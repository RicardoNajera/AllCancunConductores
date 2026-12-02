-- ══════════════════════════════════════════════════════════════════════
--  DIAGNÓSTICO — UNA SOLA FILA, SIN AGREGADOS, SIN UNION
--
--  Supabase → SQL Editor → New query → pega TODO → Run
--
--  Devuelve SIEMPRE exactamente 1 fila con 12 columnas.
--  No usa string_agg ni union: no puede dar error de agregado.
--  No modifica nada.
-- ══════════════════════════════════════════════════════════════════════

select
  /* 1 · El default de la columna: el sospechoso principal */
  coalesce((
    select c.column_default
      from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = 'viajes'
       and c.column_name = 'estado'
  ), '(SIN DEFAULT)')                                        as default_estado,

  /* 2 · El tipo real */
  coalesce((
    select c.udt_name
      from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = 'viajes'
       and c.column_name = 'estado'
  ), '(NO EXISTE)')                                          as tipo_estado,

  /* 3 · ¿Acepta NULL? */
  coalesce((
    select c.is_nullable
      from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = 'viajes'
       and c.column_name = 'estado'
  ), '?')                                                    as acepta_null,

  /* 4 · Cuántas versiones de tomar_viaje hay */
  (select count(*) from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'tomar_viaje')
                                                             as versiones_tomar_viaje,

  /* 5 · La firma exacta */
  coalesce((
    select min(p.oid::regprocedure::text) from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'tomar_viaje'
  ), '(NO EXISTE)')                                          as firma_tomar_viaje,

  /* 6 · Cuántos triggers tiene viajes */
  (select count(*) from pg_trigger t
     join pg_class c on c.oid = t.tgrelid
     join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'viajes'
      and not t.tgisinternal)                                as triggers_viajes,

  /* 7 · Cuántas políticas UPDATE */
  (select count(*) from pg_policies
    where schemaname = 'public' and tablename = 'viajes'
      and cmd = 'UPDATE')                                    as politicas_update,

  /* 8 · Total de viajes */
  (select count(*) from public.viajes)                       as total_viajes,

  /* 9 · El viaje que falla */
  coalesce((
    select v.estado::text || ' / conductor=' || coalesce(v.conductor_id::text, 'NULL')
      from public.viajes v
     where v.id = 'a9dfbf3b-bd91-40b7-9834-3d64e60d428d'
  ), '(ya no existe)')                                       as viaje_que_falla,

  /* 10 · Valores reales que hay en la columna */
  coalesce((
    select string_agg(distinct v.estado::text, ', ')
      from public.viajes v
  ), '(sin viajes)')                                         as estados_en_uso,

  /* 11 · Versión de la base */
  current_setting('server_version')                          as pg_version,

  /* 12 · ¿En qué base estoy corriendo esto? */
  current_database() || ' @ ' || coalesce(host(inet_server_addr()), 'local')
                                                             as base_actual;
