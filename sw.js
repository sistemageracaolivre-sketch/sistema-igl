/* IGL · Sistema da Igreja — service worker
   Rede primeiro; sem internet usa o que ficou em cache.
   Ao publicar uma versão nova, troque o número de CACHE. */
const CACHE = 'igl-v10';
const BASE = ['./', 'index.html', 'privacidade.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(BASE)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const url = e.request.url;
  const cacheavel = e.request.method === 'GET' && (url.startsWith(self.location.origin) || url.includes('cdnjs.cloudflare.com') || url.includes('cdn.jsdelivr.net') || url.includes('fonts.g'));
  if (!cacheavel) return; /* Supabase e outras APIs passam direto */
  e.respondWith(
    fetch(e.request).then(r => {
      if (r.ok) { const cp = r.clone(); caches.open(CACHE).then(c => c.put(e.request, cp)); }
      return r;
    }).catch(() => caches.match(e.request).then(r => r || caches.match('index.html')))
  );
});

/* Avisos no celular (push) */
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { titulo: 'IGL', texto: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.titulo || 'Igreja Geração Livre', {
    body: d.texto || '', icon: 'icon-192.png', badge: 'icon-192.png', tag: d.id || undefined,
    data: { link: d.link || '' }, lang: 'pt-BR'
  }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const link = (e.notification.data && e.notification.data.link) || '';
  const alvo = new URL('./' + (link ? '?ir=' + encodeURIComponent(link) : ''), self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(cs => {
    for (const c of cs) if (c.url.startsWith(self.registration.scope) && 'focus' in c) { c.navigate(alvo).catch(() => {}); return c.focus(); }
    return self.clients.openWindow(alvo);
  }));
});
