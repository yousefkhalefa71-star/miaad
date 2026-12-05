/// Build-time settings, passed with:
///   flutter run --dart-define-from-file=supabase.env.json
/// When they are missing the app runs on in-memory demo data.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// The publishable (anon) key — safe in a client app. Never the secret key.
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Where students send transfers. Set the real values with --dart-define
  /// (or in supabase.env.json); the demo values are placeholders.
  static const instapayAddress = String.fromEnvironment('PAY_INSTAPAY', defaultValue: 'miaad@instapay (تجريبي)');
  static const walletNumber = String.fromEnvironment('PAY_WALLET', defaultValue: '010 0000 0000 (تجريبي)');

  /// Who collects cash in V1 (docs/business-model.md: cash to operations).
  static const cashCollector = String.fromEnvironment('PAY_CASH_COLLECTOR', defaultValue: 'مدير التشغيل');

  static bool get hasSupabase => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
