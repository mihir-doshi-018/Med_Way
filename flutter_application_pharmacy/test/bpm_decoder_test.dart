import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_pharmacy/services/sensor/bpm_decoder.dart';

void main() {
  group('BpmDecoder Clinical & Hardware Tests', () {
    test('Decodes standard Bluetooth SIG 8-bit Heart Rate format', () {
      // Flags: 0x00 (8-bit value), BPM: 74
      final payload = [0x00, 74];
      final result = BpmDecoder.decode(payload);

      expect(result.bpm, 74);
      expect(result.isValid, true);
      expect(result.qualityStatus, 'valid');
    });

    test('Decodes standard Bluetooth SIG 16-bit Heart Rate format', () {
      // Flags: 0x01 (16-bit value), BPM: 82 (0x0052)
      final payload = [0x01, 0x52, 0x00];
      final result = BpmDecoder.decode(payload);

      expect(result.bpm, 82);
      expect(result.isValid, true);
      expect(result.qualityStatus, 'valid');
    });

    test('Extracts RR-intervals when present in payload', () {
      // Flags: 0x10 (8-bit value + RR present), BPM: 70, RR: 1024 (~1000ms)
      final payload = [0x10, 70, 0x00, 0x04];
      final result = BpmDecoder.decode(payload);

      expect(result.bpm, 70);
      expect(result.rrIntervalsMs.isNotEmpty, true);
      expect(result.rrIntervalsMs.first, 1000);
    });

    test('Decodes Arduino Nano BLE custom direct byte format', () {
      // Custom direct byte: 68
      final payload = [68];
      final result = BpmDecoder.decode(payload);

      expect(result.bpm, 68);
      expect(result.isValid, true);
    });

    test('Flags physiologically impossible readings as invalid', () {
      // Sensor artifact: 12 BPM (< 30 valid min)
      final payload = [0x00, 12];
      final result = BpmDecoder.decode(payload);

      expect(result.isValid, false);
      expect(result.qualityStatus, 'invalid');
    });

    test('Flags extreme readings as suspect', () {
      // Extreme exertion: 215 BPM (> 200)
      final payload = [0x00, 215];
      final result = BpmDecoder.decode(payload);

      expect(result.qualityStatus, 'suspect');
    });

    test('Gracefully handles empty payload', () {
      final result = BpmDecoder.decode([]);
      expect(result.bpm, 0);
      expect(result.isValid, false);
      expect(result.qualityStatus, 'invalid');
    });
  });
}

