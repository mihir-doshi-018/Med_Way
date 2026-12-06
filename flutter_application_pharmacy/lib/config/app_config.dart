class AppConfig {
  // Supabase Configuration
  static const String supabaseUrl =
      'https://kbhizitzrwkilfxfkphm.supabase.co';

  static const String supabasePublishableKey =
      'sb_publishable_ZcUv2TmHLHt8cbRSoD44qQ_siu89vk2';

  // Backward compatibility alias for any references
  static const String supabaseAnonKey = supabasePublishableKey;

  // Python FastAPI AI Backend URL
  static const String backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://127.0.0.1:8000', // Localhost for Windows Desktop & Web
  );

  // Heart Rate Thresholds
  static const int minValidBpm = 30;
  static const int maxValidBpm = 240;
  static const int restingBpmMin = 60;
  static const int restingBpmMax = 100;
}
