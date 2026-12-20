/* =====================================================================
   24 — Caché de búsquedas (para pagar Google lo mínimo posible)
   ---------------------------------------------------------------------
   Guarda el resultado ya normalizado de cada consulta hecha a Google
   Places desde la Edge Function `buscar-google`.

   Regla: si la consulta ya está aquí (menos de 30 días), se responde
   desde Postgres y NO se llama a Google. Con miles de usuarios, la
   mayoría de las búsquedas son las mismas decenas de lugares repetidos:
   se paga una vez y se sirve infinitas veces.

   La lee y escribe únicamente la Edge Function con service_role (RLS
   activado y sin políticas: nadie más tiene acceso).

   Correr en el SQL Editor de Supabase. Es idempotente.
   ===================================================================== */

create table if not exists public.geocache (
  consulta   text primary key,              -- consulta normalizada (minúsculas, sin acentos)
  resultado  jsonb not null default '[]',   -- mismo formato que devuelve la Edge Function
  creado_en  timestamptz not null default now()
);

create index if not exists geocache_fecha_idx on public.geocache (creado_en desc);

alter table public.geocache enable row level security;

/* Sin políticas: solo service_role (que ignora RLS) puede leer/escribir.
   La anon key del navegador no puede tocar esta tabla. */
revoke all on public.geocache from anon, authenticated;

/* Vista rápida para saber cuánto se ha ahorrado:
   select count(*) as consultas_cacheadas, max(creado_en) as ultima from public.geocache; */
