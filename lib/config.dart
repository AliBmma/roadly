/// Build-time configuration. Values are passed with --dart-define, e.g.
///   flutter build apk --dart-define=MAPBOX_TOKEN=pk.xxx
///                     --dart-define=SUPABASE_URL=https://xyz.supabase.co
///                     --dart-define=SUPABASE_ANON_KEY=eyJ...
/// The GitHub Actions workflow fills these from repository secrets.
class AppConfig {
  static const mapboxToken = String.fromEnvironment('MAPBOX_TOKEN');
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get hasMapbox => mapboxToken.isNotEmpty;
  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Language for voice + instructions. 'en' or 'ar' work well in Iraq.
  static const language = String.fromEnvironment('NAV_LANGUAGE', defaultValue: 'en');

  /// Default map centre (Baghdad) used until GPS is available.
  static const defaultLat = 33.3152;
  static const defaultLng = 44.3661;

  // Navigation tuning.
  static const offRouteMeters = 45.0;
  static const fasterRouteCheck = Duration(minutes: 2);
  static const fasterRouteMinSavingSec = 90;
  static const reportAlertMeters = 600.0;
}
