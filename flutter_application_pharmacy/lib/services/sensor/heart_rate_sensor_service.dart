import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../models/heart_rate_reading.dart';
import '../supabase_service.dart';
import 'bpm_decoder.dart';
import 'heart_rate_adapter.dart';
import 'heart_rate_buffer_service.dart';

class HeartRateSensorService extends ChangeNotifier {
  static final HeartRateSensorService _instance =
      HeartRateSensorService._internal();
  factory HeartRateSensorService() => _instance;

  static const int batchTargetCount = 30;
  static const int minCleanBpm = 40;
  static const int maxCleanBpm = 200;
  static const int maxSingleJumpBpm = 35;

  HeartRateAdapter _adapter;
  final HeartRateBufferService _bufferService = heartRateBufferService;

  StreamSubscription<SensorConnectionState>? _stateSubscription;
  StreamSubscription<DecodedBpmResult>? _hrSubscription;
  StreamSubscription<String>? _rawLineSubscription;

  final _averageSavedController = StreamController<HeartRateReading>.broadcast();

  int _latestBpm = 0;
  DateTime? _lastTimestamp;
  String _qualityStatus = 'valid';
  String? _currentSessionId;
  String? _rawLine;
  final List<HeartRateReading> _recentReadings = [];

  // 30-clean-record averaging batch state (noise excluded)
  final List<int> _batchBpms = [];
  DateTime? _batchStartTime;
  int _noiseRejectedInBatch = 0;
  int _totalNoiseRejected = 0;
  int? _pendingSpikeBpm;
  int? _lastSavedAverageBpm;
  DateTime? _lastSavedAverageAt;
  int _lastSavedSampleCount = 0;
  int _lastSavedNoiseCount = 0;

  int get latestBpm => _latestBpm;
  DateTime? get lastTimestamp => _lastTimestamp;
  String get qualityStatus => _qualityStatus;
  SensorConnectionState get connectionState => _adapter.currentState;
  String? get deviceId => _adapter.connectedDeviceId;
  String? get errorMessage => _adapter.lastErrorMessage;
  List<HeartRateReading> get recentReadings => List.unmodifiable(_recentReadings);
  int get pendingSyncCount => _bufferService.pendingCount;
  Stream<HeartRateReading> get averageSavedStream => _averageSavedController.stream;

  bool get isUsbAdapter => _adapter is UsbSerialHeartRateAdapter;
  List<Map<String, dynamic>> get availableUsbPorts => _adapter is UsbSerialHeartRateAdapter
      ? (_adapter as UsbSerialHeartRateAdapter).availablePorts
      : const [];
  String? get selectedUsbPort => _adapter is UsbSerialHeartRateAdapter
      ? (_adapter as UsbSerialHeartRateAdapter).selectedPort
      : null;
  int get baudRate => _adapter is UsbSerialHeartRateAdapter
      ? (_adapter as UsbSerialHeartRateAdapter).baudRate
      : 115200;
  String? get lastRawLine => _rawLine ??
      (_adapter is UsbSerialHeartRateAdapter
          ? (_adapter as UsbSerialHeartRateAdapter).lastRawLine
          : null);

  int get batchTarget => batchTargetCount;
  int get batchSampleCount => _batchBpms.length;
  int get noiseRejectedInBatch => _noiseRejectedInBatch;
  int get totalNoiseRejected => _totalNoiseRejected;
  double? get currentBatchAverage => _batchBpms.isEmpty
      ? null
      : _batchBpms.reduce((a, b) => a + b) / _batchBpms.length;
  int? get lastSavedAverageBpm => _lastSavedAverageBpm;
  DateTime? get lastSavedAverageAt => _lastSavedAverageAt;
  int get lastSavedSampleCount => _lastSavedSampleCount;
  int get lastSavedNoiseCount => _lastSavedNoiseCount;

  HeartRateSensorService._internal()
      : _adapter = UsbSerialHeartRateAdapter() {
    _initAdapter();
  }

  void _initAdapter() {
    _stateSubscription?.cancel();
    _hrSubscription?.cancel();
    _rawLineSubscription?.cancel();

    _stateSubscription = _adapter.connectionStateStream.listen((state) {
      if (state == SensorConnectionState.connected) {
        _currentSessionId = const Uuid().v4();
        _resetBatch();
      } else if (state == SensorConnectionState.disconnected ||
          state == SensorConnectionState.error) {
        _resetBatch();
      }
      notifyListeners();
    });

    _hrSubscription = _adapter.heartRateStream.listen((decoded) {
      _processIncomingBpm(decoded);
    });

    _rawLineSubscription = _adapter.rawLineStream.listen((line) {
      _rawLine = line;
      notifyListeners();
    });
  }

  void _resetBatch() {
    _batchBpms.clear();
    _batchStartTime = null;
    _noiseRejectedInBatch = 0;
    _pendingSpikeBpm = null;
  }

  double _recentCleanMedian() {
    final source = _batchBpms.isNotEmpty
        ? _batchBpms
        : _recentReadings.map((r) => r.bpm).toList();
    final slice = source.length > 5 ? source.sublist(source.length - 5) : List<int>.from(source);
    slice.sort();
    return slice[slice.length ~/ 2].toDouble();
  }

  bool _isNoiseReading(DecodedBpmResult decoded) {
    // 1. Reject non-valid quality statuses or out-of-range physiological BPM
    if (decoded.qualityStatus != 'valid' ||
        decoded.bpm < minCleanBpm ||
        decoded.bpm > maxCleanBpm) {
      return true;
    }

    // 2. Reject single-sample sudden spike / motion artifacts (>35 BPM jump)
    if (_batchBpms.length >= 2 || _recentReadings.length >= 2) {
      final median = _recentCleanMedian();
      if ((decoded.bpm - median).abs() > maxSingleJumpBpm) {
        if (_pendingSpikeBpm != null &&
            (decoded.bpm - _pendingSpikeBpm!).abs() <= 15) {
          // Two consecutive samples confirmed the new steady level
          _pendingSpikeBpm = null;
          return false;
        }
        _pendingSpikeBpm = decoded.bpm;
        return true;
      }
    }

    _pendingSpikeBpm = null;
    return false;
  }

  Future<void> _commitBatchAverageToDatabase({
    required List<int> samples,
    required int noiseRejected,
    required DateTime? periodStart,
    required DateTime periodEnd,
  }) async {
    if (samples.isEmpty) return;

    final sum = samples.reduce((a, b) => a + b);
    final exactAvg = sum / samples.length;
    final avgBpm = exactAvg.round();
    final minBpm = samples.reduce((a, b) => a < b ? a : b);
    final maxBpm = samples.reduce((a, b) => a > b ? a : b);
    final devId = _adapter.connectedDeviceId ?? 'USB-Sensor';

    _lastSavedAverageBpm = avgBpm;
    _lastSavedAverageAt = periodEnd;
    _lastSavedSampleCount = samples.length;
    _lastSavedNoiseCount = noiseRejected;

    await _bufferService.addAveragedReading(
      averageBpm: avgBpm,
      qualityStatus: 'valid',
      deviceId: devId,
      sessionId: _currentSessionId,
      extraMetadata: {
        'sample_count': samples.length,
        'noise_rejected_count': noiseRejected,
        'exact_average_bpm': double.parse(exactAvg.toStringAsFixed(2)),
        'min_bpm': minBpm,
        'max_bpm': maxBpm,
        if (periodStart != null)
          'period_start': periodStart.toIso8601String(),
        'period_end': periodEnd.toIso8601String(),
      },
    );

    await supabaseService.saveHeartRateToUser(
      avgBpm,
      sensorId: devId,
    );

    if (!_averageSavedController.isClosed) {
      _averageSavedController.add(
        HeartRateReading(
          bpm: avgBpm,
          recordedAt: periodEnd,
          source: 'usb_serial_30_avg',
          deviceId: devId,
          measurementSessionId: _currentSessionId,
          qualityStatus: 'valid',
        ),
      );
    }

    notifyListeners();
  }

  void _processIncomingBpm(DecodedBpmResult decoded) {
    // Exclude noise completely: do not show as valid BPM and do not count toward 30 records
    if (_isNoiseReading(decoded)) {
      _noiseRejectedInBatch++;
      _totalNoiseRejected++;
      _qualityStatus = 'noise filtered';
      notifyListeners();
      return;
    }

    final now = DateTime.now().toUtc();
    _latestBpm = decoded.bpm;
    _qualityStatus = 'valid';
    _lastTimestamp = now;

    final devId = _adapter.connectedDeviceId ?? 'USB-Sensor';
    final reading = HeartRateReading(
      bpm: decoded.bpm,
      recordedAt: now,
      source: 'usb_serial',
      deviceId: devId,
      measurementSessionId: _currentSessionId,
      qualityStatus: 'valid',
    );

    // Keep up to 100 clean live readings in memory for live chart visualization only
    _recentReadings.insert(0, reading);
    if (_recentReadings.length > 100) {
      _recentReadings.removeLast();
    }

    // Accumulate clean reading toward the 30-record batch
    _batchStartTime ??= now;
    _batchBpms.add(decoded.bpm);

    // Every 30 clean readings, save only the average of those 30 readings to Supabase
    if (_batchBpms.length >= batchTargetCount) {
      final completedSamples = List<int>.from(_batchBpms);
      final rejectedCount = _noiseRejectedInBatch;
      final startTime = _batchStartTime;

      _resetBatch();

      _commitBatchAverageToDatabase(
        samples: completedSamples,
        noiseRejected: rejectedCount,
        periodStart: startTime,
        periodEnd: now,
      );
    }

    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> refreshUsbPorts() async {
    if (_adapter is UsbSerialHeartRateAdapter) {
      final ports = await (_adapter as UsbSerialHeartRateAdapter).fetchAvailablePorts();
      notifyListeners();
      return ports;
    }
    return [];
  }

  Future<void> connectUsbPort({String? port, int baudRate = 115200}) async {
    if (_adapter is! UsbSerialHeartRateAdapter) {
      useMockAdapter(false);
    }
    await (_adapter as UsbSerialHeartRateAdapter).connectToPort(
      port: port,
      baud: baudRate,
    );
    notifyListeners();
  }

  Future<void> connect() async {
    await _adapter.startScanAndConnect();
  }

  Future<void> disconnect() async {
    await _adapter.disconnect();
    _resetBatch();
    notifyListeners();
  }

  void useMockAdapter(bool useMock) {
    _adapter.dispose();
    _resetBatch();
    _adapter = useMock ? MockHeartRateAdapter() : UsbSerialHeartRateAdapter();
    _initAdapter();
    notifyListeners();
  }

  Future<void> triggerSync() async {
    await _bufferService.syncBuffer();
    notifyListeners();
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _hrSubscription?.cancel();
    _rawLineSubscription?.cancel();
    _averageSavedController.close();
    _adapter.dispose();
    super.dispose();
  }
}

final heartRateSensorService = HeartRateSensorService();
