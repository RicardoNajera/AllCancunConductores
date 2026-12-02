-- ══════════════════════════════════════════════════════════════════════
--  DIAGNÓSTICO EN UNA SOLA CONSULTA
--
--  Supabase → SQL Editor → New query → pega TODO → Run
--
--  Devuelve SIEMPRE una tabla con varias filas (una por dato).
--  No modifica nada.
-- ══════════════════════════════════════════════════════════════════════

with datos as (

  select '1. columna estado: tipo' as dato,
         coalesce((
           select data_type || ' / ' || udt_name
             from information_schema.columns
            where table_schema = 'public' and table_name = 'viajes'
              and column_name = 'estado'
         ), 'NO EXISTE') as valor

  union all

  select '2. columna estado: default',
         coalesce((
           select column_default
             from information_schema.columns
            where table_schema = 'public' and table_name = 'viajes'
              and column_name = 'estado'
         ), '(SIN DEFAULT)')

  union all

  select '3. columna estado: acepta NULL',
         coalesce((
           select is_nullable
             from information_schema.columns
            where table_schema = 'public' and table_name = 'viajes'
              and column_name = 'estado'
         ), '?')

  union all

  select '4. triggers en viajes',
         coalesce((
           select string_agg(t.tgname || ' :: ' || pg_get_triggerdef(t.oid), ' | ')
             from pg_trigger t
             join pg_class c on c.oid = t.tgrelid
             join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relname = 'viajes'
              and not t.tgisinternal
         ), '(NINGUNO)')

  union all

  select '5. firmas de tomar_viaje',
         coalesce((
           select string_agg(p.oid::regprocedure::text, ' | ')
             from pg_proc p
             join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname = 'tomar_viaje'
         ), '(NO EXISTE)')

  union all

  select '6. politicas UPDATE de viajes',
         coalesce((
           select string_agg(policyname || ' :: using=' || coalesce(qual, '-')
                             || ' :: check=' || coalesce(with_check, '-'), ' | ')
             from pg_policies
            where schemaname = 'public' and tablename = 'viajes' and cmd = 'UPDATE'
         ), '(NINGUNA)')

  union all

  select '7. funcion que escribe estado (buscar veneno)',
         coalesce((
           select string_agg(f.firma, ' | ')
             from (
               select p.oid::regprocedure::text as firma
                 from pg_proc p
                 join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'public'
                  and p.prokind = 'f'
                  and p.oid in (
                    select pp.oid from pg_proc pp where pp.oid = p.oid
                      and pg_get_functiondef(pp.oid) ~* 'update\s+(public\.)?viajes'
                      and pg_get_functiondef(pp.oid) ilike '%estado%'
                  )
             ) f
         ), '(NINGUNA)')

  union all

  select '8. el viaje que falla existe?',
         coalesce((
           select 'si, estado=' || estado::text || ', conductor=' || coalesce(conductor_id::text, 'NULL')
             from public.viajes
            where id = 'a9dfbf3b-bd91-40b7-9834-3d64e60d428d'
         ), 'NO (ya no existe)')

  union all

  select '9. total de viajes',
         (select count(*)::text from public.viajes)

  union all

  select '10. version de Postgres',
         current_setting('server_version')

  union all

  select '11. base de datos actual',
         current_database() || ' @ ' || coalesce(inet_server_addr()::text, 'local')

)

select dato, valor from datos;
