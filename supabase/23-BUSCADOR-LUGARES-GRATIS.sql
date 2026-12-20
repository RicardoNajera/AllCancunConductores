/* =====================================================================
   23 — Buscador de lugares tipo Google Maps a costo $0
   ---------------------------------------------------------------------
   Crea la tabla `lugares` (POIs de Cancún: clínicas, farmacias, escuelas,
   tiendas, plazas, direcciones, comercios) y la función
   `buscar_lugares(q, lat, lng, limite)` que busca por nombre, alias,
   dirección y colonia ignorando acentos, ordenando por coincidencia y
   cercanía.

   - Cuesta $0 por búsqueda: es Postgres en Supabase, no una API externa.
   - Índice GIN trigram: encuentra aunque escribas "clinica juarez",
     "clínica Juárez" o con una errata ("clnca juarez").
   - Público de lectura (RLS: solo activos). La escritura se hace con la
     service_role desde el script de importación o desde el panel.

   Ejecutar en el SQL Editor de Supabase. Es idempotente.
   ===================================================================== */

create extension if not exists pg_trgm;
create extension if not exists unaccent;

/* ------------------------------- Tabla ------------------------------- */
create table if not exists public.lugares (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null,
  alias          text,                          -- "la clínica del IMSS", "cruz roja"
  categoria      text,                          -- clinic, pharmacy, school, shop, …
  direccion      text,
  colonia        text,
  lat            double precision not null,
  lng            double precision not null,
  telefono       text,
  fuente         text not null default 'osm',   -- osm | comercio | google
  externo_id     text,                          -- "node/123" de OSM, place_id de Google
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  texto_busqueda text                           -- normalizado por trigger
);

/* Un mismo lugar no se duplica al re-importar OSM */
create unique index if not exists lugares_fuente_externo
  on public.lugares (fuente, externo_id);

create index if not exists lugares_tipo_idx on public.lugares (categoria);

/* --------------------- Normalización (sin acentos) -------------------
   `unaccent` de un argumento es STABLE y no puede usarse en un índice;
   por eso el texto normalizado se calcula en un trigger y el índice vive
   sobre esa columna. */
create or replace function public.lugares_normalizar()
returns trigger
language plpgsql
set search_path = public, extensions
as $$
begin
  new.texto_busqueda := lower(
    unaccent(
      coalesce(new.nombre, '') || ' ' ||
      coalesce(new.alias, '') || ' ' ||
      coalesce(new.direccion, '') || ' ' ||
      coalesce(new.colonia, '')
    )
  );
  return new;
end $$;

drop trigger if exists trg_lugares_normalizar on public.lugares;
create trigger trg_lugares_normalizar
  before insert or update on public.lugares
  for each row execute function public.lugares_normalizar();

/* Rellena los que ya existían */
update public.lugares set nombre = nombre where texto_busqueda is null;

create index if not exists lugares_texto_trgm
  on public.lugares using gin (texto_busqueda gin_trgm_ops);

/* ------------------------------ Permisos ----------------------------- */
alter table public.lugares enable row level security;

drop policy if exists "lugares_lectura_publica" on public.lugares;
create policy "lugares_lectura_publica"
  on public.lugares for select
  using (activo);

grant select on public.lugares to anon, authenticated;

/* ------------------------------ Buscador -----------------------------
   Devuelve los lugares activos que coinciden, mejor primero:
     1) los que EMPIEZAN con lo escrito,
     2) luego por similitud trigram + cercanía (25 km de influencia).
   `p_lat`/`p_lng` son opcionales: sin ellos solo ordena por texto. */
create or replace function public.buscar_lugares(
  p_q      text,
  p_lat    double precision default null,
  p_lng    double precision default null,
  p_limite integer default 8
)
returns table (
  id        uuid,
  nombre    text,
  direccion text,
  categoria text,
  lat       double precision,
  lng       double precision,
  fuente    text,
  sim       double precision,
  distancia double precision
)
language sql
stable
security definer
set search_path = public, extensions
as $$
  with entrada as (
    select btrim(lower(unaccent(coalesce(p_q, '')))) as q
  )
  select
    l.id, l.nombre, l.direccion, l.categoria, l.lat, l.lng, l.fuente,
    similarity(l.texto_busqueda, e.q) as sim,
    case
      when p_lat is not null and p_lng is not null then
        6371000 * 2 * asin(least(1, sqrt(
          power(sin(radians(l.lat - p_lat) / 2), 2) +
          cos(radians(p_lat)) * cos(radians(l.lat)) *
          power(sin(radians(l.lng - p_lng) / 2), 2)
        )))
    end as distancia
  from public.lugares l, entrada e
  where l.activo
    and e.q <> ''
    and (
      l.texto_busqueda like '%' || e.q || '%'
      or l.texto_busqueda % e.q
    )
  order by
    case when l.texto_busqueda like e.q || '%' then 0 else 1 end,
    (
      similarity(l.texto_busqueda, e.q) +
      case
        when p_lat is not null and p_lng is not null then
          least(1, 1 - (
            6371000 * 2 * asin(least(1, sqrt(
              power(sin(radians(l.lat - p_lat) / 2), 2) +
              cos(radians(p_lat)) * cos(radians(l.lat)) *
              power(sin(radians(l.lng - p_lng) / 2), 2)
            ))) / 25000
          )) * 0.5
        else 0
      end
    ) desc,
    l.nombre
  limit greatest(1, least(coalesce(p_limite, 8), 25));
$$;

grant execute on function public.buscar_lugares(text, double precision, double precision, integer)
  to anon, authenticated;

/* ------------------------- Alta / edición manual ---------------------
   Para dar de alta un lugar a mano con sesión iniciada (sin service_role).
   Revisa si ya existe por nombre + cercanía antes de insertar. */
create or replace function public.guardar_lugar(
  p_nombre    text,
  p_lat       double precision,
  p_lng       double precision,
  p_categoria text default null,
  p_direccion text default null,
  p_colonia   text default null,
  p_alias     text default null,
  p_fuente    text default 'comercio',
  p_externo   text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_id uuid;
begin
  if p_externo is not null then
    select id into v_id from public.lugares
      where fuente = p_fuente and externo_id = p_externo;
  end if;

  if v_id is null then
    select id into v_id from public.lugares
      where activo
        and lower(unaccent(nombre)) = lower(unaccent(coalesce(p_nombre, '')))
        and abs(lat - p_lat) < 0.002 and abs(lng - p_lng) < 0.002
      limit 1;
  end if;

  if v_id is not null then
    update public.lugares set
      nombre = coalesce(nullif(p_nombre, ''), nombre),
      categoria = coalesce(p_categoria, categoria),
      direccion = coalesce(p_direccion, direccion),
      colonia = coalesce(p_colonia, colonia),
      alias = coalesce(p_alias, alias),
      activo = true
    where id = v_id;
    return v_id;
  end if;

  insert into public.lugares (nombre, alias, categoria, direccion, colonia, lat, lng, fuente, externo_id)
  values (p_nombre, p_alias, p_categoria, p_direccion, p_colonia, p_lat, p_lng, coalesce(p_fuente, 'comercio'), p_externo)
  returning id into v_id;
  return v_id;
end $$;

grant execute on function public.guardar_lugar(text, double precision, double precision, text, text, text, text, text, text)
  to authenticated;

/* ------------------------------- Prueba ------------------------------
   select * from public.buscar_lugares('clinica juarez', 21.1619, -86.8515, 5);
   --------------------------------------------------------------------- */
