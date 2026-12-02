-- ══════════════════════════════════════════════════════════════════════
--  19 · ARREGLO REAL: el trigger trg_viaje_sellar_cancelacion
--
--  CAUSA CONFIRMADA (reproducida en Postgres 17 con tus triggers)
--
--  El trigger hacía:
--      if new.estado = 'cancelado'
--         and coalesce(old.estado, '') <> 'cancelado' then
--
--  Ese coalesce(old.estado, '') es el error. `old.estado` es del enum
--  estado_viaje, y '' NO es un valor del enum. Al evaluar
--  coalesce(NULL, '') Postgres intenta castear '' a estado_viaje y
--  revienta con:
--      invalid input value for enum estado_viaje: ""
--
--  Ese es EXACTAMENTE el error que sale al aceptar un viaje, porque
--  tomar_viaje() hace un UPDATE que dispara este trigger.
--
--  LA CORRECCIÓN
--  Comparar como texto (old.estado::text) en vez de como enum. Así el
--  '' nunca se castea al enum y no puede fallar.
--
--  QUÉ NO CAMBIA
--  El trigger sigue sellando cancelado_en y cancelado_por igual que
--  antes. Solo deja de reventar cuando old.estado viene null.
--
--  CÓMO USARLO
--  Supabase → SQL Editor → pega TODO → Run. Es idempotente.
-- ══════════════════════════════════════════════════════════════════════

create or replace function public.viaje_sellar_cancelacion()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  /* Antes: coalesce(old.estado, '')  ->  casteaba '' al enum y fallaba.
     Ahora: se compara como texto, que sí admite '' sin romper nada. */
  if new.estado = 'cancelado'
     and coalesce(old.estado::text, '') <> 'cancelado' then

    new.cancelado_en := coalesce(new.cancelado_en, now());

    new.cancelado_por := coalesce(
      new.cancelado_por,
      case
        when auth.uid() = new.cliente_id  then 'cliente'
        when auth.uid() = new.conductor_id then 'conductor'
        else 'sistema'
      end
    );
  end if;

  return new;
end $function$;

comment on function public.viaje_sellar_cancelacion() is
  'Sella cancelado_en y cancelado_por. Compara old.estado como texto para no castear el enum con la cadena vacia.';

-- El trigger ya existe y apunta a esta función; no hace falta recrearlo.
-- Se deja por si en algún momento se perdió.
drop trigger if exists trg_viaje_sellar_cancelacion on public.viajes;
create trigger trg_viaje_sellar_cancelacion
  before update on public.viajes
  for each row execute function public.viaje_sellar_cancelacion();
