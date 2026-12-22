// Reçoit les notifications push quand l'appli n'est pas à l'écran.
// Firebase l'enregistre lui-même, avec une portée séparée du service worker
// de Flutter.

// Enregistré AVANT de charger Firebase, sinon son propre gestionnaire de clic
// passe en premier.
self.addEventListener('notificationclick', (event) => {
  const message = event.notification.data && event.notification.data.FCM_MSG;
  if (!message) return;
  event.stopImmediatePropagation();
  event.notification.close();
  event.waitUntil(openApp(message.data || {}));
});

// Safari (et tout navigateur iOS) retire l'abonnement après quelques push sans
// notification. Or Firebase n'affiche rien quand l'appli est à l'écran.
const isSafari = /AppleWebKit/.test(self.navigator.userAgent)
  && !/Chrome/.test(self.navigator.userAgent);
if (isSafari) {
  self.addEventListener('push', (event) => {
    if (event.data) event.waitUntil(showBriefly(event.data.json()));
  });
}

/** Appli à l'écran : montre la notification sans bruit et la referme. */
async function showBriefly(payload) {
  if (!payload.notification) return;
  const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  if (!tabs.some((t) => t.visibilityState === 'visible')) return;
  const { title, ...options } = payload.notification;
  await self.registration.showNotification(title, {
    ...options, silent: true, renotify: false, data: { FCM_MSG: payload },
  });
  const shown = await self.registration.getNotifications({ tag: options.tag });
  shown.forEach((notification) => notification.close());
}

/** Ramène l'onglet existant et lui transmet le clic, sinon ouvre l'appli. */
async function openApp(data) {
  const tabs = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  const tab = tabs.find((t) => t.visibilityState === 'visible') || tabs[0];
  if (tab) {
    tab.postMessage({ pushTap: data });
    return tab.focus();
  }
  const url = new URL('/', self.location.origin);
  // Relus par lib/services/push/web_push_bridge.dart.
  if (data.type) url.searchParams.set('push', data.type);
  if (data.roomName) url.searchParams.set('room', data.roomName);
  if (data.senderId) url.searchParams.set('sender', data.senderId);
  return self.clients.openWindow(url.href);
}

// Même version que le plugin (firebase_core_web : supportedFirebaseJsSdkVersion).
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-messaging-compat.js');

// Valeurs publiques, identiques à lib/firebase_options.dart.
firebase.initializeApp({
  apiKey: 'AIzaSyAkuKyE0eg_zI9SBzBCT2yKzsZ3ftMhZXk',
  authDomain: 'mon-campus-36826.firebaseapp.com',
  projectId: 'mon-campus-36826',
  storageBucket: 'mon-campus-36826.firebasestorage.app',
  messagingSenderId: '192434454554',
  appId: '1:192434454554:web:ccf1a33bd603ec647491a3',
});
// Suffit à afficher les notifications reçues en arrière-plan.
firebase.messaging();
