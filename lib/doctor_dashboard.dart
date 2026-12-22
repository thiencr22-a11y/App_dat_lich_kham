import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'widgets/clinical_draft_assistant.dart';
import 'services/clinic_assistant_service.dart';

const Color _doctorPrimary = Color(0xFF087F8C);
const Color _doctorInk = Color(0xFF173B3D);
const Color _doctorBackground = Color(0xFFF3F8F6);

String _doctorDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class DoctorDashboard extends StatelessWidget {
  final User user;
  final String doctorId;

  const DoctorDashboard({
    super.key,
    required this.user,
    required this.doctorId,
  });

  Future<void> _signOut() => FirebaseAuth.instance.signOut();

  @override
  Widget build(BuildContext context) {
    final firestore = FirebaseFirestore.instance;
    return Scaffold(
      backgroundColor: _doctorBackground,
      appBar: AppBar(
        title: const Text('MEDORA · KHU VỰC BÁC SĨ'),
        actions: [
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: firestore.collection('doctors').doc(doctorId).snapshots(),
        builder: (context, doctorSnapshot) {
          if (doctorSnapshot.connectionState == ConnectionState.waiting &&
              !doctorSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (doctorSnapshot.hasError) {
            return _DoctorMessage(
              message: 'Không tải được hồ sơ bác sĩ: ${doctorSnapshot.error}',
            );
          }
          if (!doctorSnapshot.hasData || !doctorSnapshot.data!.exists) {
            return const _DoctorMessage(
              message: 'Hồ sơ bác sĩ không còn tồn tại. Hãy liên hệ Admin.',
            );
          }

          final profile = doctorSnapshot.data!.data() ?? {};
          final doctorName = profile['name']?.toString() ?? 'Bác sĩ';
          final specialty =
              profile['specialty']?.toString() ?? 'Chưa cập nhật chuyên khoa';

          return LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 720;
              final horizontal = compact ? 16.0 : 28.0;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(horizontal, 22, horizontal, 36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _DoctorWelcomeCard(
                          name: doctorName,
                          specialty: specialty,
                          email: user.email ?? '',
                        ),
                        const SizedBox(height: 20),
                        _DoctorDataSection(
                          doctorId: doctorId,
                          doctorName: doctorName,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _DoctorWelcomeCard extends StatelessWidget {
  final String name;
  final String specialty;
  final String email;

  const _DoctorWelcomeCard({
    required this.name,
    required this.specialty,
    required this.email,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF123B40), Color(0xFF087F8C), Color(0xFF239B91)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.medical_services_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BẢNG ĐIỀU KHIỂN BÁC SĨ',
                  style: TextStyle(
                    color: Color(0xFFC9E9E2),
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Xin chào, $name',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$specialty  •  $email',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE0F1ED),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoctorDataSection extends StatelessWidget {
  final String doctorId;
  final String doctorName;

  const _DoctorDataSection({required this.doctorId, required this.doctorName});

  Future<void> _openVisitRecord(
    BuildContext context,
    String appointmentId,
    Map<String, dynamic> appointmentData,
  ) async {
    final status = appointmentData['status']?.toString() ?? '';
    if (status != 'Đang khám' && status != 'Đã khám') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Chỉ có thể nhập kết quả khi lượt khám đang diễn ra hoặc đã hoàn tất.',
          ),
        ),
      );
      return;
    }

    try {
      final recordRef = FirebaseFirestore.instance
          .collection('visit_records')
          .doc(appointmentId);
      final recordSnapshot = await recordRef.get();
      if (!context.mounted) return;

      final saved = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _VisitRecordDialog(
          appointmentId: appointmentId,
          doctorId: doctorId,
          doctorName: doctorName,
          appointmentData: appointmentData,
          existingData: recordSnapshot.data() ?? <String, dynamic>{},
          recordExists: recordSnapshot.exists,
        ),
      );

      if (saved == true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu kết quả khám vào hồ sơ bệnh nhân.'),
          ),
        );
      }
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể mở hồ sơ kết quả khám: ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  Future<void> _updateAppointmentStatus(
    BuildContext context,
    String appointmentId,
    String newStatus,
  ) async {
    final firestore = FirebaseFirestore.instance;
    final appointmentRef = firestore
        .collection('appointments')
        .doc(appointmentId);
    final notificationRef = firestore.collection('notifications').doc();

    try {
      await firestore.runTransaction((transaction) async {
        final appointmentSnapshot = await transaction.get(appointmentRef);
        if (!appointmentSnapshot.exists) {
          throw StateError('Lịch hẹn không còn tồn tại.');
        }

        final data = appointmentSnapshot.data() ?? <String, dynamic>{};
        if (data['doctorId']?.toString() != doctorId) {
          throw StateError(
            'Lịch hẹn này không thuộc danh sách được giao cho bác sĩ.',
          );
        }

        final currentStatus = data['status']?.toString() ?? '';
        if (!_canDoctorChangeStatus(currentStatus, newStatus)) {
          throw StateError(
            'Không thể chuyển trạng thái từ "$currentStatus" sang "$newStatus".',
          );
        }

        final patientId =
            (data['bookingType'] == 'enterprise'
                    ? data['bookedBy']
                    : data['patientId'])
                ?.toString() ??
            '';
        if (patientId.isEmpty) {
          throw StateError(
            'Lịch hẹn thiếu patientId nên không thể gửi thông báo.',
          );
        }

        transaction.update(appointmentRef, {
          'status': newStatus,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        if (data['bookingType'] == 'enterprise' &&
            data['enterpriseBookingId'] is String &&
            data['enterpriseEmployeeId'] is String) {
          transaction.update(
            firestore
                .collection('enterprise_bookings')
                .doc(data['enterpriseBookingId'] as String)
                .collection('employees')
                .doc(data['enterpriseEmployeeId'] as String),
            {'appointmentStatus': newStatus},
          );
        }

        transaction.set(notificationRef, {
          'userId': patientId,
          'appointmentId': appointmentId,
          'type': 'appointment_status',
          'appointmentStatus': newStatus,
          'title': _doctorNotificationTitle(newStatus),
          'message': _doctorNotificationMessage(data, newStatus),
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã cập nhật trạng thái: $newStatus')),
      );
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể cập nhật lịch khám: ${error.message ?? error.code}',
          ),
        ),
      );
    } on StateError catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message.toString())));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Có lỗi khi cập nhật lịch khám: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final firestore = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: firestore
          .collection('appointments')
          .where('doctorId', isEqualTo: doctorId)
          .snapshots(),
      builder: (context, appointmentSnapshot) {
        if (appointmentSnapshot.hasError) {
          return _DoctorMessage(
            message:
                'Không tải được lịch khám được phân công: ${appointmentSnapshot.error}',
          );
        }
        if (appointmentSnapshot.connectionState == ConnectionState.waiting &&
            !appointmentSnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final appointments = [...?appointmentSnapshot.data?.docs];
        appointments.sort((a, b) {
          final aDate =
              '${a.data()['dateKey'] ?? ''} ${a.data()['time'] ?? ''}';
          final bDate =
              '${b.data()['dateKey'] ?? ''} ${b.data()['time'] ?? ''}';
          return aDate.compareTo(bDate);
        });

        final todayKey = _doctorDateKey(DateTime.now());
        final todayAppointments = appointments
            .where((doc) => doc.data()['dateKey'] == todayKey)
            .toList();
        final pending = todayAppointments.where((doc) {
          final status = doc.data()['status']?.toString() ?? '';
          return status == 'Chờ xác nhận' ||
              status == 'Đã xác nhận' ||
              status == 'Đã đến' ||
              status == 'Đang khám';
        }).length;
        final completed = todayAppointments
            .where((doc) => doc.data()['status'] == 'Đã khám')
            .length;
        final noShow = todayAppointments
            .where((doc) => doc.data()['status'] == 'Vắng mặt')
            .length;
        final activeAppointments = appointments.where((doc) {
          final status = doc.data()['status']?.toString() ?? '';
          return status != 'Đã hủy' && status != 'Từ chối';
        }).toList();
        final sessionCounts = <String, int>{};
        for (final doc in activeAppointments) {
          final data = doc.data();
          final sessionKey = '${data['dateKey'] ?? ''}_${data['time'] ?? ''}';
          sessionCounts.update(
            sessionKey,
            (currentCount) => currentCount + 1,
            ifAbsent: () => 1,
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'TỔNG QUAN HÔM NAY',
              style: TextStyle(
                color: _doctorPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 900
                    ? (constraints.maxWidth - 36) / 4
                    : (constraints.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _DoctorStatCard(
                        title: 'Lịch hôm nay',
                        value: '${todayAppointments.length}',
                        icon: Icons.calendar_month_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _DoctorStatCard(
                        title: 'Chờ xử lý',
                        value: '$pending',
                        icon: Icons.pending_actions_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _DoctorStatCard(
                        title: 'Đã khám',
                        value: '$completed',
                        icon: Icons.task_alt_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _DoctorStatCard(
                        title: 'Vắng mặt',
                        value: '$noShow',
                        icon: Icons.person_off_outlined,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            _DoctorScheduleList(doctorId: doctorId),
            const SizedBox(height: 24),
            _DoctorAppointmentBrowser(
              appointments: appointments,
              sessionCounts: sessionCounts,
              onStatusChanged: (id, status) =>
                  _updateAppointmentStatus(context, id, status),
              onOpenRecord: (id, data) => _openVisitRecord(context, id, data),
            ),
          ],
        );
      },
    );
  }
}

class _DoctorAppointmentBrowser extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments;
  final Map<String, int> sessionCounts;
  final Future<void> Function(String id, String status) onStatusChanged;
  final void Function(String id, Map<String, dynamic> data) onOpenRecord;

  const _DoctorAppointmentBrowser({
    required this.appointments,
    required this.sessionCounts,
    required this.onStatusChanged,
    required this.onOpenRecord,
  });

  @override
  State<_DoctorAppointmentBrowser> createState() =>
      _DoctorAppointmentBrowserState();
}

class _DoctorAppointmentBrowserState extends State<_DoctorAppointmentBrowser> {
  String _range = 'Hôm nay';
  String _search = '';

  @override
  Widget build(BuildContext context) {
    const normalizer = ClinicAssistantService();
    final today = _doctorDateKey(DateTime.now());
    final search = normalizer.normalizeMessage(_search);
    final filtered = widget.appointments.where((doc) {
      final data = doc.data();
      final date = data['dateKey']?.toString() ?? '';
      final matchesRange =
          _range == 'Tất cả' ||
          (_range == 'Hôm nay' ? date == today : date.compareTo(today) > 0);
      final text = normalizer.normalizeMessage(
        '${data['patientName'] ?? ''} ${data['time'] ?? ''} ${data['status'] ?? ''}',
      );
      return matchesRange && (search.isEmpty || text.contains(search));
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Lịch hẹn bệnh nhân',
          style: TextStyle(
            color: _doctorInk,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final range in ['Hôm nay', 'Sắp tới', 'Tất cả'])
              ChoiceChip(
                label: Text(range),
                selected: _range == range,
                onSelected: (_) => setState(() => _range = range),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: (value) => setState(() => _search = value),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Tìm tên bệnh nhân, giờ hoặc trạng thái',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${filtered.length} lịch phù hợp',
          style: const TextStyle(color: Colors.black54),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          const _DoctorMessage(
            message:
                'Không có lịch phù hợp. Hãy đổi khoảng thời gian hoặc từ khóa.',
          ),
        for (final doc in filtered)
          _DoctorAppointmentCard(
            data: doc.data(),
            sessionPatientCount:
                widget
                    .sessionCounts['${doc.data()['dateKey'] ?? ''}_${doc.data()['time'] ?? ''}'] ??
                0,
            onStatusChanged: (status) => widget.onStatusChanged(doc.id, status),
            onOpenVisitRecord: () => widget.onOpenRecord(doc.id, doc.data()),
          ),
      ],
    );
  }
}

class _VisitRecordDialog extends StatefulWidget {
  final String appointmentId;
  final String doctorId;
  final String doctorName;
  final Map<String, dynamic> appointmentData;
  final Map<String, dynamic> existingData;
  final bool recordExists;

  const _VisitRecordDialog({
    required this.appointmentId,
    required this.doctorId,
    required this.doctorName,
    required this.appointmentData,
    required this.existingData,
    required this.recordExists,
  });

  @override
  State<_VisitRecordDialog> createState() => _VisitRecordDialogState();
}

class _VisitRecordDialogState extends State<_VisitRecordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _chiefComplaintController;
  late final TextEditingController _symptomsController;
  late final TextEditingController _diagnosisController;
  late final TextEditingController _conclusionController;
  late final TextEditingController _treatmentPlanController;
  late final TextEditingController _prescriptionController;
  late final TextEditingController _followUpDateController;
  bool _saving = false;

  String _existingText(String field) =>
      widget.existingData[field]?.toString() ?? '';

  @override
  void initState() {
    super.initState();
    _chiefComplaintController = TextEditingController(
      text: _existingText('chiefComplaint'),
    );
    _symptomsController = TextEditingController(
      text: _existingText('symptoms'),
    );
    _diagnosisController = TextEditingController(
      text: _existingText('diagnosis'),
    );
    _conclusionController = TextEditingController(
      text: _existingText('conclusion'),
    );
    _treatmentPlanController = TextEditingController(
      text: _existingText('treatmentPlan'),
    );
    _prescriptionController = TextEditingController(
      text: _existingText('prescription'),
    );
    _followUpDateController = TextEditingController(
      text: _existingText('followUpDate'),
    );
  }

  @override
  void dispose() {
    _chiefComplaintController.dispose();
    _symptomsController.dispose();
    _diagnosisController.dispose();
    _conclusionController.dispose();
    _treatmentPlanController.dispose();
    _prescriptionController.dispose();
    _followUpDateController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final appointment = widget.appointmentData;
    final record = <String, dynamic>{
      'appointmentId': widget.appointmentId,
      'patientId': appointment['patientId']?.toString() ?? '',
      'patientName': appointment['patientName']?.toString() ?? '',
      'patientProfileId': appointment['patientProfileId']?.toString() ?? 'self',
      'patientRelationship':
          appointment['patientRelationship']?.toString() ?? 'Bản thân',
      if (appointment['bookingType'] == 'enterprise') ...{
        'bookingType': 'enterprise',
        'enterpriseBookingId': appointment['enterpriseBookingId'],
        'enterpriseEmployeeId': appointment['enterpriseEmployeeId'],
      },
      'doctorId': widget.doctorId,
      'doctorName': widget.doctorName,
      'specialty': appointment['specialty']?.toString() ?? '',
      'specialtyId': appointment['specialtyId']?.toString() ?? '',
      'date': appointment['date']?.toString() ?? '',
      'dateKey': appointment['dateKey']?.toString() ?? '',
      'time': appointment['time']?.toString() ?? '',
      'chiefComplaint': _chiefComplaintController.text.trim(),
      'symptoms': _symptomsController.text.trim(),
      'diagnosis': _diagnosisController.text.trim(),
      'conclusion': _conclusionController.text.trim(),
      'treatmentPlan': _treatmentPlanController.text.trim(),
      'prescription': _prescriptionController.text.trim(),
      'followUpDate': _followUpDateController.text.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (record['patientId'] == '') {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lịch hẹn thiếu patientId, không thể lưu hồ sơ.'),
        ),
      );
      return;
    }

    if (!widget.recordExists) {
      record['createdAt'] = FieldValue.serverTimestamp();
    }

    try {
      await FirebaseFirestore.instance
          .collection('visit_records')
          .doc(widget.appointmentId)
          .set(record, SetOptions(merge: true));

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể lưu kết quả khám: ${error.message ?? error.code}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Có lỗi khi lưu kết quả khám: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openDraftAssistant() async {
    final fields = <String, TextEditingController>{
      'Lý do khám': _chiefComplaintController,
      'Ghi nhận': _symptomsController,
      'Chẩn đoán đã ghi': _diagnosisController,
      'Kết luận đã ghi': _conclusionController,
      'Hướng điều trị đã ghi': _treatmentPlanController,
      'Đơn thuốc đã ghi': _prescriptionController,
      'Ngày tái khám': _followUpDateController,
    };
    final notes = fields.entries
        .where((entry) => entry.value.text.trim().isNotEmpty)
        .map((entry) => '${entry.key} · ${entry.value.text.trim()}')
        .join('\n');
    final draft = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ClinicalDraftAssistant(initialNotes: notes),
    );
    if (!mounted || draft == null) return;
    final previous = _conclusionController.text.trim();
    _conclusionController.text = previous.isEmpty
        ? draft
        : '$previous\n\n$draft';
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
    alignLabelWithHint: true,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    int maxLines = 2,
    bool required = false,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        minLines: maxLines == 1 ? 1 : 2,
        maxLines: maxLines,
        textCapitalization: TextCapitalization.sentences,
        decoration: _decoration(label, icon).copyWith(hintText: hint),
        validator: required
            ? (value) => value == null || value.trim().isEmpty
                  ? 'Vui lòng nhập ${label.toLowerCase()}.'
                  : null
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appointment = widget.appointmentData;
    final patientName = appointment['patientName']?.toString() ?? 'Bệnh nhân';
    final date =
        appointment['date']?.toString() ??
        appointment['dateKey']?.toString() ??
        '';
    final time = appointment['time']?.toString() ?? '';

    return AlertDialog(
      title: Text(
        widget.recordExists ? 'Cập nhật kết quả khám' : 'Nhập kết quả khám',
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEAF5F1),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Text(
                    '$patientName  •  $date  •  $time',
                    style: const TextStyle(
                      color: _doctorInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _saving ? null : _openDraftAssistant,
                  icon: const Icon(Icons.auto_awesome_outlined),
                  label: const Text('Soạn nháp từ ghi chú với AI'),
                ),
                const SizedBox(height: 12),
                _field(
                  _chiefComplaintController,
                  'Lý do khám',
                  Icons.chat_bubble_outline_rounded,
                ),
                _field(
                  _symptomsController,
                  'Triệu chứng và ghi nhận',
                  Icons.notes_rounded,
                ),
                _field(
                  _diagnosisController,
                  'Chẩn đoán',
                  Icons.health_and_safety_outlined,
                  required: true,
                  hint: 'Nhập chẩn đoán của bác sĩ',
                ),
                _field(
                  _conclusionController,
                  'Kết luận',
                  Icons.fact_check_outlined,
                  required: true,
                ),
                _field(
                  _treatmentPlanController,
                  'Hướng điều trị / chỉ định',
                  Icons.medical_services_outlined,
                ),
                _field(
                  _prescriptionController,
                  'Đơn thuốc / thuốc được kê',
                  Icons.medication_outlined,
                ),
                _field(
                  _followUpDateController,
                  'Ngày tái khám (nếu có)',
                  Icons.event_repeat_outlined,
                  maxLines: 1,
                  hint: 'Ví dụ: 20/12/2026',
                ),
                const Text(
                  'Chỉ nhập thông tin đã được bác sĩ xác nhận trong quá trình khám.',
                  style: TextStyle(color: Colors.black54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(_saving ? 'Đang lưu...' : 'Lưu kết quả'),
        ),
      ],
    );
  }
}

class _DoctorScheduleList extends StatelessWidget {
  final String doctorId;

  const _DoctorScheduleList({required this.doctorId});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('doctor_schedules')
          .where('doctorId', isEqualTo: doctorId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _DoctorMessage(
            message: 'Không tải được ca trực: ${snapshot.error}',
          );
        }
        final schedules = [...?snapshot.data?.docs]
          ..sort(
            (a, b) => (a.data()['dateKey']?.toString() ?? '').compareTo(
              b.data()['dateKey']?.toString() ?? '',
            ),
          );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CA TRỰC CỦA TÔI',
              style: TextStyle(
                color: _doctorPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData)
              const LinearProgressIndicator()
            else if (schedules.isEmpty)
              const _DoctorMessage(
                message: 'Chưa có ca trực nào được Admin xếp lịch.',
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: schedules.take(8).map((doc) {
                  final data = doc.data();
                  final date =
                      data['date']?.toString() ??
                      data['dateKey']?.toString() ??
                      '';
                  final start = data['startTime']?.toString() ?? '';
                  final end = data['endTime']?.toString() ?? '';
                  final capacity =
                      (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
                  final active = data['isActive'] == true;
                  return Container(
                    width: 250,
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(17),
                      border: Border.all(color: const Color(0xFFE1ECE8)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          color: _doctorPrimary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                date,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: _doctorInk,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '$start – $end',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                'Tối đa $capacity bệnh nhân mỗi khung giờ',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                active ? 'Đang áp dụng' : 'Đã khóa',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: active ? Colors.green : Colors.orange,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
          ],
        );
      },
    );
  }
}

class _DoctorStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const _DoctorStatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE1ECE8)),
    ),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFFE4F3EF),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, color: _doctorPrimary),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  color: _doctorInk,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                title,
                style: const TextStyle(color: Colors.black54, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _DoctorAppointmentCard extends StatefulWidget {
  final Map<String, dynamic> data;
  final int sessionPatientCount;
  final Future<void> Function(String status) onStatusChanged;
  final VoidCallback onOpenVisitRecord;

  const _DoctorAppointmentCard({
    required this.data,
    required this.sessionPatientCount,
    required this.onStatusChanged,
    required this.onOpenVisitRecord,
  });

  @override
  State<_DoctorAppointmentCard> createState() => _DoctorAppointmentCardState();
}

class _DoctorAppointmentCardState extends State<_DoctorAppointmentCard> {
  bool _saving = false;

  Future<void> _changeStatus(String status) async {
    if (_saving) return;

    if (status == 'Vắng mặt') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Xác nhận bệnh nhân vắng mặt'),
          content: const Text(
            'Chỉ chọn trạng thái này khi bệnh nhân không đến sau giờ hẹn '
            'và đã hết thời gian chờ của phòng khám. Lượt đặt sẽ không được '
            'giải phóng khỏi ca khám đã diễn ra.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB65B55),
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Xác nhận vắng mặt'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      await widget.onStatusChanged(status);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<(String, String, IconData)> _availableActions(String status) {
    switch (status) {
      case 'Chờ xác nhận':
        return [
          ('Đã xác nhận', 'Xác nhận lịch', Icons.event_available_outlined),
          ('Đã đến', 'Ghi nhận đã đến', Icons.how_to_reg_rounded),
          ('Vắng mặt', 'Vắng mặt', Icons.person_off_outlined),
        ];
      case 'Đã xác nhận':
        return [
          ('Đã đến', 'Ghi nhận đã đến', Icons.how_to_reg_rounded),
          ('Vắng mặt', 'Vắng mặt', Icons.person_off_outlined),
        ];
      case 'Đã đến':
        return [
          ('Đang khám', 'Bắt đầu khám', Icons.play_circle_outline_rounded),
        ];
      case 'Đang khám':
        return [('Đã khám', 'Hoàn tất khám', Icons.task_alt_rounded)];
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final status = data['status']?.toString() ?? 'Chưa rõ';
    final patient = data['patientName']?.toString() ?? 'Bệnh nhân';
    final phone = data['phone']?.toString() ?? '';
    final date = data['date']?.toString() ?? data['dateKey']?.toString() ?? '';
    final time = data['time']?.toString() ?? '';
    final specialty = data['specialty']?.toString() ?? '';
    final queueNumber = (data['queueNumber'] as num?)?.toInt() ?? 0;
    final capacity = (data['slotCapacity'] as num?)?.toInt() ?? 5;
    final packageName = data['examPackageName']?.toString() ?? '';
    final packagePrice = (data['examPackagePrice'] as num?)?.toInt() ?? 0;
    final promotionCode = data['promotionCode']?.toString() ?? '';
    final promotionDiscount =
        (data['promotionDiscountAmount'] as num?)?.toInt() ?? 0;
    final promotionFinalAmount =
        (data['promotionFinalAmount'] as num?)?.toInt() ?? packagePrice;
    final packageDuration =
        (data['examPackageDurationMinutes'] as num?)?.toInt() ?? 0;
    final packageIncludes = data['examPackageIncludes'] is List
        ? (data['examPackageIncludes'] as List)
              .map((item) => item.toString())
              .toList()
        : <String>[];
    final hasPackage =
        packageName.isNotEmpty && packageName != 'Không chọn gói khám';
    final actions = _availableActions(status);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFE1ECE8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFE4F3EF),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.person_outline_rounded,
                  color: _doctorPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patient,
                      style: const TextStyle(
                        color: _doctorInk,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                    if (data['bookingType'] == 'enterprise')
                      Text(
                        'Doanh nghiệp · ${data['enterpriseCompanyName'] ?? ''}',
                        style: const TextStyle(
                          color: _doctorPrimary,
                          fontSize: 11,
                        ),
                      ),
                    if ((data['patientRelationship']?.toString() ??
                            'Bản thân') !=
                        'Bản thân')
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Đặt thay · ${data['patientRelationship']}',
                          style: const TextStyle(
                            color: Color(0xFF68847D),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '$date  •  $time  •  $specialty',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 11,
                      ),
                    ),
                    if (queueNumber > 0) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Số thứ tự: $queueNumber',
                        style: const TextStyle(
                          color: _doctorPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _statusColor(status),
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Khung giờ này: ${widget.sessionPatientCount}/$capacity bệnh nhân',
            style: const TextStyle(color: Colors.black54, fontSize: 10),
          ),
          if (phone.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              phone,
              style: const TextStyle(color: Colors.black54, fontSize: 11),
            ),
          ],
          if (hasPackage) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF5F1),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFD6E9E2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GÓI KHÁM ĐÃ ĐĂNG KÝ',
                    style: TextStyle(
                      color: _doctorPrimary,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    packageName,
                    style: const TextStyle(
                      color: _doctorInk,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (packagePrice > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Giá gốc tại thời điểm đặt: ${_formatDoctorVnd(packagePrice)}',
                      style: const TextStyle(
                        color: _doctorPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (promotionCode.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Mã ưu đãi: $promotionCode · Giảm ${_formatDoctorVnd(promotionDiscount)}',
                      style: const TextStyle(
                        color: Color(0xFF25865F),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Giá sau ưu đãi: ${_formatDoctorVnd(promotionFinalAmount)}',
                      style: const TextStyle(
                        color: _doctorInk,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (packageDuration > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Thời lượng dự kiến: $packageDuration phút',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 10,
                      ),
                    ),
                  ],
                  if (packageIncludes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ...packageIncludes
                        .take(5)
                        .map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: _doctorPrimary,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    item,
                                    style: const TextStyle(
                                      color: _doctorInk,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ],
          if (!['Vắng mặt', 'Đã hủy', 'Từ chối'].contains(status)) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed:
                    _saving || !(status == 'Đang khám' || status == 'Đã khám')
                    ? null
                    : widget.onOpenVisitRecord,
                icon: const Icon(Icons.assignment_rounded, size: 17),
                label: Text(
                  status == 'Đã khám'
                      ? 'Xem / cập nhật kết quả khám'
                      : status == 'Đang khám'
                      ? 'Nhập kết quả khám'
                      : 'Nhập kết quả (khả dụng khi đang khám)',
                ),
                style: FilledButton.styleFrom(
                  foregroundColor: _doctorPrimary,
                  backgroundColor: const Color(0xFFE4F3EF),
                  disabledForegroundColor: const Color(0xFF82938E),
                  disabledBackgroundColor: const Color(0xFFF0F4F2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 13),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: actions.map((action) {
                final isNoShow = action.$1 == 'Vắng mặt';
                return OutlinedButton.icon(
                  onPressed: _saving ? null : () => _changeStatus(action.$1),
                  icon: _saving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(action.$3, size: 16),
                  label: Text(_saving ? 'Đang lưu...' : action.$2),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isNoShow
                        ? const Color(0xFFB65B55)
                        : _doctorPrimary,
                    side: BorderSide(
                      color: isNoShow
                          ? const Color(0xFFE9C9C5)
                          : const Color(0xFFB9D7D1),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                );
              }).toList(),
            ),
          ] else ...[
            const SizedBox(height: 10),
            const Text(
              'Lượt khám đã kết thúc hoặc đã được hủy.',
              style: TextStyle(color: Colors.black45, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  String _formatDoctorVnd(num value) {
    final digits = value.round().toString();
    final buffer = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[index]);
    }
    return '${buffer.toString()} đ';
  }

  Color _statusColor(String status) {
    if (status == 'Đã khám') return const Color(0xFF26845F);
    if (status == 'Đã hủy' || status == 'Từ chối' || status == 'Vắng mặt') {
      return const Color(0xFFB65B55);
    }
    if (status == 'Đang khám') return const Color(0xFF8A58A8);
    if (status == 'Đã đến') return const Color(0xFF258477);
    if (status == 'Đã xác nhận') return const Color(0xFF2877A5);
    return const Color(0xFFB97831);
  }
}

bool _canDoctorChangeStatus(String oldStatus, String newStatus) {
  return (oldStatus == 'Chờ xác nhận' &&
          ['Đã xác nhận', 'Đã đến', 'Vắng mặt'].contains(newStatus)) ||
      (oldStatus == 'Đã xác nhận' &&
          ['Đã đến', 'Vắng mặt'].contains(newStatus)) ||
      (oldStatus == 'Đã đến' && newStatus == 'Đang khám') ||
      (oldStatus == 'Đang khám' && newStatus == 'Đã khám');
}

String _doctorNotificationTitle(String status) {
  switch (status) {
    case 'Đã xác nhận':
      return 'Lịch khám đã được bác sĩ xác nhận';
    case 'Đã đến':
      return 'Đã ghi nhận bạn đến phòng khám';
    case 'Đang khám':
      return 'Bác sĩ đang tiến hành khám';
    case 'Đã khám':
      return 'Lượt khám đã hoàn tất';
    case 'Vắng mặt':
      return 'Lượt hẹn được ghi nhận vắng mặt';
    default:
      return 'Cập nhật lịch khám';
  }
}

String _doctorNotificationMessage(
  Map<String, dynamic> appointment,
  String status,
) {
  final date = appointment['date']?.toString() ?? '';
  final time = appointment['time']?.toString() ?? '';
  switch (status) {
    case 'Đã xác nhận':
      return 'Bác sĩ đã xác nhận lịch khám của bạn vào $date lúc $time.';
    case 'Đã đến':
      return 'Phòng khám đã ghi nhận bạn đến cho lịch hẹn $date lúc $time.';
    case 'Đang khám':
      return 'Bác sĩ đã bắt đầu lượt khám của bạn.';
    case 'Đã khám':
      return 'Lượt khám của bạn đã được hoàn tất. Kết quả khám sẽ được cập nhật trong hồ sơ.';
    case 'Vắng mặt':
      return 'Lượt hẹn $date lúc $time đã được ghi nhận là vắng mặt. Vui lòng liên hệ phòng khám nếu cần hỗ trợ.';
    default:
      return 'Trạng thái lịch khám của bạn đã được cập nhật.';
  }
}

class _DoctorMessage extends StatelessWidget {
  final String message;

  const _DoctorMessage({required this.message});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFE1ECE8)),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Colors.black54, fontSize: 12, height: 1.5),
    ),
  );
}
