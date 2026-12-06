import 'dart:async';
import '../backend_api_service.dart';
import 'bpm_decoder.dart';

enum SensorConnectionState {
  disconnected,
  scanning,
  connecting,
  connected,
  error,
}

abstract class HeartRateAdapter {
  Stream<SensorConnectionState> get connectionStateStream;
  Stream<DecodedBpmResult> get heartRateStream;
  Stream<String> get rawLineStream;
  SensorConnectionState get currentState;
  String? get connectedDeviceId;
  String? get lastErrorMessage;

  Future<bool> requestPermissions();
  Future<void> startScanAndConnect();
  Future<void> disconnect();
  void dispose();
}

/// Connects to a heart-rate sensor plugged into the laptop's USB serial port
/// (e.g., Arduino / ESP32 / NanoHRM on COM5) via the Python pyserial bridge.
class UsbSerialHeartRateAdapter implements HeartRateAdapter {
  final _connectionStateController =
      StreamController<SensorConnectionState>.broadcast();
  final _heartRateController = StreamController<DecodedBpmResult>.broadcast();
  final _rawLineController = StreamController<String>.broadcast();

  SensorConnectionState _currentState = SensorConnectionState.disconnected;
  String? _connectedDeviceId;
  String? _lastError;

  String? selectedPort;
  int baudRate = 115200;
  String? lastRawLine;
  List<Map<String, dynamic>> availablePorts = [];

  Timer? _pollTimer;
  int _lastSeq = 0;
  bool _isPolling = false;

  @override
  Stream<SensorConnectionState> get connectionStateStream =>
      _connectionStateController.stream;

  @override
  Stream<DecodedBpmResult> get heartRateStream => _heartRateController.stream;

  @override
  Stream<String> get rawLineStream => _rawLineController.stream;

  @override
  SensorConnectionState get currentState => _currentState;

  @override
  String? get connectedDeviceId => _connectedDeviceId;

  @override
  String? get lastErrorMessage => _lastError;

  void _setState(SensorConnectionState state) {
    _currentState = state;
    if (!_connectionStateController.isClosed) {
      _connectionStateController.add(state);
    }
  }

  @override
  Future<bool> requestPermissions() async => true;

  Future<List<Map<String, dynamic>>> fetchAvailablePorts() async {
    _setState(SensorConnectionState.scanning);
    availablePorts = await BackendApiService.getUsbPorts();
    if (selectedPort == null && availablePorts.isNotEmpty) {
      selectedPort = availablePorts.first['port'] as String?;
    }
    if (_currentState == SensorConnectionState.scanning) {
      _setState(SensorConnectionState.disconnected);
    }
    return availablePorts;
  }

  Future<void> connectToPort({String? port, int? baud}) async {
    if (port != null && port.isNotEmpty) {
      selectedPort = port;
    }
    if (baud != null) {
      baudRate = baud;
    }

    _lastError = null;
    _setState(SensorConnectionState.connecting);

    try {
      final status = await BackendApiService.connectUsbSensor(
        port: selectedPort,
        baudRate: baudRate,
      );

      final backendState = (status['state'] as String? ?? '').toLowerCase();
      _connectedDeviceId = status['device_id'] as String?;
      if (status['port'] != null) {
        selectedPort = status['port'] as String;
      }
      _lastSeq = (status['sequence_id'] as num?)?.toInt() ?? 0;

      if (backendState == 'connected') {
        _setState(SensorConnectionState.connected);
        _startPolling();
      } else {
        _lastError = status['error_message'] as String? ??
            'Could not connect to USB serial port.';
        _setState(SensorConnectionState.error);
      }
    } catch (e) {
      _lastError = 'USB bridge unreachable: $e';
      _setState(SensorConnectionState.error);
    }
  }

  @override
  Future<void> startScanAndConnect() async {
    await fetchAvailablePorts();
    if (availablePorts.isEmpty) {
      _lastError =
          'No USB serial sensor detected. Plug sensor into laptop USB port.';
      _setState(SensorConnectionState.error);
      return;
    }
    await connectToPort(port: selectedPort, baud: baudRate);
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (_isPolling || _currentState != SensorConnectionState.connected) {
        return;
      }
      _isPolling = true;
      try {
        final status = await BackendApiService.getUsbSensorStatus(
          sinceSeq: _lastSeq,
        );
        if (status == null) {
          _isPolling = false;
          return;
        }

        final backendState = (status['state'] as String? ?? '').toLowerCase();
        final newRawLine = status['last_raw_line'] as String?;
        if (newRawLine != null && newRawLine != lastRawLine) {
          lastRawLine = newRawLine;
          if (!_rawLineController.isClosed) {
            _rawLineController.add(newRawLine);
          }
        }

        if (backendState == 'error' || backendState == 'disconnected') {
          _lastError = status['error_message'] as String? ??
              'USB sensor disconnected.';
          _pollTimer?.cancel();
          _setState(backendState == 'error'
              ? SensorConnectionState.error
              : SensorConnectionState.disconnected);
          _isPolling = false;
          return;
        }

        final newReadings = status['new_readings'] as List<dynamic>? ?? [];
        for (final item in newReadings) {
          if (item is Map<String, dynamic>) {
            final seq = (item['seq'] as num?)?.toInt() ?? 0;
            if (seq > _lastSeq) _lastSeq = seq;

            final bpm = (item['bpm'] as num?)?.toInt() ?? 0;
            final quality = item['quality_status'] as String? ?? 'valid';
            final rrRaw = item['rr_intervals_ms'] as List<dynamic>? ?? [];
            final rrList = rrRaw.map((e) => (e as num).toInt()).toList();

            if (!_heartRateController.isClosed) {
              _heartRateController.add(
                DecodedBpmResult(
                  bpm: bpm,
                  qualityStatus: quality,
                  rrIntervalsMs: rrList,
                  rawBytes: [0, bpm],
                ),
              );
            }
          }
        }
      } finally {
        _isPolling = false;
      }
    });
  }

  @override
  Future<void> disconnect() async {
    _pollTimer?.cancel();
    await BackendApiService.disconnectUsbSensor();
    _connectedDeviceId = null;
    _lastError = null;
    _setState(SensorConnectionState.disconnected);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _connectionStateController.close();
    _heartRateController.close();
    _rawLineController.close();
  }
}

class MockHeartRateAdapter implements HeartRateAdapter {
  final _stateController = StreamController<SensorConnectionState>.broadcast();
  final _hrController = StreamController<DecodedBpmResult>.broadcast();
  final _rawLineController = StreamController<String>.broadcast();
  SensorConnectionState _state = SensorConnectionState.disconnected;
  Timer? _mockTimer;

  @override
  Stream<SensorConnectionState> get connectionStateStream =>
      _stateController.stream;

  @override
  Stream<DecodedBpmResult> get heartRateStream => _hrController.stream;

  @override
  Stream<String> get rawLineStream => _rawLineController.stream;

  @override
  SensorConnectionState get currentState => _state;

  @override
  String? get connectedDeviceId => "USB-Simulator";

  @override
  String? get lastErrorMessage => null;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> startScanAndConnect() async {
    _state = SensorConnectionState.connecting;
    _stateController.add(_state);
    await Future.delayed(const Duration(milliseconds: 500));
    _state = SensorConnectionState.connected;
    _stateController.add(_state);

    _mockTimer?.cancel();
    int currentBpm = 72;
    _mockTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      currentBpm = 70 + (timer.tick % 8);
      if (!_hrController.isClosed) {
        _hrController.add(
          DecodedBpmResult(
            bpm: currentBpm,
            qualityStatus: 'valid',
            rawBytes: [0, currentBpm],
          ),
        );
      }
    });
  }

  @override
  Future<void> disconnect() async {
    _mockTimer?.cancel();
    _state = SensorConnectionState.disconnected;
    _stateController.add(_state);
  }

  @override
  void dispose() {
    disconnect();
    _stateController.close();
    _hrController.close();
    _rawLineController.close();
  }
}
