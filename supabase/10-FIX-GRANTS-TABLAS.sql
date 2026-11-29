-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · CAUSA REAL: faltaban los GRANT de tabla
--
--  Síntoma: el cliente pedía el viaje y no se guardaba NADA (0 viajes),
--  el conductor no veía nada. Las políticas RLS estaban bien: el
--  problema es que al rol anon/authenticated nunca se le dio permiso
--  sobre la TABLA, así que Postgres rechaza antes de mirar RLS.
--
--     42501: permission denied for table viajes
--     hint: GRANT SELECT, INSERT ON public.viajes TO anon;
--
--  Ejecutar completo. Es idempotente: se puede correr las veces que sea.
-- ══════════════════════════════════════════════════════════════════════

-- 1) Privilegios de tabla -------------------------------------------------
--    RLS sigue filtrando fila por fila; GRANT solo abre la puerta para
--    poder llegar a la tabla. Sin esto, las políticas no se evalúan.
grant usage on schema public to anon, authenticated;

-- perfiles y conductores: el cliente lee el perfil público del conductor.
grant select on public.perfiles    to anon, authenticated;
grant select, insert, update on public.conductores to authenticated;
grant select on public.conductores to anon;

-- viajes: el cliente crea y lee los suyos; el conductor lee y actualiza.
grant select, insert, update on public.viajes to authenticated;
grant select on public.viajes to anon;

-- 2) Por si faltan secuencias (ids autoincrementales) --------------------
grant usage, select on all sequences in schema public to anon, authenticated;

-- 3) Refresco del esquema para que PostgREST vea los permisos ------------
notify pgrst, 'reload schema';

-- 4) Verificación --------------------------------------------------------
select
  table_name,
  string_agg(distinct grantee, ', ' order by grantee) as roles_con_permiso
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('viajes', 'conductores', 'perfiles')
  and grantee in ('anon', 'authenticated')
group by table_name
order by table_name;
