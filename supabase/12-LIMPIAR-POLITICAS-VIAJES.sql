-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · Limpiar políticas duplicadas de public.viajes
--
--  Había dos políticas INSERT ("Pedir viaje" y "Cliente crea su viaje")
--  y dos SELECT de cliente. Se dejan solo las buenas.
--  Idempotente: se puede correr las veces que haga falta.
-- ══════════════════════════════════════════════════════════════════════

-- Se borran TODAS las que se van a recrear (si no, 42710 already exists)
drop policy if exists "Pedir viaje"                  on public.viajes;
drop policy if exists "Cliente crea su viaje"        on public.viajes;
drop policy if exists "Ver mis viajes como cliente"  on public.viajes;

-- El cliente crea el viaje a su nombre, siempre como 'solicitado'
create policy "Cliente crea su viaje"
  on public.viajes for insert to authenticated
  with check (
    cliente_id = auth.uid()
    and estado = 'solicitado'::public.estado_viaje
  );

-- El cliente ve sus propios viajes (incluidos los 'solicitado')
create policy "Ver mis viajes como cliente"
  on public.viajes for select to authenticated
  using (cliente_id = auth.uid());

notify pgrst, 'reload schema';

-- Verificación: deben quedar exactamente estas 7
select policyname, cmd
from pg_policies
where schemaname = 'public' and tablename = 'viajes'
order by cmd, policyname;
