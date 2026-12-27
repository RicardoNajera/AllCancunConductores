/* ===================================================================
   All Conductor — Service Worker
   Estrategia:
   - Código propio (app.js, jsfiles/, config.js) -> NETWORK-FIRST.
     Antes era stale-while-revalidate: servía la copia vieja y recién
     en la siguiente visita traía la nueva, así que un arreglo publicado
     requería recargar dos veces (y con suerte). Ahora siempre se ejecuta
     lo último; la caché solo responde si no hay conexión.
   - Navegaciones -> network-first con fallback al shell cacheado.
   - Imágenes e iconos -> cache-first: pesan y no cambian.
   - CDNs (Tailwind, Leaflet, fuentes, Lucide) -> cache-first runtime
     para que la app funcione sin conexión después de la primera visita.
   =================================================================== */

const VERSION = 'allconductor-v1.6.4';
const SHELL_CACHE = `allconductor-shell-${VERSION}`;
const RUNTIME_CACHE = `allconductor-runtime-${VERSION}`;

const SHELL_ASSETS = [
  './',
  './index.html',
  './config.js',
  './app.js',
  './jsfiles/supabase.js',
  './jsfiles/viajes.js',
  './jsfiles/forense.js',
  './jsfiles/instalar-app.js',
  './jsfiles/install.js',
  './manifest.json',
  './icons/icon.svg',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './icons/icon-maskable-512.png'
];

/* ---------- Install ---------- */
self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(SHELL_CACHE)
      .then((cache) =>
        Promise.allSettled(SHELL_ASSETS.map((asset) => cache.add(new Request(asset, { cache: 'reload' }))))
      )
      .then(() => self.skipWaiting())
  );
});

/* ---------- Activate ---------- */
self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((key) => key !== SHELL_CACHE && key !== RUNTIME_CACHE)
            .map((key) => caches.delete(key))
        )
      )
      .then(() => self.clients.claim())
  );
});

/* ---------- Helpers ---------- */
const isNavigation = (request) => request.mode === 'navigate';

const isCacheableGet = (request) =>
  request.method === 'GET' && !request.url.startsWith('chrome-extension://');

async function staleWhileRevalidate(request, cacheName) {
  const cache = await caches.open(cacheName);
  const cached = await cache.match(request);

  const network = fetch(request)
    .then((response) => {
      if (response && (response.ok || response.type === 'opaque')) {
        cache.put(request, response.clone());
      }
      return response;
    })
    .catch(() => null);

  if (cached) return cached;

  const fresh = await network;
  if (fresh) return fresh;

  // Último recurso: página offline mínima (solo para navegaciones)
  if (isNavigation(request)) {
    const shell = await cache.match('./index.html');
    if (shell) return shell;
  }
  return new Response('Recurso no disponible sin conexión.', {
    status: 503,
    headers: { 'Content-Type': 'text/plain; charset=utf-8' }
  });
}

/* Código propio: red primero, caché solo como respaldo sin conexión. */
async function networkFirstCode(request) {
  const cache = await caches.open(SHELL_CACHE);
  try {
    const response = await fetch(request);
    if (response && response.ok) cache.put(request, response.clone());
    return response;
  } catch (error) {
    const cached = await cache.match(request);
    return (
      cached ||
      new Response('// Sin conexión', {
        status: 503,
        headers: { 'Content-Type': 'text/javascript; charset=utf-8' }
      })
    );
  }
}

/* ¿Es código propio de la app? (lo que no conviene servir viejo) */
const isAppCode = (url) =>
  /\.(js|css|json|webmanifest)$/i.test(new URL(url).pathname);

/* Imágenes, iconos y fuentes: pesados y estables. */
const isHeavyStable = (url) =>
  /\.(png|jpe?g|webp|avif|gif|svg|ico|woff2?|ttf|otf)$/i.test(new URL(url).pathname);

async function networkFirstNavigation(request) {
  try {
    const response = await fetch(request);
    if (response && response.ok) {
      const cache = await caches.open(SHELL_CACHE);
      cache.put('./index.html', response.clone());
    }
    return response;
  } catch (error) {
    const cache = await caches.open(SHELL_CACHE);
    const shell = (await cache.match(request)) || (await cache.match('./index.html')) || (await cache.match('./'));
    return (
      shell ||
      new Response('<h1>All Conductor</h1><p>Sin conexión. Vuelve a abrir la app.</p>', {
        status: 200,
        headers: { 'Content-Type': 'text/html; charset=utf-8' }
      })
    );
  }
}

/* ---------- Fetch ---------- */
self.addEventListener('fetch', (event) => {
  const { request } = event;

  if (!isCacheableGet(request)) return;

  // El mapa (tiles de OpenStreetMap) siempre va a red con fallback a caché.
  if (/tile\.openstreetmap\.org/.test(request.url)) {
    event.respondWith(
      caches.open(RUNTIME_CACHE).then(async (cache) => {
        try {
          const response = await fetch(request);
          if (response && (response.ok || response.type === 'opaque')) {
            cache.put(request, response.clone());
          }
          return response;
        } catch (error) {
          const cachedTile = await cache.match(request);
          return (
            cachedTile ||
            new Response('', { status: 204, statusText: 'offline-tile' })
          );
        }
      })
    );
    return;
  }

  if (isNavigation(request)) {
    event.respondWith(networkFirstNavigation(request));
    return;
  }

  // Código propio del mismo origen: red primero, para no servir JS viejo.
  const mismoOrigen = new URL(request.url).origin === self.location.origin;
  if (mismoOrigen && isAppCode(request.url)) {
    event.respondWith(networkFirstCode(request));
    return;
  }

  // Imágenes e iconos propios: cache primero, pesan y no cambian.
  if (mismoOrigen && isHeavyStable(request.url)) {
    event.respondWith(
      caches.open(SHELL_CACHE).then(async (cache) => {
        const cached = await cache.match(request);
        if (cached) return cached;
        const response = await fetch(request);
        if (response && response.ok) cache.put(request, response.clone());
        return response;
      })
    );
    return;
  }

  event.respondWith(staleWhileRevalidate(request, RUNTIME_CACHE));
});

/* ---------- Mensajes desde la app ---------- */
self.addEventListener('message', (event) => {
  const data = event.data || {};
  if (data.type === 'SKIP_WAITING') {
    self.skipWaiting();
  }
  if (data.type === 'PING') {
    event.source && event.source.postMessage({ type: 'PONG', version: VERSION });
  }
});
