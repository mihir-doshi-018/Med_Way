import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: avoid_web_libraries_in_flutter
import 'dart:ui_web' as ui_web;
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../config/app_config.dart';
import '../../services/backend_api_service.dart';
import '../documents/clinical_documents_screen.dart';
import '../reports/enhanced_reports_screen.dart';

class ChatMessageItem {
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime timestamp;
  final String? intent;
  final List<dynamic>? sources;
  final Map<String, dynamic>? heartRateSummary;

  ChatMessageItem({
    required this.role,
    required this.content,
    required this.timestamp,
    this.intent,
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
  bool _isLoading = false;
  String? _currentSessionId;
  String _sessionTitle = 'Heart Rate Assistant';
  bool _useEmbeddedWeb = kIsWeb;
  String? _viewType;

  String get _chatbotUrl {
    final user = Supabase.instance.client.auth.currentUser;
    final userId = user?.id ?? '00000000-0000-0000-0000-000000000000';
    final encodedName = Uri.encodeComponent(widget.userName.isNotEmpty ? widget.userName : 'Patient');
    return '${AppConfig.backendUrl}/chatbot?user_id=$userId&user_name=$encodedName';
  }

  void _initWebIframe() {
    if (kIsWeb) {
      final viewType = 'medway-chatbot-frame-${DateTime.now().millisecondsSinceEpoch}';
      _viewType = viewType;
      ui_web.platformViewRegistry.registerViewFactory(
        viewType,
        (int viewId) {
          final iframe = html.IFrameElement()
            ..src = _chatbotUrl
            ..style.border = 'none'
            ..style.height = '100%'
            ..style.width = '100%';
          return iframe;
        },
      );
    }
  }

  final List<String> _suggestedPrompts = [
    "What was my heart rate yesterday?",
    "What is my resting heart rate estimate?",
    "Show my peak and minimum heart rate yesterday",
    "Generate a clinical report of my heart rate values",
  ];

  @override
  void initState() {
    super.initState();
    _initWebIframe();
    _messages.add(
      ChatMessageItem(
        role: 'assistant',
        content:
            "Hello **${widget.userName}**! I am your Personalized Heart Rate AI Assistant.\n\n"
            "I am connected directly to your **Supabase sensor telemetry** (`heart_rate_readings`) and medical documents.\n\n"
            "Ask me about your **yesterday's average heart rate**, resting BPM, peak nadirs, or ask me to generate your clinical report.",
        timestamp: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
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
        sessionId: _currentSessionId,
      );

      _currentSessionId = res['session_id'];

      final assistantMsg = ChatMessageItem(
        role: 'assistant',
        content: res['content'] ?? res['answer'] ?? "No response generated.",
        timestamp: DateTime.now(),
        intent: res['intent'],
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
              content: "⚠️ Error contacting AI Assistant: $e\nPlease tap below to retry.",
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

  void _showSessionSelector() async {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return FutureBuilder<List<Map<String, dynamic>>>(
          future: BackendApiService.getChatSessions(),
          builder: (context, snapshot) {
            return Container(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Chat Sessions',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      TextButton.icon(
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Session'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _startNewSession();
                        },
                      ),
                    ],
                  ),
                  const Divider(),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
                  else if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text('No previous chat sessions found.', style: TextStyle(color: Colors.grey))),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: snapshot.data!.length,
                        itemBuilder: (context, idx) {
                          final session = snapshot.data![idx];
                          final sId = session['id'] as String;
                          final title = session['title'] ?? 'Clinical Consultation';
                          final isCurrent = sId == _currentSessionId;

                          return ListTile(
                            leading: Icon(
                              isCurrent ? Icons.chat_bubble : Icons.chat_bubble_outline,
                              color: isCurrent ? const Color(0xFF00A896) : Colors.grey,
                            ),
                            title: Text(
                              title,
                              style: TextStyle(
                                fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                                color: isCurrent ? const Color(0xFF00A896) : Colors.black87,
                              ),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.grey),
                              onPressed: () async {
                                final nav = Navigator.of(ctx);
                                await BackendApiService.deleteChatSession(sId);
                                nav.pop();
                                if (mounted) _showSessionSelector();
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
      },
    );
  }

  Future<void> _startNewSession() async {
    setState(() {
      _messages.clear();
      _currentSessionId = null;
      _sessionTitle = 'Clinical Consultation';
      _messages.add(
        ChatMessageItem(
          role: 'assistant',
          content: "Started a new consultation session. How can I assist you with your health records today?",
          timestamp: DateTime.now(),
        ),
      );
    });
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
      setState(() {
        for (final m in messages) {
          _messages.add(
            ChatMessageItem(
              role: m['role'] ?? 'assistant',
              content: m['content'] ?? m['message'] ?? '',
              timestamp: DateTime.tryParse(m['created_at'] ?? '') ?? DateTime.now(),
              sources: m['metadata']?['retrieved_context'],
            ),
          );
        }
        if (_messages.isEmpty) {
          _messages.add(
            ChatMessageItem(
              role: 'assistant',
              content: "Resumed session: **$title**.",
              timestamp: DateTime.now(),
            ),
          );
        }
        _isLoading = false;
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb && _useEmbeddedWeb && _viewType != null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF7FAFC),
        appBar: AppBar(
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.favorite, size: 20, color: Color(0xFF0284C7)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Heart Rate AI Assistant',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      'Personalized: ${widget.userName} • Supabase Telemetry',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          backgroundColor: Colors.white,
          elevation: 0.5,
          actions: [
            IconButton(
              tooltip: 'Switch to Native Flutter Chat',
              icon: const Icon(Icons.chat_bubble_outline, color: Color(0xFF475569)),
              onPressed: () {
                setState(() {
                  _useEmbeddedWeb = false;
                });
              },
            ),
            IconButton(
              tooltip: 'Reload Chatbot',
              icon: const Icon(Icons.refresh, color: Color(0xFF475569)),
              onPressed: () {
                setState(() {
                  _initWebIframe();
                });
              },
            ),
          ],
        ),
        body: HtmlElementView(viewType: _viewType!),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFC),
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(
                color: Color(0xFFEBF8FF),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.favorite, size: 20, color: Color(0xFF00A896)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _sessionTitle,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Personalized: ${widget.userName} • Supabase RAG',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF718096)),
                  ),
                ],
              ),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 0.5,
        actions: [
          if (kIsWeb)
            IconButton(
              tooltip: 'Switch to Embedded Web Chatbot',
              icon: const Icon(Icons.web, color: Color(0xFF0284C7)),
              onPressed: () {
                setState(() {
                  _useEmbeddedWeb = true;
                });
              },
            ),
          IconButton(
            tooltip: 'Clinical Documents',
            icon: const Icon(Icons.file_copy_outlined, color: Color(0xFF00A896)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ClinicalDocumentsScreen()),
              );
            },
          ),
          IconButton(
            tooltip: 'Sessions & History',
            icon: const Icon(Icons.history, color: Color(0xFF4A5568)),
            onPressed: _showSessionSelector,
          ),
          IconButton(
            tooltip: 'New Conversation',
            icon: const Icon(Icons.add, color: Color(0xFF4A5568)),
            onPressed: _startNewSession,
          ),
        ],
      ),
      body: Column(
        children: [
          // Chat Messages List
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                return _buildMessageBubble(msg);
              },
            ),
          ),

          // Suggested Prompts Chips
          if (_messages.length <= 2)
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: _suggestedPrompts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  return ActionChip(
                    label: Text(
                      _suggestedPrompts[i],
                      style: const TextStyle(fontSize: 11, color: Color(0xFF2B6CB0)),
                    ),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFFCBD5E0)),
                    onPressed: () => _sendMessage(_suggestedPrompts[i]),
                  );
                },
              ),
            ),

          if (_isLoading)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00A896)),
                  ),
                  SizedBox(width: 8),
                  Text('Synthesizing your clinical records & guidelines...', style: TextStyle(fontSize: 11, color: Color(0xFF718096))),
                ],
              ),
            ),

          // Bottom Input Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.upload_file, color: Color(0xFF00A896)),
                    tooltip: 'Upload Clinical Document',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ClinicalDocumentsScreen()),
                      );
                    },
                  ),
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _sendMessage,
                      decoration: InputDecoration(
                        hintText: 'Ask about your health records or conditions...',
                        hintStyle: const TextStyle(color: Color(0xFFA0AEC0), fontSize: 13),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        filled: true,
                        fillColor: const Color(0xFFF7FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: const Color(0xFF00A896),
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white, size: 18),
                      onPressed: () => _sendMessage(_textController.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessageItem msg) {
    final isUser = msg.role == 'user';
    final timeStr = DateFormat('HH:mm').format(msg.timestamp);

    // Extract sources
    final sources = msg.sources ?? [];
    final personalSources = sources.where((s) => s is Map && s['is_personal_record'] == true).toList();
    final generalSources = sources.where((s) => s is Map && s['is_personal_record'] != true).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                const CircleAvatar(
                  radius: 14,
                  backgroundColor: Color(0xFFE6FFFA),
                  child: Icon(Icons.health_and_safety, size: 16, color: Color(0xFF00A896)),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isUser ? const Color(0xFF1A365D) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: isUser ? null : Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.02),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: isUser
                      ? Text(msg.content, style: const TextStyle(color: Colors.white, fontSize: 13.5))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MarkdownBody(
                              data: msg.content,
                              styleSheet: MarkdownStyleSheet(
                                p: const TextStyle(color: Color(0xFF2D3748), fontSize: 13.5, height: 1.4),
                                strong: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1A365D)),
                              ),
                            ),

                            // Personal Records Source Badges
                            if (personalSources.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Divider(height: 12),
                              const Text(
                                'CITED MEDICAL RECORDS:',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF00A896),
                                  letterSpacing: 0.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ...personalSources.map((s) {
                                final sMap = s as Map<String, dynamic>;
                                final fname = sMap['filename'] ?? sMap['title'] ?? 'Record';
                                final chunkIdx = sMap['chunk_index'];
                                final chunkStr = chunkIdx != null ? ' (Section ${chunkIdx + 1})' : '';
                                return Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE6FFFA),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFF38B2AC).withOpacity(0.4)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.verified, size: 14, color: Color(0xFF00A896)),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          '📄 Grounded in your record: $fname$chunkStr',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF234E52),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ],

                            // General Clinical References
                            if (generalSources.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: generalSources.map((g) {
                                  final gMap = g as Map<String, dynamic>;
                                  final title = gMap['title'] ?? gMap['source_title'] ?? 'Clinical Guidelines';
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEDF2F7),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '📚 $title',
                                      style: const TextStyle(fontSize: 10.5, color: Color(0xFF4A5568)),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],

                            // Quick Action for Reports
                            if (msg.intent == 'report' || msg.content.toLowerCase().contains("report")) ...[
                              const SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => EnhancedReportsScreen(userName: widget.userName)),
                                  );
                                },
                                icon: const Icon(Icons.picture_as_pdf, size: 16),
                                label: const Text('Open Reports Center', style: TextStyle(fontSize: 12)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1A365D),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 36, right: 8),
            child: Text(timeStr, style: const TextStyle(fontSize: 10, color: Color(0xFFA0AEC0))),
          ),
        ],
      ),
    );
  }
}
