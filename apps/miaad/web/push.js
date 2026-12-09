// Turns on phone notifications and returns this browser's push token, for the Dart side
// (lib/push/push_web.dart). Its own service worker scope keeps it apart from Flutter's.
// Firebase is only downloaded when a token is needed, not on every page load.
const sdk = 'https://www.gstatic.com/firebasejs/10.12.2/';

async function token() {
  const [{ initializeApp }, { getMessaging, getToken }] = await Promise.all([
    import(sdk + 'firebase-app.js'),
    import(sdk + 'firebase-messaging.js'),
  ]);
  const reg = await navigator.serviceWorker.register('firebase-messaging-sw.js', { scope: 'firebase-cloud-messaging-push-scope' });
  return getToken(getMessaging(initializeApp(self.MIAAD_FIREBASE)), { serviceWorkerRegistration: reg });
}

const supported = 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;

window.miaadPush = {
  // 'granted' | 'denied' | 'default' | 'unsupported' (e.g. iPhone Safari outside the home screen)
  state: async () => (supported ? Notification.permission : 'unsupported'),
  // Asks the student (needs a tap), then returns the token, or null if they said no.
  enable: async () => ((await Notification.requestPermission()) === 'granted' ? token() : null),
  // Token again without asking, when permission was already given.
  refresh: token,
};
