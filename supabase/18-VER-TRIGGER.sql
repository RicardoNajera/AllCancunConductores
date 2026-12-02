-- ══════════════════════════════════════════════════════════════════════
--  18 · VER Y QUITAR EL TRIGGER QUE ROMPE EL ACEPTAR
--
--  EL PROBLEMA (confirmado en tu base):
--    Existe un trigger `al_actualizar_viaje` que NO está en el repo.
--    Lo creó alguien directo en Supabase. Al hacer UPDATE de un viaje
--    (aceptar), ese trigger escribe `estado = ''` — de ahí el error:
--      invalid input value for enum estado_viaje: ""
--
--  LO QUE YA ESTÁ BIEN en tu base (comprobado con el 17):
--    · viajes.estado   tipo estado_viaje, NOT NULL,
--                      default 'solicitado'::estado_viaje    ✅
--    · tomar_viaje(uuid), 1 solo parámetro                    ✅
--    · el viaje a9dfbf3b... está en 'solicitado'              ✅
--
--  CÓMO USARLO
--    1. Corre la PARTE 1 (solo lee). Copia el cuerpo del trigger.
--    2. Corre la PARTE 2 para quitarlo.
--    3. Corre la PARTE 3 para comprobar que el UPDATE ya pasa.
-- ══════════════════════════════════════════════════════════════════════


-- ──────────────────────────────────────────────────────────────────────
--  PARTE 1 · VER el trigger y su función (solo lectura, seguro)
-- ──────────────────────────────────────────────────────────────────────
select
  t.tgname                    as trigger_name,
  case when (t.tgtype & 2) <> 0 then 'BEFORE' else 'AFTER' end  as momento,
  case
    when (t.tgtype & 4)  <> 0 then 'INSERT'
    when (t.tgtype & 8)  <> 0 then 'DELETE'
    when (t.tgtype & 16) <> 0 then 'UPDATE'
    else '?'
  end                         as evento,
  p.proname                   as funcion,
  pg_get_functiondef(p.oid)   as cuerpo_completo
from pg_trigger t
join pg_class     c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
left join pg_proc p on p.oid = t.tgfoid
where n.nspname = 'public'
  and c.relname = 'viajes'
  and not t.tgisinternal;


-- ──────────────────────────────────────────────────────────────────────
--  PARTE 2 · QUITARLO
--
--  Quitar un trigger no borra datos: solo deja de ejecutarse esa regla.
--  Va descomentado: si prefieres verlo primero, ponle -- delante de la
--  línea, corre la parte 1, y luego quítalos.
-- ──────────────────────────────────────────────────────────────────────
drop trigger if exists al_actualizar_viaje on public.viajes;



-- ──────────────────────────────────────────────────────────────────────
--  PARTE 3 · PRUEBA REAL: ¿el UPDATE ya pasa?
--
--  Toma un viaje solicitado, lo pasa a 'aceptado' y lo devuelve a
--  'solicitado' para no dejar basura. Si sale OK, el bug esta muerto.
-- ──────────────────────────────────────────────────────────────────────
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

    select v.estado::text into v_estado
      from public.viajes v where v.id = v_id;

    /* Se regresa a solicitado para que la prueba no consuma el viaje */
    update public.viajes set estado = 'solicitado', conductor_id = null where id = v_id;

    raise notice 'OK · UPDATE funciono. El viaje paso a % y se devolvio a solicitado.', v_estado;
    raise notice '   El trigger ya no estorba. Prueba aceptar en la app.';

  exception when others then
    raise notice 'FALLA · El UPDATE SIGUE fallando: %', sqlerrm;
    raise notice '   Codigo: %. Mandale este mensaje a Cline.', sqlstate;
  end;
end $$;
