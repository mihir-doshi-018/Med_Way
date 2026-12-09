import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/heart_rate_reading.dart';
import '../../services/backend_api_service.dart';
import '../../services/sensor/heart_rate_adapter.dart';
import '../../services/sensor/heart_rate_sensor_service.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';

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
  bool _isSyncing = false;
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
    final now = DateTime.now().toUtc();
    DateTime start;
    String preset;

    switch (_selectedPeriod) {
      case ChartPeriod.realTime:
        start = now.subtract(const Duration(minutes: 30));
        preset = 'today';
        break;
      case ChartPeriod.daily:
        start = now.subtract(const Duration(days: 1));
        preset = 'today';
        break;
      case ChartPeriod.weekly:
        start = now.subtract(const Duration(days: 7));
        preset = '7days';
        break;
      case ChartPeriod.monthly:
        start = now.subtract(const Duration(days: 30));
        preset = '30days';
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
    if (bpm == 0) return AppColors.subtle;
    if (bpm < 60) return AppColors.info;
    if (bpm <= 100) return AppColors.positive;
    if (bpm <= 130) return AppColors.accent;
    return AppColors.destructive;
  }

  StatusTone _getBpmTone(int bpm) {
    if (bpm == 0) return StatusTone.neutral;
    if (bpm < 60) return StatusTone.info;
    if (bpm <= 100) return StatusTone.positive;
    if (bpm <= 130) return StatusTone.warning;
    return StatusTone.destructive;
  }

  String _getBpmLabel(int bpm) {
    if (bpm == 0) return 'Standby';
    if (bpm < 60) return 'Resting Low';
    if (bpm <= 100) return 'Normal Sinus';
    if (bpm <= 130) return 'Elevated';
    return 'High Exertion';
  }

  Future<void> _handleSync() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    try {
      await _sensorService.triggerSync();
      await _fetchHistoricalData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Telemetry synchronization complete')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  void _toggleMockSensor() {
    setState(() {
      _useMockSensor = !_useMockSensor;
      _sensorService.useMockAdapter(_useMockSensor);
    });
  }

  @override
  Widget build(BuildContext context) {
    final liveBpm = _sensorService.latestBpm;
    final connState = _sensorService.connectionState;
    final isConnected = connState == SensorConnectionState.connected;

    final avgBpm = _serverMetrics?['average_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? (_historicalReadings.map((r) => r.bpm).reduce((a, b) => a + b) /
                    _historicalReadings.length)
                .toStringAsFixed(1)
            : '--');

    final minBpm = _serverMetrics?['min_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? _historicalReadings
                .map((r) => r.bpm)
                .reduce((a, b) => a < b ? a : b)
                .toString()
            : '--');

    final maxBpm = _serverMetrics?['max_bpm']?.toString() ??
        (_historicalReadings.isNotEmpty
            ? _historicalReadings
                .map((r) => r.bpm)
                .reduce((a, b) => a > b ? a : b)
                .toString()
            : '--');

    return Scaffold(
      backgroundColor: AppColors.background,
      body: RefreshIndicator(
        color: AppColors.accent,
        onRefresh: _fetchHistoricalData,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: PageContainer(
            child: SmoothReveal(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    overline: 'LIVE TELEMETRY',
                    titlePrefix: 'Cardiac ',
                    titleEmphasis: 'Monitoring',
                    subtitle:
                        'Real-time optical PPG telemetry and historical rhythm analytics for ${widget.userName}.',
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildConnectionPill(connState),
                        FilterChipPill(
                          label: _useMockSensor ? 'Simulator On' : 'Simulator',
                          icon: Icons.memory_rounded,
                          active: _useMockSensor,
                          onTap: _toggleMockSensor,
                        ),
                        PillButton(
                          label: _isSyncing ? 'Syncing' : 'Sync',
                          icon: Icons.sync_rounded,
                          variant: PillButtonVariant.outline,
                          compact: true,
                          loading: _isSyncing,
                          onPressed: _handleSync,
                        ),
                        PillButton(
                          label: isConnected
                              ? (_sensorService.deviceId ?? 'Disconnect')
                              : (_useMockSensor ? 'Start Sim' : 'Select USB'),
                          icon: isConnected
                              ? Icons.usb_rounded
                              : Icons.usb_off_rounded,
                          variant: isConnected
                              ? PillButtonVariant.primary
                              : PillButtonVariant.ink,
                          compact: true,
                          onPressed: () {
                            if (isConnected) {
                              _sensorService.disconnect();
                            } else {
                              _showUsbPortSelectorDialog();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  _buildBentoRow(liveBpm, avgBpm, minBpm, maxBpm, connState),
                  if (isConnected) ...[
                    const SizedBox(height: 16),
                    _buildBatchProgressStrip(),
                  ],
                  const SizedBox(height: 24),
                  _buildAnalyticsAndLogSection(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionPill(SensorConnectionState state) {
    StatusTone tone;
    String label;
    switch (state) {
      case SensorConnectionState.connected:
        tone = StatusTone.positive;
        label = _useMockSensor
            ? 'SIMULATOR STREAMING'
            : 'USB CONNECTED (${_sensorService.deviceId ?? "COM"} @ ${_sensorService.baudRate})';
        break;
      case SensorConnectionState.connecting:
        tone = StatusTone.info;
        label = 'OPENING SERIAL PORT';
        break;
      case SensorConnectionState.scanning:
        tone = StatusTone.warning;
        label = 'SCANNING USB PORTS';
        break;
      case SensorConnectionState.error:
        tone = StatusTone.destructive;
        label = 'PORT ERROR';
        break;
      case SensorConnectionState.disconnected:
        tone = StatusTone.neutral;
        label = _useMockSensor ? 'SIMULATOR STANDBY' : 'USB SENSOR STANDBY';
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
      borderRadius: BorderRadius.circular(999),
      child: StatusBadge(
        label: label,
        tone: tone,
        showDot: true,
      ),
    );
  }

  Widget _buildBentoRow(
    int liveBpm,
    String avgBpm,
    String minBpm,
    String maxBpm,
    SensorConnectionState connState,
  ) {
    final isConnected = connState == SensorConnectionState.connected;
    final timestampStr = _sensorService.lastTimestamp != null
        ? DateFormat('HH:mm:ss').format(_sensorService.lastTimestamp!.toLocal())
        : 'Awaiting signal';

    final cards = [
      BentoStatCard(
        tone: BentoTone.black,
        label: isConnected ? 'Live Heart Rate' : 'Live Standby',
        value: liveBpm > 0 ? '$liveBpm' : '--',
        suffix: 'BPM',
        icon: Icons.favorite_rounded,
        onTap: () {
          if (!isConnected) _showUsbPortSelectorDialog();
        },
        topRightBadge: ScaleTransition(
          scale: isConnected && liveBpm > 0
              ? _pulseAnimation
              : const AlwaysStoppedAnimation(1.0),
          child: Icon(
            Icons.monitor_heart_rounded,
            size: 22,
            color: isConnected ? AppColors.accent : const Color(0xFF78716C),
          ),
        ),
        footer: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                isConnected && _sensorService.lastRawLine != null
                    ? '$timestampStr  |  ${_sensorService.lastRawLine}'
                    : timestampStr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.mono(
                  size: 11,
                  color: const Color(0xFFA8A29E),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1917),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFF292524)),
              ),
              child: Text(
                _sensorService.qualityStatus.toUpperCase(),
                style: AppTypography.mono(
                  size: 10,
                  weight: FontWeight.w600,
                  color: const Color(0xFFD6D3D1),
                ),
              ),
            ),
          ],
        ),
      ),
      BentoStatCard(
        tone: BentoTone.cream,
        label: 'Period Average',
        value: avgBpm,
        suffix: 'BPM',
        icon: Icons.show_chart_rounded,
        footer: Text(
          _periodDescription(),
          style: AppTypography.body(size: 12, color: AppColors.muted),
        ),
      ),
      BentoStatCard(
        tone: BentoTone.stone,
        label: 'Minimum Nadir',
        value: minBpm,
        suffix: 'BPM',
        icon: Icons.south_east_rounded,
        footer: Text(
          'Lowest recorded beat',
          style: AppTypography.body(size: 12, color: AppColors.muted),
        ),
      ),
      BentoStatCard(
        tone: BentoTone.white,
        label: 'Peak Exertion',
        value: maxBpm,
        suffix: 'BPM',
        icon: Icons.north_east_rounded,
        footer: Text(
          'Highest recorded beat',
          style: AppTypography.body(size: 12, color: AppColors.muted),
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width >= 980) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 13, child: cards[0]),
                const SizedBox(width: 16),
                Expanded(flex: 10, child: cards[1]),
                const SizedBox(width: 16),
                Expanded(flex: 10, child: cards[2]),
                const SizedBox(width: 16),
                Expanded(flex: 10, child: cards[3]),
              ],
            ),
          );
        }

        if (width >= 600) {
          return Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 14),
                    Expanded(child: cards[1]),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cards[2]),
                    const SizedBox(width: 14),
                    Expanded(child: cards[3]),
                  ],
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            cards[0],
            const SizedBox(height: 12),
            cards[1],
            const SizedBox(height: 12),
            cards[2],
            const SizedBox(height: 12),
            cards[3],
          ],
        );
      },
    );
  }

  String _periodDescription() {
    switch (_selectedPeriod) {
      case ChartPeriod.realTime:
        return 'Last 30 minutes window';
      case ChartPeriod.daily:
        return '24-hour rolling mean';
      case ChartPeriod.weekly:
        return '7-day clinical window';
      case ChartPeriod.monthly:
        return '30-day trend baseline';
    }
  }

  Widget _buildBatchProgressStrip() {
    final progress =
        (_sensorService.batchSampleCount / _sensorService.batchTarget).clamp(0.0, 1.0);
    final avgText = _sensorService.currentBatchAverage != null
        ? 'Avg ${_sensorService.currentBatchAverage!.toStringAsFixed(1)} BPM'
        : 'Collecting baseline';

    return HoverCard(
      backgroundColor: AppColors.cream,
      borderColor: AppColors.stone,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.layers_outlined, size: 17, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Text(
                    'Batch Averaging Window',
                    style: AppTypography.body(size: 13, weight: FontWeight.w700),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${_sensorService.batchSampleCount} / ${_sensorService.batchTarget} clean  |  $avgText',
                    style: AppTypography.mono(size: 12, color: AppColors.muted),
                  ),
                ],
              ),
              // StatusBadge(
              //   label: 'NOISE FILTERED: ${_sensorService.noiseRejectedInBatch}',
              //   tone: _sensorService.noiseRejectedInBatch > 0
              //       ? StatusTone.warning
              //       : StatusTone.neutral,
              // ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: AppColors.stone,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.ink),
            ),
          ),
          if (_sensorService.lastSavedAverageBpm != null &&
              _sensorService.lastSavedAverageAt != null) ...[
            const SizedBox(height: 10),
            Text(
              'Last 30-record average committed to Supabase: ${_sensorService.lastSavedAverageBpm} BPM '
              '(${_sensorService.lastSavedSampleCount} clean, ${_sensorService.lastSavedNoiseCount} noise ignored at '
              '${DateFormat('HH:mm:ss').format(_sensorService.lastSavedAverageAt!.toLocal())})',
              style: AppTypography.mono(size: 11.5, color: AppColors.positive),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnalyticsAndLogSection() {
    final chartCard = _buildChartCard();
    final recentCard = _buildRecentReadingsCard();

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 960) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: chartCard),
              const SizedBox(width: 20),
              Expanded(flex: 5, child: recentCard),
            ],
          );
        }
        return Column(
          children: [
            chartCard,
            const SizedBox(height: 20),
            recentCard,
          ],
        );
      },
    );
  }

  Widget _buildChartCard() {
    return HoverCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Heart Rate Analytics',
                    style: AppTypography.heading(size: 18, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _periodDescription(),
                    style: AppTypography.body(size: 12.5, color: AppColors.subtle),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.cream,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.stone),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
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
          const SizedBox(height: 24),
          SizedBox(
            height: 290,
            child: _buildLineChart(),
          ),
        ],
      ),
    );
  }

  Widget _periodButton(String text, ChartPeriod period) {
    final isSelected = _selectedPeriod == period;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () {
          setState(() => _selectedPeriod = period);
          _fetchHistoricalData();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: AppCurves.glide,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            text,
            style: AppTypography.body(
              size: 12.5,
              weight: FontWeight.w600,
              color: isSelected ? AppColors.inkForeground : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLineChart() {
    final List<FlSpot> spots = [];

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
      return Container(
        decoration: BoxDecoration(
          color: AppColors.creamSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.stone),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timeline_rounded, size: 28, color: AppColors.subtle),
              const SizedBox(height: 8),
              Text(
                _selectedPeriod == ChartPeriod.realTime
                    ? 'Connect USB sensor or enable Simulator to stream live telemetry.'
                    : 'No historical readings found in this observation window.',
                textAlign: TextAlign.center,
                style: AppTypography.body(size: 13, color: AppColors.muted),
              ),
            ],
          ),
        ),
      );
    }

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 20,
          getDrawingHorizontalLine: (val) => const FlLine(
            color: AppColors.stone,
            strokeWidth: 1,
            dashArray: [4, 4],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 38,
              interval: 20,
              getTitlesWidget: (val, meta) => Text(
                '${val.toInt()}',
                style: AppTypography.mono(size: 10.5, color: AppColors.subtle),
              ),
            ),
          ),
          bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => AppColors.ink,
            tooltipRoundedRadius: 10,
            getTooltipItems: (touchedSpots) => touchedSpots
                .map(
                  (spot) => LineTooltipItem(
                    '${spot.y.toInt()} BPM',
                    AppTypography.mono(
                      size: 12,
                      weight: FontWeight.w600,
                      color: AppColors.inkForeground,
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        borderData: FlBorderData(show: false),
        minY: 40,
        maxY: 160,
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.28,
            color: AppColors.accent,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppColors.accentSoft.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentReadingsCard() {
    final readings = _historicalReadings.take(10).toList();

    return HoverCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent Measurements',
                style: AppTypography.heading(size: 18, weight: FontWeight.w600),
              ),
              Text(
                '${readings.length} RECORDS',
                style: AppTypography.mono(
                  size: 11,
                  weight: FontWeight.w600,
                  color: AppColors.subtle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (readings.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.creamSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.stone),
              ),
              child: Center(
                child: Text(
                  'No recorded readings available yet.',
                  style: AppTypography.body(size: 13, color: AppColors.muted),
                ),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Text(
                      'TIMESTAMP',
                      style: AppTypography.mono(size: 10.5, color: AppColors.subtle),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Text(
                      'CLASS',
                      style: AppTypography.mono(size: 10.5, color: AppColors.subtle),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'BPM',
                      textAlign: TextAlign.right,
                      style: AppTypography.mono(size: 10.5, color: AppColors.subtle),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: readings.length,
              separatorBuilder: (_, __) => const Divider(),
              itemBuilder: (ctx, idx) {
                final r = readings[idx];
                final timeStr = DateFormat('MMM d, HH:mm').format(r.recordedAt.toLocal());
                final color = _getBpmColor(r.bpm);

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                timeStr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.mono(size: 12, color: AppColors.ink),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: StatusBadge(
                            label: r.isDemo ? 'SIMULATED' : _getBpmLabel(r.bpm).toUpperCase(),
                            tone: r.isDemo ? StatusTone.warning : _getBpmTone(r.bpm),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${r.bpm}',
                          textAlign: TextAlign.right,
                          style: AppTypography.heading(
                            size: 16,
                            weight: FontWeight.w700,
                            color: AppColors.ink,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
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
              title: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.stone),
                    ),
                    child: const Icon(Icons.usb_rounded, size: 18, color: AppColors.ink),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Connect Laptop USB Sensor',
                      style: AppTypography.heading(size: 18, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'AVAILABLE SERIAL PORTS',
                          style: AppTypography.mono(
                            size: 11,
                            weight: FontWeight.w600,
                            color: AppColors.subtle,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh Ports',
                          icon: loading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.accent,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 18, color: AppColors.ink),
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
                    const SizedBox(height: 8),
                    if (ports.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.destructiveSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.destructiveBorder),
                        ),
                        child: Text(
                          'No USB serial ports detected. Plug your Arduino Nano BLE sensor into a laptop USB port and tap Refresh, or toggle Simulator on.',
                          style: AppTypography.body(size: 12.5, color: AppColors.destructive),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: ports.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final p = ports[idx];
                            final portName = p['port'] as String? ?? '';
                            final desc = p['description'] as String? ?? portName;
                            final isSelected = chosenPort == portName;

                            return InkWell(
                              onTap: () => setDialogState(() => chosenPort = portName),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isSelected ? AppColors.cream : AppColors.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected ? AppColors.accent : AppColors.stone,
                                    width: isSelected ? 1.5 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      isSelected
                                          ? Icons.radio_button_checked_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 18,
                                      color: isSelected ? AppColors.accent : AppColors.subtle,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            portName,
                                            style: AppTypography.mono(
                                              size: 13,
                                              weight: FontWeight.w600,
                                              color: AppColors.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            desc,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.body(
                                              size: 11.5,
                                              color: AppColors.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 18),
                    Text(
                      'SERIAL BAUD RATE',
                      style: AppTypography.mono(
                        size: 11,
                        weight: FontWeight.w600,
                        color: AppColors.subtle,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [9600, 57600, 115200].map((baud) {
                        return FilterChipPill(
                          label: '$baud bps',
                          active: chosenBaud == baud,
                          onTap: () => setDialogState(() => chosenBaud = baud),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                PillButton(
                  label: 'Cancel',
                  variant: PillButtonVariant.outline,
                  compact: true,
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
                PillButton(
                  label: 'Connect USB',
                  icon: Icons.usb_rounded,
                  variant: PillButtonVariant.ink,
                  compact: true,
                  onPressed: ports.isEmpty || chosenPort == null
                      ? null
                      : () async {
                          Navigator.of(ctx).pop();
                          await _sensorService.connectUsbPort(
                            port: chosenPort,
                            baudRate: chosenBaud,
                          );
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }
}
