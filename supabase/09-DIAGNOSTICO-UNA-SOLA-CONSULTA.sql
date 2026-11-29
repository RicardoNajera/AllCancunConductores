-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · Diagnóstico de viajes en UNA sola consulta
--
--  Copia TODO este archivo, pégalo en Supabase → SQL Editor → Run.
--  No cambia nada: solo informa. Devuelve dos tablas.
-- ══════════════════════════════════════════════════════════════════════

-- ─────────────────────────────────────────────────────────────────────
--  TABLA 1 · Resumen general
--  Dice de un tiro: ¿hay viajes?, ¿en qué estado?, ¿hay conductores
--  aprobados?, ¿hay usuarios registrados?
-- ─────────────────────────────────────────────────────────────────────
select
  'viajes por estado'        as revision,
  estado::text               as dato,
  count(*)::text             as cuantos
from public.viajes
group by estado

union all

select
  'conductores por estado'   as revision,
  estado::text               as dato,
  count(*)::text             as cuantos
from public.conductores
group by estado

union all

select 'TOTAL de viajes', '', count(*)::text
from public.viajes

union all

select 'USUARIOS registrados', '', count(*)::text
from auth.users

order by 1, 3 desc;

-- ─────────────────────────────────────────────────────────────────────
--  TABLA 2 · Los últimos 10 viajes
--  Para ver si el último pedido llegó bien y con qué datos.
-- ─────────────────────────────────────────────────────────────────────
select
  id,
  estado,
  conductor_id is null  as sin_conductor,
  origen_texto,
  destino_texto,
  solicitado_en
from public.viajes
order by solicitado_en desc nulls last
limit 10;
