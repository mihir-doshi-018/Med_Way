import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../models/heart_rate_reading.dart';

class BackendApiService {
  static String get _baseUrl => AppConfig.backendUrl;

  static Map<String, String> _getHeaders() {
    String token = '';
    String userId = '';
    try {
      final session = Supabase.instance.client.auth.currentSession;
      token = session?.accessToken ?? '';
      userId = Supabase.instance.client.auth.currentUser?.id ?? '';
    } catch (_) {}
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      if (userId.isNotEmpty) 'X-User-Id': userId,
    };
  }

  /// Sends user prompt to the RAG pipeline.
  static Future<Map<String, dynamic>> sendChatMessage({
    required String message,
    String? sessionId,
    String? userId,
  }) async {
    final effectiveUserId = userId ?? Supabase.instance.client.auth.currentUser?.id;
    final url = Uri.parse('$_baseUrl/api/chat');
    final payload = {
      'message': message,
      if (sessionId != null && sessionId != 'offline-session')
        'session_id': sessionId,
      if (effectiveUserId != null) 'user_id': effectiveUserId,
    };

    try {
      final response = await http
          .post(url, headers: _getHeaders(), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 180));

      if (response.statusCode == 200) {
        return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      } else {
        final err = jsonDecode(response.body);
        throw Exception(err['detail'] ?? 'Chat request failed (${response.statusCode})');
      }
    } catch (e) {
      debugPrint('[BackendApiService] Chat API notice: $e');
      // Offline fallback response
      return {
        'session_id': sessionId ?? 'offline-session',
        'message_id': 'offline-msg',
        'role': 'assistant',
        'content':
            "**Offline Assistant Mode**: I am currently unable to reach the healthcare AI backend ($e).\n\n"
            "Please ensure the backend server is running. Once connection is restored, clinical knowledge queries and explanations will resume.",
        'intent': 'offline_fallback',
        'retrieved_sources': [],
      };
    }
  }

  /// Batches uploads buffered heart rate measurements.
  static Future<void> batchUploadHeartRate(List<HeartRateReading> readings) async {
    final url = Uri.parse('$_baseUrl/api/heart-rate/batch');
    final payload = {
      'readings': readings.map((r) => r.toJson()).toList(),
    };

    final response = await http
        .post(url, headers: _getHeaders(), body: jsonEncode(payload))
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('Batch upload failed with status ${response.statusCode}');
    }
  }

  /// Requests statistical analysis for the dashboard.
  static Future<Map<String, dynamic>?> analyzeHeartRate({
    String? presetPeriod,
    DateTime? periodStart,
    DateTime? periodEnd,
  }) async {
    final url = Uri.parse('$_baseUrl/api/heart-rate/analyze');
    final payload = {
      if (presetPeriod != null) 'preset_period': presetPeriod,
      if (periodStart != null) 'period_start': periodStart.toUtc().toIso8601String(),
      if (periodEnd != null) 'period_end': periodEnd.toUtc().toIso8601String(),
    };

    try {
      final response = await http
          .post(url, headers: _getHeaders(), body: jsonEncode(payload))
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error analyzing heart rate: $e');
    }
    return null;
  }

  /// Generates a new PDF report.
  static Future<Map<String, dynamic>> generateReport({
    String reportType = 'weekly',
    DateTime? periodStart,
    DateTime? periodEnd,
    bool isDemo = false,
  }) async {
    final url = Uri.parse('$_baseUrl/api/reports/generate');
    final payload = {
      'report_type': reportType,
      if (periodStart != null) 'period_start': periodStart.toUtc().toIso8601String(),
      if (periodEnd != null) 'period_end': periodEnd.toUtc().toIso8601String(),
      'include_ai_explanation': true,
      'is_demo': isDemo,
    };

    final response = await http
        .post(url, headers: _getHeaders(), body: jsonEncode(payload))
        .timeout(const Duration(seconds: 45));

    if (response.statusCode == 200) {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } else {
      throw Exception('Failed to generate report: ${response.body}');
    }
  }

  /// Retrieves user's generated reports list.
  static Future<List<Map<String, dynamic>>> getReports() async {
    final url = Uri.parse('$_baseUrl/api/reports');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final list = data['reports'] as List<dynamic>? ?? [];
        return list.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error fetching reports: $e');
    }
    return [];
  }

  /// Deletes a clinical report.
  static Future<bool> deleteReport(String reportId) async {
    final url = Uri.parse('$_baseUrl/api/reports/$reportId');
    try {
      final response = await http
          .delete(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('[BackendApiService] Error deleting report: $e');
      return false;
    }
  }

  // =========================================================================
  // Clinical Documents Ingestion & Management
  // =========================================================================

  /// Uploads a clinical document (PDF, TXT, DOCX) to FastAPI multipart endpoint.
  static Future<Map<String, dynamic>> uploadClinicalDocument({
    required String filename,
    required List<int> bytes,
  }) async {
    final url = Uri.parse('$_baseUrl/api/documents/upload');
    final request = http.MultipartRequest('POST', url);

    // Add Auth token
    String token = '';
    try {
      final session = Supabase.instance.client.auth.currentSession;
      token = session?.accessToken ?? '';
    } catch (_) {}
    if (token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
      ),
    );

    final streamed = await request.send().timeout(const Duration(seconds: 60));
    final response = await http.Response.fromStream(streamed);

    if (response.statusCode == 201) {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } else {
      String detail = 'Upload failed (${response.statusCode})';
      try {
        final err = jsonDecode(response.body);
        detail = err['detail'] ?? detail;
      } catch (_) {}
      throw Exception(detail);
    }
  }

  /// Lists all clinical documents uploaded by the authenticated user.
  static Future<List<Map<String, dynamic>>> getClinicalDocuments() async {
    final url = Uri.parse('$_baseUrl/api/documents');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final list = data['documents'] as List<dynamic>? ?? [];
        return list.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error listing documents: $e');
    }
    return [];
  }

  /// Deletes a clinical document and its associated pgvector chunks.
  static Future<bool> deleteClinicalDocument(String documentId) async {
    final url = Uri.parse('$_baseUrl/api/documents/$documentId');
    try {
      final response = await http
          .delete(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('[BackendApiService] Error deleting document: $e');
      return false;
    }
  }

  // =========================================================================
  // Chat Sessions
  // =========================================================================

  /// Lists chat sessions for the authenticated user.
  static Future<List<Map<String, dynamic>>> getChatSessions() async {
    final url = Uri.parse('$_baseUrl/api/chat/sessions');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final list = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>? ?? [];
        return list.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error listing chat sessions: $e');
    }
    return [];
  }

  /// Creates a new chat session.
  static Future<Map<String, dynamic>?> createChatSession([String? title]) async {
    final url = Uri.parse('$_baseUrl/api/chat/sessions');
    try {
      final response = await http
          .post(
            url,
            headers: _getHeaders(),
            body: jsonEncode({'title': title ?? 'Clinical Consultation'}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 201) {
        return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error creating chat session: $e');
    }
    return null;
  }

  /// Gets message history for a specific session.
  static Future<List<Map<String, dynamic>>> getChatSessionMessages(String sessionId) async {
    final url = Uri.parse('$_baseUrl/api/chat/sessions/$sessionId/messages');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final list = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>? ?? [];
        return list.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error fetching session messages: $e');
    }
    return [];
  }

  /// Deletes a chat session.
  static Future<bool> deleteChatSession(String sessionId) async {
    final url = Uri.parse('$_baseUrl/api/chat/sessions/$sessionId');
    try {
      final response = await http
          .delete(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 10));
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('[BackendApiService] Error deleting chat session: $e');
      return false;
    }
  }

  // =========================================================================
  // Laptop USB Serial Sensor Bridge
  // =========================================================================

  /// Lists available USB/COM serial ports connected to the laptop.
  static Future<List<Map<String, dynamic>>> getUsbPorts() async {
    final url = Uri.parse('$_baseUrl/api/usb-sensor/ports');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final list = data['ports'] as List<dynamic>? ?? [];
        return list.cast<Map<String, dynamic>>();
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error listing USB ports: $e');
    }
    return [];
  }

  /// Connects the backend USB serial reader to a laptop COM/USB port.
  static Future<Map<String, dynamic>> connectUsbSensor({
    String? port,
    int baudRate = 115200,
  }) async {
    final url = Uri.parse('$_baseUrl/api/usb-sensor/connect');
    final payload = {
      if (port != null && port.isNotEmpty) 'port': port,
      'baud_rate': baudRate,
    };
    final response = await http
        .post(url, headers: _getHeaders(), body: jsonEncode(payload))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode == 200) {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    }
    throw Exception('Failed to connect USB sensor (${response.statusCode})');
  }

  /// Disconnects the active USB serial sensor.
  static Future<Map<String, dynamic>?> disconnectUsbSensor() async {
    final url = Uri.parse('$_baseUrl/api/usb-sensor/disconnect');
    try {
      final response = await http
          .post(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error disconnecting USB sensor: $e');
    }
    return null;
  }

  /// Polls live USB serial sensor status and any new readings since [sinceSeq].
  static Future<Map<String, dynamic>?> getUsbSensorStatus({int sinceSeq = 0}) async {
    final url = Uri.parse('$_baseUrl/api/usb-sensor/status?since_seq=$sinceSeq');
    try {
      final response = await http
          .get(url, headers: _getHeaders())
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('[BackendApiService] Error fetching USB status: $e');
    }
    return null;
  }
}

