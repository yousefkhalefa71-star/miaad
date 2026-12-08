// Turns on phone notifications and returns this browser's push token, for the Dart side
// (lib/push/push_web.dart). Its own service worker scope keeps it apart from Flutter's.
import { initializeApp } from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js';
import { getMessaging, getToken, isSupported } from 'https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging.js';

async function token() {
  const reg = await navigator.serviceWorker.register('firebase-messaging-sw.js', { scope: 'firebase-cloud-messaging-push-scope' });
  return getToken(getMessaging(initializeApp(self.MIAAD_FIREBASE)), { serviceWorkerRegistration: reg });
}

window.miaadPush = {
  // 'granted' | 'denied' | 'default' | 'unsupported' (e.g. iPhone Safari outside the home screen)
  state: async () => ((await isSupported()) && 'Notification' in window ? Notification.permission : 'unsupported'),
  // Asks the student (needs a tap), then returns the token, or null if they said no.
  enable: async () => ((await Notification.requestPermission()) === 'granted' ? token() : null),
  // Token again without asking, when permission was already given.
  refresh: token,
};
