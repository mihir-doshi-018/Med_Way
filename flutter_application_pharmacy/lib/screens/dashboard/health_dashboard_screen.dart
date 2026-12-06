import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/heart_rate_reading.dart';
import '../../services/backend_api_service.dart';
import '../../services/sensor/heart_rate_adapter.dart';
import '../../services/sensor/heart_rate_sensor_service.dart';
import '../../services/supabase_service.dart';

enum ChartPeriod { realTime, daily, weekly, monthly }

class HealthDashboardScreen extends StatefulWidget {
  final String userName;
  const HealthDashboardScreen({super.key, required this.userName});

  @override
  State<HealthDashboardScreen> createState() => _HealthDashboardScreenState();
}

class _HealthDashboardScreenState extends State<HealthDashboardScreen>
    with SingleTickerProviderStateMixin {
  final HeartRateSensorService _sensorService = heartRateSensorService;

  ChartPeriod _selectedPeriod = ChartPeriod.realTime;
  List<HeartRateReading> _historicalReadings = [];
  Map<String, dynamic>? _serverMetrics;

  bool _useMockSensor = false;
  StreamSubscription<HeartRateReading>? _avgSavedSubscription;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _sensorService.addListener(_onSensorUpdate);
    _avgSavedSubscription = _sensorService.averageSavedStream.listen((_) {
      _fetchHistoricalData();
    });

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadInitialData();
  }

  @override
  void dispose() {
    _avgSavedSubscription?.cancel();
    _sensorService.removeListener(_onSensorUpdate);
    _pulseController.dispose();
    super.dispose();
  }

  void _onSensorUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInitialData() async {
    await _fetchHistoricalData();
  }

  Future<void> _fetchHistoricalData() async {
    DateTime now = DateTime.now().toUtc();
    DateTime start;
    String preset;

    switch (_selectedPeriod) {
      case ChartPeriod.realTime:
        start = now.subtract(const Duration(minutes: 30));
        preset = "today";
        break;
      case ChartPeriod.daily:
        start = now.subtract(const Duration(days: 1));
        preset = "today";
        break;
      case ChartPeriod.weekly:
        start = now.subtract(const Duration(days: 7));
        preset = "7days";
        break;
      case ChartPeriod.monthly:
        start = now.subtract(const Duration(days: 30));
        preset = "30days";
        break;
    }

    final readings = await supabaseService.fetchHeartRateHistory(
      startDate: start,
      endDate: now,
      limit: 300,
    );

    final metrics = await BackendApiService.analyzeHeartRate(presetPeriod: preset);

    if (mounted) {
      setState(() {
        _historicalReadings = readings;
        _serverMetrics = metrics;
      });
    }
  }

  Color _getBpmColor(int bpm) {
    if (bpm == 0) return Colors.grey;
    if (bpm < 60) return const Color(0xFF3182CE); // Blue (bradycardia / resting)
    if (bpm <= 100) return const Color(0xFF38A169); // Green (normative)
    if (bpm <= 130) return const Color(0xFFDD6B20); // Amber (elevated / active)
    return const Color(0xFFE53E3E); // Red (high exertion / tachycardia)
  }

  @override
  Widget build(BuildContext context) {
    final liveBpm = _sensorService.latestBpm;
    final connState = _sensorService.connectionState;

    // Derived daily stats
    final avgBpm = _serverMetrics?['average_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? (_historicalReadings.map((r) => r.bpm).reduce((a, b) => a + b) /
                    _historicalReadings.length)
                .toStringAsFixed(1)
            : "--");

    final minBpm = _serverMetrics?['min_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? _historicalReadings.map((r) => r.bpm).reduce((a, b) => a < b ? a : b).toString()
            : "--");

    final maxBpm = _serverMetrics?['max_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? _historicalReadings.map((r) => r.bpm).reduce((a, b) => a > b ? a : b).toString()
            : "--");

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFC),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hello, ${widget.userName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
            ),
            const Text(
              'Cardiac Monitoring Overview',
              style: TextStyle(fontSize: 12, color: Color(0xFF718096)),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          IconButton(
            tooltip: 'Sync Data',
            icon: const Icon(Icons.sync, color: Color(0xFF2B6CB0)),
            onPressed: () async {
              await _sensorService.triggerSync();
              await _fetchHistoricalData();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Synchronization complete')),
                );
              }
            },
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Color(0xFF4A5568)),
            onSelected: (val) {
              if (val == 'toggle_mock') {
                setState(() {
                  _useMockSensor = !_useMockSensor;
                  _sensorService.useMockAdapter(_useMockSensor);
                });
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'toggle_mock',
                child: Row(
                  children: [
                    Icon(
                      _useMockSensor ? Icons.sensors_off : Icons.usb,
                      color: const Color(0xFF2B6CB0),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(_useMockSensor ? 'Switch to Laptop USB Port' : 'Enable USB Sensor Simulator'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchHistoricalData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Connection Status Banner
              _buildConnectionBanner(connState),
              const SizedBox(height: 14),

              // 2. Real-time Heart Rate Metric Card
              _buildLiveHeartRateCard(liveBpm, connState),
              const SizedBox(height: 14),

              // 3. Quantitative Summary Statistics Grid
              _buildMetricsGrid(avgBpm, minBpm, maxBpm),
              const SizedBox(height: 18),

              // 4. Trend Analysis LineChart with Period Switcher
              _buildChartCard(),
              const SizedBox(height: 18),

              // 5. Recent Measurements Log
              _buildRecentReadingsList(),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showUsbPortSelectorDialog() async {
    if (_useMockSensor) {
      await _sensorService.connect();
      return;
    }

    List<Map<String, dynamic>> ports = await _sensorService.refreshUsbPorts();
    String? chosenPort = _sensorService.selectedUsbPort ??
        (ports.isNotEmpty ? ports.first['port'] as String? : null);
    int chosenBaud = _sensorService.baudRate;

    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        bool loading = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.usb, color: Color(0xFF2B6CB0)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Connect Laptop USB Sensor',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Available USB / COM Ports',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        IconButton(
                          tooltip: 'Refresh Ports',
                          icon: loading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh, size: 18),
                          onPressed: loading
                              ? null
                              : () async {
                                  setDialogState(() => loading = true);
                                  ports = await _sensorService.refreshUsbPorts();
                                  if (ports.isNotEmpty &&
                                      !ports.any((p) => p['port'] == chosenPort)) {
                                    chosenPort = ports.first['port'] as String?;
                                  }
                                  setDialogState(() => loading = false);
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (ports.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF5F5),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFEB2B2)),
                        ),
                        child: const Text(
                          'No USB serial ports found. Plug your sensor into a laptop USB port and tap Refresh.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF9B2C2C)),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 160),
                        child: SingleChildScrollView(
                          child: Column(
                            children: ports.map((p) {
                              final portName = p['port'] as String? ?? '';
                              final desc = p['description'] as String? ?? portName;
                              final isSelected = chosenPort == portName;
                              return RadioListTile<String>(
                                dense: true,
                                value: portName,
                                groupValue: chosenPort,
                                title: Text(
                                  portName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                subtitle: Text(
                                  desc,
                                  style: const TextStyle(fontSize: 11),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                selected: isSelected,
                                onChanged: (val) => setDialogState(() => chosenPort = val),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    const Text(
                      'Serial Baud Rate',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [9600, 57600, 115200].map((baud) {
                        return ChoiceChip(
                          label: Text('$baud', style: const TextStyle(fontSize: 12)),
                          selected: chosenBaud == baud,
                          onSelected: (_) => setDialogState(() => chosenBaud = baud),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: ports.isEmpty || chosenPort == null
                      ? null
                      : () async {
                          Navigator.of(ctx).pop();
                          await _sensorService.connectUsbPort(
                            port: chosenPort,
                            baudRate: chosenBaud,
                          );
                        },
                  icon: const Icon(Icons.usb, size: 16),
                  label: const Text('Connect USB'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2B6CB0),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildConnectionBanner(SensorConnectionState state) {
    Color bg;
    Color fg;
    IconData icon;
    String statusText;

    switch (state) {
      case SensorConnectionState.connected:
        bg = const Color(0xFFC6F6D5);
        fg = const Color(0xFF22543D);
        icon = Icons.usb;
        statusText =
            'Connected via USB (${_sensorService.deviceId ?? "COM Port"} @ ${_sensorService.baudRate})';
        break;
      case SensorConnectionState.connecting:
        bg = const Color(0xFFEBF8FF);
        fg = const Color(0xFF2B6CB0);
        icon = Icons.usb;
        statusText = 'Opening laptop USB serial port...';
        break;
      case SensorConnectionState.scanning:
        bg = const Color(0xFFFEFCBF);
        fg = const Color(0xFF744210);
        icon = Icons.usb;
        statusText = 'Scanning laptop USB COM ports...';
        break;
      case SensorConnectionState.error:
        bg = const Color(0xFFFED7D7);
        fg = const Color(0xFF742A2A);
        icon = Icons.usb_off;
        statusText = _sensorService.errorMessage ?? 'USB port error. Tap to retry.';
        break;
      case SensorConnectionState.disconnected:
      default:
        bg = const Color(0xFFEDF2F7);
        fg = const Color(0xFF4A5568);
        icon = Icons.usb_off;
        statusText = _useMockSensor
            ? 'USB Simulator Disconnected. Tap to Start.'
            : 'USB Sensor Disconnected. Tap to Select Laptop USB Port.';
        break;
    }

    return InkWell(
      onTap: () {
        if (state == SensorConnectionState.connected) {
          _sensorService.disconnect();
        } else {
          _showUsbPortSelectorDialog();
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: fg.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                statusText,
                style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            Text(
              state == SensorConnectionState.connected ? 'Disconnect' : 'Select USB',
              style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveHeartRateCard(int liveBpm, SensorConnectionState state) {
    final isConnected = state == SensorConnectionState.connected;
    final color = isConnected ? _getBpmColor(liveBpm) : Colors.grey;
    final timestampStr = _sensorService.lastTimestamp != null
        ? DateFormat('HH:mm:ss').format(_sensorService.lastTimestamp!.toLocal())
        : 'Awaiting signal';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isConnected ? Colors.green : Colors.grey,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isConnected ? 'LIVE SENSOR STREAM' : 'SENSOR STANDBY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: isConnected ? Colors.green.shade700 : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF2F7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _sensorService.qualityStatus.toUpperCase(),
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF4A5568)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              ScaleTransition(
                scale: isConnected && liveBpm > 0 ? _pulseAnimation : const AlwaysStoppedAnimation(1.0),
                child: Icon(Icons.favorite, size: 54, color: color),
              ),
              const SizedBox(width: 14),
              Text(
                liveBpm > 0 ? '$liveBpm' : '--',
                style: TextStyle(
                  fontSize: 68,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF1A365D),
                  fontFamily: 'sans-serif',
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'BPM',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF718096)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _sensorService.lastRawLine != null && isConnected
                ? 'Last Reading: $timestampStr  •  USB: ${_sensorService.lastRawLine}'
                : 'Last Reading: $timestampStr',
            style: const TextStyle(fontSize: 12, color: Color(0xFF718096)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (isConnected) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFEBF8FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBEE3F8)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Batch: ${_sensorService.batchSampleCount} / ${_sensorService.batchTarget} clean readings'
                        '${_sensorService.currentBatchAverage != null ? ' • Avg ${_sensorService.currentBatchAverage!.toStringAsFixed(1)} BPM' : ''}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF2B6CB0),
                        ),
                      ),
                      Text(
                        'Noise filtered: ${_sensorService.noiseRejectedInBatch}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF744210),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: _sensorService.batchSampleCount / _sensorService.batchTarget,
                      minHeight: 5,
                      backgroundColor: const Color(0xFFBEE3F8),
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF2B6CB0)),
                    ),
                  ),
                  if (_sensorService.lastSavedAverageBpm != null &&
                      _sensorService.lastSavedAverageAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Last 30-Record Avg Stored in DB: ${_sensorService.lastSavedAverageBpm} BPM '
                      '(${_sensorService.lastSavedSampleCount} clean, ${_sensorService.lastSavedNoiseCount} noise ignored at '
                      '${DateFormat('HH:mm:ss').format(_sensorService.lastSavedAverageAt!.toLocal())})',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF22543D),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMetricsGrid(String avg, String min, String max) {
    return Row(
      children: [
        Expanded(
          child: _metricCard('Daily Average', avg, 'BPM', Icons.show_chart, const Color(0xFF2B6CB0)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metricCard('Minimum', min, 'BPM', Icons.arrow_downward, const Color(0xFF3182CE)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _metricCard('Maximum', max, 'BPM', Icons.arrow_upward, const Color(0xFFDD6B20)),
        ),
      ],
    );
  }

  Widget _metricCard(String title, String value, String unit, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11, color: Color(0xFF718096), fontWeight: FontWeight.w500),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: const TextStyle(fontSize: 10, color: Color(0xFF718096)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChartCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Heart Rate Analytics',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
              ),
              // Segmented Period Switcher
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF2F7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    _periodButton('Live', ChartPeriod.realTime),
                    _periodButton('Day', ChartPeriod.daily),
                    _periodButton('Week', ChartPeriod.weekly),
                    _periodButton('Month', ChartPeriod.monthly),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 200,
            child: _buildLineChart(),
          ),
        ],
      ),
    );
  }

  Widget _periodButton(String text, ChartPeriod period) {
    final isSelected = _selectedPeriod == period;
    return GestureDetector(
      onTap: () {
        setState(() => _selectedPeriod = period);
        _fetchHistoricalData();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2B6CB0) : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF4A5568),
          ),
        ),
      ),
    );
  }

  Widget _buildLineChart() {
    List<FlSpot> spots = [];

    if (_selectedPeriod == ChartPeriod.realTime) {
      final recent = _sensorService.recentReadings;
      if (recent.isNotEmpty) {
        final reversed = recent.reversed.toList();
        for (int i = 0; i < reversed.length; i++) {
          spots.add(FlSpot(i.toDouble(), reversed[i].bpm.toDouble()));
        }
      }
    } else {
      if (_historicalReadings.isNotEmpty) {
        final reversed = _historicalReadings.reversed.toList();
        for (int i = 0; i < reversed.length; i++) {
          spots.add(FlSpot(i.toDouble(), reversed[i].bpm.toDouble()));
        }
      }
    }

    if (spots.isEmpty) {
      return Center(
        child: Text(
          _selectedPeriod == ChartPeriod.realTime
              ? 'Connect sensor to stream real-time chart data.'
              : 'No historical database measurements found.',
          style: const TextStyle(color: Color(0xFF718096), fontSize: 12),
        ),
      );
    }

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (val) => FlLine(
            color: const Color(0xFFE2E8F0),
            strokeWidth: 0.8,
            dashArray: [4, 4],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              getTitlesWidget: (val, meta) => Text(
                '${val.toInt()}',
                style: const TextStyle(color: Color(0xFF718096), fontSize: 9),
              ),
            ),
          ),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        minY: 40,
        maxY: 160,
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: const Color(0xFF2B6CB0),
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: const Color(0xFF2B6CB0).withOpacity(0.12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentReadingsList() {
    final readings = _historicalReadings.take(8).toList();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent Measurement History',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
          ),
          const SizedBox(height: 12),
          if (readings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text('No recorded readings available.', style: TextStyle(color: Color(0xFF718096), fontSize: 12)),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: readings.length,
              separatorBuilder: (_, __) => const Divider(height: 16, color: Color(0xFFEDF2F7)),
              itemBuilder: (ctx, idx) {
                final r = readings[idx];
                final timeStr = DateFormat('MMM d, HH:mm').format(r.recordedAt.toLocal());
                final color = _getBpmColor(r.bpm);

                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Text(timeStr, style: const TextStyle(fontSize: 12, color: Color(0xFF4A5568))),
                      ],
                    ),
                    Row(
                      children: [
                        if (r.isDemo)
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF5F5),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFFFEB2B2)),
                            ),
                            child: const Text(
                              'SIMULATED',
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFC53030)),
                            ),
                          ),
                        Text(
                          '${r.bpm} BPM',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

