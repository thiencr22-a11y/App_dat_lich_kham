import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'weekly_schedule_utils.dart';
import 'notification_content.dart';
import 'widgets/admin_assistant_chat.dart';
import 'promotions_management.dart';
import 'widgets/enterprise_booking_form.dart';
import 'widgets/operations_report_page.dart';

const Color _adminPrimary = Color(0xFF087F8C);
const Color _adminDeep = Color(0xFF123F45);
const Color _adminBackground = Color(0xFFF3F8F6);
const Color _adminBorder = Color(0xFFE1ECE8);
const Color _adminInk = Color(0xFF173B3D);

class AdminDashboard extends StatefulWidget {
  final User user;

  const AdminDashboard({super.key, required this.user});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _selectedIndex = 0;
  String _appointmentInitialFilter = 'Tất cả';

  void _selectPage(int index) {
    setState(() {
      _selectedIndex = index;
      _appointmentInitialFilter = 'Tất cả';
    });
  }

  Future<void> _openAllSections() async {
    final selection = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Chức năng quản trị',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 210,
                  mainAxisExtent: 82,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: _AdminSidebar._items.length,
                itemBuilder: (context, index) {
                  final item = _AdminSidebar._items[index];
                  return Card(
                    color: index == _selectedIndex
                        ? const Color(0xFFDDF0EA)
                        : Colors.white,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(sheetContext, index),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            Icon(item.$2, color: _adminPrimary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.$1,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted && selection != null) _selectPage(selection);
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
  }

  void _openAdminAssistant() {
    final screenSize = MediaQuery.sizeOf(context);
    if (screenSize.width >= 760) {
      showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.all(24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: 960,
            height: screenSize.height * 0.86,
            child: AdminAssistantChatPage(
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      );
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * 0.94,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: AdminAssistantChatPage(
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ),
    );
  }

  Future<void> _updateAppointmentStatus(
    String appointmentId,
    String status,
  ) async {
    try {
      final firestore = FirebaseFirestore.instance;
      final appointmentRef = firestore
          .collection('appointments')
          .doc(appointmentId);
      final notificationRef = firestore.collection('notifications').doc();

      await firestore.runTransaction((transaction) async {
        final appointmentSnapshot = await transaction.get(appointmentRef);
        if (!appointmentSnapshot.exists) {
          throw StateError('Không tìm thấy lịch hẹn.');
        }

        final data = appointmentSnapshot.data() ?? <String, dynamic>{};
        final previousStatus = data['status']?.toString() ?? '';
        if (previousStatus == status) return;
        if (previousStatus == 'Đã hủy' || previousStatus == 'Từ chối') {
          throw StateError('Lịch hẹn đã kết thúc, không thể đổi trạng thái.');
        }

        final patientId =
            (data['bookingType'] == 'enterprise'
                    ? data['bookedBy']
                    : data['patientId'])
                ?.toString() ??
            '';
        if (patientId.isEmpty) {
          throw StateError(
            'Lịch hẹn không có patientId nên không thể gửi thông báo.',
          );
        }

        final slotId = data['slotId']?.toString() ?? '';
        DocumentReference<Map<String, dynamic>>? slotRef;
        DocumentSnapshot<Map<String, dynamic>>? slotSnapshot;
        DocumentReference<Map<String, dynamic>>? timeLockRef;
        DocumentSnapshot<Map<String, dynamic>>? timeLockSnapshot;
        final shouldReleaseCapacity =
            (status == 'Đã hủy' || status == 'Từ chối') &&
            previousStatus != 'Đã hủy' &&
            previousStatus != 'Từ chối';
        if (shouldReleaseCapacity) {
          if (slotId.isNotEmpty) {
            slotRef = firestore.collection('booked_slots').doc(slotId);
            slotSnapshot = await transaction.get(slotRef);
          }
          final lockPatientId = data['patientId']?.toString() ?? '';
          final lockProfileId = data['patientProfileId']?.toString() ?? 'self';
          final lockDateKey = data['dateKey']?.toString() ?? '';
          final lockTime = data['time']?.toString() ?? '';
          if (lockPatientId.isNotEmpty &&
              lockProfileId.isNotEmpty &&
              lockDateKey.isNotEmpty &&
              lockTime.isNotEmpty) {
            timeLockRef = firestore
                .collection('patient_time_locks')
                .doc(
                  '${lockPatientId}_${lockProfileId}_${lockDateKey}_$lockTime',
                );
            timeLockSnapshot = await transaction.get(timeLockRef);
          }
        }

        transaction.update(appointmentRef, {
          'status': status,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        if (timeLockRef != null &&
            timeLockSnapshot != null &&
            timeLockSnapshot.exists &&
            timeLockSnapshot.data()?['appointmentId'] == appointmentId &&
            timeLockSnapshot.data()?['status'] == 'active') {
          transaction.update(timeLockRef, {
            'status': 'released',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        if (data['bookingType'] == 'enterprise' &&
            data['enterpriseBookingId'] is String &&
            data['enterpriseEmployeeId'] is String) {
          transaction.update(
            firestore
                .collection('enterprise_bookings')
                .doc(data['enterpriseBookingId'] as String)
                .collection('employees')
                .doc(data['enterpriseEmployeeId'] as String),
            {'appointmentStatus': status},
          );
        }

        if (slotRef != null && slotSnapshot != null && slotSnapshot.exists) {
          final slotData = slotSnapshot.data() ?? <String, dynamic>{};
          final currentCount =
              (slotData['bookedCount'] as num?)?.toInt() ??
              (slotData['status'] == 'booked' ? 1 : 0);
          final nextCount = (currentCount - 1).clamp(0, 999999).toInt();
          final nextQueue =
              (slotData['nextQueueNumber'] as num?)?.toInt() ??
              currentCount + 1;
          transaction.update(slotRef, {
            'capacity': (slotData['capacity'] as num?)?.toInt() ?? 5,
            'bookedCount': nextCount,
            'nextQueueNumber': nextQueue,
            'status': nextCount > 0 ? 'booked' : 'open',
            'lastAppointmentId': appointmentId,
            'lastAction': 'cancel',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        final content = notificationContentForStatus(
          status: status,
          doctor: data['doctor']?.toString() ?? 'bác sĩ',
          specialty: data['specialty']?.toString() ?? 'khám bệnh',
          date: data['date']?.toString() ?? '',
          time: data['time']?.toString() ?? '',
        );

        // Cập nhật lịch và tạo thông báo trong cùng transaction.
        transaction.set(notificationRef, {
          'userId': patientId,
          'appointmentId': appointmentId,
          'type': 'appointment_status',
          'appointmentStatus': status,
          'title': content.title,
          'message': content.message,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã cập nhật trạng thái: $status')),
      );
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể cập nhật lịch: ${error.message ?? error.code}',
          ),
        ),
      );
    } on StateError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message.toString())));
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortAppointments(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final sorted = [...docs];
    sorted.sort((a, b) {
      final aDate = a.data()['createdAt'];
      final bDate = b.data()['createdAt'];
      if (aDate is Timestamp && bDate is Timestamp) {
        return bDate.compareTo(aDate);
      }
      if (aDate is Timestamp) return -1;
      if (bDate is Timestamp) return 1;
      return 0;
    });
    return sorted;
  }

  Widget _buildPage(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments,
  ) {
    switch (_selectedIndex) {
      case 0:
        return _OverviewPage(
          appointments: appointments,
          onOpenAppointments: () => setState(() => _selectedIndex = 1),
          onOpenAssistant: _openAdminAssistant,
          onOpenReports: () => _selectPage(9),
        );
      case 1:
        return _AppointmentsManagementPage(
          appointments: appointments,
          onStatusChanged: _updateAppointmentStatus,
          initialFilter: _appointmentInitialFilter,
        );
      case 2:
        return _PatientsManagementPage(appointments: appointments);
      case 3:
        return const _DoctorsManagementPage();
      case 4:
        return const _SpecialtiesManagementPage();
      case 5:
        return const ServicesManagementPage();
      case 6:
        return const _DoctorScheduleManagementPage();
      case 7:
        return _AdminAccountPage(user: widget.user, onSignOut: _signOut);
      case 8:
        return const _EnterpriseManagementPage();
      case 9:
        return OperationsReportPage(
          appointments: appointments.map((doc) => doc.data()).toList(),
          onOpenCancelled: () => setState(() {
            _appointmentInitialFilter = 'Đã hủy';
            _selectedIndex = 1;
          }),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        return Scaffold(
          backgroundColor: _adminBackground,
          body: SafeArea(
            child: Row(
              children: [
                if (isWide)
                  _AdminSidebar(
                    selectedIndex: _selectedIndex,
                    onSelected: _selectPage,
                    onSignOut: _signOut,
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _AdminHeader(
                        email: widget.user.email ?? 'Tài khoản quản trị',
                        onSignOut: _signOut,
                        onAccountTap: () => setState(() => _selectedIndex = 7),
                      ),
                      Expanded(
                        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: FirebaseFirestore.instance
                              .collection('appointments')
                              .snapshots(),
                          builder: (context, snapshot) {
                            if (snapshot.connectionState ==
                                ConnectionState.waiting) {
                              return const Center(
                                child: CircularProgressIndicator(),
                              );
                            }
                            if (snapshot.hasError) {
                              return _ErrorPanel(
                                message:
                                    'Không tải được lịch hẹn. Hãy kiểm tra quyền admin trong users/{uid} và Firestore Rules.\n\n${snapshot.error}',
                              );
                            }
                            final docs = _sortAppointments(
                              snapshot.data?.docs ?? [],
                            );
                            return _buildPage(docs);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'medora_admin_assistant_fab',
            onPressed: _openAdminAssistant,
            backgroundColor: _adminDeep,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.auto_awesome_rounded),
            label: const Text(
              'Trợ lý AI',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  backgroundColor: Colors.white,
                  indicatorColor: const Color(0xFFDDF0EA),
                  elevation: 0,
                  selectedIndex: _selectedIndex < 3 ? _selectedIndex : 3,
                  labelBehavior:
                      NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: (index) {
                    if (index == 3) {
                      _openAllSections();
                    } else {
                      _selectPage(index);
                    }
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      selectedIcon: Icon(Icons.dashboard_rounded),
                      label: 'Tổng quan',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.event_note_outlined),
                      selectedIcon: Icon(Icons.event_note_rounded),
                      label: 'Lịch hẹn',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.people_outline_rounded),
                      selectedIcon: Icon(Icons.people_rounded),
                      label: 'Bệnh nhân',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.apps_outlined),
                      selectedIcon: Icon(Icons.apps_rounded),
                      label: 'Thêm',
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _EnterpriseManagementPage extends StatefulWidget {
  const _EnterpriseManagementPage();

  @override
  State<_EnterpriseManagementPage> createState() =>
      _EnterpriseManagementPageState();
}

class _EnterpriseManagementPageState extends State<_EnterpriseManagementPage> {
  String company = '';
  String date = '';
  String status = '';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(
        () => date =
            '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text(
        'Khám doanh nghiệp',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      TextField(
        decoration: const InputDecoration(
          labelText: 'Tìm doanh nghiệp',
          border: OutlineInputBorder(),
        ),
        onChanged: (value) => setState(() => company = value),
      ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_today),
            label: Text(date.isEmpty ? 'Lọc ngày khám' : date),
          ),
          if (date.isNotEmpty)
            TextButton(
              onPressed: () => setState(() => date = ''),
              child: const Text('Xóa ngày'),
            ),
          DropdownButton<String>(
            value: status,
            items: const [
              DropdownMenuItem(value: '', child: Text('Mọi trạng thái')),
              DropdownMenuItem(value: 'pending', child: Text('Chờ đặt')),
              DropdownMenuItem(
                value: 'Chờ xác nhận',
                child: Text('Chờ xác nhận'),
              ),
              DropdownMenuItem(
                value: 'Đã xác nhận',
                child: Text('Đã xác nhận'),
              ),
              DropdownMenuItem(value: 'Đã khám', child: Text('Đã khám')),
              DropdownMenuItem(value: 'Đã hủy', child: Text('Đã hủy')),
              DropdownMenuItem(value: 'Từ chối', child: Text('Từ chối')),
            ],
            onChanged: (value) => setState(() => status = value ?? ''),
          ),
        ],
      ),
      EnterpriseBookingsList(
        companyFilter: company,
        dateFilter: date,
        statusFilter: status,
      ),
    ],
  );
}

class _AdminAccountPage extends StatelessWidget {
  final User user;
  final VoidCallback onSignOut;

  const _AdminAccountPage({required this.user, required this.onSignOut});

  String _providerLabel() {
    if (user.providerData.isEmpty) return 'Firebase Authentication';
    final providerId = user.providerData.first.providerId;
    return switch (providerId) {
      'password' => 'Email và mật khẩu',
      'google.com' => 'Google',
      'phone' => 'Số điện thoại',
      'apple.com' => 'Apple',
      _ => 'Firebase Authentication',
    };
  }

  String _dateLabel(DateTime? date) {
    if (date == null) return 'Chưa có thông tin';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Đăng xuất tài khoản?'),
        content: const Text(
          'Bạn sẽ cần đăng nhập lại để tiếp tục quản lý phòng khám.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB65B55),
            ),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (confirmed == true) onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final name = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : 'Quản trị viên';
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : 'A';
    final email = user.email?.trim().isNotEmpty == true
        ? user.email!.trim()
        : 'Chưa cập nhật email';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        final horizontalPadding = compact ? 18.0 : 30.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            26,
            horizontalPadding,
            36,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'HỒ SƠ QUẢN TRỊ',
                    style: TextStyle(
                      color: _adminPrimary,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Tài khoản của tôi',
                    style: TextStyle(
                      color: _adminInk,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Thông tin đăng nhập và trạng thái bảo mật của tài khoản quản trị.',
                    style: TextStyle(
                      color: Color(0xFF7D918B),
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(compact ? 20 : 28),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF123B40),
                          Color(0xFF087F8C),
                          Color(0xFF239B91),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1D123B40),
                          blurRadius: 24,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _AdminAccountIdentity(
                                initial: initial,
                                name: name,
                                email: email,
                              ),
                              const SizedBox(height: 18),
                              _AdminRolePill(),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: _AdminAccountIdentity(
                                  initial: initial,
                                  name: name,
                                  email: email,
                                ),
                              ),
                              const SizedBox(width: 18),
                              const _AdminRolePill(),
                            ],
                          ),
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, cardConstraints) {
                      final cardWidth = cardConstraints.maxWidth >= 720
                          ? (cardConstraints.maxWidth - 16) / 2
                          : cardConstraints.maxWidth;
                      return Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          SizedBox(
                            width: cardWidth,
                            child: _AdminAccountCard(
                              title: 'Thông tin đăng nhập',
                              subtitle: 'Thông tin từ Firebase Authentication',
                              icon: Icons.account_circle_outlined,
                              children: [
                                _AdminAccountInfoTile(
                                  icon: Icons.email_outlined,
                                  label: 'Địa chỉ email',
                                  value: email,
                                ),
                                _AdminAccountInfoTile(
                                  icon: Icons.login_rounded,
                                  label: 'Phương thức đăng nhập',
                                  value: _providerLabel(),
                                ),
                                _AdminAccountInfoTile(
                                  icon: Icons.calendar_today_outlined,
                                  label: 'Ngày tạo tài khoản',
                                  value: _dateLabel(user.metadata.creationTime),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: _AdminAccountCard(
                              title: 'Bảo mật tài khoản',
                              subtitle: 'Trạng thái phiên đăng nhập hiện tại',
                              icon: Icons.shield_outlined,
                              children: [
                                _AdminAccountStatusTile(
                                  icon: user.emailVerified
                                      ? Icons.verified_rounded
                                      : Icons.mark_email_unread_outlined,
                                  title: 'Xác minh email',
                                  detail: user.emailVerified
                                      ? 'Email đã được xác minh.'
                                      : 'Email chưa được xác minh.',
                                  positive: user.emailVerified,
                                ),
                                _AdminAccountStatusTile(
                                  icon: Icons.lock_person_outlined,
                                  title: 'Phiên quản trị',
                                  detail: 'Đang đăng nhập trên thiết bị này.',
                                  positive: true,
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: _adminBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF0ED),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.logout_rounded,
                            color: Color(0xFFB65B55),
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Kết thúc phiên làm việc',
                                style: TextStyle(
                                  color: _adminInk,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Đăng xuất khỏi tài khoản quản trị trên thiết bị này.',
                                style: TextStyle(
                                  color: Color(0xFF82938E),
                                  fontSize: 10,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          onPressed: () => _confirmSignOut(context),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFB65B55),
                            side: const BorderSide(color: Color(0xFFE9C9C5)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          child: const Text('Đăng xuất'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AdminAccountIdentity extends StatelessWidget {
  final String initial;
  final String name;
  final String email;

  const _AdminAccountIdentity({
    required this.initial,
    required this.name,
    required this.email,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 68,
          height: 68,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.30),
              width: 1.5,
            ),
          ),
          child: Text(
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                email,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFD4EAE5),
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AdminRolePill extends StatelessWidget {
  const _AdminRolePill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.admin_panel_settings_rounded,
            color: Color(0xFFAEE8CE),
            size: 17,
          ),
          SizedBox(width: 7),
          Text(
            'TÀI KHOẢN QUẢN TRỊ',
            style: TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminAccountCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Widget> children;

  const _AdminAccountCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _adminBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFE7F4F0),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: _adminPrimary, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: _adminInk,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFF879892),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _AdminAccountInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _AdminAccountInfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _adminPrimary),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Color(0xFF82938E), fontSize: 9),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _adminInk,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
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

class _AdminAccountStatusTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final bool positive;

  const _AdminAccountStatusTile({
    required this.icon,
    required this.title,
    required this.detail,
    required this.positive,
  });

  @override
  Widget build(BuildContext context) {
    final color = positive ? const Color(0xFF25865F) : const Color(0xFFB97831);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _adminInk,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: const TextStyle(
                    color: Color(0xFF82938E),
                    fontSize: 10,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            positive ? Icons.check_circle_rounded : Icons.info_rounded,
            color: color,
            size: 15,
          ),
        ],
      ),
    );
  }
}

class _AdminSidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onSignOut;

  const _AdminSidebar({
    required this.selectedIndex,
    required this.onSelected,
    required this.onSignOut,
  });

  static const _items = <(String, IconData)>[
    ('Tổng quan', Icons.space_dashboard_rounded),
    ('Quản lý lịch hẹn', Icons.calendar_month_rounded),
    ('Bệnh nhân', Icons.groups_rounded),
    ('Bác sĩ', Icons.medical_services_rounded),
    ('Chuyên khoa', Icons.category_rounded),
    ('Gói khám & dịch vụ', Icons.medical_services_rounded),
    ('Lịch làm việc', Icons.date_range_rounded),
    ('Tài khoản quản trị', Icons.manage_accounts_rounded),
    ('Khám doanh nghiệp', Icons.business_rounded),
    ('Báo cáo vận hành', Icons.bar_chart_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 264,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF123B40), Color(0xFF0A5B63), Color(0xFF087F8C)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: const Icon(
                  Icons.health_and_safety_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 11),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MEDORA',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.3,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'CLINIC ADMIN',
                    style: TextStyle(
                      color: Color(0xFFB8DCD5),
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.7,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 39),
          const Padding(
            padding: EdgeInsets.only(left: 10, bottom: 12),
            child: Text(
              'KHÔNG GIAN QUẢN TRỊ',
              style: TextStyle(
                color: Color(0xFFB2D3CD),
                fontSize: 9,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.35,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: _items.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _SidebarItem(
                  title: _items[i].$1,
                  icon: _items[i].$2,
                  selected: selectedIndex == i,
                  onTap: () => onSelected(i),
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.circle, color: Color(0xFF83D8B5), size: 8),
                    SizedBox(width: 7),
                    Text(
                      'DỮ LIỆU FIRESTORE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  'Các trang quản trị nhận cập nhật trực tiếp từ dữ liệu Firebase.',
                  style: TextStyle(
                    color: Color(0xFFD1E6E1),
                    fontSize: 10,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SidebarItem(
            title: 'Đăng xuất',
            icon: Icons.logout_rounded,
            selected: false,
            onTap: onSignOut,
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.title,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Icon(
                icon,
                size: 19,
                color: selected ? Colors.white : const Color(0xFFB7D4CF),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xFFD2E3DF),
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              if (selected)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white,
                  size: 19,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminHeader extends StatelessWidget {
  final String email;
  final VoidCallback onSignOut;
  final VoidCallback onAccountTap;

  const _AdminHeader({
    required this.email,
    required this.onSignOut,
    required this.onAccountTap,
  });

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 620;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: _adminBorder)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Không gian quản trị',
                  style: TextStyle(
                    color: _adminInk,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Quản lý hoạt động và dữ liệu phòng khám',
                  style: TextStyle(color: Color(0xFF82938E), fontSize: 10),
                ),
              ],
            ),
          ),
          if (isWide)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onAccountTap,
                borderRadius: BorderRadius.circular(15),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: _adminBackground,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: _adminBorder),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        radius: 16,
                        backgroundColor: Color(0xFFDDF0EA),
                        child: Icon(
                          Icons.admin_panel_settings_rounded,
                          color: _adminPrimary,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 9),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 210),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'QUẢN TRỊ VIÊN',
                              style: TextStyle(
                                color: _adminPrimary,
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              email,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _adminInk,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 7),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: _adminPrimary,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            IconButton(
              tooltip: 'Tài khoản quản trị',
              onPressed: onAccountTap,
              style: IconButton.styleFrom(
                backgroundColor: _adminBackground,
                foregroundColor: _adminPrimary,
              ),
              icon: const Icon(Icons.manage_accounts_rounded),
            ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: onSignOut,
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFFFFF0ED),
              foregroundColor: const Color(0xFFB65B55),
            ),
            icon: const Icon(Icons.logout_rounded, size: 19),
          ),
        ],
      ),
    );
  }
}

class _OverviewPage extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments;
  final VoidCallback onOpenAppointments;
  final VoidCallback onOpenAssistant;
  final VoidCallback onOpenReports;

  const _OverviewPage({
    required this.appointments,
    required this.onOpenAppointments,
    required this.onOpenAssistant,
    required this.onOpenReports,
  });

  int _countStatus(String status) => appointments
      .where((doc) => doc.data()['status']?.toString() == status)
      .length;

  bool _isInCurrentMonth(dynamic value, DateTime now) {
    if (value is! Timestamp) return false;
    final date = value.toDate();
    return date.year == now.year && date.month == now.month;
  }

  List<MapEntry<String, int>> _monthlyAppointmentStats(DateTime now) {
    return List.generate(6, (index) {
      final monthDate = DateTime(now.year, now.month - (5 - index), 1);
      final count = appointments.where((doc) {
        final createdAt = doc.data()['createdAt'];
        if (createdAt is! Timestamp) return false;
        final date = createdAt.toDate();
        return date.year == monthDate.year && date.month == monthDate.month;
      }).length;
      final label =
          '${monthDate.month.toString().padLeft(2, '0')}/${monthDate.year}';
      return MapEntry(label, count);
    });
  }

  List<Map<String, dynamic>> _specialtyAppointmentStats() {
    final grouped = <String, Map<String, dynamic>>{};

    for (final doc in appointments) {
      final data = doc.data();

      final specialtyId = data['specialtyId']?.toString().trim() ?? '';
      final specialtyName = data['specialty']?.toString().trim() ?? '';

      final displayName = specialtyName.isEmpty
          ? 'Chưa xác định chuyên khoa'
          : specialtyName;

      // Ưu tiên nhóm theo ID để tránh trùng tên chuyên khoa.
      final key = specialtyId.isNotEmpty
          ? specialtyId
          : displayName.toLowerCase();

      final stat = grouped.putIfAbsent(
        key,
        () => {'name': displayName, 'total': 0, 'completed': 0},
      );

      stat['total'] = (stat['total'] as int) + 1;

      if (data['status']?.toString() == 'Đã khám') {
        stat['completed'] = (stat['completed'] as int) + 1;
      }
    }

    final result = grouped.values.toList();

    // Chuyên khoa có nhiều lịch nhất được xếp lên đầu.
    result.sort((a, b) => (b['total'] as int).compareTo(a['total'] as int));

    return result;
  }

  Widget _buildCompletionCard(int completed, int total) {
    final rate = total == 0 ? 0.0 : completed / total;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tỷ lệ lịch đã khám',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Số lịch có trạng thái Đã khám trên tổng số lịch hẹn.',
            style: TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                '${(rate * 100).toStringAsFixed(1)}%',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: _adminPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '$completed / $total lịch',
                style: const TextStyle(
                  color: Colors.black54,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 10,
              backgroundColor: const Color(0xFFE7ECEF),
              valueColor: const AlwaysStoppedAnimation<Color>(_adminPrimary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final total = appointments.length;
    final pending = _countStatus('Chờ xác nhận');
    final confirmed = _countStatus('Đã xác nhận');
    final completed = _countStatus('Đã khám');
    final cancelled = _countStatus('Đã hủy');
    final rejected = _countStatus('Từ chối');
    final monthlyAppointments = appointments
        .where((doc) => _isInCurrentMonth(doc.data()['createdAt'], now))
        .length;
    final monthlyStats = _monthlyAppointmentStats(now);
    final specialtyStats = _specialtyAppointmentStats();
    final todayKey =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final pendingToday = appointments.where((doc) {
      final data = doc.data();
      return data['dateKey']?.toString() == todayKey &&
          data['status']?.toString() == 'Chờ xác nhận';
    }).length;
    final monthLabel =
        'Tháng ${now.month.toString().padLeft(2, '0')}/${now.year}';

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, userSnapshot) {
        final users = userSnapshot.data?.docs ?? [];
        final patients = users
            .where((doc) => doc.data()['role'] == 'patient')
            .toList();
        final newPatients = patients
            .where((doc) => _isInCurrentMonth(doc.data()['createdAt'], now))
            .length;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1250),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF123F45), Color(0xFF087F8C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(25),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x22075C62),
                          blurRadius: 22,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'MEDORA  /  ADMIN OVERVIEW',
                                style: TextStyle(
                                  color: Color(0xFFC2E2DB),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.3,
                                ),
                              ),
                              SizedBox(height: 12),
                              Text(
                                'Tổng quan phòng khám',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 25,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              SizedBox(height: 7),
                              Text(
                                'Theo dõi lịch hẹn, bệnh nhân và hoạt động chuyên môn trên một màn hình.',
                                style: TextStyle(
                                  color: Color(0xFFD7ECE7),
                                  fontSize: 11,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 18),
                        Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(23),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.17),
                            ),
                          ),
                          child: const Icon(
                            Icons.monitor_heart_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: onOpenReports,
                      icon: const Icon(Icons.bar_chart_rounded),
                      label: const Text('Báo cáo vận hành'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Chỉ số hoạt động',
                          style: TextStyle(
                            color: _adminInk,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE4F3EC),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.circle,
                              color: Color(0xFF299568),
                              size: 7,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'ĐỒNG BỘ LIVE',
                              style: TextStyle(
                                color: Color(0xFF357A5D),
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 1000
                          ? 4
                          : constraints.maxWidth >= 550
                          ? 2
                          : 1;
                      final cardWidth =
                          (constraints.maxWidth - (columns - 1) * 14) / columns;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Tổng lịch hẹn',
                            value: '$total',
                            icon: Icons.calendar_month_rounded,
                            color: _adminPrimary,
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Chờ xác nhận',
                            value: '$pending',
                            icon: Icons.schedule_rounded,
                            color: const Color(0xFFD18B32),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Đã xác nhận',
                            value: '$confirmed',
                            icon: Icons.check_circle_outline_rounded,
                            color: const Color(0xFF299568),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Đã khám',
                            value: '$completed',
                            icon: Icons.task_alt_rounded,
                            color: const Color(0xFF3478C8),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Đã hủy',
                            value: '$cancelled',
                            icon: Icons.event_busy_rounded,
                            color: const Color(0xFFD94C55),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Từ chối',
                            value: '$rejected',
                            icon: Icons.block_rounded,
                            color: const Color(0xFF8A5CB5),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Hoạt động trong tháng',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      Text(
                        monthLabel,
                        style: const TextStyle(
                          color: _adminPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 650 ? 2 : 1;
                      final cardWidth =
                          (constraints.maxWidth - (columns - 1) * 14) / columns;
                      return Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Lịch được tạo tháng này',
                            value: '$monthlyAppointments',
                            icon: Icons.event_available_rounded,
                            color: const Color(0xFF3478C8),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Bệnh nhân mới tháng này',
                            value: userSnapshot.hasError
                                ? '--'
                                : '$newPatients',
                            icon: Icons.person_add_alt_1_rounded,
                            color: const Color(0xFF299568),
                          ),
                        ],
                      );
                    },
                  ),
                  if (userSnapshot.hasError) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Không tải được thống kê bệnh nhân: ${userSnapshot.error}',
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 24),
                  _buildCompletionCard(completed, total),
                  const SizedBox(height: 18),
                  _AdminInsightCard(
                    pending: pendingToday,
                    total: total,
                    topSpecialty: specialtyStats.isEmpty
                        ? 'Chưa có dữ liệu chuyên khoa'
                        : '${specialtyStats.first['name']} (${specialtyStats.first['total']} lịch)',
                    onOpenAssistant: onOpenAssistant,
                  ),
                  const SizedBox(height: 24),

                  _SpecialtyAppointmentStatsCard(items: specialtyStats),

                  const SizedBox(height: 24),
                  _MonthlyAppointmentChart(items: monthlyStats),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Lịch hẹn gần đây',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: onOpenAppointments,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: const Text('Xem tất cả'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (appointments.isEmpty)
                    const _EmptyPanel(
                      title: 'Chưa có lịch hẹn',
                      message: 'Lịch đặt từ ứng dụng bệnh nhân sẽ xuất hiện tại đây.',
                      icon: Icons.event_note_outlined,
                    )
                  else
                    ...appointments
                        .take(5)
                        .map(
                          (doc) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _AppointmentCard(
                              data: doc.data(),
                              onConfirm: onOpenAppointments,
                              onCancel: onOpenAppointments,
                              onComplete: onOpenAppointments,
                              compact: true,
                            ),
                          ),
                        ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AdminInsightCard extends StatelessWidget {
  final int pending;
  final int total;
  final String topSpecialty;
  final VoidCallback onOpenAssistant;

  const _AdminInsightCard({
    required this.pending,
    required this.total,
    required this.topSpecialty,
    required this.onOpenAssistant,
  });

  @override
  Widget build(BuildContext context) {
    final message = pending > 0
        ? 'Có $pending lịch hẹn trong hôm nay đang chờ xác nhận. Nên kiểm tra để bệnh nhân sớm nhận được phản hồi.'
        : total == 0
        ? 'Chưa có lịch hẹn để phân tích. Các chỉ số sẽ xuất hiện khi bệnh nhân bắt đầu đặt lịch.'
        : 'Hiện không có lịch hôm nay đang chờ xác nhận. Tiếp tục theo dõi trạng thái lịch và khối lượng theo chuyên khoa.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF5F1),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: const Color(0xFFD4E9E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: _adminPrimary,
                ),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GỢI Ý VẬN HÀNH',
                      style: TextStyle(
                        color: _adminPrimary,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Điểm cần chú ý hôm nay',
                      style: TextStyle(
                        color: _adminInk,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'TỪ DỮ LIỆU LIVE',
                  style: TextStyle(
                    color: Color(0xFF528174),
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            message,
            style: const TextStyle(
              color: Color(0xFF49645E),
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.local_hospital_outlined,
                color: _adminPrimary,
                size: 16,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Chuyên khoa có nhiều lịch nhất: $topSpecialty',
                  style: const TextStyle(
                    color: _adminInk,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: onOpenAssistant,
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 17),
              label: const Text('Hỏi trợ lý quản trị'),
              style: FilledButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: _adminDeep,
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 11,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyAppointmentChart extends StatelessWidget {
  final List<MapEntry<String, int>> items;

  const _MonthlyAppointmentChart({required this.items});

  @override
  Widget build(BuildContext context) {
    final maxCount = items.fold<int>(
      0,
      (maximum, item) => item.value > maximum ? item.value : maximum,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 15,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Thống kê lịch hẹn 6 tháng gần đây',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Số lịch được tạo theo từng tháng.',
            style: TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 155,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: items.map((item) {
                final barHeight = maxCount == 0
                    ? 4.0
                    : (item.value / maxCount * 105)
                          .clamp(4.0, 105.0)
                          .toDouble();
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          '${item.value}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 400),
                          width: 25,
                          height: barHeight,
                          decoration: BoxDecoration(
                            color: item.value == 0
                                ? const Color(0xFFE7ECEF)
                                : _adminPrimary,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(7),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.key,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 9,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Icon(Icons.circle, color: _adminPrimary, size: 10),
              SizedBox(width: 6),
              Text(
                'Số lịch hẹn được tạo',
                style: TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpecialtyAppointmentStatsCard extends StatelessWidget {
  final List<Map<String, dynamic>> items;

  const _SpecialtyAppointmentStatsCard({required this.items});

  @override
  Widget build(BuildContext context) {
    final maxCount = items.fold<int>(0, (maximum, item) {
      final count = item['total'] as int? ?? 0;
      return count > maximum ? count : maximum;
    });

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 15,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.bar_chart_rounded,
                color: _adminPrimary,
                size: 23,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Thống kê lịch hẹn theo chuyên khoa',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Số lịch đặt và số lịch đã khám của từng chuyên khoa.',
            style: TextStyle(color: Colors.black54, fontSize: 12),
          ),
          const SizedBox(height: 20),

          if (items.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Chưa có dữ liệu thống kê theo chuyên khoa.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            )
          else
            ...items.map((item) {
              final name = item['name']?.toString() ?? 'Chưa xác định';

              final total = item['total'] as int? ?? 0;
              final completed = item['completed'] as int? ?? 0;

              final progress = maxCount == 0 ? 0.0 : total / maxCount;

              return Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Text(
                          '$total lịch',
                          style: const TextStyle(
                            color: _adminPrimary,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 9,
                        backgroundColor: const Color(0xFFE7ECEF),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          _adminPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Đã khám: $completed / $total lịch',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _AdminStatCard extends StatelessWidget {
  final double width;
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _AdminStatCard({
    required this.width,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080B4F4D),
            blurRadius: 17,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: _adminInk,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF7D8E89),
                    fontWeight: FontWeight.w700,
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

class _AppointmentsManagementPage extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments;
  final Future<void> Function(String id, String status) onStatusChanged;
  final String initialFilter;

  const _AppointmentsManagementPage({
    required this.appointments,
    required this.onStatusChanged,
    this.initialFilter = 'Tất cả',
  });

  @override
  Widget build(BuildContext context) => _AppointmentsList(
    appointments: appointments,
    onStatusChanged: onStatusChanged,
    initialFilter: initialFilter,
  );
}

class _AppointmentsList extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments;
  final Future<void> Function(String id, String status) onStatusChanged;
  final String initialFilter;

  const _AppointmentsList({
    required this.appointments,
    required this.onStatusChanged,
    this.initialFilter = 'Tất cả',
  });

  @override
  State<_AppointmentsList> createState() => _AppointmentsListState();
}

class _AppointmentsListState extends State<_AppointmentsList> {
  String _bookingScope = 'personal';
  late String _filter = widget.initialFilter;
  String _specialtyFilter = 'Tất cả';
  DateTime? _selectedDate;
  final TextEditingController _searchController = TextEditingController();

  bool _isEnterprise(QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
      doc.data()['bookingType'] == 'enterprise';

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  String _dateLabel(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? now,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: 'Chọn ngày cần xem lịch hẹn',
      cancelText: 'Hủy',
      confirmText: 'Áp dụng',
    );
    if (picked != null && mounted) setState(() => _selectedDate = picked);
  }

  bool _matchesSelectedDate(Map<String, dynamic> data, DateTime? date) {
    if (date == null) return true;
    final isoDate = _dateKey(date);
    final displayDate = _dateLabel(date);
    final dateKey = data['dateKey']?.toString().trim() ?? '';
    if (dateKey.isNotEmpty) return dateKey == isoDate;
    final rawDate = data['date'];
    if (rawDate is Timestamp) return _dateKey(rawDate.toDate()) == isoDate;
    final dateText = rawDate?.toString().trim() ?? '';
    return dateText == displayDate || dateText == isoDate;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final search = _searchController.text.trim().toLowerCase();
    const statuses = [
      'Tất cả',
      'Chờ xác nhận',
      'Đã xác nhận',
      'Đã khám',
      'Đã hủy',
      'Từ chối',
    ];
    final personalAppointments =
        widget.appointments.where((doc) => !_isEnterprise(doc)).toList();
    final enterpriseAppointments =
        widget.appointments.where(_isEnterprise).toList();
    final scopedAppointments = _bookingScope == 'enterprise'
        ? enterpriseAppointments
        : personalAppointments;

    final specialtyOptions =
        scopedAppointments
            .map((doc) => doc.data()['specialty']?.toString().trim() ?? '')
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    if (_specialtyFilter != 'Tất cả' &&
        !specialtyOptions.contains(_specialtyFilter)) {
      _specialtyFilter = 'Tất cả';
    }

    int countStatus(String status) => scopedAppointments.where((doc) {
      return (doc.data()['status']?.toString() ?? 'Chờ xác nhận') == status;
    }).length;

    final today = DateTime.now();
    final todayAppointments = scopedAppointments
        .where((doc) => _matchesSelectedDate(doc.data(), today))
        .length;
    final waitingCount = countStatus('Chờ xác nhận');
    final confirmedCount = countStatus('Đã xác nhận');
    final completedCount = countStatus('Đã khám');

    final filtered = scopedAppointments.where((doc) {
      final data = doc.data();
      final status = data['status']?.toString() ?? 'Chờ xác nhận';
      final patient = data['patientName']?.toString().toLowerCase() ?? '';
      final doctor = data['doctor']?.toString().toLowerCase() ?? '';
      final phone = data['phone']?.toString().toLowerCase() ?? '';
      final company =
          data['enterpriseCompanyName']?.toString().toLowerCase() ?? '';
      final specialty = data['specialty']?.toString() ?? '';
      final matchesStatus = _filter == 'Tất cả' || status == _filter;
      final matchesSpecialty =
          _specialtyFilter == 'Tất cả' || specialty == _specialtyFilter;
      final matchesSearch =
          search.isEmpty ||
          patient.contains(search) ||
          doctor.contains(search) ||
          phone.contains(search) ||
          (_bookingScope == 'enterprise' && company.contains(search));
      return matchesStatus &&
          matchesSpecialty &&
          matchesSearch &&
          _matchesSelectedDate(data, _selectedDate);
    }).toList();

    final width = MediaQuery.sizeOf(context).width;
    final pagePadding = width < 620 ? 16.0 : 26.0;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pagePadding, 22, pagePadding, 34),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(width < 620 ? 20 : 26),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFF123F45),
                      Color(0xFF087F8C),
                      Color(0xFF169A98),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1C087F8C),
                      blurRadius: 22,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TRUNG TÂM ĐIỀU PHỐI',
                            style: TextStyle(
                              color: Color(0xFFC7EAE3),
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Quản lý lịch hẹn',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: width < 620 ? 23 : 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 7),
                          const Text(
                            'Theo dõi yêu cầu khám, xác nhận lịch và cập nhật tiến trình phục vụ bệnh nhân.',
                            style: TextStyle(
                              color: Color(0xFFE0F1EE),
                              height: 1.45,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (width >= 560) ...[
                      const SizedBox(width: 16),
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.13),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.18),
                          ),
                        ),
                        child: const Icon(
                          Icons.calendar_month_rounded,
                          color: Colors.white,
                          size: 38,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'personal',
                    icon: const Icon(Icons.person_outline_rounded, size: 18),
                    label: Text('Cá nhân · ${personalAppointments.length}'),
                  ),
                  ButtonSegment(
                    value: 'enterprise',
                    icon: const Icon(Icons.business_outlined, size: 18),
                    label: Text(
                      'Doanh nghiệp · ${enterpriseAppointments.length}',
                    ),
                  ),
                ],
                selected: {_bookingScope},
                onSelectionChanged: (selection) => setState(() {
                  _bookingScope = selection.first;
                  _specialtyFilter = 'Tất cả';
                }),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _AdminManagementMetric(
                    label: _bookingScope == 'enterprise'
                        ? 'Lịch doanh nghiệp'
                        : 'Lịch cá nhân',
                    value: '${scopedAppointments.length}',
                    helper: _bookingScope == 'enterprise'
                        ? 'Đặt khám theo doanh nghiệp'
                        : 'Đặt khám cá nhân & người thân',
                    icon: _bookingScope == 'enterprise'
                        ? Icons.business_rounded
                        : Icons.event_note_rounded,
                    accent: const Color(0xFF087F8C),
                  ),
                  _AdminManagementMetric(
                    label: 'Chờ xác nhận',
                    value: '$waitingCount',
                    helper: 'Cần được xử lý',
                    icon: Icons.pending_actions_rounded,
                    accent: const Color(0xFFD18B32),
                  ),
                  _AdminManagementMetric(
                    label: 'Đã xác nhận',
                    value: '$confirmedCount',
                    helper: 'Đã sắp xếp lịch khám',
                    icon: Icons.event_available_rounded,
                    accent: const Color(0xFF299568),
                  ),
                  _AdminManagementMetric(
                    label: 'Đã khám',
                    value: '$completedCount',
                    helper: 'Hoàn tất tiếp nhận',
                    icon: Icons.task_alt_rounded,
                    accent: const Color(0xFF3478C8),
                  ),
                  _AdminManagementMetric(
                    label: 'Lịch hôm nay',
                    value: '$todayAppointments',
                    helper: 'Theo ngày hiện tại',
                    icon: Icons.today_rounded,
                    accent: const Color(0xFF805AB5),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Bộ lọc và tra cứu',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: _adminInk,
                      ),
                    ),
                  ),
                  Text(
                    '${filtered.length} kết quả',
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _adminBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: _bookingScope == 'enterprise'
                            ? 'Tìm nhân viên, doanh nghiệp, bác sĩ hoặc SĐT'
                            : 'Tìm bệnh nhân, bác sĩ hoặc số điện thoại',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Xóa tìm kiếm',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {});
                                },
                                icon: const Icon(Icons.close_rounded),
                              )
                            : null,
                        filled: true,
                        fillColor: _adminBackground,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _pickDate,
                          icon: const Icon(
                            Icons.calendar_month_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _selectedDate == null
                                ? 'Chọn ngày khám'
                                : _dateLabel(_selectedDate!),
                          ),
                        ),
                        if (_selectedDate != null)
                          OutlinedButton.icon(
                            onPressed: () =>
                                setState(() => _selectedDate = null),
                            icon: const Icon(Icons.close_rounded, size: 17),
                            label: const Text('Xóa ngày'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.red,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Trạng thái',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: _adminInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: statuses.map((status) {
                        final count = status == 'Tất cả'
                            ? scopedAppointments.length
                            : countStatus(status);
                        return ChoiceChip(
                          label: Text('$status · $count'),
                          selected: _filter == status,
                          onSelected: (_) => setState(() => _filter = status),
                          selectedColor: const Color(0xFFDDF0EA),
                          side: BorderSide(
                            color: _filter == status
                                ? _adminPrimary
                                : _adminBorder,
                          ),
                          labelStyle: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _filter == status
                                ? _adminDeep
                                : Colors.black54,
                            fontSize: 11,
                          ),
                        );
                      }).toList(),
                    ),
                    if (specialtyOptions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Chuyên khoa',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: _adminInk,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Tất cả', ...specialtyOptions]
                            .map(
                              (specialty) => ChoiceChip(
                                label: Text(specialty),
                                selected: _specialtyFilter == specialty,
                                onSelected: (_) => setState(
                                  () => _specialtyFilter = specialty,
                                ),
                                selectedColor: const Color(0xFFDDF0EA),
                                side: BorderSide(
                                  color: _specialtyFilter == specialty
                                      ? _adminPrimary
                                      : _adminBorder,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _bookingScope == 'enterprise'
                          ? 'Danh sách lịch hẹn doanh nghiệp'
                          : 'Danh sách lịch hẹn cá nhân',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: _adminInk,
                      ),
                    ),
                  ),
                  Text(
                    '${filtered.length} lịch',
                    style: const TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const _EmptyPanel(
                  title: 'Không tìm thấy lịch hẹn',
                  message: 'Thử thay đổi từ khóa, ngày khám, chuyên khoa hoặc trạng thái.',
                  icon: Icons.search_off_rounded,
                )
              else
                ...filtered.map(
                  (doc) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _AppointmentCard(
                      data: doc.data(),
                      onConfirm: () =>
                          widget.onStatusChanged(doc.id, 'Đã xác nhận'),
                      onCancel: () => widget.onStatusChanged(doc.id, 'Đã hủy'),
                      onComplete: () =>
                          widget.onStatusChanged(doc.id, 'Đã khám'),
                      onReject: () => widget.onStatusChanged(doc.id, 'Từ chối'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppointmentCard extends StatelessWidget {
  static String _formatAdminVnd(int amount) {
    final raw = amount.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final pos = raw.length - i;
      buffer.write(raw[i]);
      if (pos > 1 && pos % 3 == 1) buffer.write('.');
    }
    return '$bufferđ';
  }

  final Map<String, dynamic> data;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final VoidCallback onComplete;
  final VoidCallback? onReject;
  final bool compact;

  const _AppointmentCard({
    required this.data,
    required this.onConfirm,
    required this.onCancel,
    required this.onComplete,
    this.onReject,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final name = data['patientName']?.toString().trim() ?? 'Chưa có tên';
    final phone = data['phone']?.toString().trim() ?? '';
    final doctor = data['doctor']?.toString().trim() ?? 'Chưa chọn bác sĩ';
    final specialty =
        data['specialty']?.toString().trim() ?? 'Chưa có chuyên khoa';
    final date = data['date']?.toString().trim() ?? '';
    final time = data['time']?.toString().trim() ?? '';
    final queueNumber = (data['queueNumber'] as num?)?.toInt() ?? 0;
    final slotCapacity = (data['slotCapacity'] as num?)?.toInt() ?? 0;
    final note = data['note']?.toString().trim() ?? '';
    final status = data['status']?.toString() ?? 'Chờ xác nhận';
    final isEnterprise = data['bookingType'] == 'enterprise';
    final companyName = data['enterpriseCompanyName']?.toString().trim() ?? '';
    final promoCode = data['promotionCode']?.toString().trim() ?? '';
    final promoDiscount = (data['promotionDiscountAmount'] as num?)?.toInt() ?? 0;
    final initial = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: const Color(0xFFDDF0EA),
                foregroundColor: _adminPrimary,
                child: Text(
                  initial,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Chưa có tên bệnh nhân' : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: _adminInk,
                      ),
                    ),
                    if (phone.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        phone,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusBadge(status: status),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: _adminBorder),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (isEnterprise && companyName.isNotEmpty)
                _ScheduleDetailPill(
                  icon: Icons.business_outlined,
                  label: companyName,
                ),
              if (promoCode.isNotEmpty)
                _ScheduleDetailPill(
                  icon: Icons.local_offer_outlined,
                  label: promoDiscount > 0
                      ? 'Mã $promoCode · Giảm ${_formatAdminVnd(promoDiscount)}'
                      : 'Mã $promoCode',
                ),
              _ScheduleDetailPill(
                icon: Icons.medical_services_outlined,
                label: specialty,
              ),
              _ScheduleDetailPill(
                icon: Icons.person_outline_rounded,
                label: doctor,
              ),
              if (date.isNotEmpty || time.isNotEmpty)
                _ScheduleDetailPill(
                  icon: Icons.calendar_month_rounded,
                  label: [
                    date,
                    time,
                  ].where((value) => value.isNotEmpty).join(' · '),
                ),
              if (queueNumber > 0)
                _ScheduleDetailPill(
                  icon: Icons.confirmation_number_outlined,
                  label: 'Số thứ tự $queueNumber',
                ),
              if (slotCapacity > 0)
                _ScheduleDetailPill(
                  icon: Icons.groups_outlined,
                  label: 'Khung tối đa $slotCapacity người',
                ),
            ],
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 13),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _adminBackground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.sticky_note_2_outlined,
                    size: 16,
                    color: _adminPrimary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      note,
                      style: const TextStyle(
                        fontSize: 11,
                        color: _adminInk,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (!compact &&
              status != 'Đã hủy' &&
              status != 'Đã khám' &&
              status != 'Từ chối') ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status == 'Chờ xác nhận')
                  FilledButton.icon(
                    onPressed: onConfirm,
                    icon: const Icon(Icons.check_rounded, size: 17),
                    label: const Text('Xác nhận lịch'),
                  ),
                if (status == 'Chờ xác nhận' && onReject != null)
                  OutlinedButton.icon(
                    onPressed: onReject,
                    icon: const Icon(Icons.block_rounded, size: 17),
                    label: const Text('Từ chối'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.deepOrange,
                    ),
                  ),
                if (status == 'Đã xác nhận')
                  OutlinedButton.icon(
                    onPressed: onComplete,
                    icon: const Icon(Icons.task_alt_rounded, size: 17),
                    label: const Text('Đánh dấu đã khám'),
                  ),
                OutlinedButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded, size: 17),
                  label: const Text('Hủy lịch'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'Đã xác nhận' ||
      'Đang hoạt động' ||
      'Đang nhận lịch' => const Color(0xFF299568),
      'Đã hủy' || 'Ngừng hoạt động' || 'Tạm ngưng' => const Color(0xFFD94C55),
      'Đã khám' => const Color(0xFF3478C8),
      'Từ chối' => const Color(0xFF8A5CB5),
      _ => const Color(0xFFD18B32),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoItem({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: _adminPrimary),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: Colors.black87),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _PatientsManagementPage extends StatefulWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments;

  const _PatientsManagementPage({required this.appointments});

  @override
  State<_PatientsManagementPage> createState() =>
      _PatientsManagementPageState();
}

class _PatientsManagementPageState extends State<_PatientsManagementPage> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortAppointments(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final sorted = [...docs];
    sorted.sort((a, b) {
      final aDate = a.data()['createdAt'];
      final bDate = b.data()['createdAt'];
      if (aDate is Timestamp && bDate is Timestamp) {
        return bDate.compareTo(aDate);
      }
      if (aDate is Timestamp) return -1;
      if (bDate is Timestamp) return 1;
      return 0;
    });
    return sorted;
  }

  int _countStatus(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
    String status,
  ) => docs.where((doc) => doc.data()['status']?.toString() == status).length;

  Future<void> _showPatientDetails(
    QueryDocumentSnapshot<Map<String, dynamic>> patient,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> appointments,
  ) async {
    final data = patient.data();
    final name = data['displayName']?.toString() ?? 'Chưa có tên';
    final email = data['email']?.toString() ?? '';
    final phone = data['phone']?.toString() ?? '';
    final history = _sortAppointments(appointments);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        return AlertDialog(
          title: const Text('Chi tiết bệnh nhân'),
          content: SizedBox(
            width: (screenSize.width - 48).clamp(280.0, 560.0).toDouble(),
            height: (screenSize.height * 0.55).clamp(260.0, 440.0).toDouble(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE4F5F4),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: Colors.white,
                            foregroundColor: _adminPrimary,
                            child: Icon(Icons.person_rounded),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (email.isNotEmpty)
                        _InfoItem(icon: Icons.email_outlined, text: email),
                      if (phone.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _InfoItem(icon: Icons.phone_outlined, text: phone),
                      ],
                      if (email.isEmpty && phone.isEmpty)
                        const Text(
                          'Chưa cập nhật email và số điện thoại.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Lịch sử đặt khám',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      '${history.length} lịch',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: history.isEmpty
                      ? const Center(
                          child: Text(
                            'Bệnh nhân chưa có lịch hẹn.',
                            style: TextStyle(color: Colors.black54),
                          ),
                        )
                      : ListView.separated(
                          itemCount: history.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final appointment = history[index].data();
                            final doctor =
                                appointment['doctor']?.toString() ??
                                'Chưa chọn bác sĩ';
                            final specialty =
                                appointment['specialty']?.toString() ??
                                'Chưa có chuyên khoa';
                            final date = appointment['date']?.toString() ?? '';
                            final time = appointment['time']?.toString() ?? '';
                            final status =
                                appointment['status']?.toString() ??
                                'Chờ xác nhận';
                            final note =
                                appointment['note']?.toString().trim() ?? '';
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF4F7FA),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE7ECEF),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          doctor,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      _StatusBadge(status: status),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    specialty,
                                    style: const TextStyle(
                                      color: Colors.black54,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  _InfoItem(
                                    icon: Icons.calendar_month_outlined,
                                    text: '$date · $time',
                                  ),

                                  const SizedBox(height: 10),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEAF5F4),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: const Color(0xFFD5EAE8),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.sticky_note_2_outlined,
                                              color: _adminPrimary,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 7),
                                            const Text(
                                              'Ghi chú của bệnh nhân',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: _adminPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        SelectableText(
                                          note.isEmpty
                                              ? 'Bệnh nhân không để lại ghi chú.'
                                              : note,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            height: 1.5,
                                            color: Colors.black87,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Đóng'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _ErrorPanel(
            message: 'Không tải được danh sách bệnh nhân: ${snapshot.error}',
          );
        }

        final allPatients = (snapshot.data?.docs ?? [])
            .where((doc) => doc.data()['role'] == 'patient')
            .toList();
        final patients = allPatients.where((doc) {
          final data = doc.data();
          final keyword = _search.trim().toLowerCase();
          if (keyword.isEmpty) return true;
          final name = data['displayName']?.toString().toLowerCase() ?? '';
          final email = data['email']?.toString().toLowerCase() ?? '';
          final phone = data['phone']?.toString().toLowerCase() ?? '';
          return name.contains(keyword) ||
              email.contains(keyword) ||
              phone.contains(keyword);
        }).toList();
        patients.sort(
          (a, b) => (a.data()['displayName']?.toString() ?? '')
              .toLowerCase()
              .compareTo(
                (b.data()['displayName']?.toString() ?? '').toLowerCase(),
              ),
        );

        final totalAppointments = widget.appointments.length;
        final pendingAppointments = _countStatus(
          widget.appointments,
          'Chờ xác nhận',
        );
        final completedAppointments = _countStatus(
          widget.appointments,
          'Đã khám',
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quản lý bệnh nhân',
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Tra cứu hồ sơ và theo dõi lịch sử khám của bệnh nhân.',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 850
                          ? 4
                          : constraints.maxWidth >= 500
                          ? 2
                          : 1;
                      final cardWidth =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Bệnh nhân',
                            value: '${allPatients.length}',
                            icon: Icons.people_alt_outlined,
                            color: _adminPrimary,
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Tổng lịch hẹn',
                            value: '$totalAppointments',
                            icon: Icons.calendar_month_outlined,
                            color: const Color(0xFF3478C8),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Chờ xác nhận',
                            value: '$pendingAppointments',
                            icon: Icons.schedule_rounded,
                            color: const Color(0xFFD18B32),
                          ),
                          _AdminStatCard(
                            width: cardWidth,
                            title: 'Đã khám',
                            value: '$completedAppointments',
                            icon: Icons.task_alt_rounded,
                            color: const Color(0xFF299568),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _search = value),
                    decoration: InputDecoration(
                      hintText: 'Tìm theo tên, email hoặc số điện thoại...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.isNotEmpty
                          ? IconButton(
                              tooltip: 'Xóa tìm kiếm',
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _search = '');
                              },
                              icon: const Icon(Icons.close_rounded),
                            )
                          : null,
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Danh sách bệnh nhân',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${patients.length} kết quả',
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (patients.isEmpty)
                    _EmptyPanel(
                      title: _search.isEmpty
                          ? 'Chưa có bệnh nhân'
                          : 'Không tìm thấy bệnh nhân',
                      message: _search.isEmpty
                          ? 'Tài khoản đăng ký từ ứng dụng sẽ xuất hiện tại đây.'
                          : 'Thử tên, email hoặc số điện thoại khác.',
                      icon: Icons.people_outline_rounded,
                    )
                  else
                    ...patients.map((doc) {
                      final data = doc.data();
                      final name =
                          data['displayName']?.toString() ?? 'Chưa có tên';
                      final email = data['email']?.toString() ?? '';
                      final phone = data['phone']?.toString() ?? '';
                      final patientAppointments = widget.appointments
                          .where(
                            (appointment) =>
                                appointment.data()['patientId']?.toString() ==
                                doc.id,
                          )
                          .toList();
                      final pending = _countStatus(
                        patientAppointments,
                        'Chờ xác nhận',
                      );
                      final confirmed = _countStatus(
                        patientAppointments,
                        'Đã xác nhận',
                      );
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE7ECEF)),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () =>
                              _showPatientDetails(doc, patientAppointments),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 24,
                                      backgroundColor: const Color(0xFFDDF3F2),
                                      foregroundColor: _adminPrimary,
                                      child: Text(
                                        name.isNotEmpty
                                            ? name.substring(0, 1).toUpperCase()
                                            : '?',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            email.isEmpty
                                                ? 'Chưa cập nhật email'
                                                : email,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.black54,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.black45,
                                    ),
                                  ],
                                ),
                                if (phone.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  _InfoItem(
                                    icon: Icons.phone_outlined,
                                    text: phone,
                                  ),
                                ],
                                const SizedBox(height: 14),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    Chip(
                                      avatar: const Icon(
                                        Icons.calendar_month_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '${patientAppointments.length} lịch hẹn',
                                      ),
                                    ),
                                    Chip(
                                      avatar: const Icon(
                                        Icons.schedule_rounded,
                                        size: 16,
                                      ),
                                      label: Text('$pending chờ xác nhận'),
                                    ),
                                    Chip(
                                      avatar: const Icon(
                                        Icons.check_circle_outline,
                                        size: 16,
                                      ),
                                      label: Text('$confirmed đã xác nhận'),
                                    ),
                                  ],
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => _showPatientDetails(
                                      doc,
                                      patientAppointments,
                                    ),
                                    icon: const Icon(
                                      Icons.visibility_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Xem hồ sơ và lịch sử'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  final String title;
  final String message;
  final IconData icon;

  const _EmptyPanel({
    required this.title,
    required this.message,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(36),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 15,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, color: _adminPrimary, size: 44),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// QUẢN LÝ BÁC SĨ - CRUD FIRESTORE
// ============================================================

class _DoctorsManagementPage extends StatefulWidget {
  const _DoctorsManagementPage();

  @override
  State<_DoctorsManagementPage> createState() => _DoctorsManagementPageState();
}

class _DoctorsManagementPageState extends State<_DoctorsManagementPage> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';
  String _selectedSpecialtyId = 'all';
  String _doctorStatusFilter = 'Tất cả';
  bool _isMigratingLegacyContacts = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _migrateLegacyDoctorContacts() async {
    if (_isMigratingLegacyContacts) return;

    setState(() => _isMigratingLegacyContacts = true);

    try {
      final firestore = FirebaseFirestore.instance;

      final doctorSnapshot = await firestore.collection('doctors').get();

      final privateSnapshot = await firestore
          .collection('doctor_private')
          .get();

      if (!mounted) return;

      final privateByDoctorId = {
        for (final item in privateSnapshot.docs) item.id: item.data(),
      };

      final existingPrivateIds = privateSnapshot.docs
          .map((item) => item.id)
          .toSet();

      final legacyDoctors = doctorSnapshot.docs.where((doctor) {
        final data = doctor.data();
        return data.containsKey('phone') || data.containsKey('email');
      }).toList();

      if (legacyDoctors.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không còn dữ liệu liên hệ cũ cần chuyển.'),
          ),
        );
        return;
      }

      // Kiểm tra số điện thoại và email có bị xung đột không.
      final contactConflicts = <String>[];

      for (final doctor in legacyDoctors) {
        final oldData = doctor.data();

        final privateData = privateByDoctorId[doctor.id] ?? <String, dynamic>{};

        final oldPhone = oldData['phone']?.toString().trim() ?? '';

        final oldEmail = oldData['email']?.toString().trim() ?? '';

        final currentPhone = privateData['phone']?.toString().trim() ?? '';

        final currentEmail = privateData['email']?.toString().trim() ?? '';

        final conflictFields = <String>[];

        if (oldPhone.isNotEmpty &&
            currentPhone.isNotEmpty &&
            oldPhone != currentPhone) {
          conflictFields.add('Số điện thoại');
        }

        if (oldEmail.isNotEmpty &&
            currentEmail.isNotEmpty &&
            oldEmail != currentEmail) {
          conflictFields.add('Email');
        }

        if (conflictFields.isNotEmpty) {
          final doctorName = oldData['name']?.toString() ?? doctor.id;

          contactConflicts.add('$doctorName: ${conflictFields.join(', ')}');
        }
      }

      // Nếu có xung đột thì dừng, không thực hiện migration.
      if (contactConflicts.isNotEmpty) {
        if (!mounted) return;

        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Phát hiện dữ liệu không khớp'),
            content: SingleChildScrollView(
              child: Text(
                'Không thể tự động chuyển dữ liệu vì phát hiện '
                'thông tin liên hệ khác nhau giữa hai collection:\n\n'
                '${contactConflicts.join('\n')}\n\n'
                'Hãy kiểm tra và đối chiếu các thông tin này trước '
                'khi thực hiện chuyển dữ liệu.',
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Đã hiểu'),
              ),
            ],
          ),
        );

        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Chuyển dữ liệu liên hệ bác sĩ?'),
          content: Text(
            'Tìm thấy ${legacyDoctors.length} hồ sơ còn thông tin liên hệ cũ.\n\n'
            'Thông tin sẽ được sao chép sang doctor_private. '
            'Thông tin riêng đã tồn tại và có giá trị sẽ được giữ nguyên. '
            'Sau đó dữ liệu cũ sẽ được xóa khỏi doctors.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Đồng ý chuyển'),
            ),
          ],
        ),
      );

      if (!mounted || confirmed != true) return;

      var copiedPhone = 0;
      var copiedEmail = 0;
      var processedDoctors = 0;

      // Mỗi bác sĩ tối đa 2 thao tác ghi.
      // Chia nhóm 200 bác sĩ để không vượt giới hạn batch.
      const chunkSize = 200;

      for (var start = 0; start < legacyDoctors.length; start += chunkSize) {
        final end = (start + chunkSize < legacyDoctors.length)
            ? start + chunkSize
            : legacyDoctors.length;

        final batch = firestore.batch();

        for (final doctor in legacyDoctors.sublist(start, end)) {
          final oldData = doctor.data();
          final existingPrivate =
              privateByDoctorId[doctor.id] ?? <String, dynamic>{};

          final privatePayload = <String, dynamic>{};

          final oldPhone = oldData['phone']?.toString() ?? '';
          final oldEmail = oldData['email']?.toString() ?? '';

          final currentPhone =
              existingPrivate['phone']?.toString().trim() ?? '';
          final currentEmail =
              existingPrivate['email']?.toString().trim() ?? '';

          // Giữ dữ liệu riêng đã có giá trị.
          // Chỉ sao chép dữ liệu cũ khi trường riêng đang trống.
          if (oldData.containsKey('phone') && currentPhone.isEmpty) {
            privatePayload['phone'] = oldPhone;
            copiedPhone++;
          }

          if (oldData.containsKey('email') && currentEmail.isEmpty) {
            privatePayload['email'] = oldEmail;
            copiedEmail++;
          }

          if (privatePayload.isNotEmpty) {
            privatePayload['updatedAt'] = FieldValue.serverTimestamp();

            if (!existingPrivateIds.contains(doctor.id)) {
              privatePayload['createdAt'] = FieldValue.serverTimestamp();
            }

            batch.set(
              firestore.collection('doctor_private').doc(doctor.id),
              privatePayload,
              SetOptions(merge: true),
            );
          }

          // Xóa thông tin liên hệ khỏi hồ sơ công khai.
          final doctorUpdate = <String, dynamic>{};

          if (oldData.containsKey('phone')) {
            doctorUpdate['phone'] = FieldValue.delete();
          }

          if (oldData.containsKey('email')) {
            doctorUpdate['email'] = FieldValue.delete();
          }

          doctorUpdate['updatedAt'] = FieldValue.serverTimestamp();

          batch.update(doctor.reference, doctorUpdate);

          processedDoctors++;
        }

        await batch.commit();
      }

      // Kiểm tra lại dữ liệu sau khi di chuyển.
      final verification = await firestore.collection('doctors').get();

      final remaining = verification.docs.where((doctor) {
        final data = doctor.data();
        return data.containsKey('phone') || data.containsKey('email');
      }).length;

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã xử lý $processedDoctors bác sĩ. '
            'Sao chép $copiedPhone số điện thoại, '
            '$copiedEmail email. '
            'Còn $remaining hồ sơ chứa trường liên hệ cũ.',
          ),
          duration: const Duration(seconds: 8),
        ),
      );
    } on FirebaseException catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể chuyển dữ liệu: ${error.message ?? error.code}',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isMigratingLegacyContacts = false);
      }
    }
  }

  Future<void> _showDoctorDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? doctor,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> specialties,
  }) async {
    final data = doctor?.data() ?? <String, dynamic>{};

    // Đọc thông tin liên hệ riêng từ doctor_private.
    Map<String, dynamic> privateData = {};

    String accountEmailValue = '';

    if (doctor != null) {
      try {
        final firestore = FirebaseFirestore.instance;
        final privateSnapshot = await firestore
            .collection('doctor_private')
            .doc(doctor.id)
            .get();

        privateData = privateSnapshot.data() ?? {};

        final linkedAccounts = await firestore
            .collection('users')
            .where('doctorId', isEqualTo: doctor.id)
            .limit(2)
            .get();
        if (linkedAccounts.docs.length == 1) {
          accountEmailValue =
              linkedAccounts.docs.first.data()['email']?.toString() ?? '';
        }
      } on FirebaseException catch (error) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Không thể tải thông tin riêng của bác sĩ: ${error.message ?? error.code}',
            ),
          ),
        );
        return;
      }
    }

    final formKey = GlobalKey<FormState>();

    // Tạm hỗ trợ đọc dữ liệu cũ trong doctors trong thời gian chuyển đổi.
    var nameValue = data['name']?.toString() ?? '';

    var phoneValue =
        privateData['phone']?.toString() ?? data['phone']?.toString() ?? '';

    var emailValue =
        privateData['email']?.toString() ?? data['email']?.toString() ?? '';

    var descriptionValue = data['description']?.toString() ?? '';
    var titleValue = data['title']?.toString() ?? '';
    var educationValue = data['education']?.toString() ?? '';
    var photoValue = data['photoUrl']?.toString() ?? '';
    var experienceValue = data['yearsExperience']?.toString() ?? '';

    final activeSpecialties = specialties
        .where((item) => item.data()['isActive'] != false)
        .toList();

    final availableSpecialties = activeSpecialties.isNotEmpty
        ? activeSpecialties
        : specialties;

    String? selectedSpecialtyId = data['specialtyId']?.toString();

    if (!availableSpecialties.any((item) => item.id == selectedSpecialtyId)) {
      selectedSpecialtyId = availableSpecialties.isNotEmpty
          ? availableSpecialties.first.id
          : null;
    }

    bool isActive = data['isActive'] != false;

    // Kiểm tra widget còn tồn tại sau khi đọc Firestore.
    if (!mounted) return;

    var accountLinked = false;
    var accountLinkChanged = false;
    String? accountLinkNotice;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(doctor == null ? 'Thêm bác sĩ' : 'Cập nhật bác sĩ'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      initialValue: nameValue,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Họ tên bác sĩ *',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? 'Vui lòng nhập họ tên bác sĩ.'
                          : null,
                      onSaved: (value) => nameValue = value?.trim() ?? '',
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedSpecialtyId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Chuyên khoa *',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                      items: availableSpecialties.map((item) {
                        final specialtyName =
                            item.data()['name']?.toString() ?? 'Chưa có tên';

                        return DropdownMenuItem<String>(
                          value: item.id,
                          child: Text(
                            specialtyName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: availableSpecialties.isEmpty
                          ? null
                          : (value) {
                              setDialogState(() => selectedSpecialtyId = value);
                            },
                      validator: (value) => value == null
                          ? 'Hãy tạo chuyên khoa trước khi thêm bác sĩ.'
                          : null,
                    ),

                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: phoneValue,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Số điện thoại',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      onSaved: (value) {
                        phoneValue = value?.trim() ?? '';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: emailValue,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      onSaved: (value) {
                        emailValue = value?.trim() ?? '';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: accountEmailValue,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email đăng nhập tài khoản bác sĩ',
                        prefixIcon: Icon(Icons.verified_user_outlined),
                        helperText: 'Tài khoản cần đăng ký trong ứng dụng trước. Để trống nếu chưa liên kết.',
                      ),
                      onSaved: (value) {
                        accountEmailValue = value?.trim() ?? '';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: descriptionValue,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả / chức danh',
                        prefixIcon: Icon(Icons.notes_rounded),
                        alignLabelWithHint: true,
                      ),
                      onSaved: (value) {
                        descriptionValue = value?.trim() ?? '';
                      },
                    ),
                    TextFormField(
                      initialValue: titleValue,
                      decoration: const InputDecoration(labelText: 'Chức vụ'),
                      onSaved: (value) => titleValue = value?.trim() ?? '',
                    ),
                    TextFormField(
                      initialValue: educationValue,
                      decoration: const InputDecoration(
                        labelText: 'Trình độ học vấn',
                      ),
                      onSaved: (value) => educationValue = value?.trim() ?? '',
                    ),
                    TextFormField(
                      initialValue: photoValue,
                      decoration: const InputDecoration(
                        labelText: 'URL ảnh đại diện',
                      ),
                      onSaved: (value) => photoValue = value?.trim() ?? '',
                    ),
                    TextFormField(
                      initialValue: experienceValue,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Số năm kinh nghiệm',
                      ),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        final years = int.tryParse(text);
                        return text.isNotEmpty && (years == null || years < 0)
                            ? 'Nhập số nguyên không âm'
                            : null;
                      },
                      onSaved: (value) => experienceValue = value?.trim() ?? '',
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Đang hoạt động'),
                      value: isActive,
                      onChanged: (value) {
                        setDialogState(() => isActive = value);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;

                formKey.currentState!.save();

                final specialty = availableSpecialties.firstWhere(
                  (item) => item.id == selectedSpecialtyId,
                );

                final specialtyName =
                    specialty.data()['name']?.toString() ?? '';

                // Thông tin công khai: không lưu phone và email ở đây.
                final payload = <String, dynamic>{
                  'name': nameValue,
                  'specialtyId': specialty.id,
                  'specialty': specialtyName,
                  'description': descriptionValue,
                  'title': titleValue,
                  'education': educationValue,
                  'photoUrl': photoValue,
                  'yearsExperience': experienceValue.isEmpty
                      ? null
                      : int.parse(experienceValue),
                  'isActive': isActive,
                  'updatedAt': FieldValue.serverTimestamp(),
                };

                // Xóa hai trường liên hệ cũ khỏi doctors khi cập nhật.
                if (doctor != null) {
                  payload['phone'] = FieldValue.delete();
                  payload['email'] = FieldValue.delete();
                } else {
                  payload['createdAt'] = FieldValue.serverTimestamp();
                }

                // Thông tin riêng: chỉ lưu ở doctor_private.
                final privatePayload = <String, dynamic>{
                  'phone': phoneValue,
                  'email': emailValue,
                  'updatedAt': FieldValue.serverTimestamp(),
                };

                if (doctor == null) {
                  privatePayload['createdAt'] = FieldValue.serverTimestamp();
                }

                try {
                  final firestore = FirebaseFirestore.instance;
                  final doctorsCollection = firestore.collection('doctors');

                  // Lưu hồ sơ bác sĩ trước. Việc liên kết tài khoản là bước riêng,
                  // không được làm mất hồ sơ nếu email chưa có tài khoản đăng ký.
                  final doctorRef = doctor == null
                      ? doctorsCollection.doc()
                      : doctorsCollection.doc(doctor.id);
                  final privateRef = firestore
                      .collection('doctor_private')
                      .doc(doctorRef.id);

                  final profileBatch = firestore.batch();
                  profileBatch.set(doctorRef, payload, SetOptions(merge: true));
                  profileBatch.set(
                    privateRef,
                    privatePayload,
                    SetOptions(merge: true),
                  );
                  await profileBatch.commit();

                  // Chỉ liên kết tài khoản đã đăng ký sẵn. Không tìm thấy email
                  // hoặc gặp lỗi liên kết thì hồ sơ bác sĩ vẫn được lưu thành công.
                  try {
                    final currentLinkedAccounts = await firestore
                        .collection('users')
                        .where('doctorId', isEqualTo: doctorRef.id)
                        .limit(2)
                        .get();

                    if (currentLinkedAccounts.docs.length > 1) {
                      accountLinkNotice =
                          'Hồ sơ đã được lưu, nhưng đang có nhiều tài khoản liên kết. '
                          'Cần kiểm tra dữ liệu liên kết trước khi đổi tài khoản.';
                    } else if (accountEmailValue.isNotEmpty) {
                      final normalizedEmail = accountEmailValue.trim();
                      var targetAccounts = await firestore
                          .collection('users')
                          .where('email', isEqualTo: normalizedEmail)
                          .limit(2)
                          .get();

                      if (targetAccounts.docs.isEmpty &&
                          normalizedEmail.toLowerCase() != normalizedEmail) {
                        targetAccounts = await firestore
                            .collection('users')
                            .where(
                              'email',
                              isEqualTo: normalizedEmail.toLowerCase(),
                            )
                            .limit(2)
                            .get();
                      }

                      if (targetAccounts.docs.isEmpty) {
                        accountLinkNotice =
                            'Hồ sơ đã được lưu. Email đăng nhập này chưa có tài khoản '
                            'trong ứng dụng nên chưa thể liên kết; bác sĩ có thể đăng ký '
                            'sau và Admin liên kết lại.';
                      } else if (targetAccounts.docs.length > 1) {
                        accountLinkNotice =
                            'Hồ sơ đã được lưu, nhưng có nhiều tài khoản dùng email này. '
                            'Không thể xác định tài khoản cần liên kết.';
                      } else {
                        final targetAccount = targetAccounts.docs.first;
                        final targetData = targetAccount.data();
                        final targetRole =
                            targetData['role']?.toString() ?? 'patient';
                        final targetDoctorId =
                            targetData['doctorId']?.toString() ?? '';

                        if (targetRole != 'patient' && targetRole != 'doctor') {
                          accountLinkNotice =
                              'Hồ sơ đã được lưu, nhưng tài khoản đích không có '
                              'vai trò phù hợp để liên kết.';
                        } else if (targetRole == 'doctor' &&
                            targetDoctorId.isNotEmpty &&
                            targetDoctorId != doctorRef.id) {
                          accountLinkNotice =
                              'Hồ sơ đã được lưu, nhưng tài khoản này đang liên kết '
                              'với hồ sơ bác sĩ khác.';
                        } else {
                          final linkBatch = firestore.batch();
                          if (currentLinkedAccounts.docs.isNotEmpty &&
                              currentLinkedAccounts.docs.first.id !=
                                  targetAccount.id) {
                            final oldAccount = currentLinkedAccounts.docs.first;
                            if (oldAccount.data()['role']?.toString() !=
                                'doctor') {
                              accountLinkNotice =
                                  'Hồ sơ đã được lưu, nhưng liên kết cũ không hợp lệ. '
                                  'Tài khoản mới chưa được liên kết.';
                            } else {
                              linkBatch.update(oldAccount.reference, {
                                'role': 'patient',
                                'doctorId': FieldValue.delete(),
                                'updatedAt': FieldValue.serverTimestamp(),
                              });
                            }
                          }

                          if (accountLinkNotice == null) {
                            linkBatch.update(targetAccount.reference, {
                              'role': 'doctor',
                              'doctorId': doctorRef.id,
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            await linkBatch.commit();
                            accountLinked = true;
                            accountLinkChanged = true;
                          }
                        }
                      }
                    } else if (currentLinkedAccounts.docs.isNotEmpty) {
                      // Để trống email không tự ý gỡ liên kết hiện có.
                      accountLinked = true;
                    }
                  } on FirebaseException catch (linkError) {
                    accountLinkNotice =
                        'Hồ sơ đã được lưu nhưng chưa liên kết được tài khoản: '
                        '${linkError.message ?? linkError.code}';
                  }

                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext, true);
                  }
                } on FirebaseException catch (error) {
                  if (!dialogContext.mounted) return;

                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Không thể lưu bác sĩ: ${error.message ?? error.code}',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      final message = accountLinked
          ? (accountLinkChanged
                ? 'Đã lưu hồ sơ và liên kết tài khoản bác sĩ.'
                : (doctor == null
                      ? 'Đã thêm hồ sơ bác sĩ và liên kết tài khoản.'
                      : 'Đã cập nhật hồ sơ bác sĩ. Tài khoản đang được liên kết giữ nguyên.'))
          : (doctor == null
                ? 'Đã thêm hồ sơ bác sĩ. Chưa liên kết tài khoản đăng nhập.'
                : 'Đã cập nhật hồ sơ bác sĩ. Chưa có tài khoản bác sĩ được liên kết.');
      final fullMessage = accountLinkNotice == null
          ? message
          : '$message\n$accountLinkNotice';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(fullMessage),
          duration: const Duration(seconds: 9),
        ),
      );
    }
  }

  Future<void> _deleteDoctor(
    QueryDocumentSnapshot<Map<String, dynamic>> doctor,
  ) async {
    final name = doctor.data()['name']?.toString() ?? 'bác sĩ này';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa bác sĩ?'),
        content: Text(
          'Mày có chắc muốn xóa $name khỏi danh sách bác sĩ? Thông tin lịch hẹn cũ vẫn được giữ lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Không'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final firestore = FirebaseFirestore.instance;
      final linkedAccounts = await firestore
          .collection('users')
          .where('doctorId', isEqualTo: doctor.id)
          .get();
      final batch = firestore.batch();

      // Gỡ vai trò bác sĩ trước khi xóa hồ sơ để tài khoản không bị mồ côi.
      for (final account in linkedAccounts.docs) {
        if (account.data()['role']?.toString() == 'doctor') {
          batch.update(account.reference, {
            'role': 'patient',
            'doctorId': FieldValue.delete(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }

      batch.delete(firestore.collection('doctors').doc(doctor.id));
      batch.delete(firestore.collection('doctor_private').doc(doctor.id));

      await batch.commit();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa bác sĩ.')));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('specialties').snapshots(),
      builder: (context, specialtySnapshot) {
        final specialties = specialtySnapshot.data?.docs ?? [];
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('doctors').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _ErrorPanel(
                message: 'Không tải được danh sách bác sĩ: ${snapshot.error}',
              );
            }
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('doctor_private')
                  .snapshots(),
              builder: (context, privateSnapshot) {
                if (privateSnapshot.connectionState ==
                        ConnectionState.waiting &&
                    !privateSnapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (privateSnapshot.hasError) {
                  return _ErrorPanel(
                    message:
                        'Không tải được thông tin liên hệ bác sĩ: ${privateSnapshot.error}',
                  );
                }

                final privateByDoctorId = {
                  for (final privateDoc in privateSnapshot.data?.docs ?? [])
                    privateDoc.id: privateDoc.data(),
                };
                final allDoctors = snapshot.data?.docs ?? [];
                final specialtyNameById = <String, String>{
                  for (final item in specialties)
                    item.id: item.data()['name']?.toString() ?? 'Chuyên khoa',
                };
                final search = _search.trim().toLowerCase();
                final visibleDoctors =
                    allDoctors.where((doc) {
                      final data = doc.data();
                      final privateData =
                          privateByDoctorId[doc.id] ?? <String, dynamic>{};
                      final specialtyId = data['specialtyId']?.toString() ?? '';
                      final specialtyName =
                          specialtyNameById[specialtyId] ??
                          data['specialty']?.toString() ??
                          'Chưa phân chuyên khoa';
                      final phone = privateData['phone']?.toString() ?? '';
                      final email = privateData['email']?.toString() ?? '';
                      final name = data['name']?.toString() ?? '';
                      final isActive = data['isActive'] != false;
                      final matchesSearch =
                          search.isEmpty ||
                          name.toLowerCase().contains(search) ||
                          specialtyName.toLowerCase().contains(search) ||
                          phone.toLowerCase().contains(search) ||
                          email.toLowerCase().contains(search);
                      final matchesSpecialty =
                          _selectedSpecialtyId == 'all' ||
                          (_selectedSpecialtyId == '__unassigned__'
                              ? specialtyId.isEmpty
                              : specialtyId == _selectedSpecialtyId);
                      final matchesStatus =
                          _doctorStatusFilter == 'Tất cả' ||
                          (_doctorStatusFilter == 'Đang hoạt động'
                              ? isActive
                              : !isActive);
                      return matchesSearch && matchesSpecialty && matchesStatus;
                    }).toList()..sort(
                      (a, b) => (a.data()['name']?.toString() ?? '')
                          .toLowerCase()
                          .compareTo(
                            (b.data()['name']?.toString() ?? '').toLowerCase(),
                          ),
                    );

                final activeCount = allDoctors
                    .where((doc) => doc.data()['isActive'] != false)
                    .length;
                final inactiveCount = allDoctors.length - activeCount;
                final unassignedCount = allDoctors
                    .where(
                      (doc) =>
                          (doc.data()['specialtyId']?.toString() ?? '').isEmpty,
                    )
                    .length;

                final groups =
                    <
                      String,
                      List<QueryDocumentSnapshot<Map<String, dynamic>>>
                    >{};
                final groupLabels = <String, String>{};
                for (final doctor in visibleDoctors) {
                  final data = doctor.data();
                  final specialtyId = data['specialtyId']?.toString() ?? '';
                  final legacyName = data['specialty']?.toString().trim() ?? '';
                  final groupKey = specialtyId.isNotEmpty
                      ? specialtyId
                      : (legacyName.isNotEmpty
                            ? 'legacy:$legacyName'
                            : '__unassigned__');
                  final groupName =
                      specialtyNameById[specialtyId] ??
                      (legacyName.isNotEmpty
                          ? legacyName
                          : 'Chưa phân chuyên khoa');
                  groupLabels[groupKey] = groupName;
                  groups.putIfAbsent(groupKey, () => []).add(doctor);
                }
                final sortedGroupKeys = groups.keys.toList()
                  ..sort(
                    (a, b) => (groupLabels[a] ?? '').toLowerCase().compareTo(
                      (groupLabels[b] ?? '').toLowerCase(),
                    ),
                  );
                final width = MediaQuery.sizeOf(context).width;
                final pagePadding = width < 620 ? 16.0 : 26.0;

                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    pagePadding,
                    22,
                    pagePadding,
                    36,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.all(width < 620 ? 20 : 26),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFF123F45),
                                  Color(0xFF087F8C),
                                  Color(0xFF169A98),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x1C087F8C),
                                  blurRadius: 22,
                                  offset: Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'DANH BẠ CHUYÊN MÔN',
                                        style: TextStyle(
                                          color: Color(0xFFC7EAE3),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.5,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'Quản lý bác sĩ',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: width < 620 ? 23 : 28,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      const Text(
                                        'Tổ chức đội ngũ theo chuyên khoa, theo dõi trạng thái hành nghề và cập nhật hồ sơ chuyên môn.',
                                        style: TextStyle(
                                          color: Color(0xFFE0F1EE),
                                          height: 1.45,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (width >= 560) ...[
                                  const SizedBox(width: 16),
                                  Container(
                                    width: 76,
                                    height: 76,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.13,
                                      ),
                                      borderRadius: BorderRadius.circular(22),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.18,
                                        ),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.medical_services_rounded,
                                      color: Colors.white,
                                      size: 38,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _AdminManagementMetric(
                                label: 'Tổng bác sĩ',
                                value: '${allDoctors.length}',
                                helper: 'Hồ sơ trong hệ thống',
                                icon: Icons.groups_2_rounded,
                                accent: const Color(0xFF087F8C),
                              ),
                              _AdminManagementMetric(
                                label: 'Đang hoạt động',
                                value: '$activeCount',
                                helper: 'Có thể phân lịch khám',
                                icon: Icons.verified_user_rounded,
                                accent: const Color(0xFF299568),
                              ),
                              _AdminManagementMetric(
                                label: 'Ngừng hoạt động',
                                value: '$inactiveCount',
                                helper: 'Không nhận lịch mới',
                                icon: Icons.pause_circle_outline_rounded,
                                accent: const Color(0xFFD18B32),
                              ),
                              _AdminManagementMetric(
                                label: 'Chuyên khoa',
                                value: '${specialties.length}',
                                helper:
                                    '$unassignedCount bác sĩ chưa gán ngành',
                                icon: Icons.category_rounded,
                                accent: const Color(0xFF805AB5),
                              ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              const Text(
                                'Đội ngũ theo chuyên khoa',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: _adminInk,
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: specialties.isEmpty
                                        ? null
                                        : () => _showDoctorDialog(
                                            specialties: specialties,
                                          ),
                                    icon: const Icon(
                                      Icons.person_add_alt_1_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Thêm bác sĩ'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _isMigratingLegacyContacts
                                        ? null
                                        : _migrateLegacyDoctorContacts,
                                    icon: _isMigratingLegacyContacts
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.sync_alt_rounded,
                                            size: 18,
                                          ),
                                    label: Text(
                                      _isMigratingLegacyContacts
                                          ? 'Đang chuyển...'
                                          : 'Chuyển dữ liệu liên hệ cũ',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(color: _adminBorder),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                TextField(
                                  controller: _searchController,
                                  onChanged: (value) =>
                                      setState(() => _search = value),
                                  decoration: InputDecoration(
                                    hintText: 'Tìm bác sĩ theo tên, chuyên khoa, email hoặc điện thoại',
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                    ),
                                    filled: true,
                                    fillColor: _adminBackground,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'Chuyên khoa',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: _adminInk,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ChoiceChip(
                                      label: Text(
                                        'Tất cả · ${allDoctors.length}',
                                      ),
                                      selected: _selectedSpecialtyId == 'all',
                                      onSelected: (_) => setState(
                                        () => _selectedSpecialtyId = 'all',
                                      ),
                                    ),
                                    ...specialties.map((specialty) {
                                      final count = allDoctors
                                          .where(
                                            (doc) =>
                                                doc
                                                    .data()['specialtyId']
                                                    ?.toString() ==
                                                specialty.id,
                                          )
                                          .length;
                                      return ChoiceChip(
                                        label: Text(
                                          '${specialty.data()['name'] ?? 'Chuyên khoa'} · $count',
                                        ),
                                        selected:
                                            _selectedSpecialtyId ==
                                            specialty.id,
                                        onSelected: (_) => setState(
                                          () => _selectedSpecialtyId =
                                              specialty.id,
                                        ),
                                      );
                                    }),
                                    if (unassignedCount > 0)
                                      ChoiceChip(
                                        label: Text(
                                          'Chưa phân ngành · $unassignedCount',
                                        ),
                                        selected:
                                            _selectedSpecialtyId ==
                                            '__unassigned__',
                                        onSelected: (_) => setState(
                                          () => _selectedSpecialtyId =
                                              '__unassigned__',
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Trạng thái hồ sơ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: _adminInk,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children:
                                      [
                                            'Tất cả',
                                            'Đang hoạt động',
                                            'Ngừng hoạt động',
                                          ]
                                          .map(
                                            (status) => ChoiceChip(
                                              label: Text(status),
                                              selected:
                                                  _doctorStatusFilter == status,
                                              onSelected: (_) => setState(
                                                () => _doctorStatusFilter =
                                                    status,
                                              ),
                                            ),
                                          )
                                          .toList(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (specialtySnapshot.hasError)
                            _ErrorPanel(
                              message:
                                  'Không tải được chuyên khoa: ${specialtySnapshot.error}',
                            )
                          else if (specialties.isEmpty)
                            const _EmptyPanel(
                              title: 'Chưa có chuyên khoa',
                              message: 'Hãy tạo chuyên khoa trước khi phân công bác sĩ.',
                              icon: Icons.category_outlined,
                            )
                          else if (allDoctors.isEmpty)
                            const _EmptyPanel(
                              title: 'Chưa có bác sĩ',
                              message: 'Tạo hồ sơ bác sĩ đầu tiên để bắt đầu xây dựng đội ngũ.',
                              icon: Icons.medical_services_outlined,
                            )
                          else if (visibleDoctors.isEmpty)
                            const _EmptyPanel(
                              title: 'Không tìm thấy bác sĩ',
                              message: 'Thử thay đổi từ khóa, chuyên khoa hoặc trạng thái hồ sơ.',
                              icon: Icons.search_off_rounded,
                            )
                          else
                            ...sortedGroupKeys.map((groupKey) {
                              final groupDoctors = groups[groupKey]!;
                              final groupActive = groupDoctors
                                  .where(
                                    (doc) => doc.data()['isActive'] != false,
                                  )
                                  .length;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  border: Border.all(color: _adminBorder),
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x060B4F4D),
                                      blurRadius: 14,
                                      offset: Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 42,
                                          height: 42,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFDDF0EA),
                                            borderRadius: BorderRadius.circular(
                                              13,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.medical_services_rounded,
                                            color: _adminPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                groupLabels[groupKey] ??
                                                    'Chuyên khoa',
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w900,
                                                  color: _adminInk,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                '${groupDoctors.length} bác sĩ · $groupActive đang hoạt động',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.black54,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        _StatusBadge(
                                          status: '$groupActive đang hoạt động',
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        final cardWidth =
                                            constraints.maxWidth >= 760
                                            ? 340.0
                                            : (constraints.maxWidth >= 520
                                                  ? 300.0
                                                  : constraints.maxWidth);
                                        return Wrap(
                                          spacing: 12,
                                          runSpacing: 12,
                                          children: groupDoctors.map((doctor) {
                                            final data = doctor.data();
                                            final privateData =
                                                privateByDoctorId[doctor.id] ??
                                                <String, dynamic>{};
                                            final name =
                                                data['name']?.toString() ??
                                                'Chưa có tên';
                                            final phone =
                                                privateData['phone']
                                                    ?.toString() ??
                                                data['phone']?.toString() ??
                                                '';
                                            final email =
                                                privateData['email']
                                                    ?.toString() ??
                                                data['email']?.toString() ??
                                                '';
                                            final active =
                                                data['isActive'] != false;
                                            return SizedBox(
                                              width: cardWidth,
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  15,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFFFAFCFB,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(17),
                                                  border: Border.all(
                                                    color: _adminBorder,
                                                  ),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        CircleAvatar(
                                                          radius: 23,
                                                          backgroundColor:
                                                              const Color(
                                                                0xFFDDF3F2,
                                                              ),
                                                          foregroundColor:
                                                              _adminPrimary,
                                                          child: Text(
                                                            name.isEmpty
                                                                ? '?'
                                                                : name
                                                                      .substring(
                                                                        0,
                                                                        1,
                                                                      )
                                                                      .toUpperCase(),
                                                            style:
                                                                const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w900,
                                                                ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 10,
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            name,
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w900,
                                                                  color:
                                                                      _adminInk,
                                                                  fontSize: 14,
                                                                ),
                                                          ),
                                                        ),
                                                        _StatusBadge(
                                                          status: active
                                                              ? 'Hoạt động'
                                                              : 'Tạm ngưng',
                                                        ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 12),
                                                    if (phone.isNotEmpty)
                                                      _InfoItem(
                                                        icon: Icons
                                                            .phone_outlined,
                                                        text: phone,
                                                      ),
                                                    if (email.isNotEmpty) ...[
                                                      const SizedBox(height: 7),
                                                      _InfoItem(
                                                        icon: Icons
                                                            .mail_outline_rounded,
                                                        text: email,
                                                      ),
                                                    ],
                                                    if (phone.isEmpty &&
                                                        email.isEmpty)
                                                      const Text(
                                                        'Chưa cập nhật thông tin liên hệ riêng.',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: Colors.black45,
                                                          fontStyle:
                                                              FontStyle.italic,
                                                        ),
                                                      ),
                                                    const SizedBox(height: 13),
                                                    Wrap(
                                                      spacing: 8,
                                                      runSpacing: 8,
                                                      children: [
                                                        OutlinedButton.icon(
                                                          onPressed: () =>
                                                              _showDoctorDialog(
                                                                doctor: doctor,
                                                                specialties:
                                                                    specialties,
                                                              ),
                                                          icon: const Icon(
                                                            Icons.edit_outlined,
                                                            size: 16,
                                                          ),
                                                          label: const Text(
                                                            'Chỉnh sửa',
                                                          ),
                                                        ),
                                                        OutlinedButton.icon(
                                                          onPressed: () =>
                                                              _deleteDoctor(
                                                                doctor,
                                                              ),
                                                          icon: const Icon(
                                                            Icons
                                                                .delete_outline_rounded,
                                                            size: 16,
                                                          ),
                                                          label: const Text(
                                                            'Xóa',
                                                          ),
                                                          style:
                                                              OutlinedButton.styleFrom(
                                                                foregroundColor:
                                                                    Colors.red,
                                                              ),
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

// ============================================================
// QUẢN LÝ CHUYÊN KHOA - CRUD FIRESTORE
// ============================================================

class _SpecialtiesManagementPage extends StatefulWidget {
  const _SpecialtiesManagementPage();

  @override
  State<_SpecialtiesManagementPage> createState() =>
      _SpecialtiesManagementPageState();
}

class _SpecialtiesManagementPageState
    extends State<_SpecialtiesManagementPage> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showSpecialtyDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? specialty,
  }) async {
    final data = specialty?.data() ?? <String, dynamic>{};
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(
      text: data['name']?.toString() ?? '',
    );
    final descriptionController = TextEditingController(
      text: data['description']?.toString() ?? '',
    );
    bool isActive = data['isActive'] != false;

    // Kiểm tra widget còn tồn tại sau thao tác await.
    if (!mounted) return;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(
            specialty == null ? 'Thêm chuyên khoa' : 'Cập nhật chuyên khoa',
          ),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Tên chuyên khoa *',
                      prefixIcon: Icon(Icons.category_outlined),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Vui lòng nhập tên chuyên khoa.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descriptionController,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Mô tả',
                      prefixIcon: Icon(Icons.notes_rounded),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Đang hoạt động'),
                    value: isActive,
                    onChanged: (value) =>
                        setDialogState(() => isActive = value),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final name = nameController.text.trim();
                try {
                  final collection = FirebaseFirestore.instance.collection(
                    'specialties',
                  );
                  final duplicate = await collection
                      .where('name', isEqualTo: name)
                      .limit(2)
                      .get();
                  final hasOtherDuplicate = duplicate.docs.any(
                    (doc) => doc.id != specialty?.id,
                  );
                  if (hasOtherDuplicate) {
                    if (!dialogContext.mounted) return;
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      const SnackBar(
                        content: Text('Tên chuyên khoa này đã tồn tại.'),
                      ),
                    );
                    return;
                  }
                  final payload = <String, dynamic>{
                    'name': name,
                    'description': descriptionController.text.trim(),
                    'isActive': isActive,
                    'updatedAt': FieldValue.serverTimestamp(),
                  };
                  if (specialty == null) {
                    payload['createdAt'] = FieldValue.serverTimestamp();
                    await collection.add(payload);
                  } else {
                    await collection.doc(specialty.id).update(payload);
                  }
                  if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                } on FirebaseException catch (error) {
                  if (!dialogContext.mounted) return;
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Không thể lưu chuyên khoa: ${error.message ?? error.code}',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    nameController.dispose();
    descriptionController.dispose();
    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            specialty == null
                ? 'Đã thêm chuyên khoa.'
                : 'Đã cập nhật chuyên khoa.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteSpecialty(
    QueryDocumentSnapshot<Map<String, dynamic>> specialty,
  ) async {
    final name = specialty.data()['name']?.toString() ?? 'chuyên khoa này';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa chuyên khoa?'),
        content: Text(
          'Mày có chắc muốn xóa $name? Chuyên khoa đang có bác sĩ phụ trách không thể xóa. Mày có thể chuyển sang trạng thái ngừng hoạt động.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Không'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      final doctors = FirebaseFirestore.instance.collection('doctors');
      final linkedById = await doctors
          .where('specialtyId', isEqualTo: specialty.id)
          .limit(1)
          .get();
      final linkedByName = await doctors
          .where('specialty', isEqualTo: name)
          .limit(1)
          .get();
      if (linkedById.docs.isNotEmpty || linkedByName.docs.isNotEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể xóa vì chuyên khoa đang được gán cho bác sĩ. Hãy đặt trạng thái ngừng hoạt động thay thế.',
            ),
          ),
        );
        return;
      }
      await FirebaseFirestore.instance
          .collection('specialties')
          .doc(specialty.id)
          .delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa chuyên khoa.')));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('specialties').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return _ErrorPanel(
            message: 'Không tải được chuyên khoa: ${snapshot.error}',
          );
        }
        final specialties =
            (snapshot.data?.docs ?? []).where((doc) {
              final name = doc.data()['name']?.toString() ?? '';
              final description = doc.data()['description']?.toString() ?? '';
              return _search.isEmpty ||
                  name.toLowerCase().contains(_search.toLowerCase()) ||
                  description.toLowerCase().contains(_search.toLowerCase());
            }).toList()..sort(
              (a, b) =>
                  (a.data()['name']?.toString() ?? '').toLowerCase().compareTo(
                    (b.data()['name']?.toString() ?? '').toLowerCase(),
                  ),
            );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quản lý chuyên khoa',
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Quản lý danh mục chuyên khoa của phòng khám.',
                            style: TextStyle(color: Colors.black54),
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: () => _showSpecialtyDialog(),
                        icon: const Icon(Icons.add),
                        label: const Text('Thêm chuyên khoa'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _search = value),
                    decoration: InputDecoration(
                      hintText: 'Tìm tên hoặc mô tả chuyên khoa',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (specialties.isEmpty)
                    const _EmptyPanel(
                      title: 'Chưa có chuyên khoa',
                      message: 'Thêm các chuyên khoa như Tim mạch, Nhi khoa, Nha khoa, Da liễu và Mắt.',
                      icon: Icons.category_outlined,
                    )
                  else
                    ...specialties.map((specialty) {
                      final data = specialty.data();
                      final name = data['name']?.toString() ?? 'Chưa có tên';
                      final description = data['description']?.toString() ?? '';
                      final active = data['isActive'] != false;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE7ECEF)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: const Color(0xFFDDF3F2),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.category_rounded,
                                color: _adminPrimary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (description.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      description,
                                      style: const TextStyle(
                                        color: Colors.black54,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 6),
                                  Text(
                                    active
                                        ? 'Đang hoạt động'
                                        : 'Ngừng hoạt động',
                                    style: TextStyle(
                                      color: active
                                          ? const Color(0xFF299568)
                                          : Colors.red,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Thao tác',
                              onSelected: (value) {
                                if (value == 'edit') {
                                  _showSpecialtyDialog(specialty: specialty);
                                }
                                if (value == 'delete') {
                                  _deleteSpecialty(specialty);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(Icons.edit_outlined),
                                    title: Text('Chỉnh sửa'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    title: Text('Xóa'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// QUẢN LÝ LỊCH LÀM VIỆC BÁC SĨ
// ============================================================

class _DoctorScheduleManagementPage extends StatefulWidget {
  const _DoctorScheduleManagementPage();

  @override
  State<_DoctorScheduleManagementPage> createState() =>
      _DoctorScheduleManagementPageState();
}

class _DoctorScheduleManagementPageState
    extends State<_DoctorScheduleManagementPage> {
  String _doctorFilterId = 'all';
  String _scheduleStatusFilter = 'Tất cả';
  String _scheduleDateFilter = 'Tất cả';

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  String _dateLabel(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  TimeOfDay _parseTime(String? value, TimeOfDay fallback) {
    if (value == null || !value.contains(':')) return fallback;
    final parts = value.split(':');
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return fallback;
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> _showScheduleDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? schedule,
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> doctors,
  }) async {
    final scheduleDoctorId = schedule?.data()['doctorId']?.toString();
    final activeDoctors = doctors
        .where(
          (doc) =>
              doc.data()['isActive'] != false || doc.id == scheduleDoctorId,
        )
        .toList();
    if (activeDoctors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Hãy tạo ít nhất một bác sĩ đang hoạt động trước.'),
        ),
      );
      return;
    }

    final data = schedule?.data() ?? <String, dynamic>{};
    String selectedDoctorId =
        data['doctorId']?.toString() ?? activeDoctors.first.id;
    if (!activeDoctors.any((doc) => doc.id == selectedDoctorId)) {
      selectedDoctorId = activeDoctors.first.id;
    }
    final now = DateTime.now();
    DateTime selectedDate = DateTime(now.year, now.month, now.day);
    final storedDateKey = data['dateKey']?.toString();
    if (storedDateKey != null && storedDateKey.contains('-')) {
      final parts = storedDateKey.split('-');
      if (parts.length == 3) {
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) {
          selectedDate = DateTime(y, m, d);
        }
      }
    }

    TimeOfDay startTime = _parseTime(
      data['startTime']?.toString(),
      const TimeOfDay(hour: 8, minute: 0),
    );
    TimeOfDay endTime = _parseTime(
      data['endTime']?.toString(),
      const TimeOfDay(hour: 17, minute: 0),
    );
    TimeOfDay breakStart = _parseTime(
      data['breakStart']?.toString(),
      const TimeOfDay(hour: 12, minute: 0),
    );
    TimeOfDay breakEnd = _parseTime(
      data['breakEnd']?.toString(),
      const TimeOfDay(hour: 13, minute: 0),
    );
    bool hasBreak =
        (data['breakStart']?.toString().isNotEmpty ?? false) &&
        (data['breakEnd']?.toString().isNotEmpty ?? false);
    bool isActive = data['isActive'] != false;
    int slotDuration = (data['slotDurationMinutes'] as num?)?.toInt() ?? 30;
    int capacityPerSlot = (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> pickDate() async {
            final today = DateTime.now();
            final minDate = schedule == null
                ? DateTime(today.year, today.month, today.day)
                : DateTime(2020, 1, 1);
            final picked = await showDatePicker(
              context: dialogContext,
              initialDate: selectedDate.isBefore(minDate)
                  ? minDate
                  : selectedDate,
              firstDate: minDate,
              lastDate: DateTime(today.year + 2, today.month, today.day),
              helpText: 'Chọn ngày làm việc',
            );
            if (picked != null) setDialogState(() => selectedDate = picked);
          }

          Future<void> pickTime(
            TimeOfDay current,
            ValueChanged<TimeOfDay> update,
          ) async {
            final picked = await showTimePicker(
              context: dialogContext,
              initialTime: current,
            );
            if (picked != null) setDialogState(() => update(picked));
          }

          final selectedDoctor = activeDoctors.firstWhere(
            (doc) => doc.id == selectedDoctorId,
          );
          final doctorData = selectedDoctor.data();
          final startLabel = _formatTime(startTime);
          final endLabel = _formatTime(endTime);
          final breakStartLabel = _formatTime(breakStart);
          final breakEndLabel = _formatTime(breakEnd);

          return AlertDialog(
            title: Text(
              schedule == null ? 'Thêm lịch làm việc' : 'Sửa lịch làm việc',
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedDoctorId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Bác sĩ',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      items: activeDoctors
                          .map(
                            (doc) => DropdownMenuItem<String>(
                              value: doc.id,
                              child: Text(
                                doc.data()['name']?.toString() ?? 'Bác sĩ',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: schedule == null
                          ? (value) {
                              if (value != null) {
                                setDialogState(() => selectedDoctorId = value);
                              }
                            }
                          : null,
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: schedule == null ? pickDate : null,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text('Ngày làm việc: ${_dateLabel(selectedDate)}'),
                    ),
                    if (schedule != null)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'Không đổi ngày của lịch đang sửa để giữ đúng mã lịch trong Firestore.',
                          style: TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                      ),
                    const SizedBox(height: 14),
                    const Text(
                      'Thời gian làm việc',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              pickTime(startTime, (value) => startTime = value),
                          icon: const Icon(Icons.login),
                          label: Text('Bắt đầu $startLabel'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              pickTime(endTime, (value) => endTime = value),
                          icon: const Icon(Icons.logout),
                          label: Text('Kết thúc $endLabel'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Có giờ nghỉ giữa ca'),
                      value: hasBreak,
                      onChanged: (value) =>
                          setDialogState(() => hasBreak = value),
                    ),
                    if (hasBreak)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => pickTime(
                              breakStart,
                              (value) => breakStart = value,
                            ),
                            icon: const Icon(Icons.free_breakfast_outlined),
                            label: Text('Nghỉ từ $breakStartLabel'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                pickTime(breakEnd, (value) => breakEnd = value),
                            icon: const Icon(Icons.more_time),
                            label: Text('Nghỉ đến $breakEndLabel'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int>(
                      initialValue: slotDuration,
                      decoration: const InputDecoration(
                        labelText: 'Thời lượng mỗi lượt khám',
                        prefixIcon: Icon(Icons.timer_outlined),
                      ),
                      items: const [15, 20, 30, 45, 60]
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text('$value phút'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => slotDuration = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: capacityPerSlot,
                      decoration: const InputDecoration(
                        labelText: 'Sức chứa mỗi khung giờ',
                        prefixIcon: Icon(Icons.groups_outlined),
                      ),
                      items: const [1, 3, 5, 8, 10, 15, 20]
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text('$value bệnh nhân'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => capacityPerSlot = value);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cho phép bệnh nhân đặt lịch'),
                      value: isActive,
                      onChanged: (value) =>
                          setDialogState(() => isActive = value),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Bác sĩ: ${doctorData['name'] ?? ''} · ${doctorData['specialty'] ?? ''}',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Đóng'),
              ),
              FilledButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        final startMinutes = _minutes(startTime);
                        final endMinutes = _minutes(endTime);
                        final breakStartMinutes = _minutes(breakStart);
                        final breakEndMinutes = _minutes(breakEnd);
                        if (startMinutes >= endMinutes) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Giờ kết thúc phải sau giờ bắt đầu.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (hasBreak &&
                            (breakStartMinutes < startMinutes ||
                                breakEndMinutes > endMinutes ||
                                breakStartMinutes >= breakEndMinutes)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Khoảng nghỉ phải nằm trong ca và giờ nghỉ kết thúc phải sau giờ bắt đầu.',
                              ),
                            ),
                          );
                          return;
                        }

                        setDialogState(() => isSaving = true);
                        try {
                          final dateKey = _dateKey(selectedDate);
                          final scheduleId = '${selectedDoctorId}_$dateKey';
                          final scheduleRef =
                              schedule?.reference ??
                              FirebaseFirestore.instance
                                  .collection('doctor_schedules')
                                  .doc(scheduleId);
                          final existing = await scheduleRef.get();
                          if (schedule == null && existing.exists) {
                            throw StateError(
                              'Bác sĩ đã có lịch trong ngày này. Hãy chọn lịch đó để chỉnh sửa.',
                            );
                          }

                          if (schedule != null) {
                            final bookings = await FirebaseFirestore.instance
                                .collection('appointments')
                                .where('scheduleId', isEqualTo: schedule.id)
                                .get();
                            final hasActiveBookings = bookings.docs.any(
                              (doc) =>
                                  doc.data()['status'] != 'Đã hủy' &&
                                  doc.data()['status'] != 'Từ chối',
                            );
                            final old = schedule.data();
                            final scheduleChanged =
                                old['startTime'] != startLabel ||
                                old['endTime'] != endLabel ||
                                old['breakStart'] !=
                                    (hasBreak ? breakStartLabel : '') ||
                                old['breakEnd'] !=
                                    (hasBreak ? breakEndLabel : '') ||
                                old['slotDurationMinutes'] != slotDuration ||
                                ((old['capacityPerSlot'] as num?)?.toInt() ??
                                        5) !=
                                    capacityPerSlot;
                            if (hasActiveBookings && scheduleChanged) {
                              throw StateError(
                                'Không thể đổi khung giờ vì ngày này đã có lịch hẹn. Hãy giữ giờ hiện tại hoặc ngừng nhận lịch.',
                              );
                            }
                          }

                          final validSlots = generateScheduleSlots(
                            startTime: startLabel,
                            endTime: endLabel,
                            breakStart: hasBreak ? breakStartLabel : '',
                            breakEnd: hasBreak ? breakEndLabel : '',
                            slotDurationMinutes: slotDuration,
                          );

                          if (validSlots.isEmpty) {
                            throw StateError(
                              'Không tạo được khung giờ khám hợp lệ.',
                            );
                          }

                          await scheduleRef.set({
                            'doctorId': selectedDoctorId,
                            'doctorName': doctorData['name']?.toString() ?? '',
                            'specialtyId':
                                doctorData['specialtyId']?.toString() ?? '',
                            'specialty':
                                doctorData['specialty']?.toString() ?? '',
                            'dateKey': dateKey,
                            'date': _dateLabel(selectedDate),
                            'startTime': startLabel,
                            'endTime': endLabel,
                            'breakStart': hasBreak ? breakStartLabel : '',
                            'breakEnd': hasBreak ? breakEndLabel : '',
                            'slotDurationMinutes': slotDuration,
                            'capacityPerSlot': capacityPerSlot,
                            'validSlots': validSlots,
                            'isActive': isActive,
                            'createdAt': existing.exists
                                ? ((existing.data() ??
                                          <String, dynamic>{})['createdAt'] ??
                                      FieldValue.serverTimestamp())
                                : FieldValue.serverTimestamp(),
                            'updatedAt': FieldValue.serverTimestamp(),
                          }, SetOptions(merge: true));

                          if (!mounted || !dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                schedule == null
                                    ? 'Đã tạo lịch làm việc.'
                                    : 'Đã cập nhật lịch làm việc.',
                              ),
                            ),
                          );
                        } on FirebaseException catch (error) {
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể lưu lịch: ${error.message ?? error.code}',
                              ),
                            ),
                          );
                        } catch (error) {
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                error is StateError
                                    ? error.message.toString()
                                    : 'Có lỗi: $error',
                              ),
                            ),
                          );
                        } finally {
                          if (dialogContext.mounted) {
                            setDialogState(() => isSaving = false);
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Lưu lịch'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showWeeklyScheduleDialog({
    required List<QueryDocumentSnapshot<Map<String, dynamic>>> doctors,
  }) async {
    final activeDoctors = doctors
        .where((doc) => doc.data()['isActive'] != false)
        .toList();
    if (activeDoctors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Hãy tạo ít nhất một bác sĩ đang hoạt động trước.'),
        ),
      );
      return;
    }

    final today = DateTime.now();
    DateTime startDate = DateTime(today.year, today.month, today.day);
    DateTime endDate = startDate.add(const Duration(days: 90));
    String selectedDoctorId = activeDoctors.first.id;
    TimeOfDay startTime = const TimeOfDay(hour: 8, minute: 0);
    TimeOfDay endTime = const TimeOfDay(hour: 17, minute: 0);
    TimeOfDay breakStart = const TimeOfDay(hour: 12, minute: 0);
    TimeOfDay breakEnd = const TimeOfDay(hour: 13, minute: 0);
    bool hasBreak = true;
    bool isActive = true;
    int slotDuration = 30;
    int capacityPerSlot = 5;
    bool isSaving = false;
    final selectedWeekdays = <int>{1, 2, 3, 4, 5};
    const weekdayOptions = <int, String>{
      1: 'Thứ 2',
      2: 'Thứ 3',
      3: 'Thứ 4',
      4: 'Thứ 5',
      5: 'Thứ 6',
      6: 'Thứ 7',
      7: 'Chủ nhật',
    };

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          Future<void> pickStartDate() async {
            final picked = await showDatePicker(
              context: dialogContext,
              initialDate: startDate,
              firstDate: DateTime(today.year, today.month, today.day),
              lastDate: DateTime(today.year + 2, today.month, today.day),
              helpText: 'Ngày bắt đầu áp dụng',
            );
            if (picked == null) return;
            setDialogState(() {
              startDate = DateTime(picked.year, picked.month, picked.day);
              if (endDate.isBefore(startDate)) endDate = startDate;
              if (endDate.difference(startDate).inDays > 365) {
                endDate = startDate.add(const Duration(days: 365));
              }
            });
          }

          Future<void> pickEndDate() async {
            final maxEndDate = startDate.add(const Duration(days: 365));
            final picked = await showDatePicker(
              context: dialogContext,
              initialDate: endDate.isBefore(startDate) ? startDate : endDate,
              firstDate: startDate,
              lastDate: maxEndDate,
              helpText: 'Ngày kết thúc áp dụng',
            );
            if (picked != null) {
              setDialogState(
                () => endDate = DateTime(picked.year, picked.month, picked.day),
              );
            }
          }

          Future<void> pickTime(
            TimeOfDay current,
            ValueChanged<TimeOfDay> update,
          ) async {
            final picked = await showTimePicker(
              context: dialogContext,
              initialTime: current,
            );
            if (picked != null) setDialogState(() => update(picked));
          }

          final selectedDoctor = activeDoctors.firstWhere(
            (doc) => doc.id == selectedDoctorId,
          );
          final doctorData = selectedDoctor.data();
          final startLabel = _formatTime(startTime);
          final endLabel = _formatTime(endTime);
          final breakStartLabel = _formatTime(breakStart);
          final breakEndLabel = _formatTime(breakEnd);

          return AlertDialog(
            title: const Text('Tạo lịch lặp hàng tuần'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedDoctorId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Bác sĩ',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      items: activeDoctors
                          .map(
                            (doc) => DropdownMenuItem<String>(
                              value: doc.id,
                              child: Text(
                                doc.data()['name']?.toString() ?? 'Bác sĩ',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedDoctorId = value);
                        }
                      },
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Ngày áp dụng',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: pickStartDate,
                          icon: const Icon(Icons.event_available_outlined),
                          label: Text('Từ ${_dateLabel(startDate)}'),
                        ),
                        OutlinedButton.icon(
                          onPressed: pickEndDate,
                          icon: const Icon(Icons.event_busy_outlined),
                          label: Text('Đến ${_dateLabel(endDate)}'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Các ngày lặp trong tuần',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: weekdayOptions.entries.map((entry) {
                        final selected = selectedWeekdays.contains(entry.key);
                        return FilterChip(
                          label: Text(entry.value),
                          selected: selected,
                          onSelected: (value) {
                            setDialogState(() {
                              if (value) {
                                selectedWeekdays.add(entry.key);
                              } else {
                                selectedWeekdays.remove(entry.key);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Thời gian làm việc',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              pickTime(startTime, (value) => startTime = value),
                          icon: const Icon(Icons.login),
                          label: Text('Bắt đầu $startLabel'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              pickTime(endTime, (value) => endTime = value),
                          icon: const Icon(Icons.logout),
                          label: Text('Kết thúc $endLabel'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Có giờ nghỉ giữa ca'),
                      value: hasBreak,
                      onChanged: (value) =>
                          setDialogState(() => hasBreak = value),
                    ),
                    if (hasBreak)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => pickTime(
                              breakStart,
                              (value) => breakStart = value,
                            ),
                            icon: const Icon(Icons.free_breakfast_outlined),
                            label: Text('Nghỉ từ $breakStartLabel'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () =>
                                pickTime(breakEnd, (value) => breakEnd = value),
                            icon: const Icon(Icons.more_time),
                            label: Text('Nghỉ đến $breakEndLabel'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int>(
                      initialValue: slotDuration,
                      decoration: const InputDecoration(
                        labelText: 'Thời lượng mỗi lượt khám',
                        prefixIcon: Icon(Icons.timer_outlined),
                      ),
                      items: const [15, 20, 30, 45, 60]
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text('$value phút'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => slotDuration = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: capacityPerSlot,
                      decoration: const InputDecoration(
                        labelText: 'Sức chứa mỗi khung giờ',
                        prefixIcon: Icon(Icons.groups_outlined),
                      ),
                      items: const [1, 3, 5, 8, 10, 15, 20]
                          .map(
                            (value) => DropdownMenuItem<int>(
                              value: value,
                              child: Text('$value bệnh nhân'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => capacityPerSlot = value);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cho phép bệnh nhân đặt lịch'),
                      value: isActive,
                      onChanged: (value) =>
                          setDialogState(() => isActive = value),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Bác sĩ: ${doctorData['name'] ?? ''} · ${doctorData['specialty'] ?? ''}',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Lịch sẽ được tạo thành từng ngày trong khoảng đã chọn (tối đa 366 ngày). Ngày đã có lịch sẽ được giữ nguyên, không ghi đè.',
                      style: TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Đóng'),
              ),
              FilledButton.icon(
                onPressed: isSaving
                    ? null
                    : () async {
                        if (selectedWeekdays.isEmpty) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Chọn ít nhất một ngày trong tuần.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (startDate.isAfter(endDate)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Ngày kết thúc phải từ ngày bắt đầu trở đi.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (endDate.difference(startDate).inDays > 365) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Khoảng lặp tối đa là 366 ngày tính cả ngày đầu và ngày cuối.',
                              ),
                            ),
                          );
                          return;
                        }
                        final startMinutes = _minutes(startTime);
                        final endMinutes = _minutes(endTime);
                        final breakStartMinutes = _minutes(breakStart);
                        final breakEndMinutes = _minutes(breakEnd);
                        if (startMinutes >= endMinutes) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Giờ kết thúc phải sau giờ bắt đầu.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (hasBreak &&
                            (breakStartMinutes < startMinutes ||
                                breakEndMinutes > endMinutes ||
                                breakStartMinutes >= breakEndMinutes)) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Khoảng nghỉ phải nằm trong ca và giờ nghỉ kết thúc phải sau giờ bắt đầu.',
                              ),
                            ),
                          );
                          return;
                        }

                        final occurrenceDates = generateWeeklyScheduleDates(
                          startDate: startDate,
                          endDate: endDate,
                          weekdays: selectedWeekdays,
                        );
                        if (occurrenceDates.isEmpty) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Không có ngày phù hợp trong khoảng thời gian đã chọn.',
                              ),
                            ),
                          );
                          return;
                        }

                        setDialogState(() => isSaving = true);
                        try {
                          final firestore = FirebaseFirestore.instance;
                          final currentDoctorData = activeDoctors
                              .firstWhere((doc) => doc.id == selectedDoctorId)
                              .data();
                          final references = occurrenceDates
                              .map(
                                (date) => firestore
                                    .collection('doctor_schedules')
                                    .doc(
                                      '${selectedDoctorId}_${_dateKey(date)}',
                                    ),
                              )
                              .toList();
                          final weekdays = selectedWeekdays.toList()..sort();

                          final validSlots = generateScheduleSlots(
                            startTime: startLabel,
                            endTime: endLabel,
                            breakStart: hasBreak ? breakStartLabel : '',
                            breakEnd: hasBreak ? breakEndLabel : '',
                            slotDurationMinutes: slotDuration,
                          );

                          if (validSlots.isEmpty) {
                            throw StateError(
                              'Không tạo được khung giờ khám hợp lệ.',
                            );
                          }

                          // Đọc toàn bộ ngày trước khi ghi để không ghi đè lịch đã tồn tại.
                          final createdCount = await firestore
                              .runTransaction<int>((transaction) async {
                                final snapshots =
                                    <DocumentSnapshot<Map<String, dynamic>>>[];
                                for (final reference in references) {
                                  snapshots.add(
                                    await transaction.get(reference),
                                  );
                                }
                                var created = 0;
                                for (
                                  var index = 0;
                                  index < references.length;
                                  index++
                                ) {
                                  if (snapshots[index].exists) continue;
                                  final date = occurrenceDates[index];
                                  final dateKey = _dateKey(date);
                                  transaction.set(references[index], {
                                    'doctorId': selectedDoctorId,
                                    'doctorName':
                                        currentDoctorData['name']?.toString() ??
                                        '',
                                    'specialtyId':
                                        currentDoctorData['specialtyId']
                                            ?.toString() ??
                                        '',
                                    'specialty':
                                        currentDoctorData['specialty']
                                            ?.toString() ??
                                        '',
                                    'dateKey': dateKey,
                                    'date': _dateLabel(date),
                                    'startTime': startLabel,
                                    'endTime': endLabel,
                                    'breakStart': hasBreak
                                        ? breakStartLabel
                                        : '',
                                    'breakEnd': hasBreak ? breakEndLabel : '',
                                    'slotDurationMinutes': slotDuration,
                                    'capacityPerSlot': capacityPerSlot,
                                    'validSlots': validSlots,
                                    'isActive': isActive,
                                    'scheduleSource': 'weekly',
                                    'recurrenceWeekdays': weekdays,
                                    'recurrenceStartDateKey': _dateKey(
                                      startDate,
                                    ),
                                    'recurrenceEndDateKey': _dateKey(endDate),
                                    'createdAt': FieldValue.serverTimestamp(),
                                    'updatedAt': FieldValue.serverTimestamp(),
                                  });
                                  created++;
                                }
                                return created;
                              });

                          if (!dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          if (!mounted) return;
                          final skippedCount =
                              occurrenceDates.length - createdCount;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Đã tạo $createdCount ngày làm việc; bỏ qua $skippedCount ngày đã có lịch.',
                              ),
                            ),
                          );
                        } on FirebaseException catch (error) {
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể tạo lịch lặp: ${error.message ?? error.code}',
                              ),
                            ),
                          );
                        } catch (error) {
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text('Có lỗi khi tạo lịch lặp: $error'),
                            ),
                          );
                        } finally {
                          if (dialogContext.mounted) {
                            setDialogState(() => isSaving = false);
                          }
                        }
                      },
                icon: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.repeat_rounded),
                label: const Text('Tạo lịch'),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _isMigratingScheduleSlots = false;

  /// Bổ sung validSlots cho những lịch làm việc cũ chưa có dữ liệu.
  Future<void> _migrateLegacyScheduleSlots() async {
    if (_isMigratingScheduleSlots) return;

    setState(() => _isMigratingScheduleSlots = true);

    try {
      final firestore = FirebaseFirestore.instance;

      // Lấy toàn bộ lịch làm việc hiện tại.
      final snapshot = await firestore.collection('doctor_schedules').get();

      final pending =
          <MapEntry<DocumentReference<Map<String, dynamic>>, List<String>>>[];

      var alreadyHasSlots = 0;
      var skipped = 0;

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final existingSlots = data['validSlots'];

        // Không ghi đè danh sách giờ đã tồn tại.
        if (existingSlots is List && existingSlots.isNotEmpty) {
          alreadyHasSlots++;
          continue;
        }

        final rawDuration = data['slotDurationMinutes'];
        final duration = rawDuration is num ? rawDuration.toInt() : 30;

        // Sinh lại giờ từ cấu hình lịch đang lưu.
        final slots = generateScheduleSlots(
          startTime: data['startTime']?.toString() ?? '',
          endTime: data['endTime']?.toString() ?? '',
          breakStart: data['breakStart']?.toString() ?? '',
          breakEnd: data['breakEnd']?.toString() ?? '',
          slotDurationMinutes: duration,
        );

        if (slots.isEmpty) {
          skipped++;
          continue;
        }

        pending.add(MapEntry(doc.reference, slots));
      }

      if (pending.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Không có lịch cần cập nhật. '
                'Đã có dữ liệu: $alreadyHasSlots; '
                'không hợp lệ: $skipped.',
              ),
            ),
          );
        }
        return;
      }

      // Hiện số lượng trước khi ghi dữ liệu.
      if (!mounted) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Cập nhật lịch làm việc cũ?'),
            content: Text(
              'Tìm thấy ${pending.length} lịch cần bổ sung validSlots.\n\n'
              'Lịch đã có validSlots: $alreadyHasSlots.\n'
              'Lịch có cấu hình không hợp lệ: $skipped.\n\n'
              'Chỉ bổ sung trường validSlots, không xóa hoặc thay đổi '
              'các thông tin khác của lịch.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Xác nhận cập nhật'),
              ),
            ],
          );
        },
      );

      if (!mounted || confirmed != true) return;

      // Chia thành từng nhóm tối đa 400 tài liệu để tránh giới hạn batch.
      for (var start = 0; start < pending.length; start += 400) {
        final batch = firestore.batch();

        final items = pending.skip(start).take(400);

        for (final item in items) {
          batch.update(item.key, {'validSlots': item.value});
        }

        await batch.commit();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã bổ sung validSlots cho ${pending.length} lịch. '
              'Đã bỏ qua $alreadyHasSlots lịch đã có dữ liệu '
              'và $skipped lịch không hợp lệ.',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không thể cập nhật lịch cũ: $error'),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isMigratingScheduleSlots = false);
      }
    }
  }

  Future<void> _toggleSchedule(
    QueryDocumentSnapshot<Map<String, dynamic>> schedule,
    bool isActive,
  ) async {
    try {
      await schedule.reference.update({
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isActive ? 'Đã mở nhận lịch.' : 'Đã tạm ngưng lịch mới.',
          ),
        ),
      );
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể cập nhật: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  Future<void> _deleteSchedule(
    QueryDocumentSnapshot<Map<String, dynamic>> schedule,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa lịch làm việc?'),
        content: const Text(
          'Chỉ xóa được lịch chưa có lịch hẹn đang hoạt động. Lịch đã có bệnh nhân đặt nên được tạm ngưng thay vì xóa.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Không'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Xóa lịch'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    try {
      final bookings = await FirebaseFirestore.instance
          .collection('appointments')
          .where('scheduleId', isEqualTo: schedule.id)
          .get();
      if (!mounted) return;
      final hasActiveBookings = bookings.docs.any(
        (doc) =>
            doc.data()['status'] != 'Đã hủy' &&
            doc.data()['status'] != 'Từ chối',
      );
      if (hasActiveBookings) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Lịch đã có bệnh nhân đặt. Hãy tạm ngưng nhận lịch thay vì xóa.',
            ),
          ),
        );
        return;
      }
      await schedule.reference.delete();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã xóa lịch làm việc.')));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('doctors').snapshots(),
      builder: (context, doctorSnapshot) {
        if (doctorSnapshot.connectionState == ConnectionState.waiting &&
            !doctorSnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (doctorSnapshot.hasError) {
          return _ErrorPanel(
            message: 'Không tải được bác sĩ: ${doctorSnapshot.error}',
          );
        }
        final doctors = doctorSnapshot.data?.docs ?? [];
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('doctor_schedules')
              .snapshots(),
          builder: (context, scheduleSnapshot) {
            if (scheduleSnapshot.connectionState == ConnectionState.waiting &&
                !scheduleSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (scheduleSnapshot.hasError) {
              return _ErrorPanel(
                message:
                    'Không tải được lịch làm việc: ${scheduleSnapshot.error}',
              );
            }

            final todayKey = _dateKey(DateTime.now());
            final schedules = (scheduleSnapshot.data?.docs ?? []).toList()
              ..sort(
                (a, b) => (a.data()['dateKey']?.toString() ?? '').compareTo(
                  b.data()['dateKey']?.toString() ?? '',
                ),
              );
            final activeDoctors = doctors
                .where((doc) => doc.data()['isActive'] != false)
                .toList();
            final activeSchedules = schedules
                .where((doc) => doc.data()['isActive'] == true)
                .length;
            final todaySchedules = schedules
                .where(
                  (doc) =>
                      (doc.data()['dateKey']?.toString() ?? '') == todayKey,
                )
                .length;
            final upcomingSchedules = schedules
                .where(
                  (doc) =>
                      (doc.data()['dateKey']?.toString() ?? '').compareTo(
                        todayKey,
                      ) >=
                      0,
                )
                .length;
            if (_doctorFilterId != 'all' &&
                !doctors.any((doc) => doc.id == _doctorFilterId)) {
              _doctorFilterId = 'all';
            }

            final filteredSchedules = schedules.where((schedule) {
              final data = schedule.data();
              final doctorId = data['doctorId']?.toString() ?? '';
              final dateKey = data['dateKey']?.toString() ?? '';
              final isActive = data['isActive'] == true;
              final matchesDoctor =
                  _doctorFilterId == 'all' || doctorId == _doctorFilterId;
              final matchesStatus =
                  _scheduleStatusFilter == 'Tất cả' ||
                  (_scheduleStatusFilter == 'Đang nhận lịch'
                      ? isActive
                      : !isActive);
              final matchesDate =
                  _scheduleDateFilter == 'Tất cả' ||
                  (_scheduleDateFilter == 'Sắp tới'
                      ? dateKey.compareTo(todayKey) >= 0
                      : dateKey.compareTo(todayKey) < 0);
              return matchesDoctor && matchesStatus && matchesDate;
            }).toList();

            final width = MediaQuery.sizeOf(context).width;
            final pagePadding = width < 620 ? 16.0 : 26.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pagePadding, 22, pagePadding, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(width < 620 ? 20 : 26),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF123F45),
                              Color(0xFF087F8C),
                              Color(0xFF169A98),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x1C087F8C),
                              blurRadius: 22,
                              offset: Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'ĐIỀU PHỐI NHÂN SỰ Y TẾ',
                                    style: TextStyle(
                                      color: Color(0xFFC7EAE3),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.5,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Lịch làm việc bác sĩ',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: width < 620 ? 23 : 28,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  const Text(
                                    'Thiết lập lịch theo từng bác sĩ, quản lý ca khám, thời gian nghỉ và trạng thái nhận bệnh.',
                                    style: TextStyle(
                                      color: Color(0xFFE0F1EE),
                                      height: 1.45,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (width >= 560) ...[
                              const SizedBox(width: 16),
                              Container(
                                width: 76,
                                height: 76,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.13),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.date_range_rounded,
                                  color: Colors.white,
                                  size: 38,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _AdminManagementMetric(
                            label: 'Tổng lịch',
                            value: '${schedules.length}',
                            helper: 'Các ngày đã thiết lập',
                            icon: Icons.calendar_month_rounded,
                            accent: const Color(0xFF087F8C),
                          ),
                          _AdminManagementMetric(
                            label: 'Đang nhận lịch',
                            value: '$activeSchedules',
                            helper: 'Lịch có thể đặt khám',
                            icon: Icons.event_available_rounded,
                            accent: const Color(0xFF299568),
                          ),
                          _AdminManagementMetric(
                            label: 'Lịch hôm nay',
                            value: '$todaySchedules',
                            helper: 'Được thiết lập hôm nay',
                            icon: Icons.today_rounded,
                            accent: const Color(0xFF3478C8),
                          ),
                          _AdminManagementMetric(
                            label: 'Lịch sắp tới',
                            value: '$upcomingSchedules',
                            helper:
                                '${activeDoctors.length} bác sĩ đang hoạt động',
                            icon: Icons.upcoming_rounded,
                            accent: const Color(0xFF805AB5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          const Text(
                            'Danh sách ca làm việc',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: _adminInk,
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _isMigratingScheduleSlots
                                    ? null
                                    : _migrateLegacyScheduleSlots,
                                icon: _isMigratingScheduleSlots
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.sync_rounded, size: 18),
                                label: Text(
                                  _isMigratingScheduleSlots
                                      ? 'Đang cập nhật...'
                                      : 'Cập nhật lịch cũ',
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: activeDoctors.isEmpty
                                    ? null
                                    : () => _showWeeklyScheduleDialog(
                                        doctors: doctors,
                                      ),
                                icon: const Icon(
                                  Icons.repeat_rounded,
                                  size: 18,
                                ),
                                label: const Text('Tạo lịch lặp'),
                              ),
                              FilledButton.icon(
                                onPressed: activeDoctors.isEmpty
                                    ? null
                                    : () =>
                                          _showScheduleDialog(doctors: doctors),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Thêm lịch'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: _adminBorder),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Lọc theo bác sĩ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: _adminInk,
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: _doctorFilterId,
                              isExpanded: true,
                              decoration: InputDecoration(
                                prefixIcon: const Icon(
                                  Icons.person_search_rounded,
                                ),
                                filled: true,
                                fillColor: _adminBackground,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: 'all',
                                  child: Text('Tất cả bác sĩ'),
                                ),
                                ...doctors.map(
                                  (doc) => DropdownMenuItem(
                                    value: doc.id,
                                    child: Text(
                                      '${doc.data()['name'] ?? 'Bác sĩ'} · ${doc.data()['specialty'] ?? 'Chưa phân ngành'}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (value) => setState(
                                () => _doctorFilterId = value ?? 'all',
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Trạng thái lịch',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: _adminInk,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children:
                                  ['Tất cả', 'Đang nhận lịch', 'Tạm ngưng']
                                      .map(
                                        (status) => ChoiceChip(
                                          label: Text(status),
                                          selected:
                                              _scheduleStatusFilter == status,
                                          onSelected: (_) => setState(
                                            () =>
                                                _scheduleStatusFilter = status,
                                          ),
                                        ),
                                      )
                                      .toList(),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Khoảng thời gian',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: _adminInk,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: ['Tất cả', 'Sắp tới', 'Đã qua']
                                  .map(
                                    (range) => ChoiceChip(
                                      label: Text(range),
                                      selected: _scheduleDateFilter == range,
                                      onSelected: (_) => setState(
                                        () => _scheduleDateFilter = range,
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (doctors.isEmpty)
                        const _EmptyPanel(
                          title: 'Chưa có bác sĩ',
                          message: 'Hãy tạo hồ sơ bác sĩ trước khi thiết lập lịch làm việc.',
                          icon: Icons.medical_services_outlined,
                        )
                      else if (schedules.isEmpty)
                        const _EmptyPanel(
                          title: 'Chưa có lịch làm việc',
                          message: 'Tạo lịch một ngày hoặc lịch lặp hàng tuần cho bác sĩ.',
                          icon: Icons.calendar_month_outlined,
                        )
                      else if (filteredSchedules.isEmpty)
                        const _EmptyPanel(
                          title: 'Không có lịch phù hợp',
                          message: 'Thử đổi bác sĩ, trạng thái hoặc khoảng thời gian.',
                          icon: Icons.filter_alt_off_rounded,
                        )
                      else
                        ...filteredSchedules.map((schedule) {
                          final data = schedule.data();
                          final active = data['isActive'] == true;
                          final doctorName =
                              data['doctorName']?.toString() ?? 'Bác sĩ';
                          final specialty =
                              data['specialty']?.toString() ??
                              'Chưa phân ngành';
                          final date =
                              data['date']?.toString() ??
                              data['dateKey']?.toString() ??
                              '';
                          final dateKey = data['dateKey']?.toString() ?? '';
                          final dateParts = dateKey.split('-');
                          final day = dateParts.length == 3
                              ? dateParts[2]
                              : '--';
                          final month = dateParts.length == 3
                              ? dateParts[1]
                              : '';
                          final isWeekly = data['scheduleSource'] == 'weekly';
                          final start = data['startTime']?.toString() ?? '';
                          final end = data['endTime']?.toString() ?? '';
                          final breakStart =
                              data['breakStart']?.toString() ?? '';
                          final breakEnd = data['breakEnd']?.toString() ?? '';
                          final duration =
                              (data['slotDurationMinutes'] as num?)?.toInt() ??
                              30;
                          final capacityPerSlot =
                              (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: _adminBorder),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x060B4F4D),
                                  blurRadius: 13,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 62,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE5F3EF),
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        day,
                                        style: const TextStyle(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w900,
                                          color: _adminDeep,
                                        ),
                                      ),
                                      Text(
                                        month,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _adminPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            doctorName,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 15,
                                              color: _adminInk,
                                            ),
                                          ),
                                          _StatusBadge(
                                            status: active
                                                ? 'Đang nhận lịch'
                                                : 'Tạm ngưng',
                                          ),
                                          if (isWeekly)
                                            const Chip(
                                              label: Text(
                                                'Lịch lặp',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '$specialty · $date',
                                        style: const TextStyle(
                                          color: Colors.black54,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          _ScheduleDetailPill(
                                            icon: Icons.access_time_rounded,
                                            label: '$start – $end',
                                          ),
                                          if (breakStart.isNotEmpty &&
                                              breakEnd.isNotEmpty)
                                            _ScheduleDetailPill(
                                              icon:
                                                  Icons.free_breakfast_rounded,
                                              label:
                                                  'Nghỉ $breakStart – $breakEnd',
                                            ),
                                          _ScheduleDetailPill(
                                            icon: Icons.timer_outlined,
                                            label: '$duration phút/lượt',
                                          ),
                                          _ScheduleDetailPill(
                                            icon: Icons.groups_outlined,
                                            label:
                                                'Tối đa $capacityPerSlot người/khung',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                _showScheduleDialog(
                                                  schedule: schedule,
                                                  doctors: doctors,
                                                ),
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 16,
                                            ),
                                            label: const Text('Chỉnh sửa'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () => _toggleSchedule(
                                              schedule,
                                              !active,
                                            ),
                                            icon: Icon(
                                              active
                                                  ? Icons.pause_circle_outline
                                                  : Icons.play_circle_outline,
                                              size: 16,
                                            ),
                                            label: Text(
                                              active
                                                  ? 'Tạm ngưng nhận lịch'
                                                  : 'Mở nhận lịch',
                                            ),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                _deleteSchedule(schedule),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 16,
                                            ),
                                            label: const Text('Xóa'),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.red,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF4F1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: _adminPrimary,
                              size: 19,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Lịch lặp được mở rộng thành lịch cụ thể từng ngày. Ngày đã có lịch sẽ không bị ghi đè; nếu lịch đã có bệnh nhân đặt, hãy tạm ngưng nhận lịch thay vì xóa.',
                                style: TextStyle(
                                  color: _adminDeep,
                                  fontSize: 11,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _AdminManagementMetric extends StatelessWidget {
  final String label;
  final String value;
  final String helper;
  final IconData icon;
  final Color accent;

  const _AdminManagementMetric({
    required this.label,
    required this.value,
    required this.helper,
    required this.icon,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 205,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _adminBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x050B4F4D),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: accent, size: 21),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: _adminInk,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _adminInk,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  helper,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9, color: Colors.black45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScheduleDetailPill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ScheduleDetailPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: _adminBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _adminBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: _adminPrimary),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: _adminInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  final String message;

  const _ErrorPanel({required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 650),
          child: Text(message, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
