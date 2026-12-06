class DecodedBpmResult {
  final int bpm;
  final String qualityStatus; // 'valid' | 'noisy' | 'suspect' | 'invalid'
  final List<int> rrIntervalsMs;
  final List<int> rawBytes;

  DecodedBpmResult({
    required this.bpm,
    this.qualityStatus = 'valid',
    this.rrIntervalsMs = const [],
    required this.rawBytes,
  });

  bool get isValid => qualityStatus == 'valid';
}

class BpmDecoder {
  static const int minPhysiologicalBpm = 30;
  static const int maxPhysiologicalBpm = 240;

  /// Decodes a raw byte payload from Bluetooth Low Energy.
  /// Handles both standard Bluetooth SIG 0x2A37 Heart Rate Measurement Characteristic
  /// and custom Arduino Nano BLE / DFRobot payload formats.
  static DecodedBpmResult decode(List<int> data) {
    if (data.isEmpty) {
      return DecodedBpmResult(
        bpm: 0,
        qualityStatus: 'invalid',
        rawBytes: data,
      );
    }

    int bpm = 0;
    List<int> rrIntervals = [];

    // Attempt 1: Standard Bluetooth SIG 0x2A37 Format
    // Byte 0: Flags
    // Bit 0: 0 = UINT8 format, 1 = UINT16 format
    // Bit 4: RR-Interval values present
    try {
      int flags = data[0];
      bool is16Bit = (flags & 0x01) != 0;
      int offset = 1;

      if (is16Bit && data.length >= 3) {
        bpm = data[1] | (data[2] << 8);
        offset = 3;
      } else if (!is16Bit && data.length >= 2) {
        bpm = data[1];
        offset = 2;
      }

      // Check for RR-intervals if present (Bit 4)
      bool hasRr = (flags & 0x10) != 0;
      if (hasRr) {
        while (offset + 1 < data.length) {
          int rrValue = data[offset] | (data[offset + 1] << 8);
          // Standard RR-Interval is in 1/1024 seconds units (~0.98 ms)
          int rrMs = (rrValue * 1000) ~/ 1024;
          rrIntervals.add(rrMs);
          offset += 2;
        }
      }
    } catch (_) {
      bpm = 0;
    }

    // Attempt 2: Custom Arduino Nano BLE direct byte encoding
    // If standard decoding yielded out-of-range, evaluate direct firmware byte formats
    if (bpm < minPhysiologicalBpm || bpm > maxPhysiologicalBpm) {
      if (data.length >= 2) {
        int customBpm = data[0] | (data[1] << 8);
        if (customBpm >= minPhysiologicalBpm && customBpm <= maxPhysiologicalBpm) {
          bpm = customBpm;
        }
      } else if (data.length == 1) {
        int singleByteBpm = data[0];
        if (singleByteBpm >= minPhysiologicalBpm && singleByteBpm <= maxPhysiologicalBpm) {
          bpm = singleByteBpm;
        }
      }
    }

    // Determine clinical quality status
    String quality = 'valid';
    if (bpm < minPhysiologicalBpm || bpm > maxPhysiologicalBpm) {
      quality = 'invalid';
    } else if (bpm < 40 || bpm > 200) {
      quality = 'suspect'; // Extremely low or high, flag for caution
    }

    return DecodedBpmResult(
      bpm: bpm,
      qualityStatus: quality,
      rrIntervalsMs: rrIntervals,
      rawBytes: data,
    );
  }
}

