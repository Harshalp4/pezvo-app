// Background push for the Pezvo web app (app.pezvo.in). Firebase looks for
// this file at the site root. Public config only; matches firebase_options.dart.
importScripts('https://www.gstatic.com/firebasejs/11.9.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.9.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyDPiSLCB8UzODtLGwt5PZKgtm6eG8McLkU',
  appId: '1:495449621994:web:fd84aa0998b9e223015e93',
  messagingSenderId: '495449621994',
  projectId: 'pezvo-c8cd6',
  authDomain: 'pezvo-c8cd6.firebaseapp.com',
  storageBucket: 'pezvo-c8cd6.firebasestorage.app',
});

// Messages with a "notification" block are shown by the browser itself.
// Data-only messages get a simple notification here.
const messaging = firebase.messaging();
messaging.onBackgroundMessage((payload) => {
  if (payload.notification) return;
  const d = payload.data || {};
  if (!d.title) return;
  self.registration.showNotification(d.title, {
    body: d.body || '',
    icon: '/icons/Icon-192.png',
    data: d,
  });
});

// Tapping a notification opens (or focuses) the web app.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const url = (event.notification.data && event.notification.data.url) || '/';
  event.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
    for (const c of list) { if ('focus' in c) { c.navigate(url); return c.focus(); } }
    return clients.openWindow(url);
  }));
});
