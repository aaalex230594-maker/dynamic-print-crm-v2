const CACHE_NAME = 'dp-crm-v45';
const SCOPE_URL = new URL('./', self.location.href).href;
const SCOPE_PATH = new URL('./', self.location.href).pathname;
const INDEX_URL = new URL('./index.html', self.location.href).href;
const ASSETS = [
  './',
  './index.html',
  './manifest.json',
  './supabase-js-2.120.1.min.js',
  './chart-4.6.3.min.js'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then((cache) => Promise.all(ASSETS.map((url) => cache.add(url).catch(() => null))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;

  const url = new URL(request.url);
  // Never intercept Supabase API or any other external resource.
  // API responses must always come from the network and must not be cached.
  if (url.origin !== self.location.origin) return;
  if (url.pathname.endsWith('/sw.js')) return;

  const isPage = request.mode === 'navigate'
    || (request.headers.get('accept') || '').includes('text/html');
  const isAppPage = isPage && (url.pathname === SCOPE_PATH || url.pathname === SCOPE_PATH + 'index.html');

  if (isAppPage) {
    // The HTML shell is always checked online first so users get new app versions.
    event.respondWith(
      fetch(request, { cache: 'no-store' })
        .then((response) => {
          if (response && response.ok) {
            const copy = response.clone();
            caches.open(CACHE_NAME).then((cache) => cache.put(INDEX_URL, copy));
          }
          return response;
        })
        .catch(() => caches.match(INDEX_URL).then((cached) => cached || caches.match(SCOPE_URL)))
    );
    return;
  }

  // Local static assets are cached; external APIs are handled above.
  event.respondWith(
    caches.match(request, { ignoreSearch: true }).then((cached) => {
      if (cached) return cached;
      return fetch(request).then((response) => {
        if (response && response.ok) {
          const copy = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(request, copy));
        }
        return response;
      });
    })
  );
});
