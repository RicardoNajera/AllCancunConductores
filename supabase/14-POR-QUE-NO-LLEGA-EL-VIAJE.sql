-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · 14 — POR QUÉ NO LLEGA EL VIAJE
--
--  Copia todo, pega en Supabase → SQL Editor → Run. NO cambia nada.
--
--  Revisa las 4 condiciones que tienen que cumplirse para que un viaje
--  pedido en All Cancún aparezca en la app del conductor:
--
--    1. El viaje existe y está en estado 'solicitado'
--    2. Tu ficha de conductor está 'aprobado'
--    3. Existe la política RLS que deja al conductor ver viajes libres
--    4. Realtime está activo en public.viajes
--
--  Las cuatro tienen que estar en OK. La que salga MAL es la causa.
-- ══════════════════════════════════════════════════════════════════════

-- ── 1. ¿Hay viajes solicitados ahora mismo? ───────────────────────────
select '1. VIAJES SOLICITADOS' as revision,
       case when count(*) = 0 then 'NINGUNO — el cliente no llegó a crear el viaje'
            else 'OK (' || count(*) || ' esperando)' end as valor
from public.viajes
where estado = 'solicitado' and conductor_id is null;

-- Detalle de los últimos viajes (para ver si se creó y en qué estado quedó)
select '1b. ULTIMOS VIAJES' as revision,
       estado::text || ' · ' || coalesce(origen_texto, '?') || ' -> ' ||
       coalesce(destino_texto, '?') || ' · ' ||
       to_char(solicitado_en, 'HH24:MI:SS') ||
       case when conductor_id is null then ' · SIN CONDUCTOR' else ' · TOMADO' end as valor
from public.viajes
order by solicitado_en desc
limit 5;

-- ── 2. ¿Tu ficha está aprobada? ───────────────────────────────────────
select '2. FICHA CONDUCTOR' as revision,
       coalesce(estado, 'SIN ESTADO') || ' · vehiculo=' || coalesce(vehiculo, '?') ||
       ' · en_linea=' || coalesce(en_linea::text, 'null') as valor
from public.conductores
order by actualizado_en desc;

-- ── 3. ¿Existe la política que deja ver viajes libres? ────────────────
select '3. POLITICA SELECT LIBRES' as revision,
       case when exists (
              select 1 from pg_policies
               where schemaname = 'public' and tablename = 'viajes'
                 and policyname = 'Conductor ve viajes libres')
            then 'OK' else 'FALTA — corre 05-FIX-conductor-ve-solicitados.sql' end as valor;

-- ── 4. ¿Realtime está activo en public.viajes? ────────────────────────
select '4. REALTIME EN VIAJES' as revision,
       case when exists (
              select 1 from pg_publication_tables
               where pubname = 'supabase_realtime'
                 and schemaname = 'public' and tablename = 'viajes')
            then 'OK' else 'NO — el respaldo de 4 s igual lo trae' end as valor;

-- ── 5. ¿Existe la función para aceptar? ───────────────────────────────
select '5. FUNCION tomar_viaje' as revision,
       case when to_regprocedure('public.tomar_viaje(uuid)') is not null
            then 'OK' else 'FALTA — corre 04-FIX-tomar-viaje.sql' end as valor;
