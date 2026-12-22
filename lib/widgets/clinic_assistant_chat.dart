import 'package:flutter/material.dart';

import '../services/clinic_assistant_service.dart';
import '../services/medora_ai_service.dart';
import '../services/public_clinic_catalog.dart';
import '../services/clinic_availability.dart';
import '../services/personal_assistant_service.dart';
import 'personal_share_dialog.dart';

class ClinicAssistantChatPage extends StatefulWidget {
  const ClinicAssistantChatPage({super.key});

  @override
  State<ClinicAssistantChatPage> createState() =>
      _ClinicAssistantChatPageState();
}

class _ClinicAssistantChatPageState extends State<ClinicAssistantChatPage> {
  final ClinicAssistantService _assistant = const ClinicAssistantService();

  final TextEditingController _messageController = TextEditingController();

  final ScrollController _scrollController = ScrollController();

  final List<_ChatMessage> _messages = [];
  ClinicAssistantIntent? _previousIntent;
  String? _previousUserMessage;
  bool _useAi = false;
  bool _responding = false;
  final _ai = const MedoraAiService();

  @override
  void initState() {
    super.initState();
    _addWelcomeMessage();
  }

  void _addWelcomeMessage() {
    final response = _assistant.reply('xin chao');

    _messages.add(
      _ChatMessage(
        text: response.message,
        isUser: false,
        suggestions: response.suggestions,
      ),
    );
  }

  Future<void> _setAiEnabled(bool enabled) async {
    if (!enabled) {
      setState(() => _useAi = false);
      return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bật trả lời bằng Gemini?'),
        content: const Text(
          'Câu hỏi chung bạn gửi sẽ được chuyển tới Gemini để tạo câu trả lời. '
          'Dữ liệu tài khoản chỉ được gửi khi bạn xem và đồng ý riêng. '
          'Không nhập tên, số điện thoại hoặc thông tin sức khỏe riêng tư vào câu hỏi chung. '
          'Thông tin sức khỏe chỉ mang tính tham khảo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Đồng ý'),
          ),
        ],
      ),
    );
    if (mounted && approved == true) setState(() => _useAi = true);
  }

  Future<void> _sendMessage([String? suggestedMessage]) async {
    final text = (suggestedMessage ?? _messageController.text).trim();

    if (text.isEmpty || _responding) return;

    _messageController.clear();
    FocusScope.of(context).unfocus();

    final response = _assistant.reply(
      text,
      previousIntent: _previousIntent,
      previousUserMessage: _previousUserMessage,
    );

    setState(() {
      _messages.add(_ChatMessage(text: text, isUser: true));
      _responding = true;
    });
    _scrollToBottom();
    var answer = response.message;
    final personalTopic = PersonalAssistantService.topic(text, response.intent);
    var canShare = false;
    final serviceQuestion = PublicClinicCatalog.isServiceQuestion(text);
    final publicIntent =
        serviceQuestion ||
        response.intent == ClinicAssistantIntent.booking ||
        response.intent == ClinicAssistantIntent.doctors ||
        response.intent == ClinicAssistantIntent.specialties ||
        response.intent == ClinicAssistantIntent.medicalQuestion ||
        response.intent == ClinicAssistantIntent.unknown;
    final privateIntent =
        response.intent == ClinicAssistantIntent.appointmentStatus ||
        response.intent == ClinicAssistantIntent.account ||
        response.intent == ClinicAssistantIntent.notifications ||
        response.intent == ClinicAssistantIntent.cancellation;
    try {
      if (personalTopic != null) {
        answer = await const PersonalAssistantService().reply(personalTopic);
        canShare = _useAi;
      } else if (ClinicAvailability.isQuestion(text) && !privateIntent) {
        answer = await _ai.availabilityReply(text, DateTime.now());
      } else {
        final catalog =
            (serviceQuestion || (_useAi && publicIntent && !privateIntent))
            ? await _ai.loadPublicCatalog()
            : null;
        if (serviceQuestion && catalog != null && !privateIntent) {
          answer = catalog.serviceReply(text);
        } else if (response.intent == ClinicAssistantIntent.doctors ||
            response.intent == ClinicAssistantIntent.specialties) {
          answer =
              await _ai.directoryReply(
                text,
                doctors: response.intent == ClinicAssistantIntent.doctors,
              ) ??
              answer;
        }
        if (_useAi && publicIntent && !privateIntent) {
          answer =
              '${await _ai.patientReply(text, catalog: catalog)}\n\n'
              'Thông tin sức khỏe chỉ mang tính tham khảo. Hãy trao đổi với nhân viên y tế khi cần tư vấn cá nhân.';
        }
      }
    } catch (_) {
      answer =
          '$answer\n\nHiện chưa kết nối được dịch vụ bổ sung. Bạn có thể dùng hướng dẫn trong ứng dụng.';
    }
    if (!mounted) return;
    setState(() {
      _messages.add(
        _ChatMessage(
          text: answer,
          isUser: false,
          suggestions: response.suggestions,
          canShare: canShare,
        ),
      );

      // Lưu ngữ cảnh cho câu hỏi tiếp theo.
      _previousIntent = response.intent;
      _previousUserMessage = text;
      _responding = false;
    });

    _scrollToBottom();
  }

  Future<void> _sharePersonal(String text) async {
    if (_responding || !_useAi) return;
    final approved = await showDialog<String>(
      context: context,
      builder: (_) => PersonalShareDialog(initialText: text),
    );
    if (!mounted || approved == null) return;
    setState(() => _responding = true);
    try {
      final answer = await _ai.summarizePersonal(approved);
      if (!mounted) return;
      setState(() => _messages.add(_ChatMessage(text: answer, isUser: false)));
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _messages.add(
          const _ChatMessage(
            text: 'Chưa kết nối được Gemini. Bạn vẫn có thể xem thông tin ở trên.',
            isUser: false,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _responding = false);
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _clearConversation() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Xóa cuộc trò chuyện?'),
          content: const Text(
            'Toàn bộ tin nhắn trong phiên trò chuyện hiện tại '
            'sẽ bị xóa.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Xóa'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) return;

    setState(() {
      _messages.clear();

      // Xóa cả ngữ cảnh cũ.
      _previousIntent = null;
      _previousUserMessage = null;

      _addWelcomeMessage();
    });

    _scrollToBottom();
  }

  Widget _buildMessage(_ChatMessage message) {
    final isUser = message.isUser;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: isUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Align(
            alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.82,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              decoration: BoxDecoration(
                color: isUser ? const Color(0xFF087F8C) : Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(17),
                  topRight: const Radius.circular(17),
                  bottomLeft: Radius.circular(isUser ? 17 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 17),
                ),
                border: isUser
                    ? null
                    : Border.all(color: const Color(0xFFE7ECEF)),
              ),
              child: SelectableText(
                message.text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: isUser ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ),

          if (!isUser && message.canShare && _useAi)
            ActionChip(
              label: const Text('Xem bản gửi Gemini'),
              onPressed: _responding
                  ? null
                  : () => _sharePersonal(message.text),
            ),
          if (!isUser && message.suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: message.suggestions.map((suggestion) {
                return ActionChip(
                  label: Text(
                    suggestion,
                    style: const TextStyle(
                      color: Color(0xFF087F8C),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  backgroundColor: const Color(0xFFE4F5F4),
                  side: BorderSide.none,
                  onPressed: () => _sendMessage(suggestion),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: const Color(0xFF087F8C),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.smart_toy_outlined, color: Colors.white),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Trợ lý phòng khám',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Trợ lý hướng dẫn trực tuyến',
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Xóa cuộc trò chuyện',
            onPressed: _responding ? null : _clearConversation,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          SwitchListTile(
            dense: true,
            title: const Text('Trả lời bổ sung bằng Gemini'),
            subtitle: const Text('Chỉ gửi câu hỏi khi bạn đồng ý'),
            value: _useAi,
            onChanged: _responding ? null : _setAiEnabled,
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              itemCount: _messages.length + (_responding ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Đang chuẩn bị câu trả lời…'),
                  );
                }
                return _buildMessage(_messages[index]);
              },
            ),
          ),

          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE7ECEF))),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: 'Nhập câu hỏi của bạn...',
                        filled: true,
                        fillColor: const Color(0xFFF4F7FA),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: const BorderSide(
                            color: Color(0xFF087F8C),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 46,
                    height: 46,
                    child: IconButton.filled(
                      tooltip: 'Gửi tin nhắn',
                      onPressed: _responding ? null : _sendMessage,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF087F8C),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.send_rounded),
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

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }
}

class _ChatMessage {
  final String text;
  final bool isUser;
  final List<String> suggestions;
  final bool canShare;

  const _ChatMessage({
    required this.text,
    required this.isUser,
    this.suggestions = const [],
    this.canShare = false,
  });
}
