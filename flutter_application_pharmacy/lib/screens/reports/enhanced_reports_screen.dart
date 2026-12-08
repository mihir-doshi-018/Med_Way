import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_config.dart';
import '../../services/backend_api_service.dart';
import '../../services/supabase_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';

class EnhancedReportsScreen extends StatefulWidget {
  final String userName;
  const EnhancedReportsScreen({super.key, required this.userName});

  @override
  State<EnhancedReportsScreen> createState() => _EnhancedReportsScreenState();
}

class _EnhancedReportsScreenState extends State<EnhancedReportsScreen> {
  List<Map<String, dynamic>> _reports = [];
  bool _isLoading = true;
  bool _isGenerating = false;
  String _generationStatus = 'Compiling clinical findings...';

  @override
  void initState() {
    super.initState();
    _fetchReports();
  }

  Future<void> _fetchReports() async {
    setState(() => _isLoading = true);
    try {
      final reports = await BackendApiService.getReports();
      if (reports.isEmpty) {
        final dbReports = await supabaseService.fetchUserReports();
        if (mounted) setState(() => _reports = dbReports);
      } else {
        if (mounted) setState(() => _reports = reports);
      }
    } catch (e) {
      debugPrint('[ReportsScreen] Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showGenerateDialog() async {
    String selectedType = 'weekly';
    DateTimeRange? selectedRange;
    bool isDemo = false;

    const types = [
      ('daily', 'Daily (24h)'),
      ('weekly', 'Weekly (7d)'),
      ('monthly', 'Monthly (30d)'),
      ('custom', 'Custom'),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(
              'Generate Clinical Report',
              style: AppTypography.heading(size: 19, weight: FontWeight.w600),
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Synthesizes your uploaded clinical documents, personal history, and heart-rate telemetry into a physician-ready PDF.',
                      style: AppTypography.body(size: 13.5, color: AppColors.muted),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'OBSERVATION PERIOD',
                      style: AppTypography.mono(
                        size: 11,
                        weight: FontWeight.w600,
                        color: AppColors.subtle,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: types.map((t) {
                        return FilterChipPill(
                          label: t.$2,
                          active: selectedType == t.$1,
                          onTap: () => setDialogState(() => selectedType = t.$1),
                        );
                      }).toList(),
                    ),
                    if (selectedType == 'custom') ...[
                      const SizedBox(height: 14),
                      PillButton(
                        label: selectedRange == null
                            ? 'Select Custom Date Range'
                            : '${DateFormat('MMM d').format(selectedRange!.start)} - ${DateFormat('MMM d, yyyy').format(selectedRange!.end)}',
                        icon: Icons.date_range_rounded,
                        variant: PillButtonVariant.outline,
                        compact: true,
                        onPressed: () async {
                          final picked = await showDateRangePicker(
                            context: context,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                            initialDateRange: selectedRange ??
                                DateTimeRange(
                                  start: DateTime.now()
                                      .subtract(const Duration(days: 7)),
                                  end: DateTime.now(),
                                ),
                          );
                          if (picked != null) {
                            setDialogState(() => selectedRange = picked);
                          }
                        },
                      ),
                    ],
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.stone),
                      ),
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          'Simulated / Demo Mode',
                          style: AppTypography.body(
                            size: 13.5,
                            weight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Include baseline telemetry when no active sensor is connected',
                          style: AppTypography.body(
                            size: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        value: isDemo,
                        activeThumbColor: AppColors.accent,
                        onChanged: (val) => setDialogState(() => isDemo = val),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              PillButton(
                label: 'Cancel',
                variant: PillButtonVariant.outline,
                compact: true,
                onPressed: () => Navigator.pop(ctx),
              ),
              PillButton(
                label: 'Generate Report',
                icon: Icons.add_rounded,
                variant: PillButtonVariant.ink,
                compact: true,
                onPressed: () {
                  Navigator.pop(ctx);
                  _triggerReportGeneration(
                    selectedType,
                    selectedRange?.start,
                    selectedRange?.end,
                    isDemo,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _triggerReportGeneration(
    String type, [
    DateTime? periodStart,
    DateTime? periodEnd,
    bool isDemo = false,
  ]) async {
    setState(() {
      _isGenerating = true;
      _generationStatus =
          'Synthesizing clinical documents & calculating metrics...';
    });

    try {
      final res = await BackendApiService.generateReport(
        reportType: type,
        periodStart: periodStart,
        periodEnd: periodEnd,
        isDemo: isDemo,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Clinical report generated and saved successfully'),
          ),
        );
      }
      await _fetchReports();

      if (mounted && res['id'] != null) {
        _viewReportDetail(res);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.destructive,
            content: Text('Report generation notice: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _deleteReport(String reportId, String title) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Report?'),
        content: Text('Are you sure you want to delete "$title"?'),
        actions: [
          PillButton(
            label: 'Cancel',
            variant: PillButtonVariant.outline,
            compact: true,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          PillButton(
            label: 'Delete',
            variant: PillButtonVariant.destructive,
            compact: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    final success = await BackendApiService.deleteReport(reportId);
    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report deleted')),
        );
      }
      _fetchReports();
    }
  }

  void _viewReportDetail(Map<String, dynamic> r) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportDetailScreen(report: r)),
    );
  }

  Future<void> _openUrl(String url) async {
    final resolved =
        url.startsWith('/') ? '${AppConfig.backendUrl}$url' : url;
    final uri = Uri.parse(resolved);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            )
          : RefreshIndicator(
              color: AppColors.accent,
              onRefresh: _fetchReports,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: PageContainer(
                  child: SmoothReveal(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PageHeader(
                          overline: 'PHYSICIAN SUMMARIES',
                          titlePrefix: 'Clinical ',
                          titleEmphasis: 'Reports',
                          subtitle:
                              'Structured ReportLab PDF summaries generated from verified telemetry and clinical records.',
                          trailing: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              PillButton(
                                label: 'Refresh',
                                icon: Icons.refresh_rounded,
                                variant: PillButtonVariant.outline,
                                compact: true,
                                onPressed: _fetchReports,
                              ),
                              PillButton(
                                label: _isGenerating
                                    ? 'Compiling Report'
                                    : 'Generate New Report',
                                icon: Icons.post_add_rounded,
                                variant: PillButtonVariant.ink,
                                compact: true,
                                loading: _isGenerating,
                                onPressed:
                                    _isGenerating ? null : _showGenerateDialog,
                              ),
                            ],
                          ),
                        ),
                        if (_isGenerating) ...[
                          const SizedBox(height: 18),
                          HoverCard(
                            backgroundColor: AppColors.cream,
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    _generationStatus,
                                    style: AppTypography.body(
                                      size: 13.5,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 28),
                        if (_reports.isEmpty)
                          _buildEmptyState()
                        else
                          _buildReportsGrid(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildEmptyState() {
    return HoverCard(
      backgroundColor: AppColors.cream,
      borderRadius: 28,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.stone),
            ),
            child: const Icon(
              Icons.description_outlined,
              size: 28,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'No Reports Generated Yet',
            style: AppTypography.heading(size: 20, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Text(
              'Synthesize your clinical records, vitals, and heart-rate trends into structured physician-ready PDF reports.',
              textAlign: TextAlign.center,
              style: AppTypography.body(size: 13.5, color: AppColors.muted),
            ),
          ),
          const SizedBox(height: 24),
          PillButton(
            label: 'Generate First Report',
            icon: Icons.add_rounded,
            variant: PillButtonVariant.ink,
            onPressed: _showGenerateDialog,
          ),
        ],
      ),
    );
  }

  Widget _buildReportsGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCols = constraints.maxWidth >= 860;
        if (!twoCols) {
          return ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _reports.length,
            separatorBuilder: (_, __) => const SizedBox(height: 14),
            itemBuilder: (_, idx) => _buildReportCard(_reports[idx]),
          );
        }

        final rows = <Widget>[];
        for (int i = 0; i < _reports.length; i += 2) {
          final left = _buildReportCard(_reports[i]);
          final right = i + 1 < _reports.length
              ? _buildReportCard(_reports[i + 1])
              : const SizedBox.shrink();
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: left),
                  const SizedBox(width: 16),
                  Expanded(child: right),
                ],
              ),
            ),
          );
          if (i + 2 < _reports.length) {
            rows.add(const SizedBox(height: 16));
          }
        }
        return Column(children: rows);
      },
    );
  }

  Widget _buildReportCard(Map<String, dynamic> r) {
    final type = (r['report_type'] ?? 'Report').toString().toUpperCase();
    final title = r['title'] ?? r['report_title'] ?? '$type Clinical Report';
    final isDemo = r['is_demo'] == true;
    final downloadUrl = r['download_url'];
    final id = r['id'] as String;

    String periodStr = 'Observation Period';
    if (r['period_start'] != null && r['period_end'] != null) {
      try {
        final start = DateTime.parse(r['period_start']);
        final end = DateTime.parse(r['period_end']);
        periodStr =
            '${DateFormat('MMM d').format(start)} - ${DateFormat('MMM d, yyyy').format(end)}';
      } catch (_) {}
    }

    String createdStr = '';
    if (r['created_at'] != null) {
      try {
        final dt = DateTime.parse(r['created_at']);
        createdStr = DateFormat('MMM d, yyyy  HH:mm').format(dt.toLocal());
      } catch (_) {}
    }

    return HoverCard(
      liftOnHover: true,
      borderRadius: 24,
      padding: const EdgeInsets.all(22),
      onTap: () => _viewReportDetail(r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$type REPORT',
                    style: AppTypography.mono(
                      size: 11,
                      weight: FontWeight.w600,
                      color: AppColors.accent,
                    ),
                  ),
                  StatusBadge(
                    label: isDemo ? 'SIMULATED' : 'VERIFIED METRICS',
                    tone: isDemo ? StatusTone.warning : StatusTone.positive,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.heading(size: 19, weight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                createdStr.isNotEmpty
                    ? '$periodStr  |  $createdStr'
                    : periodStr,
                style: AppTypography.mono(size: 11.5, color: AppColors.subtle),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              PillButton(
                label: 'Read Summary',
                icon: Icons.article_outlined,
                variant: PillButtonVariant.outline,
                compact: true,
                onPressed: () => _viewReportDetail(r),
              ),
              Row(
                children: [
                  if (downloadUrl != null) ...[
                    PillButton(
                      label: 'PDF',
                      icon: Icons.download_rounded,
                      variant: PillButtonVariant.ink,
                      compact: true,
                      onPressed: () => _openUrl(downloadUrl),
                    ),
                    const SizedBox(width: 6),
                  ],
                  IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: AppColors.subtle,
                    ),
                    tooltip: 'Delete report',
                    onPressed: () => _deleteReport(id, title),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class ReportDetailScreen extends StatelessWidget {
  final Map<String, dynamic> report;
  const ReportDetailScreen({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final title =
        report['title'] ?? report['report_title'] ?? 'Clinical Health Report';
    final isDemo = report['is_demo'] == true;
    final downloadUrl = report['download_url'];
    final content = (report['content'] as Map<String, dynamic>?) ??
        (report['report_data']?['structured_content'] as Map<String, dynamic>?) ??
        {};
    final summary =
        content['summary'] ?? report['summary'] ?? 'No executive summary provided.';
    final docFindings =
        content['document_findings'] ?? 'No document findings noted.';
    final sensorSummary = content['sensor_data_summary'] ??
        'Telemetry recorded via optical photoplethysmography.';
    final observations = (content['observations'] as List<dynamic>?) ?? [];
    final limitations = (content['limitations'] as List<dynamic>?) ?? [];
    final questions = (content['follow_up_questions'] as List<dynamic>?) ?? [];
    final sources = (content['source_records'] as List<dynamic>?) ?? [];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          MedWayTopBar(
            showBack: true,
            actions: [
              if (downloadUrl != null)
                PillButton(
                  label: 'Download PDF',
                  icon: Icons.download_rounded,
                  variant: PillButtonVariant.ink,
                  compact: true,
                  onPressed: () async {
                    final String raw = downloadUrl.toString();
                    final resolved = raw.startsWith('/')
                        ? '${AppConfig.backendUrl}$raw'
                        : raw;
                    final uri = Uri.parse(resolved);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              child: PageContainer(
                maxWidth: 960,
                bottomPadding: 48,
                child: SmoothReveal(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PageHeader(
                        overline: isDemo ? 'SIMULATED REPORT' : 'CLINICAL SUMMARY',
                        titlePrefix: '',
                        titleEmphasis: title,
                      ),
                      const SizedBox(height: 20),
                      if (isDemo) ...[
                        HoverCard(
                          backgroundColor: AppColors.warningSoft,
                          borderColor: AppColors.warningBorder,
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.warning,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'DEMO / SIMULATED DATA: This report incorporates synthetic baseline telemetry for evaluation.',
                                  style: AppTypography.body(
                                    size: 13,
                                    weight: FontWeight.w600,
                                    color: AppColors.warning,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      _buildSectionCard(
                        index: '01',
                        title: 'Executive Summary',
                        content: Text(
                          summary,
                          style: AppTypography.body(size: 14, height: 1.6),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildSectionCard(
                        index: '02',
                        title: 'Personal Records Synthesis',
                        content: Text(
                          docFindings,
                          style: AppTypography.body(size: 14, height: 1.6),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildSectionCard(
                        index: '03',
                        title: 'Heart Rate & Vitals Observations',
                        content: Text(
                          sensorSummary,
                          style: AppTypography.body(size: 14, height: 1.6),
                        ),
                      ),
                      if (observations.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildSectionCard(
                          index: '04',
                          title: 'Notable Observations',
                          content: _buildBulletList(observations, AppColors.positive),
                        ),
                      ],
                      if (limitations.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildSectionCard(
                          index: '05',
                          title: 'Data Gaps & Limitations',
                          content: _buildBulletList(limitations, AppColors.accent),
                        ),
                      ],
                      if (questions.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildSectionCard(
                          index: '06',
                          title: 'Discussion Points for Your Physician',
                          content: _buildBulletList(questions, AppColors.ink, bold: true),
                        ),
                      ],
                      if (sources.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildSectionCard(
                          index: '07',
                          title: 'Medical Records Cited',
                          content: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: sources
                                .map(
                                  (s) => StatusBadge(
                                    label: s.toString(),
                                    icon: Icons.description_outlined,
                                    tone: StatusTone.neutral,
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      HoverCard(
                        backgroundColor: AppColors.cream,
                        borderColor: AppColors.stone,
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          'Disclaimer: MedWay Clinical Reports are informational summaries synthesized from your records and telemetry. They do not constitute medical diagnosis or formal physician consultation. Present this report to your healthcare provider.',
                          style: AppTypography.body(size: 12.5, color: AppColors.muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBulletList(List<dynamic> items, Color dotColor, {bool bold = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 7),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.toString(),
                      style: AppTypography.body(
                        size: 13.5,
                        weight: bold ? FontWeight.w600 : FontWeight.w400,
                        color: AppColors.ink,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildSectionCard({
    required String index,
    required String title,
    required Widget content,
  }) {
    return HoverCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                index,
                style: AppTypography.mono(
                  size: 12,
                  weight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: AppTypography.heading(size: 17, weight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(),
          const SizedBox(height: 12),
          content,
        ],
      ),
    );
  }
}
