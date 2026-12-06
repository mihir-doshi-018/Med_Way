import 'package:shared_preferences/shared_preferences.dart';

/// Persists Demo Mode and the active navigation tab across browser reloads.
class SessionPrefs {
  SessionPrefs._();

  static const String _keyDemoMode = 'medway_demo_mode';
  static const String _keyDemoName = 'medway_demo_name';
  static const String _keyLastTab = 'medway_last_tab';

  static bool isDemoMode = false;
  static String demoUserName = 'Demo Patient';
  static int lastTabIndex = 0;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      isDemoMode = prefs.getBool(_keyDemoMode) ?? false;
      final savedName = prefs.getString(_keyDemoName);
      if (savedName != null && savedName.trim().isNotEmpty) {
        demoUserName = savedName.trim();
      }
      final savedTab = prefs.getInt(_keyLastTab) ?? 0;
      lastTabIndex = savedTab.clamp(0, 3);
    } catch (_) {
      isDemoMode = false;
      demoUserName = 'Demo Patient';
      lastTabIndex = 0;
    }
  }

  static Future<void> setDemoMode(
    bool enabled, {
    String userName = 'Demo Patient',
  }) async {
    isDemoMode = enabled;
    if (enabled) {
      demoUserName = userName;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyDemoMode, enabled);
      if (enabled) {
        await prefs.setString(_keyDemoName, userName);
      } else {
        await prefs.remove(_keyDemoName);
      }
    } catch (_) {}
  }

  static Future<void> setLastTabIndex(int index) async {
    final clamped = index.clamp(0, 3);
    lastTabIndex = clamped;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keyLastTab, clamped);
    } catch (_) {}
  }

  static Future<void> clearSession() async {
    isDemoMode = false;
    demoUserName = 'Demo Patient';
    lastTabIndex = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyDemoMode);
      await prefs.remove(_keyDemoName);
      await prefs.remove(_keyLastTab);
    } catch (_) {}
  }
}
