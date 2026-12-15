// Firebase Cloud Messaging Service Worker for Web background notifications.
importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyBjVjh0U_KroPQ0pys2W5JCfA7jaxrFBLg',
  authDomain: 'smartmeet-client-manager.firebaseapp.com',
  projectId: 'smartmeet-client-manager',
  storageBucket: 'smartmeet-client-manager.firebasestorage.app',
  messagingSenderId: '807630639895',
  appId: '1:807630639895:web:cc873da3092bddccdddd52',
  measurementId: 'G-1D3MMM2445',
});

const messaging = firebase.messaging();

function resolveNavigationRoute(data) {
  if (!data || typeof data !== 'object') return '/notifications';
  const navRoute = typeof data.navigationRoute === 'string' ? data.navigationRoute.trim() : '';
  if (navRoute.startsWith('/')) return navRoute;

  const deepLink = typeof data.deepLink === 'string' ? data.deepLink.trim() : '';
  if (deepLink.startsWith('smartmeet://')) {
    const stripped = deepLink.slice('smartmeet://'.length);
    if (stripped.startsWith('visits/')) return '/' + stripped;
    if (stripped.startsWith('meetings/')) return '/' + stripped;
    if (stripped.startsWith('clients/')) return '/' + stripped;
    if (stripped.startsWith('followups')) return '/' + stripped;
    if (stripped === 'dashboard') return '/';
    if (stripped.length > 0 && stripped.includes('/')) return '/' + stripped;
  }

  const visitId = typeof data.visitId === 'string' ? data.visitId.trim() : '';
  if (visitId) {
    const eventType = String(data.eventType || data.type || '');
    if (eventType === 'visit_selfie_uploaded') return `/visits/${visitId}?section=selfie`;
    if (eventType === 'visit_checked_in' || eventType === 'visit_location_captured') {
      return `/visits/${visitId}?section=location`;
    }
    return `/visits/${visitId}`;
  }

  const meetingId = typeof data.meetingId === 'string' ? data.meetingId.trim() : '';
  if (meetingId) return `/meetings/${meetingId}`;

  const followupId = typeof data.followupId === 'string'
    ? data.followupId.trim()
    : (typeof data.followUpId === 'string' ? data.followUpId.trim() : '');
  if (followupId) return `/followups?followupId=${followupId}`;

  const clientId = typeof data.clientId === 'string' ? data.clientId.trim() : '';
  if (clientId) return `/clients/${clientId}`;

  return '/notifications';
}

messaging.onBackgroundMessage((payload) => {
  // Firebase Messaging SDK automatically displays a system notification when
  // `payload.notification` is present. Only show manually for data-only alerts.
  if (payload && payload.notification) {
    return;
  }
  const data = (payload && payload.data) || {};
  const title = data.title || 'SmartMeet Reminder';
  const body = data.body || 'You have a new update in SmartMeet.';
  const tag = data.eventId || data.notificationId || payload?.messageId || 'smartmeet_update';
  return self.registration.showNotification(title, {
    body,
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
    tag,
    data,
  });
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const rawData = (event.notification && event.notification.data) || {};
  const msgData = (rawData.FCM_MSG && rawData.FCM_MSG.data) || rawData;
  const route = resolveNavigationRoute(msgData);
  const targetUrl = `${self.location.origin}/#${route}`;

  event.waitUntil((async () => {
    const allClients = await self.clients.matchAll({
      type: 'window',
      includeUncontrolled: true,
    });
    for (const client of allClients) {
      if (client.url && client.url.startsWith(self.location.origin) && 'focus' in client) {
        await client.focus();
        client.postMessage({
          type: 'smartmeet_notification_click',
          route,
        });
        return;
      }
    }
    if (self.clients.openWindow) {
      await self.clients.openWindow(targetUrl);
    }
  })());
});
