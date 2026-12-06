import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_pharmacy/models/heart_rate_reading.dart';

void main() {
  group('HeartRateReading Model & Buffer Tests', () {
    test('Model serializes and deserializes correctly', () {
      final now = DateTime.now().toUtc();
      final reading = HeartRateReading(
        id: 'test-reading-1',
        userId: 'patient-uuid',
        bpm: 76,
        recordedAt: now,
        source: 'ble_sensor',
        deviceId: 'NanoHRM_A1',
        measurementSessionId: 'session-uuid',
        qualityStatus: 'valid',
        metadata: {'battery': 95},
      );

      final json = reading.toJson();
      expect(json['id'], 'test-reading-1');
      expect(json['user_id'], 'patient-uuid');
      expect(json['bpm'], 76);
      expect(json['device_id'], 'NanoHRM_A1');
      expect(json['quality_status'], 'valid');

      final reconstructed = HeartRateReading.fromJson(json);
      expect(reconstructed.id, reading.id);
      expect(reconstructed.bpm, reading.bpm);
      expect(reconstructed.deviceId, reading.deviceId);
      expect(reconstructed.isValid, true);
    });

    test('Identifies invalid readings from BPM', () {
      final reading = HeartRateReading(
        bpm: 25, // Below 30 BPM
        recordedAt: DateTime.now().toUtc(),
      );

      expect(reading.isValid, false);
    });
  });
}

