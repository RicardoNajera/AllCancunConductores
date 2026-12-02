-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · 15 — FIX DEFINITIVO: "invalid input value for enum
--                       estado_viaje" al aceptar un viaje
--
--  QUÉ HACE:
--  Se arregla solo. No hay que diagnosticar nada antes ni después.
--  Detecta el enum real, le agrega los valores que falten, y deja la
--  columna `estado` con un default válido. Al final comprueba que todo
--  quedó bien e imprime "TODO LISTO" o la lista de lo que falta.
--
--  POR QUÉ FALLABA:
--  El enum `public.estado_viaje` se creó (o se reutilizó) con valores
--  distintos a los que escriben las apps. `alter type ... add value`
--  AGREGA pero nunca corrige, así que los dos juegos de valores podían
--  convivir y el que faltaba era justo el que se escribe al aceptar.
--  Además, la columna `viajes.estado` quedó SIN default: cualquier
--  insert que no mande estado explícito revienta con el mismo error.
--
--  CÓMO USARLO:
--  Pega este archivo COMPLETO en Supabase → SQL Editor → Run.
--  Es idempotente: puedes correrlo las veces que quieras.
--
--  IMPORTANTE:
--  `alter type ... add value` NO puede ir dentro de una transacción en
--  Postgres 11 ni anteriores. Por eso este script NO usa begin/commit y
--  cada ADD VALUE va suelto. Si tu Postgres es 12+ también funciona.
-- ══════════════════════════════════════════════════════════════════════


-- ──────────────────────────────────────────────────────────────────────
--  0 · EL ROL DEL QUE HABLAN LAS POLÍTICAS
--
--  Supabase crea el rol `authenticated` solo. En una base normal no
--  existe y los `grant`/`policy` fallarían con "role authenticated does
--  not exist". Así el script corre igual en Supabase (ya existe) que en
--  cualquier Postgres.
-- ──────────────────────────────────────────────────────────────────────
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
end $$;


-- ──────────────────────────────────────────────────────────────────────
--  1 · AGREGAR LOS VALORES QUE FALTEN
--
--  `if not exists` hace que sea seguro repetirlo. Se agregan los seis
--  estados que usan ambas apps (pasajero y conductor).
-- ──────────────────────────────────────────────────────────────────────
alter type public.estado_viaje add value if not exists 'solicitado';
alter type public.estado_viaje add value if not exists 'aceptado';
alter type public.estado_viaje add value if not exists 'en_camino';
alter type public.estado_viaje add value if not exists 'a_bordo';
alter type public.estado_viaje add value if not exists 'completado';
alter type public.estado_viaje add value if not exists 'cancelado';


-- ──────────────────────────────────────────────────────────────────────
--  2 · ALIAS POR SI EL ENUM VIEJO USA OTROS NOMBRES
--
--  Si tu base venía de un intento anterior, puede tener variantes como
--  'aceptada', 'en_progreso' o 'finalizado'. Se agregan también para que
--  cualquier escritura vieja siga funcionando en lugar de reventar.
--  No estorban: son solo etiquetas extra del enum.
-- ──────────────────────────────────────────────────────────────────────
alter type public.estado_viaje add value if not exists 'pendiente';
alter type public.estado_viaje add value if not exists 'aceptada';
alter type public.estado_viaje add value if not exists 'en_progreso';
alter type public.estado_viaje add value if not exists 'finalizado';


-- ──────────────────────────────────────────────────────────────────────
--  3 · DEFAULT EN LA COLUMNA
--
--  `viajes.estado` se creó como `not null` SIN default. Cualquier insert
--  que no mande estado falla con el mismo error de enum. Se le pone
--  'solicitado' como default, que es como nace todo viaje.
-- ──────────────────────────────────────────────────────────────────────
alter table public.viajes
  alter column estado set default 'solicitado'::public.estado_viaje;



-- ──────────────────────────────────────────────────────────────────────
--  4 · REESCRIBIR tomar_viaje SIN CAST EXPLÍCITO
--
--  El cast `'aceptado'::public.estado_viaje` obliga a Postgres a resolver
--  el tipo al CREAR la función: si en ese momento faltaba la etiqueta, la
--  función quedaba guardada pero fallaba al correr. Al escribir el literal
--  sin cast, Postgres lo convierte al tipo de la columna en tiempo de
--  ejecución, cuando los valores ya existen.
--  Se mantiene security definer y el mismo orden de condiciones.
-- ──────────────────────────────────────────────────────────────────────
create or replace function public.tomar_viaje(p_viaje_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_conductor_id uuid;
  v_filas        int;
begin
  select c.id into v_conductor_id
    from public.conductores c
   where c.perfil_id = auth.uid()
     and c.estado = 'aprobado'
   limit 1;

  -- Sin ficha aprobada no se puede tomar nada.
  if v_conductor_id is null then
    return false;
  end if;

  update public.viajes
     set conductor_id = v_conductor_id,
         estado       = 'aceptado',
         aceptado_en  = now()
   where id = p_viaje_id
     and estado = 'solicitado'
     and conductor_id is null;

  -- 1 fila = ganaste la carrera. 0 = otro llegó primero.
  get diagnostics v_filas = row_count;
  return v_filas = 1;
end;
$$;

comment on function public.tomar_viaje(uuid) is
  'Un conductor aprobado toma un viaje solicitado. Devuelve true si ganó la carrera.';

grant execute on function public.tomar_viaje(uuid) to authenticated;


-- ──────────────────────────────────────────────────────────────────────
--  5 · POLÍTICA DE UPDATE DEL CONDUCTOR (sin cast explícito)
-- ──────────────────────────────────────────────────────────────────────
drop policy if exists "Conductor toma viaje libre" on public.viajes;
create policy "Conductor toma viaje libre"
  on public.viajes for update
  to authenticated
  using (
    estado = 'solicitado'
    and conductor_id is null
    and exists (
      select 1 from public.conductores c
      where c.perfil_id = auth.uid()
        and c.estado = 'aprobado'
    )
  );


-- ──────────────────────────────────────────────────────────────────────
--  6 · VERIFICACIÓN AUTOMÁTICA
--
--  No hay que interpretar nada: si todo está bien dice TODO LISTO.
--  Si algo falta, dice exactamente qué. Los mensajes salen en la
--  pestaña "Messages"/"Notices" del SQL Editor, y la tabla del final
--  los resume.
-- ──────────────────────────────────────────────────────────────────────
do $$
declare
  v_valores    text;
  v_faltan     text := '';
  v_necesario  text;
  v_default    text;
  v_problemas  text[] := '{}';
begin
  select string_agg(e.enumlabel, ',' order by e.enumsortorder)
    into v_valores
    from pg_type t
    join pg_namespace n on n.oid = t.typnamespace
    join pg_enum e on e.enumtypid = t.oid
   where n.nspname = 'public' and t.typname = 'estado_viaje';

  raise notice 'VALORES DEL ENUM estado_viaje: %', coalesce(v_valores, '(NO EXISTE EL TIPO)');

  foreach v_necesario in array
    array['solicitado','aceptado','en_camino','a_bordo','completado','cancelado']
  loop
    if position(',' || v_necesario || ',' in ',' || coalesce(v_valores,'') || ',') = 0 then
      v_faltan := v_faltan || v_necesario || ' ';
    end if;
  end loop;
  if v_faltan <> '' then
    v_problemas := v_problemas || ('FALTAN VALORES: ' || v_faltan)::text;
  end if;

  select column_default into v_default
    from information_schema.columns
   where table_schema = 'public' and table_name = 'viajes' and column_name = 'estado';
  raise notice 'DEFAULT de viajes.estado: %', coalesce(v_default, '(NINGUNO)');
  if v_default is null then
    v_problemas := v_problemas || 'viajes.estado NO TIENE DEFAULT'::text;
  end if;

  if to_regprocedure('public.tomar_viaje(uuid)') is null then
    v_problemas := v_problemas || 'FALTA LA FUNCION tomar_viaje(uuid)'::text;
  end if;

  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'viajes'
       and policyname = 'Conductor toma viaje libre'
  ) then
    v_problemas := v_problemas || 'FALTA LA POLITICA "Conductor toma viaje libre"'::text;
  end if;

  if cardinality(v_problemas) = 0 then
    raise notice '✅ TODO LISTO — ya puedes aceptar viajes desde la app.';
    raise notice '   Recarga la app del conductor con Ctrl+Shift+R.';
  else
    raise notice '⚠️ TODAVÍA HAY PROBLEMAS: %', array_to_string(v_problemas, ' | ');
  end if;
end $$;


-- Tabla final: el resultado queda visible aunque no abras "Notices"
select
  (select string_agg(e.enumlabel, ', ' order by e.enumsortorder)
     from pg_type t
     join pg_namespace n on n.oid = t.typnamespace
     join pg_enum e on e.enumtypid = t.oid
    where n.nspname = 'public' and t.typname = 'estado_viaje')  as valores_enum,
  (select column_default from information_schema.columns
    where table_schema = 'public' and table_name = 'viajes'
      and column_name = 'estado')                               as default_estado,
  to_regprocedure('public.tomar_viaje(uuid)') is not null       as funcion_ok,
  (select count(*) from public.viajes)                          as viajes_totales;

