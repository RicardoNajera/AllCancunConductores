alter table public.viajes enable row level security;

drop policy if exists "Actualizar viaje" on public.viajes;
drop policy if exists "Cliente cancela su viaje" on public.viajes;
drop policy if exists "Cliente crea su viaje" on public.viajes;
drop policy if exists "Conductor toma viaje libre" on public.viajes;
drop policy if exists "Conductor ve viajes libres" on public.viajes;
drop policy if exists "Ver mis viajes como cliente" on public.viajes;
drop policy if exists "Ver viajes como conductor" on public.viajes;
drop policy if exists "viajes: cliente cancela los suyos" on public.viajes;
drop policy if exists "viajes: cliente inserta" on public.viajes;
drop policy if exists "viajes: cliente lee los suyos" on public.viajes;
drop policy if exists viajes_lee_cliente on public.viajes;
drop policy if exists viajes_lee_conductor on public.viajes;
drop policy if exists viajes_crea_cliente on public.viajes;
drop policy if exists viajes_actualiza_cliente on public.viajes;
drop policy if exists viajes_actualiza_conductor on public.viajes;

create policy viajes_lee_cliente on public.viajes
  for select to authenticated
  using (cliente_id = auth.uid());

create policy viajes_lee_conductor on public.viajes
  for select to authenticated
  using (
    exists (
      select 1 from public.conductores c
       where c.perfil_id = auth.uid() and c.estado = 'aprobado'
    )
    and (
      estado = 'solicitado'
      or conductor_id in (select c.id from public.conductores c where c.perfil_id = auth.uid())
    )
  );

create policy viajes_crea_cliente on public.viajes
  for insert to authenticated
  with check (cliente_id = auth.uid() and estado = 'solicitado' and conductor_id is null);

create policy viajes_actualiza_cliente on public.viajes
  for update to authenticated
  using (cliente_id = auth.uid() and estado in ('solicitado','aceptado'))
  with check (cliente_id = auth.uid() and estado = 'cancelado');

create policy viajes_actualiza_conductor on public.viajes
  for update to authenticated
  using (
    conductor_id in (
      select c.id from public.conductores c
       where c.perfil_id = auth.uid() and c.estado = 'aprobado'
    )
  )
  with check (
    conductor_id in (
      select c.id from public.conductores c
       where c.perfil_id = auth.uid() and c.estado = 'aprobado'
    )
  );

create or replace function public.viaje_sellar_cancelacion()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.estado = 'cancelado'
     and coalesce(old.estado::text, '') <> 'cancelado' then
    new.cancelado_en := coalesce(new.cancelado_en, now());
    new.cancelado_por := coalesce(
      new.cancelado_por,
      case
        when auth.uid() = new.cliente_id then 'cliente'
        when exists (
          select 1 from public.conductores c
           where c.id = new.conductor_id and c.perfil_id = auth.uid()
        ) then 'conductor'
        else 'sistema'
      end
    );
  end if;
  return new;
end;
$$;

drop trigger if exists trg_viaje_actualizado on public.viajes;
create trigger trg_viaje_actualizado
  before update on public.viajes
  for each row execute function public.actualizar_fecha_viaje();

create or replace function public.tomar_viaje(p_viaje_id uuid)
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

  if v_conductor_id is null then
    return false;
  end if;

  update public.viajes
     set conductor_id = v_conductor_id,
         estado       = 'aceptado',
         aceptado_en  = coalesce(aceptado_en, now()),
         actualizado_en = now()
   where id = p_viaje_id
     and estado = 'solicitado'
     and conductor_id is null;

  get diagnostics v_filas = row_count;
  return v_filas = 1;
end;
$$;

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
  if p_estado not in ('en_camino','a_bordo','completado','cancelado') then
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
       (p_estado = 'completado' and v.estado in ('aceptado','en_camino','a_bordo')) or
       (p_estado = 'cancelado'  and v.estado in ('aceptado','en_camino','a_bordo'))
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
     and v.estado in ('solicitado','aceptado','en_camino','a_bordo')
     and (
       v.cliente_id = auth.uid()
       or (v_conductor_id is not null and v.conductor_id = v_conductor_id)
     );

  get diagnostics v_filas = row_count;
  return v_filas = 1;
end;
$$;

revoke all on function public.tomar_viaje(uuid) from public;
revoke all on function public.viaje_avanzar(uuid, text) from public;
revoke all on function public.viaje_cancelar(uuid, text) from public;
grant execute on function public.tomar_viaje(uuid) to authenticated;
grant execute on function public.viaje_avanzar(uuid, text) to authenticated;
grant execute on function public.viaje_cancelar(uuid, text) to authenticated;

grant select, insert, update on public.viajes to authenticated;
grant select on public.viajes to service_role;
grant all on public.viajes to postgres;

alter view public.conductor_publico set (security_invoker = false);
grant select on public.conductor_publico to anon, authenticated;

update public.conductores c
   set estado = 'aprobado'
 where c.estado <> 'aprobado'
   and (
     exists (
       select 1 from public.permisos p
        where p.perfil_id = c.perfil_id
          and p.permiso = 'conducir'
          and p.activo
     )
     or (select count(*) from public.conductores) = 1
   );

notify pgrst, 'reload schema';

select 'conductores aprobados' as chequeo,
       (select count(*)::text from public.conductores where estado = 'aprobado')
       || ' de ' || (select count(*)::text from public.conductores) as resultado
union all
select 'politicas viajes',
       string_agg(policyname, ', ' order by policyname)
from pg_policies
where schemaname = 'public' and tablename = 'viajes'
union all
select 'rpc viajes',
       string_agg(proname, ', ' order by proname)
from pg_proc
where pronamespace = 'public'::regnamespace
  and proname in ('tomar_viaje','viaje_avanzar','viaje_cancelar')
union all
select 'realtime viajes',
       coalesce((select string_agg(schemaname || '.' || tablename, ', ')
                   from pg_publication_tables where tablename = 'viajes'), 'NO ACTIVADO')
union all
select 'vista conductor_publico',
       coalesce((select reloptions::text from pg_class where relname = 'conductor_publico'), 'sin opciones')
union all
select 'viajes libres ahora',
       count(*)::text
from public.viajes
where estado = 'solicitado' and conductor_id is null;
