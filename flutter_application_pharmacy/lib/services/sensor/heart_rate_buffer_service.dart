import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/heart_rate_reading.dart';
import '../backend_api_service.dart';

enum SyncStatus {
  idle,
  syncing,
  synced,
  offline,
  error,
}

class HeartRateBufferService {
  static const String _prefBufferKey = 'pending_heart_rate_buffer_v1';
  static const int _maxBatchSize = 30;
  static const Duration _syncInterval = Duration(seconds: 30);
  static const Duration _samplingInterval = Duration(seconds: 4);

  final List<HeartRateReading> _buffer = [];
  Timer? _syncTimer;
  DateTime? _lastSampledTime;
  int? _lastSampledBpm;
  bool _isSyncing = false;

  final _syncStatusController = StreamController<SyncStatus>.broadcast();
  SyncStatus _currentSyncStatus = SyncStatus.idle;

  Stream<SyncStatus> get syncStatusStream => _syncStatusController.stream;
  SyncStatus get currentSyncStatus => _currentSyncStatus;
  int get pendingCount => _buffer.length;

  HeartRateBufferService() {
    _loadPersistedBuffer();
    _startSyncTimer();
  }

  void _setStatus(SyncStatus status) {
    _currentSyncStatus = status;
    if (!_syncStatusController.isClosed) {
      _syncStatusController.add(status);
    }
  }

  Future<void> _loadPersistedBuffer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? jsonStr = prefs.getString(_prefBufferKey);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonStr);
        for (var item in list) {
          _buffer.add(HeartRateReading.fromJson(item as Map<String, dynamic>));
        }
      }
    } catch (e) {
      debugPrint('[BufferService] Error loading persisted buffer: $e');
    }
  }

  Future<void> _persistBuffer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _buffer.map((r) => r.toJson()).toList();
      await prefs.setString(_prefBufferKey, jsonEncode(list));
    } catch (e) {
      debugPrint('[BufferService] Error persisting buffer: $e');
    }
  }

  /// Adds a reading to local buffer with sampling rate limiting and change detection.
  void addReading({
    required int bpm,
    required String qualityStatus,
    String? deviceId,
    String? sessionId,
    List<int>? rrIntervals,
  }) {
    final now = DateTime.now().toUtc();

    // Rate Limiting: Skip if received within sampling interval unless heart rate shifted by >= 6 BPM
    if (_lastSampledTime != null && _lastSampledBpm != null) {
      final diffSeconds = now.difference(_lastSampledTime!).inSeconds;
      final bpmDelta = (bpm - _lastSampledBpm!).abs();
      if (diffSeconds < _samplingInterval.inSeconds && bpmDelta < 6) {
        return;
      }
    }

    _lastSampledTime = now;
    _lastSampledBpm = bpm;

    final reading = HeartRateReading(
      bpm: bpm,
      recordedAt: now,
      deviceId: deviceId ?? 'NanoHRM',
      measurementSessionId: sessionId,
      qualityStatus: qualityStatus,
      metadata: {
        if (rrIntervals != null && rrIntervals.isNotEmpty)
          'rr_intervals_ms': rrIntervals,
      },
    );

    _buffer.add(reading);
    _persistBuffer();

    // Trigger immediate sync if batch threshold is reached
    if (_buffer.length >= _maxBatchSize && !_isSyncing) {
      syncBuffer();
    }
  }

  /// Queues a 30-record averaged heart rate reading and syncs immediately to Supabase.
  Future<void> addAveragedReading({
    required int averageBpm,
    required String qualityStatus,
    String? deviceId,
    String? sessionId,
    Map<String, dynamic>? extraMetadata,
  }) async {
    final now = DateTime.now().toUtc();
    final reading = HeartRateReading(
      bpm: averageBpm,
      recordedAt: now,
      source: 'usb_serial_30_avg',
      deviceId: deviceId ?? 'USB-Sensor',
      measurementSessionId: sessionId,
      qualityStatus: qualityStatus,
      metadata: {
        'aggregation': '30_record_average',
        if (extraMetadata != null) ...extraMetadata,
      },
    );

    _buffer.add(reading);
    await _persistBuffer();
    await syncBuffer();
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(_syncInterval, (_) {
      if (_buffer.isNotEmpty && !_isSyncing) {
        syncBuffer();
      }
    });
  }

  /// Synchronizes buffered heart rate readings to Supabase database.
  Future<void> syncBuffer() async {
    if (_isSyncing || _buffer.isEmpty) return;

    User? user;
    try {
      user = Supabase.instance.client.auth.currentUser;
    } catch (_) {
      user = null;
    }
    if (user == null) {
      _setStatus(SyncStatus.offline);
      return;
    }

    _isSyncing = true;
    _setStatus(SyncStatus.syncing);

    final batchToSync = List<HeartRateReading>.from(_buffer);

    try {
      // Direct Supabase insert matching public.heart_rate_readings schema
      final rows = batchToSync.map((r) {
        return {
          'id': r.id,
          'user_id': user!.id,
          'bpm': r.bpm,
          'recorded_at': r.recordedAt.toUtc().toIso8601String(),
          'source': r.source,
          'device_id': r.deviceId,
          if (r.measurementSessionId != null)
            'measurement_session_id': r.measurementSessionId,
          'quality_status': r.qualityStatus,
          'metadata': r.metadata,
          'created_at': r.createdAt.toUtc().toIso8601String(),
        };
      }).toList();

      await Supabase.instance.client
          .from('heart_rate_readings')
          .insert(rows);

      // Sync successful: remove uploaded readings from buffer
      _buffer.removeRange(0, batchToSync.length);
      await _persistBuffer();

      _setStatus(SyncStatus.synced);
      debugPrint('[BufferService] Successfully synced ${batchToSync.length} readings.');
    } catch (e) {
      debugPrint('[BufferService] Supabase sync failed, attempting backend batch API: $e');

      // Fallback: Try syncing through Python backend API
      try {
        await BackendApiService.batchUploadHeartRate(batchToSync);
        _buffer.removeRange(0, batchToSync.length);
        await _persistBuffer();
        _setStatus(SyncStatus.synced);
      } catch (backendErr) {
        debugPrint('[BufferService] Backend batch API also offline: $backendErr');
        _setStatus(SyncStatus.offline);
      }
    } finally {
      _isSyncing = false;
    }
  }

  void dispose() {
    _syncTimer?.cancel();
    _syncStatusController.close();
  }
}

final heartRateBufferService = HeartRateBufferService();

