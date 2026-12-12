const CACHE_NAME = 'dp-crm-v4'; // Поменял версию, чтобы сбросить старый кэш
const ASSETS = [
  './',
  './index.html',
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2',
  'https://cdn.jsdelivr.net/npm/chart.js',
  'https://cdn.jsdelivr.net/npm/sortablejs@latest/Sortable.min.js'
];

self.addEventListener('install', (e) => {
  self.skipWaiting(); // Принудительно активируем новый SW
  e.waitUntil(caches.open(CACHE_NAME).then((cache) => cache.addAll(ASSETS)));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(clients.claim()); // Сразу берем контроль над страницей
});

self.addEventListener('fetch', (e) => {
  // Сначала пытаемся загрузить из сети, если нет - из кэша
  e.respondWith(
    fetch(e.request).then((response) => {
      const responseClone = response.clone();
      caches.open(CACHE_NAME).then((cache) => {
        cache.put(e.request, responseClone);
      });
      return response;
    }).catch(() => caches.match(e.request))
  );
});
