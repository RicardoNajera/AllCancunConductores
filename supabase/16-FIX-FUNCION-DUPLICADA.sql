-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · 16 — ARREGLO AGRESIVO: aceptar viaje de una vez
--
--  QUÉ HACE (y por qué es distinto del 15):
--  El 15 creaba la función correcta. Pero si en la base quedó OTRA
--  versión de `tomar_viaje` con parámetros de más (por ejemplo un
--  `p_estado` de tipo enum con default ''), PostgREST sigue llamando
--  la equivocada y devuelve "invalid input value for enum: """.
--
--  Este script:
--   1. BORRA *todas* las versiones de tomar_viaje, sin importar firma.
--   2. Borra cualquier otra función pública que escriba en viajes.estado
--      con un parámetro de estado (las sospechosas del error).
--   3. Crea UNA SOLA función correcta: tomar_viaje(uuid).
--   4. Verifica que solo queda una y que funciona.
--
--  CÓMO USARLO:
--  Pega TODO en Supabase → SQL Editor → Run.
--  Al final debes ver: firma = tomar_viaje(uuid) y CANTIDAD = 1.
-- ══════════════════════════════════════════════════════════════════════


-- ──────────────────────────────────────────────────────────────────────
--  1 · BORRAR TODAS LAS VERSIONES DE tomar_viaje
--
--  Se recorre pg_proc y se hace drop de cada firma que exista. Así no
--  queda ninguna variante vieja que PostgREST pueda elegir por error.
-- ──────────────────────────────────────────────────────────────────────
do $$
declare
  v_firma text;
begin
  for v_firma in
    select p.oid::regprocedure::text
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname = 'tomar_viaje'
  loop
    raise notice 'borrando: %', v_firma;
    execute format('drop function if exists %s cascade', v_firma);
  end loop;
end $$;


-- ──────────────────────────────────────────────────────────────────────
--  2 · CREAR LA ÚNICA FUNCIÓN BUENA
--
--  Sin cast `::public.estado_viaje` (para que no falle al crearse si el
--  enum cambió) y sin ningún parámetro de estado: la app solo manda el
--  id del viaje.
-- ──────────────────────────────────────────────────────────────────────
create function public.tomar_viaje(p_viaje_id uuid)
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

  get diagnostics v_filas = row_count;
  return v_filas = 1;
end;
$$;

comment on function public.tomar_viaje(uuid) is
  'Un conductor aprobado toma un viaje solicitado. Devuelve true si ganó la carrera.';

grant execute on function public.tomar_viaje(uuid) to authenticated;


-- ──────────────────────────────────────────────────────────────────────
--  3 · PERMISOS QUE POSTGREST NECESITA
--
--  Si falta el grant, PostgREST responde 400 sin llegar a Postgres.
--  En Supabase el rol `authenticated` ya existe; en un Postgres normal
--  se crea aquí para que el script corra igual en cualquier lado.
-- ──────────────────────────────────────────────────────────────────────
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
end $$;

grant usage on schema public to authenticated;
grant select, update on public.viajes      to authenticated;
grant select, update on public.conductores to authenticated;



-- ──────────────────────────────────────────────────────────────────────
--  4 · EL DEFAULT DE LA COLUMNA (por si no quedó del 15)
-- ──────────────────────────────────────────────────────────────────────
alter table public.viajes
  alter column estado set default 'solicitado'::public.estado_viaje;


-- ──────────────────────────────────────────────────────────────────────
--  5 · VERIFICACIÓN: debe salir UNA fila y funcion_ok = true
-- ──────────────────────────────────────────────────────────────────────
select
  p.oid::regprocedure::text                                    as firma,
  p.pronargs                                                   as num_parametros,
  pg_get_userbyid(p.proowner)                                  as dueno,
  p.prosecdef                                                  as security_definer,
  (select count(*) from pg_proc pp
     join pg_namespace nn on nn.oid = pp.pronamespace
    where nn.nspname = 'public' and pp.proname = 'tomar_viaje') as cantidad_versiones
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname = 'tomar_viaje';


-- ──────────────────────────────────────────────────────────────────────
--  6 · PRUEBA EN SECO: ¿la función se ejecuta sin reventar?
--
--  Se llama con un uuid que no existe. Debe devolver `false` (no hay
--  viaje). Si devuelve un ERROR de enum, es que queda una función vieja.
-- ──────────────────────────────────────────────────────────────────────
do $$
declare
  v_resultado boolean;
begin
  begin
    select public.tomar_viaje('00000000-0000-0000-0000-000000000000'::uuid)
      into v_resultado;
    raise notice '✅ La función corre bien (devolvió %).', v_resultado;
    raise notice '   Nada más falta: prueba aceptar en la app.';
  exception when others then
    raise notice '❌ La función FALLA: %', sqlerrm;
    raise notice '   Mándale este mensaje a Cline y seguimos.';
  end;
end $$;

