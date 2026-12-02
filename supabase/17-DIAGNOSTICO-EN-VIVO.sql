-- ══════════════════════════════════════════════════════════════════════
--  DIAGNÓSTICO DEFINITIVO — copia TODO y pega el resultado
--  Supabase → SQL Editor → New query → Run
--
--  No modifica nada. Solo lee. Es seguro correrlo.
-- ══════════════════════════════════════════════════════════════════════

-- 1) La columna estado: tipo real, default y si acepta NULL
select
  'A · COLUMNA viajes.estado' as bloque,
  data_type,
  udt_name,
  is_nullable,
  column_default
from information_schema.columns
where table_schema = 'public' and table_name = 'viajes' and column_name = 'estado';


-- 2) TODAS las funciones / triggers que toquen viajes.estado
select
  'B · TRIGGERS de viajes' as bloque,
  t.tgname                    as nombre,
  pg_get_triggerdef(t.oid)    as definicion
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname = 'viajes' and not t.tgisinternal;


-- 3) TODAS las funciones de public que escriban en viajes
select
  'C · FUNCIONES que escriben viajes' as bloque,
  p.oid::regprocedure::text as firma,
  case when pg_get_functiondef(p.oid) ilike '%estado%' then 'SI' end as toca_estado,
  pg_get_functiondef(p.oid) as definicion
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and pg_get_functiondef(p.oid) ilike '%viajes%'
  and pg_get_functiondef(p.oid) ~* '(insert\s+into|update)\s+(public\.)?viajes';


-- 4) Las políticas RLS de viajes (la de UPDATE es la sospechosa)
select
  'D · POLITICAS viajes' as bloque,
  policyname,
  cmd,
  qual        as usando,
  with_check  as validando
from pg_policies
where schemaname = 'public' and tablename = 'viajes';


-- 5) El viaje que falla, tal cual está
select 'E · EL VIAJE que falla' as bloque, *
from public.viajes
where id = 'a9dfbf3b-bd91-40b7-9834-3d64e60d428d';
