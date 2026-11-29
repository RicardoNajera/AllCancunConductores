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

-- 4) Su perfil NO se toca: `rol` es el enum rol_usuario, cuyo único valor
--    de aplicación es 'cliente' y no incluye 'conductor'. Además cambiarlo
--    es privilegio del sistema. Que alguien sea conductor lo determina su
--    fila en public.conductores, no el rol del perfil (ver
--    jsfiles/supabase.js, ensureProfile).

notify pgrst, 'reload schema';

-- 5) Verificación: la ficha debe salir con 'aprobado'
select c.id, u.email, c.estado, c.vehiculo, c.en_linea
from public.conductores c
join auth.users u on u.id = c.perfil_id
order by c.creado_en desc nulls last;

-- 6) Si el paso 2 falló con 22P02 (valor de enum inexistente), esta consulta
--    lista los valores permitidos para escribir el correcto.
select t.typname as tipo, e.enumlabel as valor, e.enumsortorder as orden
from pg_type t
join pg_enum e on e.enumtypid = t.oid
join pg_namespace n on n.oid = t.typnamespace
where n.nspname = 'public'
  and t.typname in ('rol_usuario', 'estado_conductor', 'vehiculo_tipo')
order by t.typname, e.enumsortorder;
