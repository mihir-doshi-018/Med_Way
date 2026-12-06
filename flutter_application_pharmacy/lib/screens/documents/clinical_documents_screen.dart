import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/backend_api_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';

class ClinicalDocumentsScreen extends StatefulWidget {
  const ClinicalDocumentsScreen({super.key});

  @override
  State<ClinicalDocumentsScreen> createState() =>
      _ClinicalDocumentsScreenState();
}

class _ClinicalDocumentsScreenState extends State<ClinicalDocumentsScreen> {
  bool _isLoading = true;
  bool _isUploading = false;
  String? _uploadStatusText;
  List<Map<String, dynamic>> _documents = [];

  @override
  void initState() {
    super.initState();
    _fetchDocuments();
  }

  Future<void> _fetchDocuments() async {
    setState(() => _isLoading = true);
    final docs = await BackendApiService.getClinicalDocuments();
    if (mounted) {
      setState(() {
        _documents = docs;
        _isLoading = false;
      });
    }
  }

  Future<void> _pickAndUploadDocument() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'txt', 'docx'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final Uint8List? fileBytes = file.bytes;

      if (fileBytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not read file data. Please try again.'),
            ),
          );
        }
        return;
      }

      setState(() {
        _isUploading = true;
        _uploadStatusText =
            'Ingesting "${file.name}" & computing 768-dim embeddings...';
      });

      final res = await BackendApiService.uploadClinicalDocument(
        filename: file.name,
        bytes: fileBytes,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res['message'] ?? 'Document ingested into knowledge base',
            ),
          ),
        );
      }

      await _fetchDocuments();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppColors.destructive,
            content: Text('Upload failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadStatusText = null;
        });
      }
    }
  }

  Future<void> _deleteDocument(String documentId, String filename) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Clinical Record?'),
        content: Text(
          'Are you sure you want to remove "$filename" and all associated vector chunks from your personal knowledge base?',
        ),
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

    final success = await BackendApiService.deleteClinicalDocument(documentId);
    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted "$filename"')),
        );
      }
      _fetchDocuments();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to delete document. Please try again.'),
          ),
        );
      }
    }
  }

  StatusTone _statusTone(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
        return StatusTone.positive;
      case 'processing':
        return StatusTone.warning;
      case 'failed':
        return StatusTone.destructive;
      default:
        return StatusTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          MedWayTopBar(
            showBack: true,
            actions: [
              PillButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                variant: PillButtonVariant.outline,
                compact: true,
                onPressed: _fetchDocuments,
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.accent,
              onRefresh: _fetchDocuments,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: PageContainer(
                  maxWidth: 1120,
                  bottomPadding: 48,
                  child: SmoothReveal(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const PageHeader(
                          overline: 'KNOWLEDGE BASE',
                          titlePrefix: 'Clinical ',
                          titleEmphasis: 'Documents',
                          subtitle:
                              'Upload lab tests, ECG notes, and discharge summaries (PDF, TXT, DOCX) to ground your AI consultations.',
                        ),
                        const SizedBox(height: 24),
                        _buildFeaturedUploadPanel(),
                        const SizedBox(height: 28),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Indexed Records (${_documents.length})',
                              style: AppTypography.heading(
                                size: 18,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const StatusBadge(
                              label: 'USER-SCOPED RLS',
                              icon: Icons.lock_outline_rounded,
                              tone: StatusTone.neutral,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _buildDocumentsList(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeaturedUploadPanel() {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: AppColors.pureBlack,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1917),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF292524)),
                ),
                child: const Icon(
                  Icons.upload_file_rounded,
                  color: AppColors.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personal Clinical RAG Pipeline',
                      style: AppTypography.heading(
                        size: 19,
                        weight: FontWeight.w600,
                        color: AppColors.inkForeground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chunked, embedded at 768 dimensions via nomic-embed-text, and stored in pgvector.',
                      style: AppTypography.body(
                        size: 13,
                        color: const Color(0xFFA8A29E),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_isUploading) ...[
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _uploadStatusText ?? 'Processing document...',
                    style: AppTypography.body(
                      size: 13,
                      color: AppColors.inkForeground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: const LinearProgressIndicator(
                minHeight: 5,
                backgroundColor: Color(0xFF292524),
                color: AppColors.accent,
              ),
            ),
          ] else
            PillButton(
              label: 'Upload Medical Record',
              icon: Icons.add_rounded,
              variant: PillButtonVariant.primary,
              onPressed: _pickAndUploadDocument,
            ),
        ],
      ),
    );
  }

  Widget _buildDocumentsList() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }

    if (_documents.isEmpty) {
      return HoverCard(
        backgroundColor: AppColors.cream,
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
        child: Column(
          children: [
            const Icon(Icons.folder_open_rounded, size: 42, color: AppColors.subtle),
            const SizedBox(height: 12),
            Text(
              'No documents uploaded yet',
              style: AppTypography.heading(size: 17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Upload a PDF, TXT, or DOCX medical file above to make it searchable in AI consultations.',
              textAlign: TextAlign.center,
              style: AppTypography.body(size: 13, color: AppColors.muted),
            ),
          ],
        ),
      );
    }

    return HoverCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(8),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _documents.length,
        separatorBuilder: (_, __) => const Divider(),
        itemBuilder: (context, index) {
          final doc = _documents[index];
          final id = doc['id'] as String;
          final filename = doc['filename'] ?? doc['file_name'] ?? 'Record';
          final fileType = (doc['file_type'] ?? 'DOC').toString().toUpperCase();
          final status = doc['status'] ?? doc['document_status'] ?? 'pending';
          final errorMsg = doc['error_message'] as String?;
          final sizeBytes = doc['file_size'] as int? ?? 0;
          final sizeKb = (sizeBytes / 1024).toStringAsFixed(1);
          final createdAtStr = doc['created_at'] as String?;

          String dateFormatted = '';
          if (createdAtStr != null) {
            try {
              final dt = DateTime.parse(createdAtStr);
              dateFormatted = DateFormat('MMM d, yyyy  HH:mm').format(dt.toLocal());
            } catch (_) {
              dateFormatted = createdAtStr;
            }
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.stone),
                  ),
                  child: Text(
                    fileType,
                    style: AppTypography.mono(
                      size: 11,
                      weight: FontWeight.w600,
                      color: fileType == 'PDF'
                          ? AppColors.destructive
                          : AppColors.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.body(
                          size: 14,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$dateFormatted  |  $sizeKb KB',
                        style: AppTypography.mono(
                          size: 11.5,
                          color: AppColors.subtle,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                StatusBadge(
                  label: status.toUpperCase(),
                  tone: _statusTone(status),
                  showDot: true,
                ),
                if (status.toLowerCase() == 'failed' && errorMsg != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: AppColors.destructive,
                    ),
                    tooltip: errorMsg,
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Ingestion Error'),
                          content: Text(errorMsg),
                          actions: [
                            PillButton(
                              label: 'Close',
                              variant: PillButtonVariant.ink,
                              compact: true,
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                const SizedBox(width: 6),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: AppColors.subtle,
                  ),
                  tooltip: 'Delete document',
                  onPressed: () => _deleteDocument(id, filename),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
