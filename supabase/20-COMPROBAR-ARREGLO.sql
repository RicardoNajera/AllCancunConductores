-- ══════════════════════════════════════════════════════════════════════
--  20 · COMPROBAR QUE EL ARREGLO QUEDÓ Y QUE ACEPTAR YA FUNCIONA
--
--  Supabase → SQL Editor → pega TODO → Run
--
--  1. Muestra si el trigger ya no tiene el coalesce roto.
--  2. Hace la prueba real: acepta un viaje y lo devuelve.
--
--  Lo segundo sale por NOTICE, en la pestaña "Messages"/"Notices".
-- ══════════════════════════════════════════════════════════════════════

-- ── 1 · ¿El código ya está corregido? (una fila) ──────────────────────
select
  case
    when pg_get_functiondef(p.oid) ilike '%old.estado::text%'
      then 'SI · arreglado (compara como texto)'
    when pg_get_functiondef(p.oid) ilike '%old.estado, ''''%'
      then 'NO · sigue roto (coalesce con cadena vacia)'
    else 'revisar: no se reconocio el patron'
  end                                       as estado_del_arreglo,
  case when exists (
         select 1 from pg_trigger t
          join pg_class c on c.oid = t.tgrelid
          join pg_namespace n on n.oid = c.relnamespace
         where n.nspname = 'public' and c.relname = 'viajes'
           and t.tgname = 'trg_viaje_sellar_cancelacion'
       ) then 'SI' else 'NO' end            as trigger_existe,
  case when to_regprocedure('public.tomar_viaje(uuid)') is not null
       then 'SI' else 'NO' end              as funcion_tomar_viaje
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname = 'viaje_sellar_cancelacion'
limit 1;


-- ── 2 · Prueba real: aceptar un viaje ─────────────────────────────────
do $$
declare
  v_id     uuid;
  v_estado text;
begin
  select v.id into v_id
    from public.viajes v
   where v.estado = 'solicitado'
     and v.conductor_id is null
   limit 1;

  if v_id is null then
    raise notice 'AVISO · No hay viajes solicitados libres. Pide uno desde All Cancun y repite.';
    return;
  end if;

  begin
    update public.viajes set estado = 'aceptado' where id = v_id;
    select v.estado::text into v_estado from public.viajes v where v.id = v_id;

    update public.viajes set estado = 'solicitado', conductor_id = null where id = v_id;

    raise notice 'OK · El UPDATE ya funciona. El viaje paso a % y se devolvio.', v_estado;
    raise notice '     Ahora prueba Aceptar en la app del conductor.';

  exception when others then
    raise notice 'FALLA · Sigue roto: %', sqlerrm;
    raise notice '        Codigo: %', sqlstate;
  end;
end $$;
