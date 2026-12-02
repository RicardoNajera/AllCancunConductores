-- ══════════════════════════════════════════════════════════════════════
--  DIAGNÓSTICO · CERO AGREGADOS
--
--  Supabase → SQL Editor → New query → pega TODO → Run
--
--  No usa count, min, max, sum ni string_agg. Devuelve exactamente
--  UNA fila con 11 columnas. No modifica nada.
-- ══════════════════════════════════════════════════════════════════════

select
  /* 1 · EL SOSPECHOSO: el default de viajes.estado */
  coalesce((
    select c.column_default
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.table_name   = 'viajes'
       and c.column_name  = 'estado'
     limit 1
  ), '(SIN DEFAULT)')                    as default_estado,

  /* 2 · Tipo real de la columna */
  coalesce((
    select c.udt_name
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.table_name   = 'viajes'
       and c.column_name  = 'estado'
     limit 1
  ), '(NO EXISTE)')                      as tipo_estado,

  /* 3 · ¿Acepta NULL? */
  coalesce((
    select c.is_nullable
      from information_schema.columns c
     where c.table_schema = 'public'
       and c.table_name   = 'viajes'
       and c.column_name  = 'estado'
     limit 1
  ), '?')                                as acepta_null,

  /* 4 · La firma de tomar_viaje (si hay varias, sale la primera) */
  coalesce((
    select p.oid::regprocedure::text
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname = 'tomar_viaje'
     limit 1
  ), '(NO EXISTE)')                      as firma_tomar_viaje,

  /* 5 · ¿Cuántos parámetros tiene? */
  coalesce((
    select p.pronargs::text
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname = 'tomar_viaje'
     limit 1
  ), '?')                                as num_parametros,

  /* 6 · Cuerpo de la función: ¿usa p_estado o escribe estado a mano? */
  coalesce((
    select case
             when pg_get_functiondef(p.oid) ilike '%p_estado%'    then '⚠ USA p_estado'
             when pg_get_functiondef(p.oid) ilike '%estado = %'  then 'escribe estado'
             else 'no toca estado'
           end
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname = 'tomar_viaje'
     limit 1
  ), '?')                                as que_hace_con_estado,

  /* 7 · Triggers de viajes */
  coalesce((
    select t.tgname
      from pg_trigger t
      join pg_class c      on c.oid = t.tgrelid
      join pg_namespace n  on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relname = 'viajes'
       and not t.tgisinternal
     limit 1
  ), '(NINGUNO)')                        as primer_trigger,

  /* 8 · Política UPDATE */
  coalesce((
    select pol.policyname
      from pg_policies pol
     where pol.schemaname = 'public'
       and pol.tablename  = 'viajes'
       and pol.cmd        = 'UPDATE'
     limit 1
  ), '(NINGUNA)')                        as politica_update,

  /* 9 · El viaje que falla */
  coalesce((
    select v.estado::text
      from public.viajes v
     where v.id = 'a9dfbf3b-bd91-40b7-9834-3d64e60d428d'
     limit 1
  ), '(ya no existe)')                   as estado_del_viaje_que_falla,

  /* 10 · Versión */
  current_setting('server_version')      as pg_version,

  /* 11 · Base en la que corre esto */
  current_database()                     as base_actual;
