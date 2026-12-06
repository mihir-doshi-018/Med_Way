import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/backend_api_service.dart';
import '../../services/supabase_service.dart';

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
    String selectedType = "weekly";
    DateTimeRange? selectedRange;
    bool isDemo = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text(
              'Generate Clinical Report',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF1A365D)),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Synthesizes your uploaded clinical documents, personal health history, and heart-rate telemetry into a physician-ready report.',
                    style: TextStyle(color: Color(0xFF718096), fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    value: selectedType,
                    decoration: InputDecoration(
                      labelText: 'Report Period',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'daily', child: Text('Daily Summary (24 Hours)')),
                      DropdownMenuItem(value: 'weekly', child: Text('Weekly Analysis (7 Days)')),
                      DropdownMenuItem(value: 'monthly', child: Text('Monthly Evaluation (30 Days)')),
                      DropdownMenuItem(value: 'custom', child: Text('Custom Date Range')),
                    ],
                    onChanged: (val) {
                      if (val != null) setDialogState(() => selectedType = val);
                    },
                  ),
                  if (selectedType == 'custom') ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.date_range, size: 16),
                      label: Text(
                        selectedRange == null
                            ? 'Select Custom Date Range'
                            : '${DateFormat('MMM d').format(selectedRange!.start)} - ${DateFormat('MMM d, yyyy').format(selectedRange!.end)}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      onPressed: () async {
                        final picked = await showDateRangePicker(
                          context: context,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                          initialDateRange: selectedRange ?? DateTimeRange(
                            start: DateTime.now().subtract(const Duration(days: 7)),
                            end: DateTime.now(),
                          ),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedRange = picked);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulated / Demo Mode', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Include baseline telemetry if no active monitor connected', style: TextStyle(fontSize: 11, color: Colors.grey)),
                    value: isDemo,
                    activeColor: const Color(0xFF00A896),
                    onChanged: (val) => setDialogState(() => isDemo = val),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _triggerReportGeneration(
                    selectedType,
                    selectedRange?.start,
                    selectedRange?.end,
                    isDemo,
                  );
                },
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00A896)),
                child: const Text('Generate Report'),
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
      _generationStatus = 'Synthesizing clinical documents & calculating metrics...';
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
            backgroundColor: Color(0xFF00A896),
            content: Text('Clinical report generated & saved successfully!'),
          ),
        );
      }
      await _fetchReports();

      // Open detail view directly
      if (mounted && res['id'] != null) {
        _viewReportDetail(res);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    final success = await BackendApiService.deleteReport(reportId);
    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report deleted')));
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
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFC),
      appBar: AppBar(
        title: const Text(
          'Clinical Health Reports',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Color(0xFF1A365D)),
        ),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Color(0xFF4A5568)),
            onPressed: _fetchReports,
            tooltip: 'Refresh reports',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isGenerating ? null : _showGenerateDialog,
        backgroundColor: const Color(0xFF00A896),
        icon: _isGenerating
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : const Icon(Icons.add, color: Colors.white),
        label: Text(
          _isGenerating ? _generationStatus : 'New Report',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF00A896)))
          : _reports.isEmpty
              ? _buildEmptyState()
              : RefreshIndicator(
                  onRefresh: _fetchReports,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                    itemCount: _reports.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final report = _reports[index];
                      return _buildReportCard(report);
                    },
                  ),
                ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(color: Color(0xFFE6FFFA), shape: BoxShape.circle),
              child: const Icon(Icons.description_outlined, size: 40, color: Color(0xFF00A896)),
            ),
            const SizedBox(height: 18),
            const Text(
              'No Reports Generated Yet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
            ),
            const SizedBox(height: 8),
            const Text(
              'Synthesize your clinical records, vitals, and trends into structured physician-ready PDF reports.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF718096), fontSize: 13),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _showGenerateDialog,
              icon: const Icon(Icons.add),
              label: const Text('Generate First Report'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00A896),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportCard(Map<String, dynamic> r) {
    final type = (r['report_type'] ?? 'Report').toString().toUpperCase();
    final title = r['title'] ?? r['report_title'] ?? '$type Clinical Report';
    final isDemo = r['is_demo'] == true;
    final downloadUrl = r['download_url'];
    final id = r['id'] as String;

    String periodStr = "";
    if (r['period_start'] != null && r['period_end'] != null) {
      try {
        final start = DateTime.parse(r['period_start']);
        final end = DateTime.parse(r['period_end']);
        periodStr = "${DateFormat('MMM d').format(start)} - ${DateFormat('MMM d, yyyy').format(end)}";
      } catch (_) {
        periodStr = "Observation Period";
      }
    }

    String createdStr = "";
    if (r['created_at'] != null) {
      try {
        final dt = DateTime.parse(r['created_at']);
        createdStr = DateFormat('MMM d, yyyy • h:mm a').format(dt.toLocal());
      } catch (_) {}
    }

    return InkWell(
      onTap: () => _viewReportDetail(r),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.picture_as_pdf, color: Color(0xFFE53E3E), size: 22),
                    const SizedBox(width: 8),
                    Text(
                      '$type REPORT',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1A365D)),
                    ),
                  ],
                ),
                if (isDemo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF5F5),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFFEB2B2)),
                    ),
                    child: const Text(
                      'SIMULATED / DEMO',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFC53030)),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6FFFA),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'VERIFIED METRICS',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF234E52)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF2D3748)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              '$periodStr  •  Generated $createdStr',
              style: const TextStyle(fontSize: 12, color: Color(0xFF718096)),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => _viewReportDetail(r),
                  icon: const Icon(Icons.read_more, size: 16, color: Color(0xFF00A896)),
                  label: const Text('Read Summary', style: TextStyle(fontSize: 12.5, color: Color(0xFF00A896))),
                ),
                Row(
                  children: [
                    if (downloadUrl != null)
                      OutlinedButton.icon(
                        onPressed: () => _openUrl(downloadUrl),
                        icon: const Icon(Icons.download, size: 15),
                        label: const Text('PDF', style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2B6CB0),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                      tooltip: 'Delete report',
                      onPressed: () => _deleteReport(id, title),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ReportDetailScreen extends StatelessWidget {
  final Map<String, dynamic> report;
  const ReportDetailScreen({super.key, required this.report});

  @override
  Widget build(BuildContext context) {
    final title = report['title'] ?? report['report_title'] ?? 'Clinical Health Report';
    final isDemo = report['is_demo'] == true;
    final downloadUrl = report['download_url'];
    final content = (report['content'] as Map<String, dynamic>?) ?? (report['report_data']?['structured_content'] as Map<String, dynamic>?) ?? {};
    final summary = content['summary'] ?? report['summary'] ?? 'No executive summary provided.';
    final docFindings = content['document_findings'] ?? 'No document findings noted.';
    final sensorSummary = content['sensor_data_summary'] ?? 'Telemetry recorded via standard optical photoplethysmography.';
    final observations = (content['observations'] as List<dynamic>?) ?? [];
    final limitations = (content['limitations'] as List<dynamic>?) ?? [];
    final questions = (content['follow_up_questions'] as List<dynamic>?) ?? [];
    final sources = (content['source_records'] as List<dynamic>?) ?? [];

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          if (downloadUrl != null)
            IconButton(
              icon: const Icon(Icons.picture_as_pdf, color: Color(0xFFE53E3E)),
              tooltip: 'Download PDF',
              onPressed: () async {
                final uri = Uri.parse(downloadUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Demo notice banner if simulated
            if (isDemo) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF5F5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFEB2B2)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Color(0xFFE53E3E), size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'DEMO / SIMULATED DATA: This report incorporates synthetic baseline telemetry for evaluation.',
                        style: TextStyle(color: Color(0xFF9B2C2C), fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Section 1: Executive Summary
            _buildSectionCard(
              title: '1. Executive Summary',
              icon: Icons.summarize,
              content: Text(summary, style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF2D3748))),
            ),
            const SizedBox(height: 12),

            // Section 2: Clinical Document Findings
            _buildSectionCard(
              title: '2. Personal Records Synthesis',
              icon: Icons.folder_shared,
              content: Text(docFindings, style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF2D3748))),
            ),
            const SizedBox(height: 12),

            // Section 3: Sensor Data Summary
            _buildSectionCard(
              title: '3. Heart Rate & Vitals Observations',
              icon: Icons.favorite,
              content: Text(sensorSummary, style: const TextStyle(fontSize: 13.5, height: 1.45, color: Color(0xFF2D3748))),
            ),
            const SizedBox(height: 12),

            // Section 4: Clinical Observations
            if (observations.isNotEmpty) ...[
              _buildSectionCard(
                title: '4. Notable Observations',
                icon: Icons.visibility,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: observations.map((o) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00A896))),
                        Expanded(child: Text(o.toString(), style: const TextStyle(fontSize: 13, color: Color(0xFF2D3748)))),
                      ],
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Section 5: Limitations & Data Gaps
            if (limitations.isNotEmpty) ...[
              _buildSectionCard(
                title: '5. Data Gaps & Limitations',
                icon: Icons.info_outline,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: limitations.map((l) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange)),
                        Expanded(child: Text(l.toString(), style: const TextStyle(fontSize: 13, color: Color(0xFF2D3748)))),
                      ],
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Section 6: Follow-up Questions for Physician
            if (questions.isNotEmpty) ...[
              _buildSectionCard(
                title: '6. Recommended Discussion Points for Your Doctor',
                icon: Icons.question_answer_outlined,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: questions.map((q) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF2B6CB0))),
                        Expanded(
                          child: Text(
                            q.toString(),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1A365D)),
                          ),
                        ),
                      ],
                    ),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Section 7: Source Records Cited
            if (sources.isNotEmpty) ...[
              _buildSectionCard(
                title: '7. Medical Records Cited',
                icon: Icons.library_books_outlined,
                content: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: sources.map((s) => Chip(
                    label: Text(s.toString(), style: const TextStyle(fontSize: 11)),
                    backgroundColor: const Color(0xFFEDF2F7),
                  )).toList(),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Regulatory Disclaimer
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Text(
                'Disclaimer: MedWay Clinical Reports are informational summaries synthesized from your records and telemetry. '
                'They do not constitute medical diagnosis or formal physician consultation. '
                'Please present this report to your healthcare provider.',
                style: TextStyle(fontSize: 11, color: Color(0xFF718096), fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionCard({required String title, required IconData icon, required Widget content}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF00A896)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: Color(0xFF1A365D)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          content,
        ],
      ),
    );
  }
}
