-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · Estado real: RLS, políticas y cuentas
--  Copia todo, pega en SQL Editor, Run. No cambia nada.
-- ══════════════════════════════════════════════════════════════════════

select 'RLS' as revision, c.relname::text as dato,
       case when c.relrowsecurity then 'ACTIVADO' else 'DESACTIVADO' end as valor
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname in ('viajes','conductores','perfiles')
  and c.relkind = 'r'

union all

select 'POLITICA viajes', policyname::text, cmd::text
from pg_policies where schemaname='public' and tablename='viajes'

union all

select 'CUENTAS auth', 'total', count(*)::text from auth.users

union all

select 'CUENTAS auth', 'confirmadas',
       count(*)::text from auth.users where email_confirmed_at is not null

union all

select 'PERFILES', 'filas', count(*)::text from public.perfiles

union all

select 'CONDUCTORES', 'filas', count(*)::text from public.conductores

union all

select 'VIAJES', 'filas', count(*)::text from public.viajes

order by 1, 2;
