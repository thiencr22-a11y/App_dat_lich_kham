import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/material.dart';

import '../services/clinic_assistant_service.dart';
import '../services/assistant_directory.dart';

const Color _assistantPrimary = Color(0xFF087F8C);
const Color _assistantDeep = Color(0xFF123F45);
const Color _assistantSurface = Color(0xFFF3F8F6);
const Color _assistantBorder = Color(0xFFE1ECE8);
const Color _assistantInk = Color(0xFF173B3D);

class AdminAssistantChatPage extends StatefulWidget {
  final VoidCallback? onClose;

  const AdminAssistantChatPage({super.key, this.onClose});

  @override
  State<AdminAssistantChatPage> createState() => _AdminAssistantChatPageState();
}

class _AdminAssistantChatPageState extends State<AdminAssistantChatPage> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_AdminChatMessage> _messages = [
    const _AdminChatMessage(
      text: 'Xin chào! Tôi là trợ lý AI quản trị MEDORA, chạy bằng Gemini. Tôi có thể phân tích số liệu tổng hợp từ Firestore, so sánh các chỉ số và gợi ý việc cần ưu tiên.\n\nBạn có thể chọn câu hỏi gợi ý hoặc nhập câu hỏi bằng tiếng Việt.',
      isUser: false,
    ),
  ];

  _AdminAnalytics? _analytics;
  ChatSession? _chatSession;
  bool _isLoading = true;
  bool _isSending = false;
  bool _isWaitingForFirstChunk = false;
  bool _hasSentAnalyticsContext = false;
  String? _loadError;

  static const List<String> _suggestions = [
    'Tổng quan phòng khám',
    'Lịch hẹn hôm nay',
    'Có bao nhiêu lịch chờ xác nhận?',
    'Thống kê bệnh nhân',
    'Thống kê bác sĩ',
    'Chuyên khoa nào nhiều lịch nhất?',
    'Báo cáo tháng này',
  ];

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadAnalytics() async {
    _hasSentAnalyticsContext = false;
    setState(() {
      _isLoading = true;
      _loadError = null;
      _analytics = null;
      _chatSession = null;
    });

    try {
      final firestore = FirebaseFirestore.instance;
      final results = await Future.wait([
        firestore.collection('appointments').get(),
        firestore.collection('users').get(),
        firestore.collection('doctors').get(),
        firestore.collection('specialties').get(),
      ]);

      final appointments = results[0].docs;
      final users = results[1].docs;
      final doctors = results[2].docs;
      final specialties = results[3].docs;
      final now = DateTime.now();
      final todayKey = _dateKey(now);
      final monthPrefix = '${now.year}-${now.month.toString().padLeft(2, '0')}';

      final statusCounts = <String, int>{
        'Chờ xác nhận': 0,
        'Đã xác nhận': 0,
        'Đã khám': 0,
        'Đã hủy': 0,
        'Từ chối': 0,
      };
      final todayStatusCounts = <String, int>{
        'Chờ xác nhận': 0,
        'Đã xác nhận': 0,
        'Đã khám': 0,
        'Đã hủy': 0,
        'Từ chối': 0,
      };
      var todayCount = 0;
      var monthCreatedCount = 0;
      final specialtyCounts = <String, int>{};

      for (final appointment in appointments) {
        final data = appointment.data();
        final status = data['status']?.toString() ?? '';
        if (statusCounts.containsKey(status)) {
          statusCounts[status] = statusCounts[status]! + 1;
        }

        if (data['dateKey']?.toString() == todayKey) {
          todayCount++;
          if (todayStatusCounts.containsKey(status)) {
            todayStatusCounts[status] = todayStatusCounts[status]! + 1;
          }
        }

        final createdAt = data['createdAt'];
        if (createdAt is Timestamp) {
          final createdDate = createdAt.toDate();
          final createdMonth =
              '${createdDate.year}-${createdDate.month.toString().padLeft(2, '0')}';
          if (createdMonth == monthPrefix) {
            monthCreatedCount++;
          }
        }

        final specialtyName = data['specialty']?.toString().trim();
        if (specialtyName != null && specialtyName.isNotEmpty) {
          specialtyCounts[specialtyName] =
              (specialtyCounts[specialtyName] ?? 0) + 1;
        }
      }

      final patients = users.where((user) {
        return user.data()['role']?.toString() == 'patient';
      }).toList();
      final newPatients = patients.where((patient) {
        final createdAt = patient.data()['createdAt'];
        if (createdAt is! Timestamp) return false;
        final createdDate = createdAt.toDate();
        return createdDate.year == now.year && createdDate.month == now.month;
      }).length;
      final activeDoctors = doctors.where((doctor) {
        return doctor.data()['isActive'] != false;
      }).length;
      final activeSpecialties = specialties.where((specialty) {
        return specialty.data()['isActive'] != false;
      }).length;

      final topSpecialties = specialtyCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      final analytics = _AdminAnalytics(
        totalAppointments: appointments.length,
        pending: statusCounts['Chờ xác nhận'] ?? 0,
        confirmed: statusCounts['Đã xác nhận'] ?? 0,
        completed: statusCounts['Đã khám'] ?? 0,
        cancelled: statusCounts['Đã hủy'] ?? 0,
        rejected: statusCounts['Từ chối'] ?? 0,
        appointmentsToday: todayCount,
        todayPending: todayStatusCounts['Chờ xác nhận'] ?? 0,
        todayConfirmed: todayStatusCounts['Đã xác nhận'] ?? 0,
        todayCompleted: todayStatusCounts['Đã khám'] ?? 0,
        todayCancelled: todayStatusCounts['Đã hủy'] ?? 0,
        appointmentsThisMonth: monthCreatedCount,
        totalPatients: patients.length,
        newPatientsThisMonth: newPatients,
        activeDoctors: activeDoctors,
        activeSpecialties: activeSpecialties,
        topSpecialties: topSpecialties,
        updatedAt: now,
      );

      final model = FirebaseAI.googleAI().generativeModel(
        // Flash-Lite ưu tiên độ trễ thấp cho hỏi đáp quản trị thường ngày.
        model: 'gemini-3.5-flash-lite',
        generationConfig: GenerationConfig(maxOutputTokens: 512),
        systemInstruction: Content.text(
          'Bạn là trợ lý AI quản trị của phòng khám MEDORA. Trả lời bằng tiếng Việt, '
          'rõ ràng, ngắn gọn, chuyên nghiệp và thân thiện. Bạn hỗ trợ Admin hiểu '
          'các chỉ số vận hành, diễn giải xu hướng, so sánh số liệu đã cung cấp và '
          'đề xuất bước kiểm tra tiếp theo. Chỉ sử dụng các số liệu tổng hợp trong '
          'ngữ cảnh hội thoại; tuyệt đối không tự bịa số liệu, doanh thu, nguyên nhân '
          'hủy lịch hoặc thông tin không có trong dữ liệu. Nếu thiếu dữ liệu, hãy nói '
          'rõ chưa có dữ liệu. Không yêu cầu hoặc tiết lộ tên, email, số điện thoại, '
          'mã hồ sơ hay thông tin sức khỏe riêng tư của bệnh nhân. Không đưa ra chẩn '
          'đoán, chỉ định điều trị hoặc quyết định y tế. Bạn chỉ tư vấn; không tự xác '
          'nhận, hủy, sửa lịch hay thực hiện thao tác ghi dữ liệu. Khi đề xuất hành '
          'động quản trị, nhắc Admin tự kiểm tra và xác nhận trong màn hình quản lý.',
        ),
      );
      final chatSession = model.startChat();

      if (!mounted) return;
      setState(() {
        _analytics = analytics;
        _chatSession = chatSession;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error.toString();
      });
    }
  }

  String _dateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  String _buildAnalyticsContext(_AdminAnalytics data) {
    final topSpecialties = data.topSpecialties
        .take(6)
        .map((item) => '${item.key}: ${item.value} lịch')
        .join('; ');
    final completionRate = data.totalAppointments == 0
        ? 0.0
        : data.completed / data.totalAppointments * 100;

    return '''DỮ LIỆU TỔNG HỢP PHÒNG KHÁM MEDORA (đã tải lúc ${data.updatedAt.toIso8601String()})
Tất cả giá trị dưới đây là số lượng tổng hợp; không có dữ liệu định danh bệnh nhân.

Lịch hẹn toàn hệ thống: ${data.totalAppointments}
- Chờ xác nhận: ${data.pending}
- Đã xác nhận: ${data.confirmed}
- Đã khám: ${data.completed}
- Đã hủy: ${data.cancelled}
- Từ chối: ${data.rejected}
- Tỷ lệ đã khám trên tổng lịch hiện có: ${completionRate.toStringAsFixed(1)}%

Lịch theo ngày khám hôm nay:
- Tổng lịch: ${data.appointmentsToday}
- Chờ xác nhận: ${data.todayPending}
- Đã xác nhận: ${data.todayConfirmed}
- Đã khám: ${data.todayCompleted}
- Đã hủy: ${data.todayCancelled}

Trong tháng hiện tại:
- Số lịch được tạo trong tháng (theo createdAt): ${data.appointmentsThisMonth}
- Bệnh nhân mới trong tháng: ${data.newPatientsThisMonth}

Nguồn lực:
- Tổng bệnh nhân (role=patient): ${data.totalPatients}
- Bác sĩ đang hoạt động: ${data.activeDoctors}
- Chuyên khoa đang hoạt động: ${data.activeSpecialties}

Số lịch theo chuyên khoa, xếp giảm dần: ${topSpecialties.isEmpty ? 'Chưa có dữ liệu' : topSpecialties}

Giới hạn dữ liệu: ứng dụng hiện không cung cấp số tiền thanh toán/doanh thu, nguyên nhân hủy, lịch trống theo từng bác sĩ hoặc hồ sơ sức khỏe. Không suy đoán các thông tin này.''';
  }

  String _localAnswer(String question, _AdminAnalytics data) {
    final query = const ClinicAssistantService().normalizeMessage(question);
    if (query.contains('bac si')) {
      return 'Bác sĩ đang hoạt động · ${data.activeDoctors}';
    }
    if (query.contains('benh nhan')) {
      return 'Tổng bệnh nhân · ${data.totalPatients}\n'
          'Bệnh nhân mới trong tháng · ${data.newPatientsThisMonth}';
    }
    if (query.contains('hom nay')) {
      return 'Lịch khám hôm nay · ${data.appointmentsToday}\n'
          'Chờ xác nhận · ${data.todayPending}\n'
          'Đã xác nhận · ${data.todayConfirmed}\n'
          'Đã khám · ${data.todayCompleted}';
    }
    if (query.contains('chuyen khoa') && data.topSpecialties.isNotEmpty) {
      final top = data.topSpecialties.first;
      return 'Chuyên khoa có nhiều lịch nhất · ${top.key} (${top.value} lịch)';
    }
    if (query.contains('thang')) {
      return 'Lịch được tạo trong tháng · ${data.appointmentsThisMonth}\n'
          'Bệnh nhân mới · ${data.newPatientsThisMonth}';
    }
    if (query.contains('cho xac nhan')) {
      return 'Tổng lịch chờ xác nhận · ${data.pending}';
    }
    return 'Tổng lịch · ${data.totalAppointments}\n'
        'Chờ xác nhận · ${data.pending}\n'
        'Đã khám · ${data.completed}\n'
        'Bác sĩ hoạt động · ${data.activeDoctors}\n'
        'Bệnh nhân · ${data.totalPatients}\n\n'
        'Bạn có thể hỏi về lịch hôm nay, bệnh nhân, bác sĩ hoặc báo cáo tháng.';
  }

  Future<String?> _lookupAppointment(String question) async {
    final id = parseAppointmentLookup(question);
    if (id == null) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('appointments')
          .doc(id)
          .get();
      final data = doc.data();
      if (data == null) return 'Không tìm thấy lịch với mã đã nhập.';
      return 'Trạng thái · ${data['status'] ?? 'Chưa có'}\n'
          'Ngày · ${data['dateKey'] ?? data['date'] ?? 'Chưa có'}\n'
          'Giờ · ${data['time'] ?? 'Chưa có'}\n'
          'Chuyên khoa · ${data['specialty'] ?? 'Chưa có'}';
    } catch (_) {
      return 'Chưa tra được lịch. Vui lòng thử lại trong màn hình quản lý lịch.';
    }
  }

  Future<void> _sendMessage([String? suggestedQuestion]) async {
    if (_isLoading || _isSending) return;
    final question = (suggestedQuestion ?? _inputController.text).trim();
    if (question.isEmpty) return;

    final analytics = _analytics;
    final chat = _chatSession;
    _inputController.clear();

    setState(() {
      _messages.add(_AdminChatMessage(text: question, isUser: true));
      _isSending = true;
      _isWaitingForFirstChunk = true;
    });
    _scrollToBottom();

    String answer;
    int? assistantMessageIndex;
    final streamedAnswer = StringBuffer();

    final lookup = await _lookupAppointment(question);
    if (lookup != null) {
      answer = lookup;
    } else if (analytics == null) {
      answer = _loadError == null
          ? 'Dữ liệu quản trị chưa sẵn sàng. Hãy nhấn nút tải lại rồi thử lại.'
          : 'Chưa tải được số liệu Firestore. Kiểm tra quyền Admin và kết nối Firebase, sau đó nhấn nút tải lại.';
    } else if (chat == null) {
      answer = _localAnswer(question, analytics);
    } else {
      try {
        // Chỉ gửi bộ số liệu tổng hợp ở lượt đầu. ChatSession giữ lịch sử,
        // nên các lượt sau không cần gửi lặp lại cùng một khối dữ liệu.
        final analyticsContext = _hasSentAnalyticsContext
            ? ''
            : '${_buildAnalyticsContext(analytics)}\n\n';
        final prompt =
            '''${analyticsContext}CÂU HỎI CỦA ADMIN:
$question

Hãy trả lời bằng tiếng Việt, ngắn gọn và đi thẳng vào câu hỏi. Với câu hỏi phân tích, nêu căn cứ bằng số liệu. Nếu cần dữ liệu chưa được cung cấp, nói rõ giới hạn và chỉ cách Admin kiểm tra trong màn hình quản lý. Không hiển thị hoặc yêu cầu dữ liệu cá nhân.''';

        await for (final chunk in chat.sendMessageStream(
          Content.text(prompt),
        )) {
          final chunkText = chunk.text ?? '';
          if (chunkText.isEmpty) continue;

          streamedAnswer.write(chunkText);
          final currentText = streamedAnswer.toString();
          if (!mounted) return;

          setState(() {
            _isWaitingForFirstChunk = false;
            if (assistantMessageIndex == null) {
              assistantMessageIndex = _messages.length;
              _messages.add(
                _AdminChatMessage(text: currentText, isUser: false),
              );
            } else {
              _messages[assistantMessageIndex!] = _AdminChatMessage(
                text: currentText,
                isUser: false,
              );
            }
          });
          _scrollToBottom(immediate: true);
        }

        _hasSentAnalyticsContext = true;
        answer = streamedAnswer.toString().trim();
        if (answer.isEmpty) {
          answer = 'Gemini chưa trả về nội dung. Bạn thử diễn đạt câu hỏi ngắn và cụ thể hơn nhé.';
        }
      } catch (_) {
        answer = streamedAnswer.toString().trim();
        if (answer.isNotEmpty) {
          answer =
              '$answer\n\n(Kết nối bị gián đoạn khi đang tạo câu trả lời.)';
        } else {
          answer =
              'Gemini tạm thời không khả dụng. Số liệu cục bộ\n'
              '${_localAnswer(question, analytics)}';
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _isWaitingForFirstChunk = false;
      if (assistantMessageIndex == null) {
        _messages.add(_AdminChatMessage(text: answer, isUser: false));
      } else {
        _messages[assistantMessageIndex!] = _AdminChatMessage(
          text: answer,
          isUser: false,
        );
      }
      _isSending = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom({bool immediate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      if (immediate) {
        // Tránh khởi tạo nhiều animation khi từng mảnh văn bản đang tới.
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _assistantSurface,
      child: Column(
        children: [
          _buildHeader(),
          _buildConnectionStatus(),
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
              itemCount:
                  _messages.length +
                  ((_isLoading || (_isSending && _isWaitingForFirstChunk))
                      ? 1
                      : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length &&
                    (_isLoading || (_isSending && _isWaitingForFirstChunk))) {
                  return const _AssistantLoadingBubble();
                }
                return _AssistantMessageBubble(message: _messages[index]);
              },
            ),
          ),
          _buildSuggestions(),
          _buildInput(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_assistantDeep, _assistantPrimary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.17)),
            ),
            child: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 23,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TRỢ LÝ QUẢN TRỊ MEDORA',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Phân tích và tổng hợp dữ liệu phòng khám',
                  style: TextStyle(color: Color(0xFFD7ECE7), fontSize: 10),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Tải lại dữ liệu',
            onPressed: _isLoading || _isSending ? null : _loadAnalytics,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
          if (widget.onClose != null)
            IconButton(
              tooltip: 'Đóng trợ lý',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
        ],
      ),
    );
  }

  Widget _buildConnectionStatus() {
    final hasData = _analytics != null && _loadError == null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      color: Colors.white,
      child: Row(
        children: [
          Icon(
            hasData ? Icons.circle : Icons.info_outline_rounded,
            size: 9,
            color: hasData ? const Color(0xFF299568) : const Color(0xFFD18B32),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _isLoading
                  ? 'Đang đồng bộ dữ liệu từ Firestore...'
                  : _loadError != null
                  ? 'Chưa đọc được dữ liệu Firestore'
                  : 'Gemini • Dữ liệu tổng hợp • Chế độ chỉ đọc',
              style: const TextStyle(
                color: Color(0xFF607772),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (_analytics != null)
            Text(
              '${_analytics!.updatedAt.hour.toString().padLeft(2, '0')}:${_analytics!.updatedAt.minute.toString().padLeft(2, '0')}',
              style: const TextStyle(color: Color(0xFF8A9B96), fontSize: 10),
            ),
        ],
      ),
    );
  }

  Widget _buildSuggestions() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CÂU HỎI GỢI Ý',
            style: TextStyle(
              color: Color(0xFF82938E),
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 7),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _suggestions
                  .map(
                    (suggestion) => Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ActionChip(
                        label: Text(suggestion),
                        onPressed: _isLoading || _isSending
                            ? null
                            : () => _sendMessage(suggestion),
                        labelStyle: const TextStyle(
                          color: _assistantDeep,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                        backgroundColor: const Color(0xFFF0F7F4),
                        side: const BorderSide(color: _assistantBorder),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInput() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        14,
        10,
        14,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _assistantBorder)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _inputController,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              decoration: InputDecoration(
                hintText: 'Hỏi về hoạt động phòng khám...',
                hintStyle: const TextStyle(fontSize: 12),
                filled: true,
                fillColor: _assistantSurface,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          SizedBox(
            height: 46,
            width: 46,
            child: FilledButton(
              onPressed: _isLoading || _isSending ? null : _sendMessage,
              style: FilledButton.styleFrom(
                backgroundColor: _assistantPrimary,
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              child: const Icon(Icons.send_rounded, size: 19),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminAnalytics {
  final int totalAppointments;
  final int pending;
  final int confirmed;
  final int completed;
  final int cancelled;
  final int rejected;
  final int appointmentsToday;
  final int todayPending;
  final int todayConfirmed;
  final int todayCompleted;
  final int todayCancelled;
  final int appointmentsThisMonth;
  final int totalPatients;
  final int newPatientsThisMonth;
  final int activeDoctors;
  final int activeSpecialties;
  final List<MapEntry<String, int>> topSpecialties;
  final DateTime updatedAt;

  const _AdminAnalytics({
    required this.totalAppointments,
    required this.pending,
    required this.confirmed,
    required this.completed,
    required this.cancelled,
    required this.rejected,
    required this.appointmentsToday,
    required this.todayPending,
    required this.todayConfirmed,
    required this.todayCompleted,
    required this.todayCancelled,
    required this.appointmentsThisMonth,
    required this.totalPatients,
    required this.newPatientsThisMonth,
    required this.activeDoctors,
    required this.activeSpecialties,
    required this.topSpecialties,
    required this.updatedAt,
  });
}

class _AdminChatMessage {
  final String text;
  final bool isUser;

  const _AdminChatMessage({required this.text, required this.isUser});
}

class _AssistantMessageBubble extends StatelessWidget {
  final _AdminChatMessage message;

  const _AssistantMessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          decoration: BoxDecoration(
            color: isUser ? _assistantPrimary : Colors.white,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(17),
              topRight: const Radius.circular(17),
              bottomLeft: Radius.circular(isUser ? 17 : 5),
              bottomRight: Radius.circular(isUser ? 5 : 17),
            ),
            border: isUser ? null : Border.all(color: _assistantBorder),
            boxShadow: const [
              BoxShadow(
                color: Color(0x070B4F4D),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: SelectableText(
            message.text,
            style: TextStyle(
              color: isUser ? Colors.white : _assistantInk,
              fontSize: 12,
              height: 1.55,
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantLoadingBubble extends StatelessWidget {
  const _AssistantLoadingBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _assistantBorder),
        ),
        child: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: _assistantPrimary,
          ),
        ),
      ),
    );
  }
}
