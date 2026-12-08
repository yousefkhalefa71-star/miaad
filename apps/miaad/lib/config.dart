/// Build-time settings, passed with:
///   flutter run --dart-define-from-file=supabase.env.json
/// When they are missing the app runs on in-memory demo data.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// The publishable (anon) key — safe in a client app. Never the secret key.
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Where students send transfers (real accounts). Override with --dart-define
  /// (or in supabase.env.json).
  static const instapayAddress = String.fromEnvironment('PAY_INSTAPAY', defaultValue: 'joejoe00@instapay');
  static const walletNumber = String.fromEnvironment('PAY_WALLET', defaultValue: '010 3245 3163');

  /// Who collects cash in V1 (docs/business-model.md: cash to operations).
  static const cashCollector = String.fromEnvironment('PAY_CASH_COLLECTOR', defaultValue: 'مدير التشغيل');

  /// Management's WhatsApp, international form without '+'.
  static const supportWhatsapp = String.fromEnvironment('SUPPORT_WHATSAPP', defaultValue: '201032453163');

  /// Firebase project "maiiid" (public client settings, like web/firebase-config.js).
  /// The Android app id comes from Firebase console → Project settings → Your apps → Android (com.miaad.app);
  /// while it is empty the Android app just has no phone notifications.
  static const firebaseProject = 'maiiid';
  static const firebaseApiKey = 'AIzaSyB62cFchD3pakpzeBT3xXkWLWAR_gXlKWE';
  static const firebaseSenderId = '292989966720';
  static const firebaseAndroidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');

  /// The Android app's build number (set by .github/workflows/android.yml; 0 elsewhere).
  static const androidBuild = int.fromEnvironment('ANDROID_BUILD');

  /// Always the newest Android app; its release tag is "android-BUILD".
  static const apkUrl = 'https://github.com/yousefkhalefa71-star/miaad/releases/latest/download/miaad.apk';
  static const latestReleaseApi = 'https://api.github.com/repos/yousefkhalefa71-star/miaad/releases/latest';

  static bool get hasSupabase => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
