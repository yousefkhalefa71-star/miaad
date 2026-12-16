import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../config.dart';

/// Null when this isn't the Android app or Firebase isn't set up for it.
Future<FirebaseMessaging?> _messaging() async {
  if (!Platform.isAndroid || AppConfig.firebaseAndroidAppId.isEmpty) return null;
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: AppConfig.firebaseApiKey,
        appId: AppConfig.firebaseAndroidAppId,
        messagingSenderId: AppConfig.firebaseSenderId,
        projectId: AppConfig.firebaseProject,
      ),
    );
  }
  return FirebaseMessaging.instance;
}

/// 'granted', 'denied', 'default' or 'unsupported'.
Future<String> pushState() async {
  try {
    final m = await _messaging();
    if (m == null) return 'unsupported';
    return switch ((await m.getNotificationSettings()).authorizationStatus) {
      AuthorizationStatus.authorized || AuthorizationStatus.provisional => 'granted',
      AuthorizationStatus.denied || AuthorizationStatus.deniedPermanently => 'denied',
      AuthorizationStatus.notDetermined => 'default',
    };
  } catch (_) {
    return 'unsupported';
  }
}

/// Asks for permission (Android 13+) and returns the push token, or null.
Future<String?> enablePush() async {
  final m = await _messaging();
  if (m == null) return null;
  final settings = await m.requestPermission();
  if (settings.authorizationStatus != AuthorizationStatus.authorized) return null;
  return _token(m);
}

/// The token again, when permission was already given.
Future<String?> refreshPush() async {
  final m = await _messaging();
  return m == null ? null : _token(m);
}

/// The kind of each phone notification the student taps to open the app ('reminder', …).
Stream<String> openedPushKinds() async* {
  final m = await _messaging();
  if (m == null) return;
  final first = await m.getInitialMessage();
  if (first != null) yield first.data['kind'] as String? ?? '';
  yield* FirebaseMessaging.onMessageOpenedApp.map((r) => r.data['kind'] as String? ?? '');
}

// The classic FCM token, which the "push" Edge Function sends to (messages:send "token").
// register()/onRegistered give a Firebase Installation ID instead, a different send target.
// ignore: deprecated_member_use
Future<String?> _token(FirebaseMessaging m) => m.getToken();
