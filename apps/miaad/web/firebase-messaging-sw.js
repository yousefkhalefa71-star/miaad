// Shows push notifications while the app is closed (Firebase Cloud Messaging).
importScripts('firebase-config.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');
firebase.initializeApp(self.MIAAD_FIREBASE);
firebase.messaging(); // displays messages that carry a "notification" by itself
