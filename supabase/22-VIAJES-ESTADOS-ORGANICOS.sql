alter type public.estado_viaje add value if not exists 'en_viaje';
alter type public.estado_viaje add value if not exists 'llegado';

create or replace function public.viaje_avanzar(p_viaje_id uuid, p_estado text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_conductor_id uuid;
  v_filas        int;
begin
  if p_estado not in ('en_camino','a_bordo','en_viaje','llegado','completado','cancelado') then
    return false;
  end if;

  select c.id into v_conductor_id
    from public.conductores c
   where c.perfil_id = auth.uid()
     and c.estado = 'aprobado'
   limit 1;

  if v_conductor_id is null then
    return false;
  end if;

  update public.viajes v
     set estado = p_estado::public.estado_viaje,
         aceptado_en   = case when p_estado = 'en_camino' then coalesce(v.aceptado_en, now()) else v.aceptado_en end,
         iniciado_en   = case when p_estado = 'a_bordo'   then coalesce(v.iniciado_en, now()) else v.iniciado_en end,
         terminado_en  = case when p_estado = 'completado' then coalesce(v.terminado_en, now()) else v.terminado_en end,
         cancelado_en  = case when p_estado = 'cancelado' then coalesce(v.cancelado_en, now()) else v.cancelado_en end,
         cancelado_por = case when p_estado = 'cancelado' then coalesce(v.cancelado_por, 'conductor') else v.cancelado_por end,
         actualizado_en = now()
   where v.id = p_viaje_id
     and v.conductor_id = v_conductor_id
     and (
       (p_estado = 'en_camino'  and v.estado = 'aceptado') or
       (p_estado = 'a_bordo'    and v.estado in ('aceptado','en_camino')) or
       (p_estado = 'en_viaje'   and v.estado in ('a_bordo','en_camino')) or
       (p_estado = 'llegado'    and v.estado in ('en_viaje','a_bordo')) or
       (p_estado = 'completado' and v.estado in ('llegado','en_viaje','a_bordo')) or
       (p_estado = 'cancelado'  and v.estado in ('aceptado','en_camino','a_bordo','en_viaje'))
     );

  get diagnostics v_filas = row_count;

  if v_filas = 1 and p_estado = 'completado' then
    update public.conductores
       set viajes_completados = viajes_completados + 1
     where id = v_conductor_id;
  end if;

  return v_filas = 1;
end;
$$;

create or replace function public.viaje_cancelar(p_viaje_id uuid, p_motivo text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_conductor_id uuid;
  v_filas        int;
begin
  select c.id into v_conductor_id
    from public.conductores c
   where c.perfil_id = auth.uid()
     and c.estado = 'aprobado'
   limit 1;

  update public.viajes v
     set estado = 'cancelado',
         cancelado_en = coalesce(v.cancelado_en, now()),
         cancelado_por = case
                           when v.cliente_id = auth.uid() then 'cliente'
                           when v.conductor_id = v_conductor_id then 'conductor'
                           else 'sistema'
                         end,
         cancelado_motivo = coalesce(nullif(trim(p_motivo), ''), v.cancelado_motivo),
         actualizado_en = now()
   where v.id = p_viaje_id
     and v.estado in ('solicitado','aceptado','en_camino','a_bordo','en_viaje')
     and (
       v.cliente_id = auth.uid()
       or (v_conductor_id is not null and v.conductor_id = v_conductor_id)
     );

  get diagnostics v_filas = row_count;
  return v_filas = 1;
end;
$$;

revoke all on function public.viaje_avanzar(uuid, text) from public;
revoke all on function public.viaje_cancelar(uuid, text) from public;
grant execute on function public.viaje_avanzar(uuid, text) to authenticated;
grant execute on function public.viaje_cancelar(uuid, text) to authenticated;

notify pgrst, 'reload schema';

select 'estados del viaje' as chequeo,
       string_agg(e.enumlabel, ' → ' order by e.enumsortorder) as resultado
from pg_enum e
join pg_type t on t.oid = e.enumtypid
where t.typname = 'estado_viaje'
union all
select 'rpc viajes',
       string_agg(proname, ', ' order by proname)
from pg_proc
where pronamespace = 'public'::regnamespace
  and proname in ('tomar_viaje','viaje_avanzar','viaje_cancelar')
union all
select 'viajes libres ahora',
       count(*)::text
from public.viajes
where estado = 'solicitado' and conductor_id is null;
