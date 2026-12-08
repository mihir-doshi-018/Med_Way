import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_config.dart';
import '../../services/backend_api_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/medway_ui.dart';
import '../documents/clinical_documents_screen.dart';
import '../reports/enhanced_reports_screen.dart';
import 'chatbot_iframe_stub.dart'
    if (dart.library.html) 'chatbot_iframe_web.dart' as iframe_helper;

class ChatMessageItem {
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime timestamp;
  final String? intent;
  final String? downloadUrl;
  final List<dynamic>? sources;
  final Map<String, dynamic>? heartRateSummary;

  ChatMessageItem({
    required this.role,
    required this.content,
    required this.timestamp,
    this.intent,
    this.downloadUrl,
    this.sources,
    this.heartRateSummary,
  });
}

class AiChatScreen extends StatefulWidget {
  final String userName;
  const AiChatScreen({super.key, required this.userName});

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<ChatMessageItem> _messages = [];
  List<Map<String, dynamic>> _sessions = [];
  bool _sessionsLoading = false;
  bool _isLoading = false;
  String? _currentSessionId;
  String _sessionTitle = 'Heart Rate Consultation';
  bool _useEmbeddedWeb = false;
  String? _viewType;

  final List<String> _suggestedPrompts = const [
    'What was my heart rate yesterday?',
    'What is my resting heart rate estimate?',
    'Show my peak and minimum heart rate yesterday',
    'Generate a clinical report of my heart rate values',
  ];

  String get _chatbotUrl {
    final user = Supabase.instance.client.auth.currentUser;
    final userId = user?.id ?? '00000000-0000-0000-0000-000000000000';
    final encodedName =
        Uri.encodeComponent(widget.userName.isNotEmpty ? widget.userName : 'Patient');
    return '${AppConfig.backendUrl}/chatbot?user_id=$userId&user_name=$encodedName';
  }

  void _initWebIframe() {
    if (kIsWeb) {
      _viewType = iframe_helper.registerChatbotIframe(_chatbotUrl);
    }
  }

  @override
  void initState() {
    super.initState();
    _initWebIframe();
    _messages.add(
      ChatMessageItem(
        role: 'assistant',
        content:
            "Hello **${widget.userName}**. I am your MedWay Clinical Assistant.\n\n"
            "I query your **Supabase sensor telemetry** (`heart_rate_readings`) and indexed medical documents.\n\n"
            "Ask about your **yesterday's average heart rate**, resting BPM, peak nadirs, or request a physician-ready clinical report.",
        timestamp: DateTime.now(),
      ),
    );
    _loadSessions();
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadSessions() async {
    if (!mounted) return;
    setState(() => _sessionsLoading = true);
    try {
      final list = await BackendApiService.getChatSessions();
      if (mounted) {
        setState(() => _sessions = list);
      }
    } catch (_) {
      // Ignore if backend is offline
    } finally {
      if (mounted) setState(() => _sessionsLoading = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: AppCurves.glide,
        );
      }
    });
  }

  Future<void> _sendMessage(String text) async {
    if (text.trim().isEmpty || _isLoading) return;

    final userMsg = ChatMessageItem(
      role: 'user',
      content: text.trim(),
      timestamp: DateTime.now(),
    );

    setState(() {
      _messages.add(userMsg);
      _isLoading = true;
    });
    _textController.clear();
    _scrollToBottom();

    try {
      final res = await BackendApiService.sendChatMessage(
        message: text.trim(),
        sessionId: _currentSessionId == 'offline-session' ? null : _currentSessionId,
      );

      final nextSessionId = res['session_id'] as String?;
      if (nextSessionId != null && nextSessionId != 'offline-session') {
        _currentSessionId = nextSessionId;
        _loadSessions();
      }

      final assistantMsg = ChatMessageItem(
        role: 'assistant',
        content: res['content'] ?? res['answer'] ?? 'No response generated.',
        timestamp: DateTime.now(),
        intent: res['intent'],
        downloadUrl: res['download_url'] as String?,
        sources: res['sources'] ?? res['retrieved_sources'],
        heartRateSummary: res['heart_rate_summary'],
      );

      if (mounted) {
        setState(() {
          _messages.add(assistantMsg);
        });
        _scrollToBottom();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _messages.add(
            ChatMessageItem(
              role: 'assistant',
              content:
                  'Error contacting AI Assistant: $e\nPlease verify the FastAPI backend is running and try again.',
              timestamp: DateTime.now(),
            ),
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _startNewSession() async {
    setState(() {
      _messages.clear();
      _currentSessionId = null;
      _sessionTitle = 'Heart Rate Consultation';
      _messages.add(
        ChatMessageItem(
          role: 'assistant',
          content:
              'Started a new consultation session. Ask a question about your cardiac telemetry or uploaded clinical records.',
          timestamp: DateTime.now(),
        ),
      );
    });
  }

  DateTime _parseUtcToLocal(dynamic raw) {
    final s = raw?.toString().trim() ?? '';
    if (s.isEmpty) return DateTime.now();
    final hasTz = s.endsWith('Z') ||
        s.endsWith('z') ||
        RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(s);
    final parsed = DateTime.tryParse(hasTz ? s : '${s}Z');
    return parsed?.toLocal() ?? DateTime.now();
  }

  Future<void> _loadSession(String sessionId, String title) async {
    setState(() {
      _isLoading = true;
      _currentSessionId = sessionId;
      _sessionTitle = title;
      _messages.clear();
    });

    final messages = await BackendApiService.getChatSessionMessages(sessionId);
    if (mounted) {
      final reportUrlRegex = RegExp(r'(/api/reports/[A-Za-z0-9\-]+/download)');
      setState(() {
        for (final m in messages) {
          final meta = m['metadata'] as Map<String, dynamic>?;
          final msgContent = (m['content'] ?? m['message'] ?? '').toString();
          final metaUrl = meta?['download_url'] as String?;
          final fallbackMatch = reportUrlRegex.firstMatch(msgContent);
          final resolvedDownloadUrl = (metaUrl != null && metaUrl.isNotEmpty)
              ? metaUrl
              : fallbackMatch?.group(1);

          _messages.add(
            ChatMessageItem(
              role: m['role'] ?? 'assistant',
              content: msgContent,
              timestamp: _parseUtcToLocal(m['created_at']),
              intent: meta?['intent'] as String?,
              downloadUrl: resolvedDownloadUrl,
              sources: meta?['retrieved_context'],
            ),
          );
        }
        if (_messages.isEmpty) {
          _messages.add(
            ChatMessageItem(
              role: 'assistant',
              content: 'Resumed session: **$title**.',
              timestamp: DateTime.now(),
            ),
          );
        }
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _deleteSession(String sessionId) async {
    await BackendApiService.deleteChatSession(sessionId);
    if (_currentSessionId == sessionId) {
      await _startNewSession();
    }
    await _loadSessions();
  }

  Future<void> _downloadReportUrl(String rawUrl) async {
    final resolved =
        rawUrl.startsWith('/') ? '${AppConfig.backendUrl}$rawUrl' : rawUrl;
    final uri = Uri.parse(resolved);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open download link: $resolved')),
      );
    }
  }

  void _openDocumentsScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ClinicalDocumentsScreen()),
    );
  }

  void _showSessionSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Conversations',
                    style: AppTypography.heading(size: 18, weight: FontWeight.w600),
                  ),
                  PillButton(
                    label: 'New',
                    icon: Icons.add_rounded,
                    compact: true,
                    onPressed: () {
                      Navigator.pop(ctx);
                      _startNewSession();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              if (_sessionsLoading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.accent),
                  ),
                )
              else if (_sessions.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'No previous chat sessions found.',
                      style: AppTypography.body(size: 13, color: AppColors.muted),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _sessions.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (_, idx) {
                      final session = _sessions[idx];
                      final sId = session['id'] as String;
                      final title = session['title'] ?? 'Clinical Consultation';
                      final isCurrent = sId == _currentSessionId;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                        leading: Icon(
                          isCurrent
                              ? Icons.chat_bubble_rounded
                              : Icons.chat_bubble_outline_rounded,
                          size: 18,
                          color: isCurrent ? AppColors.accent : AppColors.muted,
                        ),
                        title: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.body(
                            size: 13.5,
                            weight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                            color: AppColors.ink,
                          ),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18, color: AppColors.subtle),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _deleteSession(sId);
                          },
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          _loadSession(sId, title);
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 960;

    if (kIsWeb && _useEmbeddedWeb && _viewType != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              decoration: const BoxDecoration(
                color: AppColors.creamSoft,
                border: Border(bottom: BorderSide(color: AppColors.stone)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const StatusBadge(
                    label: 'EMBEDDED WEB CHATBOT',
                    tone: StatusTone.neutral,
                  ),
                  FilterChipPill(
                    label: 'Switch to Native View',
                    icon: Icons.chat_bubble_outline_rounded,
                    active: true,
                    onTap: () => setState(() => _useEmbeddedWeb = false),
                  ),
                ],
              ),
            ),
            Expanded(child: iframe_helper.buildChatbotIframe(_viewType!)),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: PageContainer(
        topPadding: 16,
        bottomPadding: 20,
        expandHeight: true,
        child: isWide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 300,
                    child: _buildSidebar(),
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: _buildChatWorkspace(isWide: true)),
                ],
              )
            : _buildChatWorkspace(isWide: false),
      ),
    );
  }

  Widget _buildSidebar() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HoverCard(
          backgroundColor: AppColors.cream,
          borderColor: AppColors.stone,
          borderRadius: 24,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TELEMETRY SCOPE',
                    style: AppTypography.mono(
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: AppColors.subtle,
                    ),
                  ),
                  const StatusBadge(
                    label: 'CONNECTED',
                    tone: StatusTone.positive,
                    showDot: true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                widget.userName,
                style: AppTypography.heading(size: 18, weight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Queries isolate readings and embeddings scoped strictly to your patient ID.',
                style: AppTypography.body(size: 12.5, color: AppColors.muted),
              ),
              const SizedBox(height: 14),
              PillButton(
                label: 'Manage Clinical Files',
                icon: Icons.upload_file_outlined,
                variant: PillButtonVariant.outline,
                compact: true,
                fullWidth: true,
                onPressed: _openDocumentsScreen,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: HoverCard(
            borderRadius: 24,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Conversations',
                      style: AppTypography.heading(size: 15, weight: FontWeight.w600),
                    ),
                    IconButton(
                      tooltip: 'Refresh sessions',
                      onPressed: _loadSessions,
                      icon: const Icon(Icons.refresh_rounded,
                          size: 17, color: AppColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(),
                const SizedBox(height: 8),
                Expanded(
                  child: _sessionsLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                      : _sessions.isEmpty
                          ? Center(
                              child: Text(
                                'Your saved sessions will appear here.',
                                textAlign: TextAlign.center,
                                style: AppTypography.body(
                                  size: 12.5,
                                  color: AppColors.subtle,
                                ),
                              ),
                            )
                          : ListView.separated(
                              itemCount: _sessions.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 4),
                              itemBuilder: (_, idx) {
                                final s = _sessions[idx];
                                final sId = s['id'] as String;
                                final title = s['title'] ?? 'Clinical Consultation';
                                final active = sId == _currentSessionId;
                                return InkWell(
                                  onTap: () => _loadSession(sId, title),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active ? AppColors.cream : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: active ? AppColors.stone : Colors.transparent,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.chat_bubble_outline_rounded,
                                          size: 14,
                                          color: active ? AppColors.accent : AppColors.subtle,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.body(
                                              size: 12.5,
                                              weight: active
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: AppColors.ink,
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () => _deleteSession(sId),
                                          child: const Padding(
                                            padding: EdgeInsets.all(2),
                                            child: Icon(
                                              Icons.close_rounded,
                                              size: 14,
                                              color: AppColors.subtle,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChatWorkspace({required bool isWide}) {
    return HoverCard(
      borderRadius: 24,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.stone)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _sessionTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.heading(size: 16, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'AST-validated SQL & pgvector retrieval',
                        style: AppTypography.mono(size: 11, color: AppColors.subtle),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (kIsWeb && _viewType != null)
                      FilterChipPill(
                        label: 'Web View',
                        icon: Icons.web_asset_rounded,
                        active: false,
                        onTap: () {
                          setState(() {
                            _useEmbeddedWeb = true;
                            _initWebIframe();
                          });
                        },
                      ),
                    if (!isWide) ...[
                      PillButton(
                        label: 'Documents',
                        icon: Icons.folder_outlined,
                        variant: PillButtonVariant.outline,
                        compact: true,
                        onPressed: _openDocumentsScreen,
                      ),
                      PillButton(
                        label: 'History',
                        icon: Icons.history_rounded,
                        variant: PillButtonVariant.outline,
                        compact: true,
                        onPressed: _showSessionSheet,
                      ),
                    ],
                    PillButton(
                      label: 'New Chat',
                      icon: Icons.add_rounded,
                      variant: PillButtonVariant.ink,
                      compact: true,
                      onPressed: _startNewSession,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                return _buildMessageBubble(_messages[index]);
              },
            ),
          ),
          if (_messages.length <= 2)
            Container(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _suggestedPrompts.map((prompt) {
                  return FilterChipPill(
                    label: prompt,
                    active: false,
                    onTap: () => _sendMessage(prompt),
                  );
                }).toList(),
              ),
            ),
          if (_isLoading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Synthesizing clinical records and cardiac telemetry...',
                    style: AppTypography.body(size: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: const BoxDecoration(
              color: AppColors.creamSoft,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
              border: Border(top: BorderSide(color: AppColors.stone)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Upload Clinical Document',
                  onPressed: _openDocumentsScreen,
                  icon: const Icon(
                    Icons.attach_file_rounded,
                    size: 20,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: _textController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _sendMessage,
                    style: AppTypography.body(size: 14, color: AppColors.ink),
                    decoration: InputDecoration(
                      hintText: 'Ask about your heart rate history, resting BPM, or records...',
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: AppColors.stone),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: AppColors.stone),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                PillButton(
                  label: 'Send',
                  icon: Icons.arrow_upward_rounded,
                  variant: PillButtonVariant.ink,
                  onPressed: _isLoading ? null : () => _sendMessage(_textController.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessageItem msg) {
    final isUser = msg.role == 'user';
    final timeStr = DateFormat('HH:mm').format(msg.timestamp.toLocal());

    final sources = msg.sources ?? [];
    final personalSources =
        sources.where((s) => s is Map && s['is_personal_record'] == true).toList();
    final generalSources =
        sources.where((s) => s is Map && s['is_personal_record'] != true).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment:
            isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment:
                isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'MW',
                    style: AppTypography.mono(
                      size: 10.5,
                      weight: FontWeight.w600,
                      color: AppColors.inkForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: isUser ? AppColors.ink : AppColors.cream,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isUser ? AppColors.ink : AppColors.stone,
                      ),
                    ),
                    child: isUser
                        ? Text(
                            msg.content,
                            style: AppTypography.body(
                              size: 14,
                              color: AppColors.inkForeground,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MarkdownBody(
                                data: msg.content,
                                onTapLink: (text, href, title) {
                                  if (href != null && href.isNotEmpty) {
                                    _downloadReportUrl(href);
                                  }
                                },
                                styleSheet: MarkdownStyleSheet(
                                  p: AppTypography.body(
                                    size: 14,
                                    color: AppColors.ink,
                                    height: 1.55,
                                  ),
                                  strong: AppTypography.body(
                                    size: 14,
                                    weight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                  code: AppTypography.mono(
                                    size: 12.5,
                                    color: AppColors.ink,
                                  ),
                                  codeblockDecoration: BoxDecoration(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.stone),
                                  ),
                                ),
                              ),
                              if (personalSources.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                const Divider(),
                                const SizedBox(height: 8),
                                Text(
                                  'CITED MEDICAL RECORDS',
                                  style: AppTypography.mono(
                                    size: 10,
                                    weight: FontWeight.w600,
                                    color: AppColors.accentStrong,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                ...personalSources.map((s) {
                                  final sMap = s as Map<String, dynamic>;
                                  final fname = sMap['filename'] ??
                                      sMap['title'] ??
                                      'Clinical Record';
                                  final chunkIdx = sMap['chunk_index'];
                                  final chunkStr = chunkIdx != null
                                      ? ' (Section ${chunkIdx + 1})'
                                      : '';
                                  return Container(
                                    margin: const EdgeInsets.only(top: 5),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppColors.positiveBorder,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.verified_outlined,
                                          size: 14,
                                          color: AppColors.positive,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Grounded in your record: $fname$chunkStr',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.body(
                                              size: 12,
                                              weight: FontWeight.w600,
                                              color: AppColors.ink,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              if (generalSources.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: generalSources.map((g) {
                                    final gMap = g as Map<String, dynamic>;
                                    final title = gMap['title'] ??
                                        gMap['source_title'] ??
                                        'Clinical Guidelines';
                                    return StatusBadge(
                                      label: '$title',
                                      icon: Icons.menu_book_outlined,
                                      tone: StatusTone.neutral,
                                    );
                                  }).toList(),
                                ),
                              ],
                              if (msg.downloadUrl != null ||
                                  msg.intent == 'report' ||
                                  msg.content.toLowerCase().contains('report')) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    if (msg.downloadUrl != null)
                                      PillButton(
                                        label: 'Download PDF',
                                        icon: Icons.download_rounded,
                                        compact: true,
                                        variant: PillButtonVariant.ink,
                                        onPressed: () =>
                                            _downloadReportUrl(msg.downloadUrl!),
                                      ),
                                    PillButton(
                                      label: 'Open Reports Center',
                                      icon: Icons.description_outlined,
                                      compact: true,
                                      variant: msg.downloadUrl != null
                                          ? PillButtonVariant.outline
                                          : PillButtonVariant.ink,
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => EnhancedReportsScreen(
                                              userName: widget.userName,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(
              top: 4,
              left: isUser ? 0 : 40,
              right: isUser ? 4 : 0,
            ),
            child: Text(
              timeStr,
              style: AppTypography.mono(size: 10.5, color: AppColors.subtle),
            ),
          ),
        ],
      ),
    );
  }
}
