// sw.js - Service Worker JadwalPersib (Web Push Notification Handler)

self.addEventListener('install', (event) => {
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim());
});

// Menerima Push Notification dari Cloudflare Worker
self.addEventListener('push', (event) => {
  let payload = {
    title: 'JadwalPersib • Pengingat Laga',
    body: 'Persib Bandung akan bertanding 1 jam lagi! Siap-siap dukung Maung Bandung!',
    url: '/',
    tag: 'jadwalpersib-match-reminder'
  };

  if (event.data) {
    try {
      const parsed = event.data.json();
      payload = { ...payload, ...parsed };
    } catch (e) {
      payload.body = event.data.text() || payload.body;
    }
  }

  const options = {
    body: payload.body,
    icon: '/assets/logos/logo_192.png',
    badge: '/assets/logos/logo.png',
    tag: payload.tag || 'jadwalpersib-match-reminder',
    renotify: true,
    vibrate: [200, 100, 200],
    data: {
      url: payload.url || '/'
    }
  };

  event.waitUntil(
    self.registration.showNotification(payload.title, options)
  );
});

// Saat notifikasi diklik -> buka atau fokuskan tab JadwalPersib
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const targetUrl = (event.notification.data && event.notification.data.url) || '/';

  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        if ('focus' in client) {
          client.navigate(targetUrl).catch(() => {});
          return client.focus();
        }
      }
      if (self.clients.openWindow) {
        return self.clients.openWindow(targetUrl);
      }
    })
  );
});
