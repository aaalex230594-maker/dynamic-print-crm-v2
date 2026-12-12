const CACHE_NAME = 'dp-crm-v2';
const ASSETS = [
  './',
  './index.html', // ВАЖНО: Если твой файл называется иначе (например, crm.html), поменяй название здесь!
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2',
  'https://cdn.jsdelivr.net/npm/chart.js'
];

self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE_NAME).then((cache) => cache.addAll(ASSETS)));
});

self.addEventListener('fetch', (e) => {
  e.respondWith(caches.match(e.request).then((res) => res || fetch(e.request)));
});
