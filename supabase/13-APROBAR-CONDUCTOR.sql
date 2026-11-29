-- ══════════════════════════════════════════════════════════════════════
--  ALL CONDUCTOR · Crear y aprobar la ficha del conductor
--
--  conductores tenía 0 filas: nadie podía ver ni tomar viajes.
--  El código crea la ficha en 'pendiente' al entrar por primera vez;
--  aquí se crea directo y se aprueba.
--
--  CAMBIA el correo de la línea marcada por el tuyo.
--  Idempotente: si ya existe la ficha, solo la aprueba.
-- ══════════════════════════════════════════════════════════════════════

-- 1) Aprobación de todos los conductores que ya existan (si hay alguno)
update public.conductores set estado = 'aprobado';

-- 2) Crear la ficha si el usuario todavía no la tiene
insert into public.conductores (perfil_id, estado, vehiculo, en_linea)
select u.id, 'aprobado', 'mototaxi', false
from auth.users u
where u.email = 'annymena.29@gmail.com'          -- ← TU CORREO AQUÍ
  and not exists (
    select 1 from public.conductores c where c.perfil_id = u.id
  );

-- 3) Aprobar la ficha recién creada (por si venía en 'pendiente')
update public.conductores c
   set estado = 'aprobado'
from auth.users u
where u.id = c.perfil_id
  and u.email = 'annymena.29@gmail.com';         -- ← TU CORREO AQUÍ

-- 4) Asegurar que su perfil tenga el rol de conductor
update public.perfiles p
   set rol = 'conductor'
from auth.users u
where u.id = p.id
  and u.email = 'annymena.29@gmail.com';         -- ← TU CORREO AQUÍ

notify pgrst, 'reload schema';

-- 5) Verificación: la ficha debe salir con 'aprobado'
select c.id, u.email, c.estado, c.vehiculo, c.en_linea
from public.conductores c
join auth.users u on u.id = c.perfil_id
order by c.creado_en desc nulls last;
