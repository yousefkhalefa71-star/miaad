/// Build-time settings, passed with:
///   flutter run --dart-define-from-file=supabase.env.json
/// When they are missing the app runs on in-memory demo data.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// The publishable (anon) key — safe in a client app. Never the secret key.
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get hasSupabase => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
