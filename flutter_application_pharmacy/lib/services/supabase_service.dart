import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../models/heart_rate_reading.dart';

class SupabaseService {
  static final SupabaseService _instance = SupabaseService._internal();
  factory SupabaseService() => _instance;
  SupabaseService._internal();

  static bool _isInitialized = false;
  static Object? _initializationError;

  static bool get isInitialized => _isInitialized;
  static Object? get initializationError => _initializationError;

  static Future<void> initialize() async {
    if (_isInitialized) return;
    _initializationError = null;

    final url = AppConfig.supabaseUrl.trim();
    final key = AppConfig.supabasePublishableKey.trim();

    if (url.isEmpty ||
        key.isEmpty ||
        url.contains('your-project') ||
        key.contains('your-anon-key')) {
      final error = Exception(
        'Invalid Supabase configuration: url or publishableKey is missing or using placeholder values in lib/config/app_config.dart.',
      );
      _initializationError = error;
      debugPrint('[SupabaseService] CRITICAL: $error');
      throw error;
    }

    try {
      await Supabase.initialize(
        url: url,
        publishableKey: key,
      );
      _isInitialized = true;
      debugPrint('[SupabaseService] Initialized successfully with URL: $url');
    } catch (e, stack) {
      _isInitialized = false;
      _initializationError = e;
      debugPrint('[SupabaseService] CRITICAL: Supabase initialization failed: $e\n$stack');
      rethrow;
    }
  }

  SupabaseClient? get client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  User? get currentUser => client?.auth.currentUser;
  Session? get currentSession => client?.auth.currentSession;
  Stream<AuthState>? get authStateChanges => client?.auth.onAuthStateChange;

  // ---------------------------------------------------------------------------
  // Authentication
  // ---------------------------------------------------------------------------

  Future<String> resolveEmailForLogin(String identifier) async {
    final clean = identifier.trim();
    if (clean.contains('@')) return clean;

    final c = client;
    if (c == null) {
      throw Exception('Supabase client not initialized. Please configure credentials.');
    }

    try {
      final resolved = await c.rpc(
        'get_email_by_username',
        params: {'p_username': clean},
      );
      if (resolved is String && resolved.trim().isNotEmpty) {
        return resolved.trim();
      }
    } catch (e) {
      debugPrint('[SupabaseService] Username lookup error: $e');
    }

    throw Exception('Username "$clean" not found. Please check your username or use your email.');
  }

  Future<AuthResponse?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final c = client;
    if (c == null) {
      throw Exception('Supabase client not initialized. Please configure credentials.');
    }
    final resolvedEmail = await resolveEmailForLogin(email);
    return await c.auth.signInWithPassword(email: resolvedEmail, password: password);
  }

  Future<AuthResponse?> signUpWithEmail({
    required String email,
    required String password,
    required String fullName,
    String? username,
  }) async {
    final c = client;
    if (c == null) {
      throw Exception('Supabase client not initialized.');
    }
    final cleanUsername = (username != null && username.trim().isNotEmpty)
        ? username.trim().toLowerCase()
        : email.split('@').first.toLowerCase();

    final res = await c.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName, 'username': cleanUsername},
    );

    // Ensure public.users record is created
    if (res.user != null) {
      try {
        await c.from('users').upsert({
          'id': res.user!.id,
          'username': cleanUsername,
          'email': email,
          'full_name': fullName,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (e) {
        debugPrint('[SupabaseService] Notice upserting public.users on signup: $e');
      }
    }

    return res;
  }

  Future<void> signOut() async {
    try {
      await client?.auth.signOut();
    } catch (e) {
      debugPrint('[SupabaseService] Sign out notice: $e');
    }
  }

  Future<void> resetPasswordForEmail(String email) async {
    final c = client;
    if (c == null) throw Exception('Supabase client not initialized.');
    await c.auth.resetPasswordForEmail(email);
  }

  // ---------------------------------------------------------------------------
  // User Profile (public.users)
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    final c = client;
    if (c == null) return null;
    try {
      // 1. Try public.users table
      final userRow = await c
          .from('users')
          .select()
          .eq('id', userId)
          .maybeSingle();
      if (userRow != null) return userRow;

      // 2. Fallback to public.profiles table
      final profileRow = await c
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();
      return profileRow;
    } catch (e) {
      debugPrint('[SupabaseService] Error getting user profile: $e');
      return null;
    }
  }

  Future<void> updateUserProfile({
    required String userId,
    String? fullName,
    String? dateOfBirth,
    String? gender,
    String? sex,
    String? sensorId,
  }) async {
    final c = client;
    if (c == null) return;
    final now = DateTime.now().toUtc().toIso8601String();
    final effectiveGender = gender ?? sex;
    final updates = {
      if (fullName != null) 'full_name': fullName,
      if (dateOfBirth != null) 'date_of_birth': dateOfBirth,
      if (effectiveGender != null) 'gender': effectiveGender,
      if (sensorId != null) 'sensor_id': sensorId,
      'updated_at': now,
    };

    try {
      await c.from('users').update(updates).eq('id', userId);
    } catch (e) {
      debugPrint('[SupabaseService] Notice updating public.users: $e');
      // Also sync to profiles if table exists
      try {
        await c.from('profiles').update({
          if (fullName != null) 'full_name': fullName,
          if (dateOfBirth != null) 'date_of_birth': dateOfBirth,
          if (effectiveGender != null) 'sex': effectiveGender,
          'updated_at': now,
        }).eq('id', userId);
      } catch (_) {}
    }
  }

  /// Saves the latest BPM to public.users.heart_rate and updated_at
  Future<void> saveHeartRateToUser(int bpm, {String? sensorId}) async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return;

    final now = DateTime.now().toUtc().toIso8601String();
    final payload = {
      'heart_rate': bpm,
      'updated_at': now,
      if (sensorId != null) 'sensor_id': sensorId,
    };

    try {
      await c.from('users').update(payload).eq('id', user.id);
    } catch (e) {
      debugPrint('[SupabaseService] Notice updating user heart rate in DB: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Chatbot Storage (public.chatbot)
  // ---------------------------------------------------------------------------

  Future<String?> saveChatMessage({
    required String sessionId,
    required String role,
    required String message,
    String? sqlQuery,
    dynamic retrievedContext,
  }) async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return null;

    final payload = {
      'user_id': user.id,
      'session_id': sessionId,
      'role': role,
      'message': message,
      if (sqlQuery != null) 'sql_query': sqlQuery,
      if (retrievedContext != null) 'retrieved_context': retrievedContext,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };

    try {
      final res = await c.from('chatbot').insert(payload).select('id').maybeSingle();
      return res?['id'] as String?;
    } catch (e) {
      debugPrint('[SupabaseService] Notice inserting chatbot record: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getChatHistory(String sessionId, {int limit = 50}) async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return [];

    try {
      final List<dynamic> res = await c
          .from('chatbot')
          .select()
          .eq('user_id', user.id)
          .eq('session_id', sessionId)
          .order('created_at', ascending: true)
          .limit(limit);
      return res.cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('[SupabaseService] Notice fetching chatbot history: $e');
      return [];
    }
  }

  Future<List<String>> getUserChatSessions() async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return [];

    try {
      final List<dynamic> res = await c
          .from('chatbot')
          .select('session_id, created_at')
          .eq('user_id', user.id)
          .order('created_at', ascending: false);

      final seen = <String>{};
      final sessions = <String>[];
      for (final item in res) {
        final sid = item['session_id'] as String?;
        if (sid != null && seen.add(sid)) {
          sessions.add(sid);
        }
      }
      return sessions;
    } catch (e) {
      debugPrint('[SupabaseService] Notice fetching sessions: $e');
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Heart Rate Historical Readings
  // ---------------------------------------------------------------------------

  Future<List<HeartRateReading>> fetchHeartRateHistory({
    DateTime? startDate,
    DateTime? endDate,
    int limit = 200,
  }) async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return [];

    // 1. Try public.sensor_readings first
    try {
      var filterQuery = c
          .from('sensor_readings')
          .select()
          .eq('user_id', user.id);

      if (startDate != null) {
        filterQuery = filterQuery.gte('recorded_at', startDate.toUtc().toIso8601String());
      }
      if (endDate != null) {
        filterQuery = filterQuery.lte('recorded_at', endDate.toUtc().toIso8601String());
      }

      final query = filterQuery
          .order('recorded_at', ascending: false)
          .limit(limit);

      final List<dynamic> data = await query;
      if (data.isNotEmpty) {
        return data
            .map((item) => HeartRateReading.fromJson(item as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {}

    // 2. Fall back to heart_rate_readings
    try {
      var filterQuery = c
          .from('heart_rate_readings')
          .select()
          .eq('user_id', user.id);

      if (startDate != null) {
        filterQuery = filterQuery.gte('recorded_at', startDate.toUtc().toIso8601String());
      }
      if (endDate != null) {
        filterQuery = filterQuery.lte('recorded_at', endDate.toUtc().toIso8601String());
      }

      final query = filterQuery
          .order('recorded_at', ascending: false)
          .limit(limit);

      final List<dynamic> data = await query;
      return data
          .map((item) => HeartRateReading.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('[SupabaseService] Error fetching heart rate history: $e');
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Health Reports
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchUserReports() async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return [];

    try {
      final List<dynamic> res = await c
          .from('health_reports')
          .select()
          .eq('user_id', user.id)
          .order('created_at', ascending: false);
      return res.cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('[SupabaseService] Error fetching reports: $e');
      return [];
    }
  }

  // ---------------------------------------------------------------------------
  // Storage Helpers
  // ---------------------------------------------------------------------------

  Future<String?> uploadImageBytes({
    required String bucket,
    required String path,
    required Uint8List bytes,
    String contentType = 'image/jpeg',
  }) async {
    final c = client;
    if (c == null) return null;
    try {
      await c.storage.from(bucket).uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: true),
      );
      return c.storage.from(bucket).getPublicUrl(path);
    } catch (e) {
      debugPrint('[SupabaseService] Storage upload notice: $e');
      return null;
    }
  }
}

final supabaseService = SupabaseService();
