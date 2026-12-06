import 'package:uuid/uuid.dart';

class HeartRateReading {
  final String id;
  final String? userId;
  final int bpm;
  final DateTime recordedAt;
  final String source;
  final String deviceId;
  final String? measurementSessionId;
  final String qualityStatus; // 'valid' | 'noisy' | 'suspect' | 'invalid'
  final Map<String, dynamic> metadata;
  final bool isDemo;
  final DateTime createdAt;

  HeartRateReading({
    String? id,
    this.userId,
    required this.bpm,
    required this.recordedAt,
    this.source = 'ble_sensor',
    this.deviceId = 'NanoHRM',
    this.measurementSessionId,
    this.qualityStatus = 'valid',
    this.isDemo = false,
    Map<String, dynamic>? metadata,
    DateTime? createdAt,
  })  : id = id ?? const Uuid().v4(),
        metadata = metadata ?? {},
        createdAt = createdAt ?? DateTime.now().toUtc();

  bool get isValid => bpm >= 30 && bpm <= 240 && qualityStatus == 'valid';

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (userId != null) 'user_id': userId,
      'bpm': bpm,
      'heart_rate': bpm,
      'recorded_at': recordedAt.toUtc().toIso8601String(),
      'source': source,
      'device_id': deviceId,
      'is_demo': isDemo,
      if (measurementSessionId != null)
        'measurement_session_id': measurementSessionId,
      'quality_status': qualityStatus,
      'metadata': metadata,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory HeartRateReading.fromJson(Map<String, dynamic> json) {
    final bpmVal = json['bpm'] ?? json['heart_rate'] ?? 72;
    return HeartRateReading(
      id: json['id'] as String?,
      userId: json['user_id'] as String?,
      bpm: (bpmVal as num).toInt(),
      recordedAt: DateTime.parse((json['recorded_at'] ?? json['timestamp'] ?? DateTime.now().toUtc().toIso8601String()) as String),
      source: json['source'] as String? ?? 'ble_sensor',
      deviceId: json['device_id'] as String? ?? 'NanoHRM',
      isDemo: json['is_demo'] == true || json['isDemo'] == true,
      measurementSessionId: json['measurement_session_id'] as String?,
      qualityStatus: json['quality_status'] as String? ?? 'valid',
      metadata: (json['metadata'] as Map<String, dynamic>?) ?? {},
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
    );
  }
}

