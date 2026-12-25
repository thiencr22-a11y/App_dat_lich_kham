import 'widgets/clinic_assistant_chat.dart';

import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kDebugMode, kIsWeb, TargetPlatform;
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_options.dart';
import 'admin_dashboard.dart';
import 'doctor_dashboard.dart';
import 'notification_page.dart';
import 'models/enterprise_booking.dart';
import 'models/booking_calculations.dart';
import 'models/health_visit_record.dart';
import 'models/notification_preferences.dart';
import 'services/enterprise_booking_service.dart';
import 'services/health_record_print.dart';
import 'services/care_notice_service.dart';
import 'widgets/enterprise_booking_form.dart';
import 'widgets/medora_quick_actions.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  debugPrint('Đã nhận FCM ở chế độ nền: ${message.messageId}');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Khởi tạo Firebase App Check
  if (kIsWeb) {
    if (kDebugMode) {
      const webDebugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

      await FirebaseAppCheck.instance.activate(
        providerWeb: WebDebugProvider(
          debugToken: webDebugToken.isEmpty ? null : webDebugToken,
        ),
      );
    } else {
      const recaptchaEnterpriseSiteKey = String.fromEnvironment(
        'FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY',
      );

      if (recaptchaEnterpriseSiteKey.isEmpty) {
        throw StateError(
          'Thiếu FIREBASE_APPCHECK_RECAPTCHA_ENTERPRISE_SITE_KEY '
          'cho bản Web release.',
        );
      }

      await FirebaseAppCheck.instance.activate(
        providerWeb: ReCaptchaEnterpriseProvider(recaptchaEnterpriseSiteKey),
      );
    }
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : AndroidPlayIntegrityProvider(),
    );
  }

  // Android xử lý tin nhắn nền bằng background handler.
  // Web sử dụng web/firebase-messaging-sw.js riêng.
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  runApp(const ClinicBookingApp());
}

const Color primaryColor = Color(0xFF087F8C);
const Color pageColor = Color(0xFFF3F8F6);
const Color inkColor = Color(0xFF173B3D);
const Color mintColor = Color(0xFFE2F2EE);
const Color softBorderColor = Color(0xFFE3ECE9);

/// ID ổn định cho lịch làm việc của một bác sĩ trong một ngày.
String buildScheduleDocumentId(String doctorId, String dateKey) {
  return '${doctorId}_$dateKey';
}

/// ID ổn định cho một khung giờ; dùng làm khóa chống đặt trùng.
String buildBookedSlotDocumentId(String doctorId, String dateKey, String time) {
  return '${doctorId}_${dateKey}_$time';
}

/// ID khóa thời gian theo từng người khám để chặn đặt 2 lịch trùng giờ ở 2 khoa khác nhau.
String buildPatientTimeLockDocumentId(
  String patientId,
  String patientProfileId,
  String dateKey,
  String time,
) {
  return '${patientId}_${patientProfileId}_${dateKey}_$time';
}

String formatDateKey(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

String formatVnd(num amount) {
  final digits = amount.round().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[index]);
  }
  return '${buffer.toString()} đ';
}

// ============================================================
// MODEL LỊCH KHÁM
// ============================================================

class Appointment {
  final String id;
  final String patientName;
  final String phone;
  final String specialty;
  final String doctor;
  final String date;
  final String time;
  final String note;
  final String status;
  final String specialtyId;
  final String doctorId;
  final String dateKey;
  final String scheduleId;
  final String slotId;
  final int queueNumber;
  final int slotCapacity;
  final String patientProfileId;
  final String patientRelationship;
  final String examPackageId;
  final String examPackageName;
  final int examPackagePrice;
  final String promotionId;
  final String promotionCode;
  final int promotionDiscountAmount;
  final int promotionFinalAmount;
  // Candidate doctor IDs are resolved from active schedules at the selected time.
  // This field is client-side only and is never written to Firestore.
  final List<String> candidateDoctorIds;
  // Empty means automatic assignment. This value is checked against the
  // current schedule and capacity inside the booking transaction.
  final String selectedDoctorId;
  final String enterpriseBookingId;
  final String enterpriseEmployeeId;
  final String bookingType;
  final String enterpriseCompanyName;

  const Appointment({
    required this.id,
    required this.patientName,
    required this.phone,
    required this.specialty,
    required this.doctor,
    required this.date,
    required this.time,
    required this.note,
    this.status = 'Chờ xác nhận',
    this.specialtyId = '',
    this.doctorId = '',
    this.dateKey = '',
    this.scheduleId = '',
    this.slotId = '',
    this.queueNumber = 0,
    this.slotCapacity = 0,
    this.patientProfileId = 'self',
    this.patientRelationship = 'Bản thân',
    this.examPackageId = '',
    this.examPackageName = 'Không chọn gói khám',
    this.examPackagePrice = 0,
    this.promotionId = '',
    this.promotionCode = '',
    this.promotionDiscountAmount = 0,
    this.promotionFinalAmount = 0,
    this.candidateDoctorIds = const [],
    this.selectedDoctorId = '',
    this.enterpriseBookingId = '',
    this.enterpriseEmployeeId = '',
    this.bookingType = '',
    this.enterpriseCompanyName = '',
  });

  factory Appointment.fromFirestore(
    String documentId,
    Map<String, dynamic> data,
  ) {
    return Appointment(
      id: documentId,
      patientName: data['patientName']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      specialty: data['specialty']?.toString() ?? '',
      doctor: data['doctor']?.toString() ?? '',
      date: data['date']?.toString() ?? '',
      time: data['time']?.toString() ?? '',
      note: data['note']?.toString() ?? '',
      status: data['status']?.toString() ?? 'Chờ xác nhận',
      specialtyId: data['specialtyId']?.toString() ?? '',
      doctorId: data['doctorId']?.toString() ?? '',
      dateKey: data['dateKey']?.toString() ?? '',
      scheduleId: data['scheduleId']?.toString() ?? '',
      slotId: data['slotId']?.toString() ?? '',
      queueNumber: (data['queueNumber'] as num?)?.toInt() ?? 0,
      slotCapacity: (data['slotCapacity'] as num?)?.toInt() ?? 0,
      patientProfileId: data['patientProfileId']?.toString() ?? 'self',
      patientRelationship:
          data['patientRelationship']?.toString() ?? 'Bản thân',
      examPackageId: data['examPackageId']?.toString() ?? '',
      examPackageName:
          data['examPackageName']?.toString() ?? 'Không chọn gói khám',
      examPackagePrice: (data['examPackagePrice'] as num?)?.toInt() ?? 0,
      promotionId: data['promotionId']?.toString() ?? '',
      promotionCode: data['promotionCode']?.toString() ?? '',
      promotionDiscountAmount:
          (data['promotionDiscountAmount'] as num?)?.toInt() ?? 0,
      promotionFinalAmount:
          (data['promotionFinalAmount'] as num?)?.toInt() ?? 0,
      enterpriseBookingId: data['enterpriseBookingId']?.toString() ?? '',
      enterpriseEmployeeId: data['enterpriseEmployeeId']?.toString() ?? '',
      bookingType: data['bookingType']?.toString() ?? '',
      enterpriseCompanyName: data['enterpriseCompanyName']?.toString() ?? '',
    );
  }

  bool get isEnterprise => bookingType == 'enterprise';

  Appointment copyWith({String? status}) {
    return Appointment(
      id: id,
      patientName: patientName,
      phone: phone,
      specialty: specialty,
      doctor: doctor,
      date: date,
      time: time,
      note: note,
      status: status ?? this.status,
      specialtyId: specialtyId,
      doctorId: doctorId,
      dateKey: dateKey,
      scheduleId: scheduleId,
      slotId: slotId,
      queueNumber: queueNumber,
      slotCapacity: slotCapacity,
      patientProfileId: patientProfileId,
      patientRelationship: patientRelationship,
      examPackageId: examPackageId,
      examPackageName: examPackageName,
      examPackagePrice: examPackagePrice,
      promotionId: promotionId,
      promotionCode: promotionCode,
      promotionDiscountAmount: promotionDiscountAmount,
      promotionFinalAmount: promotionFinalAmount,
      candidateDoctorIds: candidateDoctorIds,
      selectedDoctorId: selectedDoctorId,
      enterpriseBookingId: enterpriseBookingId,
      enterpriseEmployeeId: enterpriseEmployeeId,
      bookingType: bookingType,
      enterpriseCompanyName: enterpriseCompanyName,
    );
  }
}

class BookingResult {
  final int queueNumber;
  final String doctorName;
  final int discountAmount;
  final int finalAmount;

  const BookingResult({
    required this.queueNumber,
    required this.doctorName,
    this.discountAmount = 0,
    this.finalAmount = 0,
  });
}

// Candidates have already been checked against the current schedule and slot
// counts inside the transaction.
Map<String, dynamic> chooseBookingDoctor(
  List<Map<String, dynamic>> candidates, {
  String selectedDoctorId = '',
}) {
  if (selectedDoctorId.isNotEmpty) {
    for (final candidate in candidates) {
      if (candidate['id'] == selectedDoctorId) return candidate;
    }
    throw StateError('SELECTED_DOCTOR_UNAVAILABLE');
  }
  if (candidates.isEmpty) throw StateError('SESSION_FULL');
  final sorted = List<Map<String, dynamic>>.of(candidates)
    ..sort((a, b) {
      final utilization = ((a['count'] as int) / (a['capacity'] as int))
          .compareTo((b['count'] as int) / (b['capacity'] as int));
      if (utilization != 0) return utilization;
      final byCount = (a['count'] as int).compareTo(b['count'] as int);
      return byCount != 0
          ? byCount
          : (a['id'] as String).compareTo(b['id'] as String);
    });
  return sorted.first;
}

// ============================================================
// ỨNG DỤNG
// ============================================================

class ClinicBookingApp extends StatelessWidget {
  const ClinicBookingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Đặt lịch phòng khám',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: primaryColor,
              brightness: Brightness.light,
            ).copyWith(
              primary: primaryColor,
              secondary: const Color(0xFF75B7A9),
              surface: Colors.white,
              primaryContainer: mintColor,
            ),
        scaffoldBackgroundColor: pageColor,
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: pageColor,
          foregroundColor: inkColor,
          elevation: 0,
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 17,
          ),
          labelStyle: const TextStyle(color: Color(0xFF718381)),
          hintStyle: const TextStyle(color: Color(0xFF9AA9A6)),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: softBorderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: softBorderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: primaryColor, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFD95D62)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: Color(0xFFD95D62), width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: primaryColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: primaryColor,
            side: const BorderSide(color: Color(0xFFB9D7D1)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: mintColor,
          elevation: 5,
          height: 74,
          surfaceTintColor: Colors.transparent,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: inkColor,
          contentTextStyle: TextStyle(color: Colors.white),
        ),
        dividerTheme: const DividerThemeData(
          color: softBorderColor,
          thickness: 1,
          space: 1,
        ),
      ),
      home: const AuthGate(),
    );
  }
}

// ============================================================
// QUẢN LÝ CÁC MÀN HÌNH VÀ DANH SÁCH LỊCH
// ============================================================

// ============================================================
// KIỂM TRA TRẠNG THÁI ĐĂNG NHẬP
// ============================================================

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Không thể kiểm tra đăng nhập: ${snapshot.error}'),
              ),
            ),
          );
        }

        final user = snapshot.data;
        if (user == null) return const AuthPage();

        // Đọc vai trò từ hồ sơ Firestore để phân luồng bệnh nhân / quản trị viên.
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .snapshots(),
          builder: (context, profileSnapshot) {
            if (profileSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            if (profileSnapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Không thể tải hồ sơ tài khoản. Hãy kiểm tra Firestore Rules và kết nối mạng.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => FirebaseAuth.instance.signOut(),
                          child: const Text('Đăng xuất'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final profile = profileSnapshot.data?.data();
            if (profile == null) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Tài khoản chưa có hồ sơ trong Firestore. Hãy đăng xuất và đăng ký lại hoặc kiểm tra collection users.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => FirebaseAuth.instance.signOut(),
                          child: const Text('Đăng xuất'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final role = profile['role']?.toString() ?? 'patient';
            final Widget destination;
            if (role == 'admin') {
              destination = AdminDashboard(user: user);
            } else if (role == 'doctor') {
              final doctorId = profile['doctorId']?.toString().trim() ?? '';
              if (doctorId.isEmpty) {
                destination = _DoctorAccountNotLinkedPage(user: user);
              } else {
                destination = DoctorDashboard(
                  key: ValueKey('doctor-${user.uid}-$doctorId'),
                  user: user,
                  doctorId: doctorId,
                );
              }
            } else {
              destination = AppShell(key: ValueKey(user.uid), user: user);
            }

            // In-app notices work without push registration or Cloud Functions.
            return destination;
          },
        );
      },
    );
  }
}

class _DoctorAccountNotLinkedPage extends StatelessWidget {
  final User user;

  const _DoctorAccountNotLinkedPage({required this.user});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.medical_information_outlined,
                  size: 54,
                  color: primaryColor,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Tài khoản bác sĩ chưa được liên kết',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tài khoản: ${user.email ?? user.uid}\nQuản trị viên cần liên kết email đăng nhập này với hồ sơ bác sĩ trong hệ thống trước khi sử dụng khu vực bác sĩ.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => FirebaseAuth.instance.signOut(),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Đăng xuất'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// XIN QUYỀN THÔNG BÁO ĐẨY (ANDROID / WEB)
// ============================================================

class NotificationPermissionGate extends StatefulWidget {
  final String userId;
  final Widget child;

  const NotificationPermissionGate({
    super.key,
    required this.userId,
    required this.child,
  });

  @override
  State<NotificationPermissionGate> createState() =>
      _NotificationPermissionGateState();
}

class _NotificationPermissionGateState
    extends State<NotificationPermissionGate> {
  // Tránh hiện lại hộp thoại nhiều lần trong cùng một phiên ứng dụng.
  static final Set<String> _promptedUsers = <String>{};

  StreamSubscription<String>? _registrationSubscription;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _messageOpenedSubscription;
  bool _messagingStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkNotificationPermission();
    });
  }

  Future<void> _checkNotificationPermission() async {
    if (!mounted || _promptedUsers.contains(widget.userId)) return;
    _promptedUsers.add(widget.userId);

    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      final status = settings.authorizationStatus;

      // Nếu quyền đã được cấp trước đó, đăng ký thiết bị ngay.
      if (status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional) {
        await _startFcmForCurrentUser();
        return;
      }

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Bật thông báo'),
            content: const Text(
              'Cho phép ứng dụng Đặt lịch phòng khám gửi thông báo về '
              'lịch khám và những cập nhật quan trọng nhé.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Để sau'),
              ),
              FilledButton.icon(
                onPressed: () => _requestNotificationPermission(dialogContext),
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Bật thông báo'),
              ),
            ],
          );
        },
      );
    } catch (error, stackTrace) {
      debugPrint('Không thể kiểm tra quyền thông báo: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _requestNotificationPermission(
    BuildContext dialogContext,
  ) async {
    try {
      // Gọi trực tiếp từ thao tác nhấn để đáp ứng yêu cầu quyền của Web.
      final permissionFuture = FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }

      final settings = await permissionFuture;
      if (!mounted) return;

      final status = settings.authorizationStatus;
      if (status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã cấp quyền thông báo. Đang đăng ký thiết bị...'),
          ),
        );
        await _startFcmForCurrentUser();
      } else {
        final message = status == AuthorizationStatus.denied
            ? 'Quyền thông báo đang bị từ chối. Hãy bật lại trong cài đặt ứng dụng hoặc trình duyệt.'
            : 'Chưa có trạng thái cấp quyền thông báo.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
      debugPrint('FCM authorization status: $status');
    } catch (error, stackTrace) {
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể xin quyền thông báo: $error')),
      );
      debugPrint('Lỗi xin quyền thông báo: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<void> _startFcmForCurrentUser() async {
    if (_messagingStarted) return;
    _messagingStarted = true;

    // Khi app đang mở, hiện thông báo ngay trong ứng dụng.
    _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen(
      _showForegroundMessage,
      onError: (Object error) {
        debugPrint('Lỗi lắng nghe FCM foreground: $error');
      },
    );

    // Web cần VAPID public key và firebase-messaging-sw.js riêng.
    // Chưa gọi getToken() trên Web cho tới khi hoàn tất cấu hình đó.
    if (kIsWeb) {
      debugPrint(
        'FCM Web chưa lấy token: cần cấu hình VAPID key và service worker.',
      );
      return;
    }

    // Xử lý trường hợp người dùng nhấn thông báo để mở app (Android).
    _messageOpenedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _showOpenedMessage,
      onError: (Object error) {
        debugPrint('Lỗi xử lý thao tác mở từ thông báo: $error');
      },
    );

    try {
      final initialMessage = await FirebaseMessaging.instance
          .getInitialMessage();
      if (initialMessage != null) {
        _showOpenedMessage(initialMessage);
      }

      // Firebase Messaging 17.x khuyến nghị dùng Firebase Installation ID (FID)
      // thay cho FCM registration token cũ.
      // Phải đăng ký listener trước khi gọi register() để không bỏ lỡ sự kiện.
      _registrationSubscription = FirebaseMessaging.instance.onRegistered
          .listen(
            (installationId) async {
              try {
                await _saveFcmInstallationId(installationId);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Thiết bị đã đăng ký nhận thông báo đẩy.'),
                    ),
                  );
                }
              } catch (error, stackTrace) {
                debugPrint('Không thể lưu Firebase Installation ID: $error');
                debugPrintStack(stackTrace: stackTrace);
              }
            },
            onError: (Object error) {
              debugPrint('Lỗi đăng ký Firebase Messaging: $error');
            },
          );

      // Android cần bật firebase_messaging_installation_id_enabled trong
      // AndroidManifest.xml. Trên Android, register() phát lại FID hiện có.
      await FirebaseMessaging.instance.register();
    } catch (error, stackTrace) {
      debugPrint('Không thể khởi tạo FCM: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể đăng ký thông báo đẩy: $error')),
        );
      }
    }
  }

  Future<void> _saveFcmInstallationId(String installationId) async {
    // Lưu Firebase Installation ID (FID) theo tài khoản đang đăng nhập.
    // Không in ID đầy đủ ra log.
    await FirebaseFirestore.instance.collection('users').doc(widget.userId).set(
      {
        'fcmInstallationId': installationId,
        'fcmInstallationIdUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    debugPrint(
      'Đã lưu Firebase Installation ID vào hồ sơ người dùng ${widget.userId}.',
    );
  }

  void _showForegroundMessage(RemoteMessage message) {
    if (!mounted) return;
    final title =
        message.notification?.title ??
        message.data['title']?.toString() ??
        'Thông báo mới';
    final body =
        message.notification?.body ?? message.data['body']?.toString() ?? '';
    final content = body.isEmpty ? title : '$title\n$body';
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(content)));
  }

  void _showOpenedMessage(RemoteMessage message) {
    if (!mounted) return;
    final title =
        message.notification?.title ??
        message.data['title']?.toString() ??
        'Bạn vừa mở một thông báo';
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(title)));
  }

  @override
  void dispose() {
    _registrationSubscription?.cancel();
    _foregroundMessageSubscription?.cancel();
    _messageOpenedSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// ============================================================
// ĐĂNG NHẬP VÀ ĐĂNG KÝ
// ============================================================

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isLogin = true;
  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String _authErrorMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'Email này đã được đăng ký.';
      case 'invalid-email':
        return 'Địa chỉ email không hợp lệ.';
      case 'weak-password':
        return 'Mật khẩu quá yếu. Hãy dùng ít nhất 6 ký tự.';
      case 'user-not-found':
      case 'invalid-credential':
      case 'wrong-password':
        return 'Email hoặc mật khẩu không chính xác.';
      case 'too-many-requests':
        return 'Có quá nhiều lần thử. Vui lòng thử lại sau.';
      case 'network-request-failed':
        return 'Không có kết nối mạng. Hãy kiểm tra Internet.';
      case 'operation-not-allowed':
        return 'Email/Password chưa được bật trong Firebase Console.';
      default:
        return error.message ?? 'Không thể xác thực tài khoản.';
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    try {
      if (_isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        final displayName = _nameController.text.trim();
        final phone = _phoneController.text.trim();
        final credential = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: password);

        final user = credential.user;
        if (user == null) {
          throw StateError('Firebase không trả về tài khoản vừa tạo.');
        }

        await user.updateDisplayName(displayName);
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'displayName': displayName,
          'email': email,
          'phone': phone,
          'role': 'patient',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_authErrorMessage(error))));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Lỗi lưu hồ sơ: ${error.message ?? error.code}'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Có lỗi xảy ra: $error')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nhập email hợp lệ trước nhé.')),
      );
      return;
    }

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã gửi email đặt lại mật khẩu.')),
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_authErrorMessage(error))));
    }
  }

  InputDecoration _decoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE0E5EA)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE0E5EA)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFEAF5F1), Color(0xFFF7FAF8), Color(0xFFEAF2F3)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(30, 32, 30, 26),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x160B4F4D),
                        blurRadius: 42,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 68,
                          height: 68,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF087F8C), Color(0xFF0D5962)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33087F8C),
                                blurRadius: 20,
                                offset: Offset(0, 9),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.health_and_safety_rounded,
                            color: Colors.white,
                            size: 38,
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'MEDORA  ·  HEALTHCARE',
                          style: TextStyle(
                            color: primaryColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          _isLogin
                              ? 'Chào mừng trở lại!'
                              : 'Tạo tài khoản bệnh nhân',
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _isLogin
                              ? 'Đăng nhập để quản lý lịch khám của bạn.'
                              : 'Đăng ký để bắt đầu đặt lịch khám trực tuyến.',
                          style: const TextStyle(color: Colors.black54),
                        ),
                        const SizedBox(height: 26),
                        if (!_isLogin) ...[
                          TextFormField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: _decoration(
                              'Họ và tên',
                              Icons.person_outline,
                            ),
                            validator: (value) {
                              if (!_isLogin &&
                                  (value == null || value.trim().isEmpty)) {
                                return 'Vui lòng nhập họ và tên.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            decoration: _decoration(
                              'Số điện thoại',
                              Icons.phone_outlined,
                            ),
                            validator: (value) {
                              if (!_isLogin) {
                                final phone = value?.trim() ?? '';
                                if (!RegExp(r'^\+?[0-9]{9,15}$')
                                    .hasMatch(phone)) {
                                  return 'Số điện thoại cần có 9–15 chữ số.';
                                }
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: _decoration(
                            'Email',
                            Icons.email_outlined,
                          ),
                          validator: (value) {
                            final email = value?.trim() ?? '';
                            if (email.isEmpty || !email.contains('@')) {
                              return 'Vui lòng nhập email hợp lệ.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          decoration:
                              _decoration(
                                'Mật khẩu',
                                Icons.lock_outline,
                              ).copyWith(
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                          validator: (value) {
                            if (value == null || value.length < 6) {
                              return 'Mật khẩu phải có ít nhất 6 ký tự.';
                            }
                            return null;
                          },
                        ),
                        if (_isLogin)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _isLoading ? null : _resetPassword,
                              child: const Text('Quên mật khẩu?'),
                            ),
                          )
                        else
                          const SizedBox(height: 18),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: _isLoading ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: primaryColor,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _isLogin ? 'Đăng nhập' : 'Đăng ký tài khoản',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                        const SizedBox(height: 16),
                        TextButton(
                          onPressed: _isLoading
                              ? null
                              : () => setState(() {
                                  _isLogin = !_isLogin;
                                  _formKey.currentState?.reset();
                                }),
                          child: Text(
                            _isLogin
                                ? 'Chưa có tài khoản? Đăng ký ngay'
                                : 'Đã có tài khoản? Đăng nhập',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// ỨNG DỤNG SAU KHI ĐĂNG NHẬP
// ============================================================

class AppShell extends StatefulWidget {
  final User user;

  const AppShell({super.key, required this.user});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selectedIndex = 0;
  late final Stream<List<CareNotice>> _careNotices = const CareNoticeService()
      .watch(widget.user.uid);

  void openBooking() {
    setState(() => selectedIndex = 1);
  }

  void _openAssistant() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const ClinicAssistantChatPage()),
    );
  }

  Future<BookingResult> addAppointment(Appointment appointment) async {
    final firestore = FirebaseFirestore.instance;
    final accountId = widget.user.uid;
    final isEnterprise =
        appointment.enterpriseBookingId.isNotEmpty &&
        appointment.enterpriseEmployeeId.isNotEmpty;
    final enterpriseRef = isEnterprise
        ? firestore
              .collection('enterprise_bookings')
              .doc(appointment.enterpriseBookingId)
        : null;
    final employeeRef = enterpriseRef
        ?.collection('employees')
        .doc(appointment.enterpriseEmployeeId);
    final appointmentRef = firestore
        .collection('appointments')
        .doc(
          isEnterprise
              ? enterprisePatientId(
                  appointment.enterpriseBookingId,
                  appointment.enterpriseEmployeeId,
                )
              : null,
        );
    final notificationRef = firestore.collection('notifications').doc();
    final patientId = isEnterprise
        ? enterprisePatientId(
            appointment.enterpriseBookingId,
            appointment.enterpriseEmployeeId,
          )
        : accountId;
    final availableIds = appointment.candidateDoctorIds.toSet();
    final selectedDoctorId = appointment.selectedDoctorId;
    if (selectedDoctorId.isNotEmpty &&
        !availableIds.contains(selectedDoctorId)) {
      throw StateError('SELECTED_DOCTOR_UNAVAILABLE');
    }
    final candidateIds =
        (selectedDoctorId.isEmpty
              ? availableIds.toList()
              : <String>[selectedDoctorId])
          ..sort();
    if (candidateIds.isEmpty) throw StateError('NO_DOCTOR_AVAILABLE');

    final profileRef = isEnterprise || appointment.patientProfileId == 'self'
        ? null
        : firestore
              .collection('patient_profiles')
              .doc(appointment.patientProfileId);
    final timeLockRef = firestore
        .collection('patient_time_locks')
        .doc(
          buildPatientTimeLockDocumentId(
            patientId,
            appointment.patientProfileId,
            appointment.dateKey,
            appointment.time,
          ),
        );
    final packageRef = appointment.examPackageId.isEmpty
        ? null
        : firestore.collection('exam_packages').doc(appointment.examPackageId);
    final promotionRef = appointment.promotionId.isEmpty
        ? null
        : firestore.collection('promotions').doc(appointment.promotionId);
    final redemptionRef = promotionRef
        ?.collection('redemptions')
        .doc(accountId);
    final scheduleRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    final doctorRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    final slotRefs = <String, DocumentReference<Map<String, dynamic>>>{};
    for (final id in candidateIds) {
      scheduleRefs[id] = firestore
          .collection('doctor_schedules')
          .doc(buildScheduleDocumentId(id, appointment.dateKey));
      doctorRefs[id] = firestore.collection('doctors').doc(id);
      slotRefs[id] = firestore
          .collection('booked_slots')
          .doc(
            buildBookedSlotDocumentId(
              id,
              appointment.dateKey,
              appointment.time,
            ),
          );
    }

    final bookingResult = await firestore.runTransaction<BookingResult>((
      transaction,
    ) async {
      debugPrint('BOOKING_STAGE=transaction_started');
      String companyName = '';
      if (enterpriseRef != null && employeeRef != null) {
        final company = await transaction.get(enterpriseRef);
        final employee = await transaction.get(employeeRef);
        final companyData = company.data();
        final employeeData = employee.data();
        if (companyData == null ||
            employeeData == null ||
            companyData['ownerId'] != accountId) {
          throw StateError('ENTERPRISE_BOOKING_NOT_FOUND');
        }
        if (employeeData['status'] == 'booked') {
          return BookingResult(
            queueNumber: (employeeData['queueNumber'] as num?)?.toInt() ?? 0,
            doctorName: employeeData['doctorName']?.toString() ?? '',
          );
        }
        if (employeeData['status'] != 'pending' ||
            employeeData['fullName'] != appointment.patientName ||
            employeeData['phone'] != appointment.phone ||
            employeeData['specialtyId'] != appointment.specialtyId ||
            employeeData['dateKey'] != appointment.dateKey ||
            employeeData['time'] != appointment.time ||
            (employeeData['packageId'] ?? '') != appointment.examPackageId) {
          throw StateError('ENTERPRISE_EMPLOYEE_CHANGED');
        }
        companyName = companyData['companyName']?.toString() ?? '';
      }
      final timeLockSnapshot = await transaction.get(timeLockRef);
      if (timeLockSnapshot.exists &&
          timeLockSnapshot.data()?['status'] == 'active') {
        throw StateError('PATIENT_TIME_CONFLICT');
      }
      Map<String, dynamic>? familyProfile;
      if (profileRef != null) {
        final snapshot = await transaction.get(profileRef);
        final data = snapshot.data();
        if (!snapshot.exists || data == null || data['ownerId'] != patientId) {
          throw StateError('PATIENT_PROFILE_NOT_FOUND');
        }
        familyProfile = data;
      }
      debugPrint('BOOKING_STAGE=profile_read');

      var packageName = 'Không chọn gói khám';
      var packagePrice = 0;
      var packageDuration = 0;
      var packageIncludes = <String>[];
      if (packageRef != null) {
        final snapshot = await transaction.get(packageRef);
        final data = snapshot.data();
        if (!snapshot.exists || data == null || data['isActive'] != true) {
          throw StateError('EXAM_PACKAGE_UNAVAILABLE');
        }
        packageName = data['name']?.toString().trim() ?? '';
        packagePrice = (data['price'] as num?)?.toInt() ?? -1;
        packageDuration = (data['durationMinutes'] as num?)?.toInt() ?? 0;
        packageIncludes = data['includes'] is List
            ? (data['includes'] as List).map((item) => item.toString()).toList()
            : <String>[];
        if (packageName.isEmpty || packagePrice < 0 || packageDuration < 1) {
          throw StateError('EXAM_PACKAGE_INVALID');
        }
      }
      debugPrint('BOOKING_STAGE=package_read');

      DocumentSnapshot<Map<String, dynamic>>? promotionSnapshot;
      DocumentSnapshot<Map<String, dynamic>>? redemptionSnapshot;
      var promoCode = '';
      var promoName = '';
      var discountType = 'none';
      var discountValue = 0;
      var discountAmount = 0;
      var finalAmount = packagePrice;
      if (promotionRef != null && redemptionRef != null) {
        promotionSnapshot = await transaction.get(promotionRef);
        redemptionSnapshot = await transaction.get(redemptionRef);
        final data = promotionSnapshot.data();
        if (!promotionSnapshot.exists ||
            data == null ||
            data['isActive'] != true) {
          throw StateError('PROMOTION_UNAVAILABLE');
        }
        if (packageRef == null || packagePrice < 1) {
          throw StateError('PROMOTION_REQUIRES_PACKAGE');
        }
        final startsAt = data['startsAt'];
        final endsAt = data['endsAt'];
        final now = DateTime.now();
        if (startsAt is! Timestamp ||
            endsAt is! Timestamp ||
            now.isBefore(startsAt.toDate()) ||
            now.isAfter(endsAt.toDate())) {
          throw StateError('PROMOTION_EXPIRED');
        }
        if (packagePrice < ((data['minOrderValue'] as num?)?.toInt() ?? 0)) {
          throw StateError('PROMOTION_MIN_ORDER');
        }
        final usageLimit = (data['usageLimit'] as num?)?.toInt() ?? 0;
        final usedCount = (data['usedCount'] as num?)?.toInt() ?? 0;
        if (usageLimit > 0 && usedCount >= usageLimit) {
          throw StateError('PROMOTION_EXHAUSTED');
        }
        final userCount =
            (redemptionSnapshot.data()?['usedCount'] as num?)?.toInt() ?? 0;
        final perUserLimit = (data['perUserLimit'] as num?)?.toInt() ?? 1;
        if (userCount >= perUserLimit) throw StateError('PROMOTION_USER_LIMIT');
        discountType = data['discountType']?.toString() ?? '';
        discountValue = (data['discountValue'] as num?)?.toInt() ?? 0;
        final maxDiscount = (data['maxDiscount'] as num?)?.toInt() ?? 0;
        discountAmount = calculateBookingDiscount(
          price: packagePrice,
          type: discountType,
          value: discountValue,
          maxDiscount: maxDiscount,
        );
        if (discountValue < 1 || discountAmount < 1) {
          throw StateError('PROMOTION_INVALID');
        }
        promoCode = data['code']?.toString() ?? '';
        promoName = data['name']?.toString() ?? '';
        finalAmount = packagePrice - discountAmount;
      }
      debugPrint('BOOKING_STAGE=promotion_read_and_validated');

      final scheduleSnapshots =
          <String, DocumentSnapshot<Map<String, dynamic>>>{};
      final doctorSnapshots =
          <String, DocumentSnapshot<Map<String, dynamic>>>{};
      final slotSnapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final id in candidateIds) {
        scheduleSnapshots[id] = await transaction.get(scheduleRefs[id]!);
      }
      for (final id in candidateIds) {
        doctorSnapshots[id] = await transaction.get(doctorRefs[id]!);
      }
      for (final id in candidateIds) {
        slotSnapshots[id] = await transaction.get(slotRefs[id]!);
      }
      debugPrint(
        'BOOKING_STAGE=schedules_doctors_slots_read; candidates=${candidateIds.length}',
      );

      final candidates = <Map<String, dynamic>>[];
      var hasSchedule = false;
      for (final id in candidateIds) {
        final scheduleSnapshot = scheduleSnapshots[id]!;
        final doctorSnapshot = doctorSnapshots[id]!;
        if (!scheduleSnapshot.exists || !doctorSnapshot.exists) continue;
        final schedule = scheduleSnapshot.data() ?? <String, dynamic>{};
        final doctor = doctorSnapshot.data() ?? <String, dynamic>{};
        if (schedule['isActive'] != true ||
            doctor['isActive'] == false ||
            schedule['doctorId'] != id ||
            schedule['dateKey'] != appointment.dateKey ||
            schedule['specialtyId'] != appointment.specialtyId ||
            doctor['specialtyId'] != appointment.specialtyId ||
            schedule['validSlots'] is! List ||
            !(schedule['validSlots'] as List).contains(appointment.time) ||
            (doctor['name']?.toString().trim() ?? '').isEmpty ||
            doctor['specialty'] != appointment.specialty) {
          continue;
        }
        hasSchedule = true;
        final slotSnapshot = slotSnapshots[id]!;
        final slot = slotSnapshot.data() ?? <String, dynamic>{};
        final counters = bookingSlotCounters(slotSnapshot.exists, slot);
        final count = counters.count;
        final capacity = (schedule['capacityPerSlot'] as num?)?.toInt() ?? 5;
        final next = counters.next;
        if (capacity > count && capacity > 0) {
          candidates.add({
            'id': id,
            'doctorName': doctor['name'].toString().trim(),
            'scheduleRef': scheduleRefs[id],
            'slotRef': slotRefs[id],
            'slotSnapshot': slotSnapshot,
            'count': count,
            'capacity': capacity,
            'next': next,
          });
        }
      }
      if (candidates.isEmpty) {
        if (selectedDoctorId.isNotEmpty) {
          throw StateError('SELECTED_DOCTOR_UNAVAILABLE');
        }
        throw StateError(hasSchedule ? 'SESSION_FULL' : 'SCHEDULE_UNAVAILABLE');
      }
      final selected = chooseBookingDoctor(
        candidates,
        selectedDoctorId: selectedDoctorId,
      );
      final id = selected['id'] as String;
      final doctorName = selected['doctorName'] as String;
      final slotRef =
          selected['slotRef'] as DocumentReference<Map<String, dynamic>>;
      final slotSnapshot =
          selected['slotSnapshot'] as DocumentSnapshot<Map<String, dynamic>>;
      final capacity = selected['capacity'] as int;
      final count = selected['count'] as int;
      final queue = selected['next'] as int;
      final name =
          familyProfile?['fullName']?.toString().trim() ??
          appointment.patientName;
      final phone =
          familyProfile?['phone']?.toString().trim() ?? appointment.phone;
      final relationship =
          familyProfile?['relationship']?.toString().trim() ??
          appointment.patientRelationship;
      if (name.isEmpty || (!isEnterprise && phone.isEmpty)) {
        throw StateError('PATIENT_PROFILE_INCOMPLETE');
      }

      debugPrint(
        'BOOKING_PLAN specialtyId=${appointment.specialtyId} dateKey=${appointment.dateKey} time=${appointment.time} packagePrice=$packagePrice slotExists=${slotSnapshot.exists} bookedBefore=$count capacity=$capacity queue=$queue',
      );

      if (promotionRef != null && redemptionRef != null) {
        debugPrint('BOOKING_STAGE=queue_promotion_writes');
        final data = promotionSnapshot!.data()!;
        final priorUserCount =
            (redemptionSnapshot!.data()?['usedCount'] as num?)?.toInt() ?? 0;
        debugPrint(
          'BOOKING_PLAN promo=${promotionRef.id} usedBefore=${(data['usedCount'] as num?)?.toInt() ?? 0} usageLimit=${(data['usageLimit'] as num?)?.toInt() ?? 0} redemptionExists=${redemptionSnapshot.exists} userUsedBefore=$priorUserCount perUserLimit=${(data['perUserLimit'] as num?)?.toInt() ?? 1} discountType=$discountType discountValue=$discountValue maxDiscount=${(data['maxDiscount'] as num?)?.toInt() ?? 0} discountAmount=$discountAmount',
        );
        transaction.update(promotionRef, {
          'usedCount': ((data['usedCount'] as num?)?.toInt() ?? 0) + 1,
          'lastAppointmentId': appointmentRef.id,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        final redemption = <String, dynamic>{
          'patientId': accountId,
          'usedCount': priorUserCount + 1,
          'lastAppointmentId': appointmentRef.id,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (!redemptionSnapshot.exists) {
          redemption['createdAt'] = FieldValue.serverTimestamp();
        }
        transaction.set(redemptionRef, redemption, SetOptions(merge: true));
      }

      final slotPayload = <String, dynamic>{
        'capacity': capacity,
        'bookedCount': count + 1,
        'nextQueueNumber': queue + 1,
        'status': 'booked',
        'lastAppointmentId': appointmentRef.id,
        'lastAction': 'book',
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (!slotSnapshot.exists) {
        slotPayload.addAll({
          'doctorId': id,
          'doctorName': doctorName,
          'specialtyId': appointment.specialtyId,
          'specialty': appointment.specialty,
          'dateKey': appointment.dateKey,
          'date': appointment.date,
          'time': appointment.time,
          'appointmentId': appointmentRef.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      transaction.set(slotRef, slotPayload, SetOptions(merge: true));
      transaction.set(timeLockRef, {
        'ownerId': accountId,
        'patientId': patientId,
        'patientProfileId': appointment.patientProfileId,
        'dateKey': appointment.dateKey,
        'time': appointment.time,
        'appointmentId': appointmentRef.id,
        'status': 'active',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      debugPrint('BOOKING_STAGE=queue_slot_write');
      transaction.set(appointmentRef, {
        'appointmentId': appointmentRef.id,
        'patientId': patientId,
        'patientName': name,
        'phone': phone,
        'patientProfileId': appointment.patientProfileId,
        'patientRelationship': relationship,
        if (isEnterprise) ...{
          'bookingType': 'enterprise',
          'enterpriseBookingId': appointment.enterpriseBookingId,
          'enterpriseEmployeeId': appointment.enterpriseEmployeeId,
          'enterpriseCompanyName': companyName,
          'bookedBy': accountId,
        },
        'examPackageId': appointment.examPackageId,
        'examPackageName': packageName,
        'examPackagePrice': packagePrice,
        'examPackageDurationMinutes': packageDuration,
        'examPackageIncludes': packageIncludes,
        'promotionId': promotionRef == null ? '' : promotionRef.id,
        'promotionCode': promoCode,
        'promotionName': promoName,
        'promotionDiscountType': discountType,
        'promotionDiscountValue': discountValue,
        'promotionDiscountAmount': discountAmount,
        'promotionOriginalAmount': packagePrice,
        'promotionFinalAmount': finalAmount,
        'specialty': appointment.specialty,
        'specialtyId': appointment.specialtyId,
        'doctor': doctorName,
        'doctorId': id,
        'date': appointment.date,
        'dateKey': appointment.dateKey,
        'time': appointment.time,
        'note': appointment.note,
        'scheduleId':
            (selected['scheduleRef'] as DocumentReference<Map<String, dynamic>>)
                .id,
        'slotId': slotRef.id,
        'queueNumber': queue,
        'slotCapacity': capacity,
        'status': 'Chờ xác nhận',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (employeeRef != null) {
        transaction.update(employeeRef, {
          'status': 'booked',
          'appointmentId': appointmentRef.id,
          'doctorName': doctorName,
          'queueNumber': queue,
          'appointmentStatus': 'Chờ xác nhận',
        });
      }
      debugPrint('BOOKING_STAGE=queue_appointment_write');
      return BookingResult(
        queueNumber: queue,
        doctorName: doctorName,
        discountAmount: discountAmount,
        finalAmount: finalAmount,
      );
    });

    if (isEnterprise) return bookingResult;

    // A notification is secondary to the booking. Write it after the booking
    // transaction so notification rules cannot reject a valid reservation.
    try {
      await notificationRef.set({
        'userId': patientId,
        'appointmentId': appointmentRef.id,
        'type': 'booking_created',
        'appointmentStatus': 'Chờ xác nhận',
        'title': 'Đã tiếp nhận yêu cầu đặt lịch',
        'message':
            'Yêu cầu khám ${appointment.specialty} vào ${appointment.date} lúc ${appointment.time} đã được tiếp nhận. Bác sĩ: ${bookingResult.doctorName}. Mã thứ tự là ${bookingResult.queueNumber}.${bookingResult.discountAmount > 0 ? ' Mã ${appointment.promotionCode} đã giảm ${formatVnd(bookingResult.discountAmount)}; giá sau ưu đãi ${formatVnd(bookingResult.finalAmount)}.' : ''}',
        'isRead': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      debugPrint('BOOKING_STAGE=notification_saved');
    } on FirebaseException catch (error) {
      // Do not report a confirmed booking as failed because its notification
      // could not be saved. The appointment remains visible in the booking list.
      debugPrint(
        'BOOKING_NOTIFICATION_ERROR [${error.code}]: ${error.message}',
      );
    }
    return bookingResult;
  }

  Future<void> bookEnterpriseEmployee(
    String bookingId,
    EnterpriseEmployee employee,
  ) async {
    final candidates = await EnterpriseBookingService().doctorCandidates(
      employee,
    );
    await addAppointment(
      Appointment(
        id: '',
        patientName: employee.fullName,
        phone: employee.phone,
        specialty: employee.specialty,
        specialtyId: employee.specialtyId,
        doctor: employee.preferredDoctorName.isEmpty
            ? 'Tự động phân công'
            : employee.preferredDoctorName,
        date: employee.date,
        dateKey: employee.dateKey,
        time: employee.time,
        note: '',
        patientProfileId: 'enterprise_${bookingId}_${employee.id}',
        patientRelationship: 'Nhân viên doanh nghiệp',
        examPackageId: employee.packageId,
        examPackageName: employee.packageName,
        promotionId: employee.promotionId,
        promotionCode: employee.promotionCode,
        candidateDoctorIds: candidates,
        selectedDoctorId: employee.preferredDoctorId,
        enterpriseBookingId: bookingId,
        enterpriseEmployeeId: employee.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CareNotice>>(
      stream: _careNotices,
      builder: (context, careSnapshot) =>
          StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('users')
                .doc(widget.user.uid)
                .snapshots(),
            builder: (context, snapshot) => _buildPatientShell(
              context,
              NotificationPreferences.fromUser(snapshot.data?.data()),
              careSnapshot.data ?? const [],
              CareNoticeService.readIds(snapshot.data?.data()),
            ),
          ),
    );
  }

  Widget _buildPatientShell(
    BuildContext context,
    Map<String, dynamic> preferences,
    List<CareNotice> careNotices,
    Set<String> readIds,
  ) {
    final visibleCare = careNotices
        .where(
          (notice) => NotificationPreferences.enabled(preferences, notice.type),
        )
        .toList();
    final careUnread = visibleCare
        .where((notice) => !readIds.contains(notice.id))
        .length;
    final pages = <Widget>[
      HomePage(
        onBookTap: openBooking,
        onAppointmentsTap: () => setState(() => selectedIndex = 2),
        onNotificationsTap: () => setState(() => selectedIndex = 3),
        onAccountTap: () => setState(() => selectedIndex = 4),
      ),
      BookingPage(
        patientId: widget.user.uid,
        onCreateAppointment: addAppointment,
        onBookEnterpriseEmployee: bookEnterpriseEmployee,
      ),
      AppointmentsPage(patientId: widget.user.uid),
      NotificationPage(
        userId: widget.user.uid,
        careNotices: visibleCare,
        careReadIds: readIds,
      ),
      AccountPage(user: widget.user),
    ];

    final notificationStream = FirebaseFirestore.instance
        .collection('notifications')
        .where('userId', isEqualTo: widget.user.uid)
        .limit(100)
        .snapshots();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = kIsWeb && constraints.maxWidth >= 1020;
        return Scaffold(
          backgroundColor: pageColor,
          body: SafeArea(
            child: Row(
              children: [
                if (isDesktop)
                  StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: notificationStream,
                    builder: (context, snapshot) {
                      final unreadCount =
                          (snapshot.data?.docs ?? [])
                              .where(
                                (document) =>
                                    document.data()['isRead'] != true &&
                                    NotificationPreferences.visible(
                                      document.data(),
                                      preferences,
                                    ),
                              )
                              .length +
                          careUnread;
                      return _PatientSidebar(
                        selectedIndex: selectedIndex,
                        onSelected: (index) =>
                            setState(() => selectedIndex = index),
                        displayName: widget.user.displayName ?? 'Bệnh nhân',
                        email: widget.user.email ?? '',
                        unreadCount: unreadCount,
                      );
                    },
                  ),
                Expanded(
                  child: Column(
                    children: [
                      if (isDesktop)
                        _PatientDesktopHeader(
                          selectedIndex: selectedIndex,
                          displayName: widget.user.displayName ?? 'Bệnh nhân',
                          email: widget.user.email ?? '',
                        ),
                      Expanded(child: pages[selectedIndex]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: selectedIndex == 0
              ? FloatingActionButton.extended(
                  onPressed: _openAssistant,
                  backgroundColor: const Color(0xFF173B3D),
                  foregroundColor: Colors.white,
                  elevation: 5,
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: const Text(
                    'Trợ lý Medora',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                )
              : null,
          bottomNavigationBar: isDesktop
              ? null
              : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: notificationStream,
                  builder: (context, snapshot) {
                    final unreadCount =
                        (snapshot.data?.docs ?? [])
                            .where(
                              (document) =>
                                  document.data()['isRead'] != true &&
                                  NotificationPreferences.visible(
                                    document.data(),
                                    preferences,
                                  ),
                            )
                            .length +
                        careUnread;
                    final unreadLabel = unreadCount > 99
                        ? '99+'
                        : '$unreadCount';

                    return NavigationBar(
                      selectedIndex: selectedIndex,
                      onDestinationSelected: (index) {
                        setState(() => selectedIndex = index);
                      },
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: 'Trang chủ',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.calendar_month_outlined),
                          selectedIcon: Icon(Icons.calendar_month_rounded),
                          label: 'Đặt lịch',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.assignment_outlined),
                          selectedIcon: Icon(Icons.assignment_rounded),
                          label: 'Lịch khám',
                        ),
                        NavigationDestination(
                          icon: Badge(
                            isLabelVisible: unreadCount > 0,
                            label: Text(unreadLabel),
                            child: const Icon(Icons.notifications_none_rounded),
                          ),
                          selectedIcon: Badge(
                            isLabelVisible: unreadCount > 0,
                            label: Text(unreadLabel),
                            child: const Icon(Icons.notifications_rounded),
                          ),
                          label: 'Thông báo',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.person_outline_rounded),
                          selectedIcon: Icon(Icons.person_rounded),
                          label: 'Tài khoản',
                        ),
                      ],
                    );
                  },
                ),
        );
      },
    );
  }
}

class _PatientSidebar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final String displayName;
  final String email;
  final int unreadCount;

  const _PatientSidebar({
    required this.selectedIndex,
    required this.onSelected,
    required this.displayName,
    required this.email,
    required this.unreadCount,
  });

  static const _items = <(String, String, IconData)>[
    ('Trang chủ', 'Tổng quan sức khỏe', Icons.home_rounded),
    ('Đặt lịch', 'Chọn bác sĩ & thời gian', Icons.calendar_month_rounded),
    ('Lịch khám', 'Lịch hẹn & kết quả khám', Icons.event_note_rounded),
    ('Thông báo', 'Cập nhật mới nhất', Icons.notifications_rounded),
    ('Tài khoản', 'Thông tin cá nhân', Icons.person_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 258,
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF123E43), Color(0xFF0B6269), Color(0xFF087F8C)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 45,
                height: 45,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                ),
                child: const Icon(
                  Icons.health_and_safety_rounded,
                  color: Colors.white,
                  size: 27,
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
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.3,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'HEALTHCARE',
                    style: TextStyle(
                      color: Color(0xFFB8DCD5),
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 38),
          const Padding(
            padding: EdgeInsets.only(left: 10, bottom: 12),
            child: Text(
              'KHÔNG GIAN CỦA BẠN',
              style: TextStyle(
                color: Color(0xFFB4D3CE),
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
              ),
            ),
          ),
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Material(
                color: selectedIndex == i
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(15),
                child: InkWell(
                  onTap: () => onSelected(i),
                  borderRadius: BorderRadius.circular(15),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _items[i].$3,
                          color: selectedIndex == i
                              ? Colors.white
                              : const Color(0xFFB8D5D1),
                          size: 21,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _items[i].$1,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: selectedIndex == i
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _items[i].$2,
                                style: TextStyle(
                                  color: Colors.white.withValues(
                                    alpha: selectedIndex == i ? 0.78 : 0.54,
                                  ),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i == 3 && unreadCount > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFD6C2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              unreadCount > 99 ? '99+' : '$unreadCount',
                              style: const TextStyle(
                                color: Color(0xFF8E4C3F),
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        if (selectedIndex == i)
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Colors.white,
                            size: 13,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.favorite_rounded,
                  color: Color(0xFFFFC5AE),
                  size: 20,
                ),
                SizedBox(height: 10),
                Text(
                  'Sức khỏe là ưu tiên',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Chủ động theo dõi lịch khám và chăm sóc bản thân mỗi ngày.',
                  style: TextStyle(
                    color: Color(0xFFD2E6E2),
                    height: 1.4,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: Colors.white.withValues(alpha: 0.17),
                child: const Icon(
                  Icons.person_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFB8D5D1),
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PatientDesktopHeader extends StatelessWidget {
  final int selectedIndex;
  final String displayName;
  final String email;

  const _PatientDesktopHeader({
    required this.selectedIndex,
    required this.displayName,
    required this.email,
  });

  static const _titles = [
    ('Chào mừng trở lại', 'Hôm nay bạn cảm thấy thế nào?'),
    ('Đặt lịch khám', 'Tìm thời gian phù hợp với lịch trình của bạn.'),
    ('Lịch khám & hồ sơ', 'Theo dõi cuộc hẹn và xem lại kết quả khám.'),
    ('Thông báo', 'Những cập nhật mới từ phòng khám.'),
    ('Tài khoản', 'Quản lý thông tin và thiết lập cá nhân.'),
  ];

  @override
  Widget build(BuildContext context) {
    final title = _titles[selectedIndex.clamp(0, _titles.length - 1).toInt()];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 17),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: softBorderColor)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.$1,
                  style: const TextStyle(
                    color: inkColor,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  title.$2,
                  style: const TextStyle(
                    color: Color(0xFF7B908C),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: pageColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: softBorderColor),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 15,
                  backgroundColor: mintColor,
                  child: Icon(
                    Icons.person_rounded,
                    size: 17,
                    color: primaryColor,
                  ),
                ),
                const SizedBox(width: 9),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: const TextStyle(
                        color: inkColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      email,
                      style: const TextStyle(
                        color: Color(0xFF7B908C),
                        fontSize: 9,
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
  }
}

// ============================================================
// TRANG CHỦ
// ============================================================

// ============================================================
// DỮ LIỆU CHUYÊN KHOA VÀ BÁC SĨ ĐỌC TỪ FIRESTORE
// ============================================================

class ClinicSpecialty {
  final String id;
  final String name;
  final String description;
  final bool isActive;

  const ClinicSpecialty({
    required this.id,
    required this.name,
    this.description = '',
    this.isActive = true,
  });

  factory ClinicSpecialty.fromFirestore(String id, Map<String, dynamic> data) {
    return ClinicSpecialty(
      id: id,
      name: data['name']?.toString() ?? 'Chưa có tên',
      description: data['description']?.toString() ?? '',
      isActive: data['isActive'] != false,
    );
  }
}

class ClinicDoctor {
  final String id;
  final String name;
  final String specialtyId;
  final String specialty;
  final String phone;
  final String email;
  final String description;
  final String photoUrl;
  final int? yearsExperience;
  final String title;
  final String education;
  final bool isActive;

  const ClinicDoctor({
    required this.id,
    required this.name,
    required this.specialtyId,
    required this.specialty,
    this.phone = '',
    this.email = '',
    this.description = '',
    this.photoUrl = '',
    this.yearsExperience,
    this.title = '',
    this.education = '',
    this.isActive = true,
  });

  factory ClinicDoctor.fromFirestore(String id, Map<String, dynamic> data) {
    final experience = data['yearsExperience'] ?? data['experienceYears'];
    return ClinicDoctor(
      id: id,
      name: data['name']?.toString() ?? 'Chưa có tên',
      specialtyId: data['specialtyId']?.toString() ?? '',
      specialty: data['specialty']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      description: data['description']?.toString() ?? '',
      photoUrl: (data['photoUrl'] ?? data['avatarUrl'] ?? '').toString(),
      yearsExperience: experience is num
          ? experience.toInt()
          : int.tryParse(experience?.toString() ?? ''),
      title: data['title']?.toString() ?? '',
      education: data['education']?.toString() ?? '',
      isActive: data['isActive'] != false,
    );
  }
}

// ============================================================
// TRANG CHỦ - DỮ LIỆU THAY ĐỔI THEO FIRESTORE
// ============================================================

class HomePage extends StatelessWidget {
  final VoidCallback onBookTap;
  final VoidCallback? onAppointmentsTap;
  final VoidCallback? onNotificationsTap;
  final VoidCallback? onAccountTap;

  // Các tham số preview chỉ dùng trong widget test; app thật đọc Firestore.
  final List<ClinicSpecialty>? previewSpecialties;
  final List<ClinicDoctor>? previewDoctors;

  const HomePage({
    super.key,
    required this.onBookTap,
    this.onAppointmentsTap,
    this.onNotificationsTap,
    this.onAccountTap,
    this.previewSpecialties,
    this.previewDoctors,
  });

  static const Map<String, (IconData, Color, Color)> _specialtyStyles = {
    'Tim mạch': (Icons.favorite_rounded, Color(0xFFFFE7E7), Color(0xFFD94C55)),
    'Nhi khoa': (
      Icons.child_care_rounded,
      Color(0xFFE4F2FF),
      Color(0xFF3478C8),
    ),
    'Nha khoa': (Icons.mood_rounded, Color(0xFFE4F8EE), Color(0xFF299568)),
    'Da liễu': (
      Icons.face_retouching_natural_rounded,
      Color(0xFFFFF0DC),
      Color(0xFFD18B32),
    ),
    'Mắt': (
      Icons.remove_red_eye_outlined,
      Color(0xFFF0E8FF),
      Color(0xFF8055C9),
    ),
  };

  Widget _loading() => const Center(child: CircularProgressIndicator());

  Widget _error(String message) => Padding(
    padding: const EdgeInsets.all(20),
    child: Text(message, style: const TextStyle(color: Colors.red)),
  );

  void _showDoctorDetails(
    BuildContext context,
    ClinicDoctor doctor,
    String specialty,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(doctor.name),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  specialty,
                  style: const TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (doctor.yearsExperience != null) ...[
                  const SizedBox(height: 10),
                  Text('${doctor.yearsExperience} năm kinh nghiệm'),
                ],
                if (doctor.education.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text('Đào tạo · ${doctor.education}'),
                ],
                if (doctor.description.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(doctor.description),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              onBookTap();
            },
            child: const Text('Mở đặt lịch'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (previewSpecialties != null && previewDoctors != null) {
      return _buildHome(context, previewSpecialties!, previewDoctors!);
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('specialties').snapshots(),
      builder: (context, specialtySnapshot) {
        if (specialtySnapshot.connectionState == ConnectionState.waiting) {
          return _loading();
        }
        if (specialtySnapshot.hasError) {
          return _error(
            'Không tải được chuyên khoa: ${specialtySnapshot.error}',
          );
        }

        final specialties =
            (specialtySnapshot.data?.docs ?? [])
                .map((doc) => ClinicSpecialty.fromFirestore(doc.id, doc.data()))
                .where((item) => item.isActive)
                .toList()
              ..sort((a, b) => a.name.compareTo(b.name));

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('doctors').snapshots(),
          builder: (context, doctorSnapshot) {
            if (doctorSnapshot.connectionState == ConnectionState.waiting) {
              return _loading();
            }
            if (doctorSnapshot.hasError) {
              return _error('Không tải được bác sĩ: ${doctorSnapshot.error}');
            }

            final doctors =
                (doctorSnapshot.data?.docs ?? [])
                    .map(
                      (doc) => ClinicDoctor.fromFirestore(doc.id, doc.data()),
                    )
                    .where((item) => item.isActive)
                    .toList()
                  ..sort((a, b) => a.name.compareTo(b.name));

            return _buildHome(context, specialties, doctors);
          },
        );
      },
    );
  }

  Widget _buildHome(
    BuildContext context,
    List<ClinicSpecialty> specialties,
    List<ClinicDoctor> doctors,
  ) {
    final specialtyNames = {
      for (final specialty in specialties) specialty.id: specialty.name,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 620;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            compact ? 18 : 30,
            24,
            compact ? 18 : 30,
            34,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1160),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 47,
                        height: 47,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF087F8C), Color(0xFF15545B)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x26087F8C),
                              blurRadius: 15,
                              offset: Offset(0, 7),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.health_and_safety_rounded,
                          color: Colors.white,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'MEDORA',
                              style: TextStyle(
                                color: inkColor,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.1,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'CHĂM SÓC SỨC KHỎE CỦA BẠN',
                              style: TextStyle(
                                color: Color(0xFF78908B),
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!compact) const Spacer(),
                      if (!compact)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(color: softBorderColor),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.verified_rounded,
                                color: Color(0xFF299568),
                                size: 15,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Đặt lịch trực tuyến',
                                style: TextStyle(
                                  color: inkColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 25),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(compact ? 22 : 30),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF123F45),
                          Color(0xFF087F8C),
                          Color(0xFF169A98),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x26075C62),
                          blurRadius: 28,
                          offset: Offset(0, 14),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          right: compact ? -34 : 115,
                          top: -65,
                          child: Container(
                            width: 190,
                            height: 190,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.055),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.13,
                                      ),
                                      borderRadius: BorderRadius.circular(30),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.16,
                                        ),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.auto_awesome_rounded,
                                          color: Color(0xFFFFD5B8),
                                          size: 14,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          'CHĂM SÓC CHỦ ĐỘNG',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.3,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Text(
                                    'Sức khỏe tốt bắt đầu\ntừ một lịch hẹn tốt.',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: compact ? 26 : 34,
                                      height: 1.18,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Chọn chuyên khoa, tìm bác sĩ phù hợp và chủ động sắp xếp thời gian khám của bạn.',
                                    style: TextStyle(
                                      color: Color(0xFFD8ECE8),
                                      fontSize: 12,
                                      height: 1.65,
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  FilledButton.icon(
                                    onPressed: onBookTap,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: const Color(0xFF0B6269),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.calendar_month_rounded,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Đặt lịch ngay',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!compact) ...[
                              const SizedBox(width: 26),
                              Container(
                                width: 176,
                                height: 176,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(38),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Container(
                                      width: 126,
                                      height: 126,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.10,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const Icon(
                                      Icons.health_and_safety_rounded,
                                      color: Colors.white,
                                      size: 100,
                                    ),
                                    Positioned(
                                      right: 18,
                                      top: 18,
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFD7BC),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.favorite_rounded,
                                          color: Color(0xFFB45F4F),
                                          size: 19,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 16,
                                      bottom: 19,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFC8E9DE),
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.add_rounded,
                                          color: Color(0xFF155E5B),
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: const [
                      _HomeFeaturePill(
                        icon: Icons.schedule_rounded,
                        title: 'Chủ động thời gian',
                      ),
                      _HomeFeaturePill(
                        icon: Icons.verified_user_outlined,
                        title: 'Thông tin rõ ràng',
                      ),
                      _HomeFeaturePill(
                        icon: Icons.notifications_active_outlined,
                        title: 'Theo dõi lịch hẹn',
                      ),
                    ],
                  ),
                  const SizedBox(height: 34),
                  SectionTitle(
                    title: 'Truy cập nhanh',
                    subtitle: 'Theo dõi và quản lý lịch khám của bạn',
                  ),
                  const SizedBox(height: 14),
                  MedoraQuickActions(
                    actions: [
                      MedoraQuickAction(
                        Icons.calendar_month_rounded,
                        'Đặt lịch',
                        onBookTap,
                      ),
                      if (onAppointmentsTap != null)
                        MedoraQuickAction(
                          Icons.assignment_outlined,
                          'Lịch khám',
                          onAppointmentsTap!,
                        ),
                      if (onNotificationsTap != null)
                        MedoraQuickAction(
                          Icons.notifications_none_rounded,
                          'Thông báo',
                          onNotificationsTap!,
                        ),
                      if (onAccountTap != null)
                        MedoraQuickAction(
                          Icons.person_outline_rounded,
                          'Tài khoản',
                          onAccountTap!,
                        ),
                    ],
                  ),
                  const SizedBox(height: 30),
                  SectionTitle(
                    title: 'Chuyên khoa',
                    subtitle: 'Lựa chọn dịch vụ chăm sóc phù hợp',
                  ),
                  const SizedBox(height: 16),
                  if (specialties.isEmpty)
                    const _PatientEmptyMessage(
                      message: 'Phòng khám chưa có chuyên khoa đang hoạt động.',
                    )
                  else
                    SizedBox(
                      height: 150,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: specialties.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 13),
                        itemBuilder: (context, index) {
                          final item = specialties[index];
                          final style =
                              _specialtyStyles[item.name] ??
                              (
                                Icons.medical_services_outlined,
                                const Color(0xFFE3F2EF),
                                primaryColor,
                              );
                          return Container(
                            width: compact ? 142 : 158,
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: softBorderColor),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x080B4F4D),
                                  blurRadius: 16,
                                  offset: Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 51,
                                  height: 51,
                                  decoration: BoxDecoration(
                                    color: style.$2,
                                    borderRadius: BorderRadius.circular(17),
                                  ),
                                  child: Icon(
                                    style.$1,
                                    color: style.$3,
                                    size: 27,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: inkColor,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'KHÁM CHUYÊN KHOA',
                                  style: TextStyle(
                                    color: Color(0xFF91A29E),
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 34),
                  SectionTitle(
                    title: 'Bác sĩ nổi bật',
                    subtitle:
                        'Đội ngũ chuyên môn đang hoạt động tại phòng khám',
                  ),
                  const SizedBox(height: 16),
                  if (doctors.isEmpty)
                    const _PatientEmptyMessage(
                      message: 'Phòng khám chưa có bác sĩ đang hoạt động.',
                    )
                  else
                    SizedBox(
                      height: 248,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: doctors.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final doctor = doctors[index];
                          final specialtyName =
                              specialtyNames[doctor.specialtyId] ??
                              (doctor.specialty.isNotEmpty
                                  ? doctor.specialty
                                  : 'Chưa phân chuyên khoa');
                          return Container(
                            width: compact ? 258 : 282,
                            padding: const EdgeInsets.all(17),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: softBorderColor),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x080B4F4D),
                                  blurRadius: 18,
                                  offset: Offset(0, 7),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 58,
                                      height: 58,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Color(0xFFDFF1EB),
                                            Color(0xFFEAF4F7),
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(19),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: doctor.photoUrl.isEmpty
                                          ? const Icon(
                                              Icons.person_rounded,
                                              color: primaryColor,
                                              size: 39,
                                            )
                                          : Image.network(
                                              doctor.photoUrl,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  const Icon(
                                                    Icons.person_rounded,
                                                    color: primaryColor,
                                                    size: 39,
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
                                            doctor.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: inkColor,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                              height: 1.25,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: mintColor,
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              specialtyName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: primaryColor,
                                                fontSize: 9,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  doctor.description.isNotEmpty
                                      ? doctor.description
                                      : 'Bác sĩ thuộc đội ngũ chuyên môn của phòng khám.',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF70817D),
                                    fontSize: 11,
                                    height: 1.5,
                                  ),
                                ),
                                const Spacer(),
                                const Divider(color: softBorderColor),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.verified_rounded,
                                      color: Color(0xFF299568),
                                      size: 15,
                                    ),
                                    const SizedBox(width: 5),
                                    const Expanded(
                                      child: Text(
                                        'Đang tiếp nhận lịch',
                                        style: TextStyle(
                                          color: Color(0xFF52736A),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _showDoctorDetails(
                                        context,
                                        doctor,
                                        specialtyName,
                                      ),
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                        ),
                                        foregroundColor: primaryColor,
                                      ),
                                      icon: const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 15,
                                      ),
                                      label: const Text(
                                        'Chi tiết',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE7F2EF),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: primaryColor,
                          size: 20,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Lịch khám và trạng thái đặt hẹn được cập nhật trực tiếp từ hệ thống phòng khám.',
                            style: TextStyle(
                              color: Color(0xFF52736A),
                              fontSize: 10,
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
  }
}

class _HomeFeaturePill extends StatelessWidget {
  final IconData icon;
  final String title;

  const _HomeFeaturePill({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: softBorderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: primaryColor, size: 16),
          const SizedBox(width: 7),
          Text(
            title,
            style: const TextStyle(
              color: inkColor,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _PatientEmptyMessage extends StatelessWidget {
  final String message;

  const _PatientEmptyMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(message, style: const TextStyle(color: Colors.black54)),
    );
  }
}

// ============================================================
// MÀN HÌNH ĐẶT LỊCH - ĐỌC BÁC SĨ / CHUYÊN KHOA TỪ FIRESTORE
// ============================================================

class BookingPage extends StatelessWidget {
  final String patientId;
  final Future<BookingResult> Function(Appointment) onCreateAppointment;
  final Future<void> Function(String, EnterpriseEmployee)
  onBookEnterpriseEmployee;

  const BookingPage({
    super.key,
    required this.patientId,
    required this.onCreateAppointment,
    required this.onBookEnterpriseEmployee,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('specialties').snapshots(),
      builder: (context, specialtySnapshot) {
        if (specialtySnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (specialtySnapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không tải được chuyên khoa: ${specialtySnapshot.error}',
              ),
            ),
          );
        }

        final specialties =
            (specialtySnapshot.data?.docs ?? [])
                .map((doc) => ClinicSpecialty.fromFirestore(doc.id, doc.data()))
                .where((item) => item.isActive)
                .toList()
              ..sort((a, b) => a.name.compareTo(b.name));

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('doctors').snapshots(),
          builder: (context, doctorSnapshot) {
            if (doctorSnapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (doctorSnapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Không tải được bác sĩ: ${doctorSnapshot.error}'),
                ),
              );
            }

            final doctors =
                (doctorSnapshot.data?.docs ?? [])
                    .map(
                      (doc) => ClinicDoctor.fromFirestore(doc.id, doc.data()),
                    )
                    .where((item) => item.isActive)
                    .toList()
                  ..sort((a, b) => a.name.compareTo(b.name));

            if (specialties.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Hiện chưa có chuyên khoa đang hoạt động. Vui lòng quay lại sau.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('patient_profiles')
                  .where('ownerId', isEqualTo: patientId)
                  .snapshots(),
              builder: (context, profileSnapshot) {
                if (profileSnapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Không tải được hồ sơ người thân: ${profileSnapshot.error}',
                      ),
                    ),
                  );
                }
                return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('exam_packages')
                      .where('isActive', isEqualTo: true)
                      .snapshots(),
                  builder: (context, packageSnapshot) {
                    if (packageSnapshot.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Không tải được gói khám: ${packageSnapshot.error}',
                          ),
                        ),
                      );
                    }
                    final packages = [...?packageSnapshot.data?.docs]
                      ..sort(
                        (a, b) => (a.data()['name']?.toString() ?? '')
                            .compareTo(b.data()['name']?.toString() ?? ''),
                      );
                    return BookingTypeSelector(
                      patientId: patientId,
                      specialties: specialties
                          .map((s) => EnterpriseOption(s.id, s.name))
                          .toList(),
                      packages: packages
                          .map(
                            (p) => EnterpriseOption(
                              p.id,
                              p.data()['name']?.toString() ?? '',
                              price: (p.data()['price'] as num?)?.toInt() ?? 0,
                            ),
                          )
                          .toList(),
                      onBookEmployee: onBookEnterpriseEmployee,
                      personalForm: _BookingForm(
                        patientId: patientId,
                        specialties: specialties,
                        doctors: doctors,
                        familyProfiles: profileSnapshot.data?.docs ?? const [],
                        examPackages: packages,
                        onCreateAppointment: onCreateAppointment,
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _BookingForm extends StatefulWidget {
  final String patientId;
  final List<ClinicSpecialty> specialties;
  final List<ClinicDoctor> doctors;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> familyProfiles;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> examPackages;
  final Future<BookingResult> Function(Appointment) onCreateAppointment;

  const _BookingForm({
    required this.patientId,
    required this.specialties,
    required this.doctors,
    required this.familyProfiles,
    required this.examPackages,
    required this.onCreateAppointment,
  });

  @override
  State<_BookingForm> createState() => _BookingFormState();
}

class _BookingFormState extends State<_BookingForm> {
  final _formKey = GlobalKey<FormState>();
  final _sectionKeys = List.generate(6, (_) => GlobalKey());
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _noteController = TextEditingController();
  final _promotionCodeController = TextEditingController();

  String? selectedSpecialtyId;
  String? selectedDate;
  String? selectedDateKey;
  String? selectedTime;
  List<String> _candidateDoctorIdsForSelection = const [];
  bool _manualDoctorSelection = false;
  String _selectedDoctorId = '';
  String _selectedPatientProfileId = 'self';
  String _selfNameDraft = '';
  String _selfPhoneDraft = '';
  String _selectedExamPackageId = '';
  String _appliedPromotionId = '';
  String _appliedPromotionCode = '';
  String _appliedPromotionName = '';
  int _appliedPromotionDiscountAmount = 0;
  bool _isApplyingPromotion = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    selectedSpecialtyId = widget.specialties.first.id;
  }

  QueryDocumentSnapshot<Map<String, dynamic>>? get _selectedFamilyProfile {
    if (_selectedPatientProfileId == 'self') return null;
    for (final profile in widget.familyProfiles) {
      if (profile.id == _selectedPatientProfileId) return profile;
    }
    return null;
  }

  String get _selectedRelationship =>
      _selectedFamilyProfile?.data()['relationship']?.toString() ?? 'Bản thân';

  QueryDocumentSnapshot<Map<String, dynamic>>? get _selectedExamPackage {
    if (_selectedExamPackageId.isEmpty) return null;
    for (final package in widget.examPackages) {
      if (package.id == _selectedExamPackageId) return package;
    }
    return null;
  }

  int get _selectedPackagePrice =>
      (_selectedExamPackage?.data()['price'] as num?)?.toInt() ?? 0;

  void _clearAppliedPromotion() {
    _appliedPromotionId = '';
    _appliedPromotionCode = '';
    _appliedPromotionName = '';
    _appliedPromotionDiscountAmount = 0;
  }

  int _calculatePromotionDiscount(Map<String, dynamic> data, int amount) {
    final type = data['discountType']?.toString() ?? '';
    final value = (data['discountValue'] as num?)?.toInt() ?? 0;
    final maxDiscount = (data['maxDiscount'] as num?)?.toInt() ?? 0;
    return calculateBookingDiscount(
      price: amount,
      type: type,
      value: value,
      maxDiscount: maxDiscount,
    );
  }

  Future<void> _applyPromotion() async {
    if (_selectedExamPackage == null || _selectedPackagePrice < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mã ưu đãi chỉ áp dụng khi chọn gói khám có giá.'),
        ),
      );
      return;
    }
    final code = _promotionCodeController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9_-]{3,24}$').hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Mã ưu đãi gồm 3–24 ký tự A–Z, số, dấu gạch ngang hoặc gạch dưới.',
          ),
        ),
      );
      return;
    }
    setState(() => _isApplyingPromotion = true);
    try {
      final promotionRef = FirebaseFirestore.instance
          .collection('promotions')
          .doc(code);
      final snapshot = await promotionRef.get();
      if (!snapshot.exists) throw StateError('PROMOTION_NOT_FOUND');
      final data = snapshot.data() ?? <String, dynamic>{};
      final now = DateTime.now();
      final startsAt = data['startsAt'];
      final endsAt = data['endsAt'];
      if (data['isActive'] != true ||
          startsAt is! Timestamp ||
          endsAt is! Timestamp ||
          now.isBefore(startsAt.toDate()) ||
          now.isAfter(endsAt.toDate())) {
        throw StateError('PROMOTION_EXPIRED');
      }
      final limit = (data['usageLimit'] as num?)?.toInt() ?? 0;
      final used = (data['usedCount'] as num?)?.toInt() ?? 0;
      if (limit > 0 && used >= limit) throw StateError('PROMOTION_EXHAUSTED');
      final redemption = await promotionRef
          .collection('redemptions')
          .doc(widget.patientId)
          .get();
      final userUsed = (redemption.data()?['usedCount'] as num?)?.toInt() ?? 0;
      final userLimit = (data['perUserLimit'] as num?)?.toInt() ?? 1;
      if (userUsed >= userLimit) throw StateError('PROMOTION_USER_LIMIT');
      if (_selectedPackagePrice <
          ((data['minOrderValue'] as num?)?.toInt() ?? 0)) {
        throw StateError('PROMOTION_MIN_ORDER');
      }
      final discount = _calculatePromotionDiscount(data, _selectedPackagePrice);
      if (discount < 1 || (data['name']?.toString().trim() ?? '').isEmpty) {
        throw StateError('PROMOTION_INVALID');
      }
      if (!mounted) return;
      setState(() {
        _appliedPromotionId = snapshot.id;
        _appliedPromotionCode = code;
        _appliedPromotionName = data['name']?.toString() ?? 'Ưu đãi';
        _appliedPromotionDiscountAmount = discount;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã áp dụng $code · giảm ${formatVnd(discount)}.'),
        ),
      );
    } on StateError catch (error) {
      if (!mounted) return;
      final message = switch (error.message) {
        'PROMOTION_NOT_FOUND' => 'Không tìm thấy mã ưu đãi này.',
        'PROMOTION_EXPIRED' =>
          'Mã ưu đãi chưa bắt đầu, đã hết hạn hoặc đang tạm ngưng.',
        'PROMOTION_EXHAUSTED' => 'Mã ưu đãi đã hết lượt sử dụng.',
        'PROMOTION_USER_LIMIT' =>
          'Tài khoản đã sử dụng hết số lượt của mã này.',
        'PROMOTION_MIN_ORDER' =>
          'Gói khám chưa đạt giá trị tối thiểu để áp dụng mã.',
        _ => 'Mã ưu đãi không hợp lệ.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể kiểm tra mã ưu đãi: ${error.message ?? error.code}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isApplyingPromotion = false);
    }
  }

  void _selectPatientProfile(String? profileId) {
    if (profileId == null) return;
    if (_selectedPatientProfileId == 'self') {
      _selfNameDraft = _nameController.text;
      _selfPhoneDraft = _phoneController.text;
    }
    setState(() {
      _selectedPatientProfileId = profileId;
      if (profileId == 'self') {
        _nameController.text = _selfNameDraft;
        _phoneController.text = _selfPhoneDraft;
      } else {
        final profile = _selectedFamilyProfile;
        if (profile != null) {
          final data = profile.data();
          _nameController.text = data['fullName']?.toString() ?? '';
          _phoneController.text = data['phone']?.toString() ?? '';
        }
      }
    });
  }

  Future<void> _openFamilyProfiles() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PatientProfilesPage(ownerId: widget.patientId),
      ),
    );
    if (!mounted) return;
    if (_selectedPatientProfileId != 'self' && _selectedFamilyProfile == null) {
      setState(() {
        _selectedPatientProfileId = 'self';
        _nameController.text = _selfNameDraft;
        _phoneController.text = _selfPhoneDraft;
      });
    }
  }

  @override
  void didUpdateWidget(covariant _BookingForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedPatientProfileId != 'self') {
      final profile = _selectedFamilyProfile;
      if (profile == null) {
        _selectedPatientProfileId = 'self';
        _nameController.text = _selfNameDraft;
        _phoneController.text = _selfPhoneDraft;
      } else {
        final data = profile.data();
        _nameController.text = data['fullName']?.toString() ?? '';
        _phoneController.text = data['phone']?.toString() ?? '';
      }
    }
    if (!widget.specialties.any((item) => item.id == selectedSpecialtyId)) {
      selectedSpecialtyId = widget.specialties.isEmpty
          ? null
          : widget.specialties.first.id;
      selectedTime = null;
      _candidateDoctorIdsForSelection = const [];
      _selectedDoctorId = '';
    }
    if (_selectedExamPackageId.isNotEmpty && _selectedExamPackage == null) {
      _selectedExamPackageId = '';
      _clearAppliedPromotion();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _noteController.dispose();
    _promotionCodeController.dispose();
    super.dispose();
  }

  String formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
  }

  Future<void> chooseDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 90)),
      helpText: 'Chọn ngày khám',
      cancelText: 'Hủy',
      confirmText: 'Chọn ngày',
    );

    if (picked != null && mounted) {
      setState(() {
        selectedDate = formatDate(picked);
        selectedDateKey = formatDateKey(picked);
        selectedTime = null;
        _candidateDoctorIdsForSelection = const [];
        _selectedDoctorId = '';
      });
    }
  }

  InputDecoration fieldDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: const Color(0xFF73918B)),
      filled: true,
      fillColor: const Color(0xFFFAFCFB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: softBorderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: softBorderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: primaryColor, width: 1.4),
      ),
    );
  }

  Widget summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 105,
            child: Text(label, style: const TextStyle(color: Colors.black54)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleSlotPicker() {
    final specialtyId = selectedSpecialtyId;
    final dateKey = selectedDateKey;

    if (specialtyId == null) {
      return const Text('Hãy chọn chuyên khoa trước.');
    }
    if (dateKey == null) {
      return const Text(
        'Chọn ngày khám để xem những khung giờ có bác sĩ trực trong chuyên khoa này.',
        style: TextStyle(color: Colors.black54),
      );
    }

    final specialtyName = widget.specialties
        .firstWhere((item) => item.id == specialtyId)
        .name;
    final activeDoctors = <String, ClinicDoctor>{
      for (final doctor in widget.doctors)
        if (doctor.isActive &&
            doctor.specialtyId == specialtyId &&
            doctor.specialty == specialtyName)
          doctor.id: doctor,
    };
    if (activeDoctors.isEmpty) {
      return const Text(
        'Chuyên khoa này hiện chưa có bác sĩ đang hoạt động.',
        style: TextStyle(color: Colors.deepOrange),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      // A single-field date query avoids a composite-index requirement.
      // Specialty and active-state filtering is performed against the live data.
      stream: FirebaseFirestore.instance
          .collection('doctor_schedules')
          .where('dateKey', isEqualTo: dateKey)
          .snapshots(),
      builder: (context, scheduleSnapshot) {
        if (scheduleSnapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (scheduleSnapshot.hasError) {
          return Text('Không tải được lịch trực: ${scheduleSnapshot.error}');
        }

        final schedules = (scheduleSnapshot.data?.docs ?? []).where((doc) {
          final data = doc.data();
          final doctorId = data['doctorId']?.toString() ?? '';
          return data['dateKey'] == dateKey &&
              data['specialtyId'] == specialtyId &&
              data['isActive'] == true &&
              activeDoctors.containsKey(doctorId);
        }).toList();

        if (schedules.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Không có bác sĩ thuộc chuyên khoa này trực vào ngày đã chọn. '
              'Vui lòng chọn ngày khác.',
              style: TextStyle(color: Colors.deepOrange),
            ),
          );
        }

        final schedulesByTime =
            <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
        for (final scheduleDoc in schedules) {
          final data = scheduleDoc.data();
          final rawSlots = data['validSlots'];
          final List<String> slots;
          if (rawSlots is List) {
            slots = rawSlots
                .whereType<String>()
                .where(
                  (time) =>
                      RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time),
                )
                .toSet()
                .toList();
          } else {
            // Firestore Rules require validSlots. Do not display a generated
            // legacy slot that would be rejected when the patient submits.
            slots = const <String>[];
          }
          for (final time in slots) {
            schedulesByTime.putIfAbsent(time, () => []).add(scheduleDoc);
          }
        }

        if (schedulesByTime.isEmpty) {
          return const Text(
            'Lịch trực chưa có danh sách khung giờ hợp lệ. '
            'Admin cần chuyển đổi lịch cũ trước khi nhận đặt khám.',
            style: TextStyle(color: Colors.deepOrange),
          );
        }

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('booked_slots')
              .where('dateKey', isEqualTo: dateKey)
              .snapshots(),
          builder: (context, bookedSnapshot) {
            if (bookedSnapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (bookedSnapshot.hasError) {
              return Text(
                'Không tải được số chỗ đã đặt: ${bookedSnapshot.error}',
              );
            }

            final bookedCountsBySlot = <String, int>{};
            for (final doc in bookedSnapshot.data?.docs ?? []) {
              final data = doc.data();
              final doctorId = data['doctorId']?.toString() ?? '';
              final time = data['time']?.toString() ?? '';
              final bookedCount =
                  (data['bookedCount'] as num?)?.toInt() ??
                  (data['status'] == 'booked' ? 1 : 0);
              if (doctorId.isNotEmpty && time.isNotEmpty && bookedCount > 0) {
                bookedCountsBySlot['${doctorId}_$time'] = bookedCount;
              }
            }

            final sortedTimes = schedulesByTime.keys.toList()..sort();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${schedules.length} bác sĩ thuộc chuyên khoa này có lịch trực '
                  'trong ngày đã chọn. Hệ thống sẽ tự phân công người còn chỗ '
                  'và có tải đặt lịch thấp nhất.',
                  style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 12,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: sortedTimes.map((time) {
                    final availableScheduleDocs =
                        <QueryDocumentSnapshot<Map<String, dynamic>>>[];
                    var remainingTotal = 0;
                    for (final scheduleDoc in schedulesByTime[time]!) {
                      final data = scheduleDoc.data();
                      final doctorId = data['doctorId']?.toString() ?? '';
                      final capacity =
                          (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
                      final bookedCount =
                          bookedCountsBySlot['${doctorId}_$time'] ?? 0;
                      final remaining = (capacity - bookedCount).clamp(
                        0,
                        capacity,
                      );
                      if (remaining > 0) {
                        availableScheduleDocs.add(scheduleDoc);
                        remainingTotal += remaining;
                      }
                    }
                    final isFull = availableScheduleDocs.isEmpty;
                    final isSelected = selectedTime == time && !isFull;
                    return ChoiceChip(
                      label: Text(
                        isFull
                            ? '$time · Hết chỗ'
                            : '$time · Còn $remainingTotal chỗ · '
                                  '${availableScheduleDocs.length} BS',
                      ),
                      selected: isSelected,
                      onSelected: isFull
                          ? null
                          : (_) {
                              setState(() {
                                selectedTime = time;
                                _selectedDoctorId = '';
                                // Include every scheduled doctor for this time,
                                // not just currently open seats. The transaction
                                // checks the latest counters and can use a seat
                                // released after the patient selected this time.
                                _candidateDoctorIdsForSelection =
                                    schedulesByTime[time]!
                                        .map(
                                          (doc) =>
                                              doc
                                                  .data()['doctorId']
                                                  ?.toString() ??
                                              '',
                                        )
                                        .where((id) => id.isNotEmpty)
                                        .toSet()
                                        .toList();
                              });
                            },
                      selectedColor: const Color(0xFFCDEDEC),
                      labelStyle: TextStyle(
                        color: isFull
                            ? Colors.grey
                            : isSelected
                            ? primaryColor
                            : Colors.black87,
                        fontWeight: FontWeight.w600,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    );
                  }).toList(),
                ),
                if (selectedTime != null) ...[
                  const SizedBox(height: 16),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Tự phân công')),
                      ButtonSegment(value: true, label: Text('Chọn bác sĩ')),
                    ],
                    selected: {_manualDoctorSelection},
                    onSelectionChanged: (value) => setState(() {
                      _manualDoctorSelection = value.first;
                      _selectedDoctorId = '';
                    }),
                  ),
                  const SizedBox(height: 10),
                  if (!_manualDoctorSelection)
                    const Text(
                      'Hệ thống sẽ phân công bác sĩ còn chỗ khi xác nhận.',
                    )
                  else
                    ..._availableDoctorTiles(
                      schedulesByTime[selectedTime] ?? [],
                      activeDoctors,
                      bookedCountsBySlot,
                      selectedTime!,
                    ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  List<Widget> _availableDoctorTiles(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> schedules,
    Map<String, ClinicDoctor> doctors,
    Map<String, int> bookedCounts,
    String time,
  ) {
    final available = <String, int>{};
    for (final schedule in schedules) {
      final data = schedule.data();
      final id = data['doctorId']?.toString() ?? '';
      final capacity = (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
      final remaining = capacity - (bookedCounts['${id}_$time'] ?? 0);
      if (doctors.containsKey(id) && remaining > 0) available[id] = remaining;
    }
    if (available.isEmpty) {
      return [const Text('Không còn bác sĩ có chỗ. Vui lòng chọn giờ khác.')];
    }
    return [
      if (_selectedDoctorId.isNotEmpty &&
          !available.containsKey(_selectedDoctorId))
        const Text(
          'Bác sĩ đã hết chỗ. Vui lòng chọn lại.',
          style: TextStyle(color: Colors.deepOrange),
        ),
      for (final id in available.keys)
        Card(
          child: ListTile(
            selected: _selectedDoctorId == id,
            onTap: () => setState(() {
              _selectedDoctorId = id;
              _candidateDoctorIdsForSelection = {
                ..._candidateDoctorIdsForSelection,
                id,
              }.toList();
            }),
            leading: CircleAvatar(
              child: doctors[id]!.photoUrl.isEmpty
                  ? const Icon(Icons.person_rounded)
                  : ClipOval(
                      child: Image.network(
                        doctors[id]!.photoUrl,
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.person_rounded),
                      ),
                    ),
            ),
            title: Text(doctors[id]!.name),
            subtitle: Text(
              [
                doctors[id]!.specialty,
                if (doctors[id]!.title.isNotEmpty) doctors[id]!.title,
                if (doctors[id]!.education.isNotEmpty) doctors[id]!.education,
                if (doctors[id]!.yearsExperience != null)
                  '${doctors[id]!.yearsExperience} năm kinh nghiệm',
                '${available[id]} chỗ còn lại',
                if (doctors[id]!.description.isNotEmpty)
                  doctors[id]!.description,
              ].join(' · '),
            ),
            trailing: Icon(
              _selectedDoctorId == id
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
          ),
        ),
    ];
  }

  Future<void> submitBooking() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    if (selectedDate == null || selectedTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn ngày và giờ khám.')),
      );
      return;
    }

    final matchingSpecialties = widget.specialties.where(
      (item) => item.id == selectedSpecialtyId,
    );
    if (matchingSpecialties.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chuyên khoa không còn hoạt động. Hãy chọn lại.'),
        ),
      );
      return;
    }
    if (_candidateDoctorIdsForSelection.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không có bác sĩ trực còn chỗ trong khung giờ này.'),
        ),
      );
      return;
    }
    if (_manualDoctorSelection && _selectedDoctorId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn một bác sĩ còn chỗ.')),
      );
      return;
    }
    final selectedDoctor = widget.doctors.where(
      (doctor) =>
          doctor.id == _selectedDoctorId &&
          doctor.isActive &&
          doctor.specialtyId == selectedSpecialtyId,
    );
    if (_manualDoctorSelection && selectedDoctor.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Bác sĩ đã chọn không còn hoạt động. Vui lòng chọn lại.',
          ),
        ),
      );
      return;
    }

    final specialty = matchingSpecialties.first;
    final appointment = Appointment(
      id: '',
      patientName: _nameController.text.trim(),
      phone: _phoneController.text.trim(),
      specialty: specialty.name,
      specialtyId: specialty.id,
      doctor: 'Tự động phân công',
      doctorId: '',
      candidateDoctorIds: List<String>.unmodifiable(
        _candidateDoctorIdsForSelection,
      ),
      selectedDoctorId: _manualDoctorSelection ? _selectedDoctorId : '',
      date: selectedDate!,
      dateKey: selectedDateKey!,
      time: selectedTime!,
      scheduleId: '',
      slotId: '',
      note: _noteController.text.trim(),
      patientProfileId: _selectedPatientProfileId,
      patientRelationship: _selectedRelationship,
      examPackageId: _selectedExamPackageId,
      examPackageName:
          _selectedExamPackage?.data()['name']?.toString() ??
          'Không chọn gói khám',
      examPackagePrice:
          (_selectedExamPackage?.data()['price'] as num?)?.toInt() ?? 0,
      promotionId: _appliedPromotionId,
    );

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Xác nhận lịch khám'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                summaryRow('Người được khám', appointment.patientName),
                summaryRow('Quan hệ', appointment.patientRelationship),
                summaryRow('Số điện thoại', appointment.phone),
                summaryRow('Chuyên khoa', appointment.specialty),
                summaryRow('Gói khám', appointment.examPackageName),
                if (appointment.examPackageId.isNotEmpty)
                  summaryRow(
                    'Giá gói',
                    formatVnd(appointment.examPackagePrice),
                  ),
                if (_appliedPromotionId.isNotEmpty) ...[
                  summaryRow('Mã ưu đãi', _appliedPromotionCode),
                  summaryRow(
                    'Giảm',
                    '-${formatVnd(_appliedPromotionDiscountAmount)}',
                  ),
                  summaryRow(
                    'Còn lại',
                    formatVnd(
                      (appointment.examPackagePrice -
                              _appliedPromotionDiscountAmount)
                          .clamp(0, 1000000000),
                    ),
                  ),
                ],
                summaryRow(
                  'Bác sĩ',
                  _manualDoctorSelection
                      ? selectedDoctor.first.name
                      : 'Hệ thống tự phân công bác sĩ đang trực',
                ),
                summaryRow('Ngày khám', appointment.date),
                summaryRow('Giờ khám', appointment.time),
                if (appointment.note.isNotEmpty)
                  summaryRow('Lý do khám', appointment.note),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _isSaving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: _isSaving
                  ? null
                  : () async {
                      setState(() => _isSaving = true);
                      try {
                        final bookingResult = await widget.onCreateAppointment(
                          appointment,
                        );
                        if (!mounted) return;
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Đặt lịch thành công! Bác sĩ: ${bookingResult.doctorName}. '
                              'Số thứ tự của bạn: ${bookingResult.queueNumber}.'
                              '${bookingResult.discountAmount > 0 ? ' Đã giảm ${formatVnd(bookingResult.discountAmount)}, còn ${formatVnd(bookingResult.finalAmount)}.' : ''}',
                            ),
                          ),
                        );
                      } on StateError catch (error) {
                        if (!dialogContext.mounted) return;
                        final message = error.message.toString();
                        final displayMessage =
                            message == 'SELECTED_DOCTOR_UNAVAILABLE'
                            ? 'Bác sĩ đã chọn vừa hết chỗ hoặc không còn lịch trực. Vui lòng chọn bác sĩ hoặc giờ khác.'
                            : message == 'SESSION_FULL'
                            ? 'Các bác sĩ trực khung giờ này vừa hết chỗ. Hãy chọn giờ khác.'
                            : message == 'NO_DOCTOR_AVAILABLE'
                            ? 'Không có bác sĩ đang trực thuộc chuyên khoa này. '
                                  'Hãy chọn ngày hoặc giờ khác.'
                            : message == 'PATIENT_TIME_CONFLICT'
                            ? 'Người khám này đã có lịch hẹn khác vào cùng ngày và giờ. Không thể đặt 2 lịch trùng thời điểm.'
                            : message == 'SLOT_TAKEN'
                            ? 'Khung giờ này vừa được người khác đặt. Hãy tải lại danh sách giờ.'
                            : message == 'SCHEDULE_UNAVAILABLE'
                            ? 'Lịch trực vừa thay đổi hoặc đã bị tạm ngưng. Hãy chọn ngày khác.'
                            : message == 'PATIENT_PROFILE_NOT_FOUND'
                            ? 'Hồ sơ người thân không còn tồn tại hoặc không thuộc tài khoản này. Hãy chọn lại người được khám.'
                            : message == 'PATIENT_PROFILE_INCOMPLETE'
                            ? 'Hồ sơ người được khám thiếu họ tên hoặc số điện thoại. Hãy cập nhật hồ sơ trước khi đặt.'
                            : message == 'EXAM_PACKAGE_UNAVAILABLE'
                            ? 'Gói khám vừa ngừng bán hoặc không còn tồn tại. Hãy chọn gói khác.'
                            : message == 'EXAM_PACKAGE_INVALID'
                            ? 'Thông tin giá hoặc thời lượng gói khám chưa hợp lệ. Hãy chọn gói khác.'
                            : message == 'PROMOTION_UNAVAILABLE'
                            ? 'Mã ưu đãi vừa bị tạm ngưng hoặc không còn tồn tại.'
                            : message == 'PROMOTION_EXPIRED'
                            ? 'Mã ưu đãi đã hết hạn hoặc chưa đến thời gian áp dụng.'
                            : message == 'PROMOTION_EXHAUSTED'
                            ? 'Mã ưu đãi đã hết lượt sử dụng.'
                            : message == 'PROMOTION_USER_LIMIT'
                            ? 'Tài khoản đã sử dụng hết số lượt của mã ưu đãi này.'
                            : message == 'PROMOTION_MIN_ORDER'
                            ? 'Gói khám không đạt giá trị tối thiểu của mã ưu đãi.'
                            : message == 'PROMOTION_REQUIRES_PACKAGE'
                            ? 'Mã ưu đãi chỉ áp dụng cho gói khám.'
                            : message;
                        ScaffoldMessenger.of(
                          dialogContext,
                        ).showSnackBar(SnackBar(content: Text(displayMessage)));
                      } on FirebaseException catch (error) {
                        debugPrint(
                          'BOOKING FIREBASE ERROR [${error.code}]: ${error.message}',
                        );

                        if (!dialogContext.mounted) return;
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            duration: const Duration(seconds: 8),
                            content: Text(
                              'Không thể lưu lịch [${error.code}]: '
                              '${error.message ?? 'Không rõ lỗi'}',
                            ),
                          ),
                        );
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(content: Text('Có lỗi xảy ra: $error')),
                        );
                      } finally {
                        if (mounted) setState(() => _isSaving = false);
                      }
                    },
              child: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Xác nhận'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget sectionCard({
      required int number,
      required String title,
      required String subtitle,
      required IconData icon,
      required List<Widget> children,
    }) {
      return Container(
        key: _sectionKeys[number - 1],
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: softBorderColor),
          boxShadow: const [
            BoxShadow(
              color: Color(0x080B4F4D),
              blurRadius: 18,
              offset: Offset(0, 7),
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
                    color: mintColor,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: primaryColor, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BƯỚC $number',
                        style: const TextStyle(
                          color: primaryColor,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        title,
                        style: const TextStyle(
                          color: inkColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Color(0xFF82918D),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 21),
            ...children,
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 650;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            compact ? 17 : 30,
            24,
            compact ? 17 : 30,
            36,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.all(compact ? 20 : 25),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF123F45), Color(0xFF087F8C)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'MEDORA  /  BOOKING',
                                  style: TextStyle(
                                    color: Color(0xFFC6E5DE),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 11),
                                Text(
                                  'Đặt lịch khám',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: compact ? 25 : 29,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                const Text(
                                  'Chọn chuyên khoa, thời gian và bác sĩ phù hợp với bạn.',
                                  style: TextStyle(
                                    color: Color(0xFFD7ECE7),
                                    fontSize: 11,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!compact) ...[
                            const SizedBox(width: 18),
                            Container(
                              width: 78,
                              height: 78,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(23),
                              ),
                              child: const Icon(
                                Icons.event_available_rounded,
                                color: Colors.white,
                                size: 43,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF5F1),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Chuyển nhanh đến mục',
                            style: TextStyle(
                              color: inkColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final entry in const [
                                'Người khám',
                                'Chuyên khoa',
                                'Gói khám',
                                'Ưu đãi',
                                'Ngày giờ',
                                'Liên hệ',
                              ].indexed)
                                ActionChip(
                                  label: Text('${entry.$1 + 1}. ${entry.$2}'),
                                  onPressed: () {
                                    final target =
                                        _sectionKeys[entry.$1].currentContext;
                                    if (target != null) {
                                      Scrollable.ensureVisible(
                                        target,
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        curve: Curves.easeOut,
                                        alignment: 0.05,
                                      );
                                    }
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 1,
                      title: 'Người được khám',
                      subtitle:
                          'Đặt cho bản thân hoặc một người thân đã lưu hồ sơ.',
                      icon: Icons.family_restroom_rounded,
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _selectedPatientProfileId,
                          isExpanded: true,
                          decoration: fieldDecoration(
                            'Chọn người được khám',
                            Icons.person_search_outlined,
                          ),
                          items: [
                            const DropdownMenuItem<String>(
                              value: 'self',
                              child: Text('Tôi (người đặt lịch)'),
                            ),
                            ...widget.familyProfiles.map((profile) {
                              final data = profile.data();
                              final name =
                                  data['fullName']?.toString() ?? 'Người thân';
                              final relationship =
                                  data['relationship']?.toString() ??
                                  'Người thân';
                              return DropdownMenuItem<String>(
                                value: profile.id,
                                child: Text(
                                  '$name · $relationship',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: _selectPatientProfile,
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _openFamilyProfiles,
                            icon: const Icon(
                              Icons.manage_accounts_outlined,
                              size: 18,
                            ),
                            label: const Text('Quản lý hồ sơ người thân'),
                          ),
                        ),
                        if (_selectedPatientProfileId != 'self' &&
                            _selectedFamilyProfile != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF5F1),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Text(
                              'Đang đặt lịch cho ${_nameController.text} ($_selectedRelationship). Thông tin lấy từ hồ sơ người thân đã lưu.',
                              style: const TextStyle(
                                color: inkColor,
                                fontSize: 11,
                                height: 1.45,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 2,
                      title: 'Thông tin lịch khám',
                      subtitle: 'Chọn chuyên khoa khám.',
                      icon: Icons.medical_services_rounded,
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: selectedSpecialtyId,
                          isExpanded: true,
                          decoration: fieldDecoration(
                            'Chuyên khoa',
                            Icons.category_outlined,
                          ),
                          items: widget.specialties
                              .map(
                                (specialty) => DropdownMenuItem<String>(
                                  value: specialty.id,
                                  child: Text(
                                    specialty.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() {
                              selectedSpecialtyId = value;
                              selectedDate = null;
                              selectedDateKey = null;
                              selectedTime = null;
                              _candidateDoctorIdsForSelection = const [];
                              _selectedDoctorId = '';
                            });
                          },
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEAF5F1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                color: primaryColor,
                                size: 19,
                              ),
                              SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  'MEDORA sẽ tự động chọn bác sĩ đang trực thuộc chuyên khoa này khi mày chọn khung giờ. Không cần chọn tên bác sĩ.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.45,
                                    color: inkColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 3,
                      title: 'Gói khám & dịch vụ',
                      subtitle: 'Chọn gói phù hợp hoặc tiếp tục đặt khám theo chuyên khoa.',
                      icon: Icons.medical_information_outlined,
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: _selectedExamPackageId,
                          isExpanded: true,
                          decoration: fieldDecoration(
                            'Chọn gói khám (không bắt buộc)',
                            Icons.assignment_outlined,
                          ),
                          items: [
                            const DropdownMenuItem<String>(
                              value: '',
                              child: Text('Không chọn gói khám'),
                            ),
                            ...widget.examPackages.map((package) {
                              final data = package.data();
                              final packageName =
                                  data['name']?.toString() ?? 'Gói khám';
                              final packagePrice =
                                  (data['price'] as num?)?.toInt() ?? 0;
                              return DropdownMenuItem<String>(
                                value: package.id,
                                child: Text(
                                  '$packageName · ${formatVnd(packagePrice)}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (value) {
                            setState(() {
                              _selectedExamPackageId = value ?? '';
                              _clearAppliedPromotion();
                              _promotionCodeController.clear();
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        if (_selectedExamPackage == null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F8F7),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Text(
                              widget.examPackages.isEmpty
                                  ? 'Hiện chưa có gói khám mở bán. Mày vẫn có thể đặt lịch theo chuyên khoa.'
                                  : 'Mày có thể bỏ qua mục này và tiếp tục đặt lịch khám thông thường.',
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 11,
                                height: 1.45,
                              ),
                            ),
                          )
                        else
                          Builder(
                            builder: (context) {
                              final data = _selectedExamPackage!.data();
                              final includes = data['includes'] is List
                                  ? (data['includes'] as List)
                                        .map((item) => item.toString())
                                        .toList()
                                  : <String>[];
                              final description =
                                  data['description']?.toString() ?? '';
                              final duration =
                                  (data['durationMinutes'] as num?)?.toInt() ??
                                  0;
                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF5F1),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFFD6E9E2),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      formatVnd(
                                        (data['price'] as num?)?.toInt() ?? 0,
                                      ),
                                      style: const TextStyle(
                                        color: primaryColor,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (duration > 0) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        'Thời lượng dự kiến: $duration phút',
                                        style: const TextStyle(
                                          color: Colors.black54,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                    if (description.isNotEmpty) ...[
                                      const SizedBox(height: 7),
                                      Text(
                                        description,
                                        style: const TextStyle(
                                          color: inkColor,
                                          fontSize: 11,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                    if (includes.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      ...includes
                                          .take(8)
                                          .map(
                                            (item) => Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 3,
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Icon(
                                                    Icons.check_rounded,
                                                    size: 14,
                                                    color: primaryColor,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      item,
                                                      style: const TextStyle(
                                                        color: inkColor,
                                                        fontSize: 10,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                    ],
                                    const SizedBox(height: 7),
                                    const Text(
                                      'Giá sẽ được ghi nhận tại thời điểm đặt lịch.',
                                      style: TextStyle(
                                        color: Color(0xFF52736A),
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 4,
                      title: 'Mã ưu đãi',
                      subtitle: 'Nhập mã do phòng khám phát hành để giảm giá gói khám.',
                      icon: Icons.local_offer_outlined,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _promotionCodeController,
                                enabled:
                                    _selectedExamPackage != null &&
                                    !_isApplyingPromotion,
                                textCapitalization:
                                    TextCapitalization.characters,
                                maxLength: 24,
                                decoration: fieldDecoration(
                                  'Mã khuyến mãi',
                                  Icons.confirmation_number_outlined,
                                ).copyWith(counterText: ''),
                                onChanged: (value) {
                                  if (_appliedPromotionId.isNotEmpty &&
                                      value.trim().toUpperCase() !=
                                          _appliedPromotionCode) {
                                    setState(_clearAppliedPromotion);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            FilledButton.tonal(
                              onPressed:
                                  _selectedExamPackage == null ||
                                      _isApplyingPromotion ||
                                      _isSaving
                                  ? null
                                  : _applyPromotion,
                              child: _isApplyingPromotion
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Áp dụng'),
                            ),
                          ],
                        ),
                        if (_appliedPromotionId.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF5F1),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: const Color(0xFFD6E9E2),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.verified_rounded,
                                  color: primaryColor,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _appliedPromotionName,
                                        style: const TextStyle(
                                          color: inkColor,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        '$_appliedPromotionCode · Giảm ${formatVnd(_appliedPromotionDiscountAmount)}',
                                        style: const TextStyle(
                                          color: primaryColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Bỏ mã',
                                  onPressed: () => setState(() {
                                    _clearAppliedPromotion();
                                    _promotionCodeController.clear();
                                  }),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                          ),
                        ] else
                          Text(
                            _selectedExamPackage == null
                                ? 'Chọn gói khám trước để áp dụng mã ưu đãi.'
                                : 'Chỉ áp dụng mã hợp lệ trong thời gian và giới hạn sử dụng do phòng khám quy định.',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 10,
                              height: 1.4,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 5,
                      title: 'Ngày và giờ khám',
                      subtitle:
                          'Chọn ngày trong 90 ngày tới và khung giờ còn trống.',
                      icon: Icons.calendar_month_rounded,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: chooseDate,
                            icon: const Icon(Icons.calendar_month_rounded),
                            label: Text(
                              selectedDate == null
                                  ? 'Chọn ngày khám'
                                  : 'Ngày khám: $selectedDate',
                            ),
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              backgroundColor: const Color(0xFFF8FBFA),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 17,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'KHUNG GIỜ CÒN TRỐNG',
                          style: TextStyle(
                            color: Color(0xFF718781),
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildScheduleSlotPicker(),
                      ],
                    ),
                    const SizedBox(height: 16),
                    sectionCard(
                      number: 6,
                      title: 'Thông tin bệnh nhân',
                      subtitle: 'Để phòng khám liên hệ xác nhận lịch hẹn.',
                      icon: Icons.assignment_ind_rounded,
                      children: [
                        TextFormField(
                          controller: _nameController,
                          readOnly: _selectedPatientProfileId != 'self',
                          textCapitalization: TextCapitalization.words,
                          decoration: fieldDecoration(
                            'Họ và tên',
                            Icons.person_outline_rounded,
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Vui lòng nhập họ và tên.'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phoneController,
                          readOnly: _selectedPatientProfileId != 'self',
                          keyboardType: TextInputType.phone,
                          decoration: fieldDecoration(
                            'Số điện thoại',
                            Icons.phone_outlined,
                          ),
                          validator: (value) {
                            final phone = value?.trim() ?? '';
                            if (!RegExp(r'^\+?[0-9]{9,15}$').hasMatch(phone)) {
                              return 'Số điện thoại phải có từ 9 đến 15 chữ số.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _noteController,
                          maxLines: 3,
                          decoration: fieldDecoration(
                            'Lý do khám (không bắt buộc)',
                            Icons.edit_note_rounded,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 17),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(19),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F2EF),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0xFFD6E9E2)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.lock_outline_rounded,
                                color: primaryColor,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Thông tin được sử dụng để tiếp nhận lịch khám.',
                                  style: TextStyle(
                                    color: Color(0xFF52736A),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed:
                                  _candidateDoctorIdsForSelection.isEmpty ||
                                      _isSaving
                                  ? null
                                  : submitBooking,
                              icon: _isSaving
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check_circle_outline_rounded,
                                    ),
                              label: Text(
                                _isSaving
                                    ? 'Đang xử lý...'
                                    : 'Xác nhận đặt lịch',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 17,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 9),
                          const Text(
                            'Vui lòng kiểm tra thông tin trước khi xác nhận.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Color(0xFF78918A),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// MÀN HÌNH LỊCH KHÁM CỦA TÔI
// ============================================================

class _AppointmentListTab extends StatefulWidget {
  final String patientId;

  const _AppointmentListTab({required this.patientId});

  @override
  State<_AppointmentListTab> createState() => _AppointmentListTabState();
}

class _AppointmentListTabState extends State<_AppointmentListTab> {
  String _bookingScope = 'personal';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _personalStream =
      FirebaseFirestore.instance
          .collection('appointments')
          .where('patientId', isEqualTo: widget.patientId)
          .snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _enterpriseStream =
      FirebaseFirestore.instance
          .collection('appointments')
          .where('bookingType', isEqualTo: 'enterprise')
          .where('bookedBy', isEqualTo: widget.patientId)
          .snapshots();

  Future<void> _confirmCancel(
    BuildContext context,
    Appointment appointment,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Hủy lịch khám?'),
          content: Text(
            'Bạn có chắc muốn hủy lịch khám của ${appointment.patientName} '
            'với ${appointment.doctor} vào ngày ${appointment.date}, lúc ${appointment.time} không?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Không'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Xác nhận hủy'),
            ),
          ],
        );
      },
    );

    if (!context.mounted || result != true) return;

    try {
      final firestore = FirebaseFirestore.instance;
      final appointmentRef = firestore
          .collection('appointments')
          .doc(appointment.id);
      await firestore.runTransaction((transaction) async {
        final appointmentSnapshot = await transaction.get(appointmentRef);
        if (!appointmentSnapshot.exists) {
          throw StateError('APPOINTMENT_NOT_FOUND');
        }

        final data = appointmentSnapshot.data() ?? <String, dynamic>{};
        final isEnterprise = data['bookingType'] == 'enterprise';
        final ownerField = isEnterprise ? data['bookedBy'] : data['patientId'];
        if (ownerField != widget.patientId) {
          throw StateError('NOT_APPOINTMENT_OWNER');
        }
        if (data['status'] == 'Đã hủy' || data['status'] == 'Từ chối') {
          return;
        }

        final slotId = data['slotId']?.toString() ?? '';
        DocumentReference<Map<String, dynamic>>? slotRef;
        DocumentSnapshot<Map<String, dynamic>>? slotSnapshot;
        if (slotId.isNotEmpty) {
          slotRef = firestore.collection('booked_slots').doc(slotId);
          slotSnapshot = await transaction.get(slotRef);
        }

        final lockPatientId = data['patientId']?.toString() ?? '';
        final lockProfileId = data['patientProfileId']?.toString() ?? 'self';
        final lockDateKey = data['dateKey']?.toString() ?? '';
        final lockTime = data['time']?.toString() ?? '';
        DocumentReference<Map<String, dynamic>>? timeLockRef;
        DocumentSnapshot<Map<String, dynamic>>? timeLockSnapshot;
        if (lockPatientId.isNotEmpty &&
            lockProfileId.isNotEmpty &&
            lockDateKey.isNotEmpty &&
            lockTime.isNotEmpty) {
          timeLockRef = firestore
              .collection('patient_time_locks')
              .doc(
                buildPatientTimeLockDocumentId(
                  lockPatientId,
                  lockProfileId,
                  lockDateKey,
                  lockTime,
                ),
              );
          timeLockSnapshot = await transaction.get(timeLockRef);
        }

        transaction.update(appointmentRef, {
          'status': 'Đã hủy',
          'updatedAt': FieldValue.serverTimestamp(),
        });

        if (timeLockRef != null &&
            timeLockSnapshot != null &&
            timeLockSnapshot.exists &&
            timeLockSnapshot.data()?['appointmentId'] == appointment.id &&
            timeLockSnapshot.data()?['status'] == 'active') {
          transaction.update(timeLockRef, {
            'status': 'released',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        if (isEnterprise &&
            data['enterpriseBookingId'] is String &&
            data['enterpriseEmployeeId'] is String) {
          transaction.update(
            firestore
                .collection('enterprise_bookings')
                .doc(data['enterpriseBookingId'] as String)
                .collection('employees')
                .doc(data['enterpriseEmployeeId'] as String),
            {'appointmentStatus': 'Đã hủy'},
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
            'lastAppointmentId': appointment.id,
            'lastAction': 'cancel',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      });

      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Đã hủy lịch khám.')));
    } on FirebaseException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể hủy lịch: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  List<Appointment> _parseAndSort(
    QuerySnapshot<Map<String, dynamic>>? snapshot,
  ) {
    final docs = snapshot?.docs.toList() ?? [];
    docs.sort((a, b) {
      final aTime = a.data()['createdAt'] as Timestamp?;
      final bTime = b.data()['createdAt'] as Timestamp?;
      if (aTime == null && bTime == null) return 0;
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      return bTime.compareTo(aTime);
    });
    return docs.map((doc) => Appointment.fromFirestore(doc.id, doc.data())).toList();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _personalStream,
      builder: (context, personalSnapshot) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _enterpriseStream,
          builder: (context, enterpriseSnapshot) {
            final activeSnapshot = _bookingScope == 'enterprise'
                ? enterpriseSnapshot
                : personalSnapshot;
            if (activeSnapshot.connectionState == ConnectionState.waiting &&
                !activeSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            if (activeSnapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Không tải được lịch khám.\n${activeSnapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final personalAppointments = _parseAndSort(personalSnapshot.data);
            final enterpriseAppointments = _parseAndSort(
              enterpriseSnapshot.data,
            );
            final appointments = _bookingScope == 'enterprise'
                ? enterpriseAppointments
                : personalAppointments;

            final pendingCount = appointments
                .where((item) => item.status == 'Chờ xác nhận')
                .length;
            final completedCount = appointments
                .where((item) => item.status == 'Đã khám')
                .length;

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Lịch khám của tôi',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Theo dõi và quản lý lịch hẹn cá nhân và doanh nghiệp.',
                        style: TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 14),
                      SegmentedButton<String>(
                        segments: [
                          ButtonSegment(
                            value: 'personal',
                            icon: const Icon(
                              Icons.person_outline_rounded,
                              size: 18,
                            ),
                            label: Text(
                              'Cá nhân · ${personalAppointments.length}',
                            ),
                          ),
                          ButtonSegment(
                            value: 'enterprise',
                            icon: const Icon(
                              Icons.business_outlined,
                              size: 18,
                            ),
                            label: Text(
                              'Doanh nghiệp · ${enterpriseAppointments.length}',
                            ),
                          ),
                        ],
                        selected: {_bookingScope},
                        onSelectionChanged: (selection) =>
                            setState(() => _bookingScope = selection.first),
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 700 ? 3 : 2;
                          final cardWidth =
                              (constraints.maxWidth - (columns - 1) * 12) /
                              columns;

                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: cardWidth,
                                child: _SummaryCard(
                                  title: 'Tổng lịch',
                                  value: '${appointments.length}',
                                  icon: Icons.calendar_month_rounded,
                                  color: primaryColor,
                                ),
                              ),
                              SizedBox(
                                width: cardWidth,
                                child: _SummaryCard(
                                  title: 'Chờ xác nhận',
                                  value: '$pendingCount',
                                  icon: Icons.schedule_rounded,
                                  color: const Color(0xFFD18B32),
                                ),
                              ),
                              SizedBox(
                                width: cardWidth,
                                child: _SummaryCard(
                                  title: 'Đã khám',
                                  value: '$completedCount',
                                  icon: Icons.task_alt_rounded,
                                  color: const Color(0xFF299568),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: appointments.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 100,
                                  height: 100,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFDDF3F2),
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  child: Icon(
                                    _bookingScope == 'enterprise'
                                        ? Icons.business_rounded
                                        : Icons.event_note_rounded,
                                    size: 52,
                                    color: primaryColor,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  _bookingScope == 'enterprise'
                                      ? 'Chưa có lịch khám doanh nghiệp'
                                      : 'Chưa có lịch khám cá nhân',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Các lịch khám sau khi đặt sẽ xuất hiện tại đây.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.black54,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: appointments.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final item = appointments[index];
                            final isCancelled =
                                item.status == 'Đã hủy' ||
                                item.status == 'Từ chối';
                            final canCancel =
                                item.status == 'Chờ xác nhận' ||
                                item.status == 'Đã xác nhận';
                            final isPositiveStatus =
                                item.status == 'Đã xác nhận' ||
                                item.status == 'Đã khám';

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(0xFFE5EAEE),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: isCancelled
                                              ? const Color(0xFFFFE8E8)
                                              : const Color(0xFFDDF3F2),
                                          borderRadius: BorderRadius.circular(
                                            15,
                                          ),
                                        ),
                                        child: Icon(
                                          isCancelled
                                              ? Icons.event_busy_rounded
                                              : item.isEnterprise
                                              ? Icons.business_rounded
                                              : Icons.medical_services_rounded,
                                          color: isCancelled
                                              ? Colors.red
                                              : primaryColor,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.specialty,
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Text(
                                              item.doctor,
                                              style: const TextStyle(
                                                color: Colors.black54,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  const Divider(height: 1),
                                  const SizedBox(height: 14),
                                  if (item.isEnterprise &&
                                      item
                                          .enterpriseCompanyName
                                          .isNotEmpty) ...[
                                    _AppointmentInfoRow(
                                      icon: Icons.business_outlined,
                                      text: item.enterpriseCompanyName,
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  _AppointmentInfoRow(
                                    icon: Icons.calendar_today_rounded,
                                    text: item.date,
                                  ),
                                  const SizedBox(height: 10),
                                  _AppointmentInfoRow(
                                    icon: Icons.access_time_rounded,
                                    text: item.time,
                                  ),
                                  if (item.queueNumber > 0) ...[
                                    const SizedBox(height: 10),
                                    _AppointmentInfoRow(
                                      icon: Icons.confirmation_number_outlined,
                                      text: item.slotCapacity > 0
                                          ? 'Số thứ tự: ${item.queueNumber} / ${item.slotCapacity}'
                                          : 'Số thứ tự: ${item.queueNumber}',
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  if (item.examPackageId.isNotEmpty) ...[
                                    _AppointmentInfoRow(
                                      icon: Icons.medical_information_outlined,
                                      text: item.examPackageName,
                                    ),
                                    const SizedBox(height: 10),
                                    _AppointmentInfoRow(
                                      icon: Icons.payments_outlined,
                                      text:
                                          'Giá tại thời điểm đặt: ${formatVnd(item.examPackagePrice)}',
                                    ),
                                    if (item.promotionCode.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      _AppointmentInfoRow(
                                        icon: Icons.local_offer_outlined,
                                        text:
                                            'Mã ${item.promotionCode} · Giảm ${formatVnd(item.promotionDiscountAmount)}',
                                      ),
                                      const SizedBox(height: 10),
                                      _AppointmentInfoRow(
                                        icon: Icons.price_check_rounded,
                                        text:
                                            'Giá sau ưu đãi: ${formatVnd(item.promotionFinalAmount)}',
                                      ),
                                    ],
                                  ],
                                  _AppointmentInfoRow(
                                    icon: Icons.person_outline_rounded,
                                    text: item.patientName,
                                  ),
                                  if (item.patientRelationship != 'Bản thân' &&
                                      !item.isEnterprise) ...[
                                    const SizedBox(height: 10),
                                    _AppointmentInfoRow(
                                      icon: Icons.family_restroom_outlined,
                                      text:
                                          'Quan hệ: ${item.patientRelationship}',
                                    ),
                                  ],
                                  if (item.phone.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    _AppointmentInfoRow(
                                      icon: Icons.phone_outlined,
                                      text: item.phone,
                                    ),
                                  ],
                                  if (item.note.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    _AppointmentInfoRow(
                                      icon: Icons.notes_rounded,
                                      text: item.note,
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isCancelled
                                              ? const Color(0xFFFFE8E8)
                                              : isPositiveStatus
                                              ? const Color(0xFFE3F5ED)
                                              : const Color(0xFFFFF0DC),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          item.status,
                                          style: TextStyle(
                                            color: isCancelled
                                                ? Colors.red.shade800
                                                : isPositiveStatus
                                                ? const Color(0xFF1D6E4C)
                                                : const Color(0xFF986317),
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      if (canCancel)
                                        TextButton.icon(
                                          onPressed: () =>
                                              _confirmCancel(context, item),
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Hủy lịch'),
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.red,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Text(
                    'Lịch khám được đồng bộ từ Firestore.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54, fontSize: 11),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class AppointmentsPage extends StatelessWidget {
  final String patientId;

  const AppointmentsPage({super.key, required this.patientId});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: softBorderColor),
            ),
            child: TabBar(
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: primaryColor,
                borderRadius: BorderRadius.circular(12),
              ),
              labelColor: Colors.white,
              unselectedLabelColor: inkColor,
              labelStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
              tabs: const [
                Tab(
                  icon: Icon(Icons.event_note_rounded, size: 18),
                  text: 'Lịch hẹn',
                  height: 54,
                ),
                Tab(
                  icon: Icon(Icons.folder_shared_outlined, size: 18),
                  text: 'Kết quả khám',
                  height: 54,
                ),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _AppointmentListTab(patientId: patientId),
                _VisitHistoryTab(patientId: patientId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitHistoryTab extends StatefulWidget {
  final String patientId;

  const _VisitHistoryTab({required this.patientId});

  @override
  State<_VisitHistoryTab> createState() => _VisitHistoryTabState();
}

class _VisitHistoryTabState extends State<_VisitHistoryTab> {
  String _subject = '';
  bool _followUpsOnly = false;
  bool _newestFirst = true;

  String _value(Map<String, dynamic> data, String field) {
    final value = data[field]?.toString().trim() ?? '';
    return value.isEmpty ? 'Chưa có thông tin' : value;
  }

  DateTime? _createdAt(Map<String, dynamic> data) {
    final value = data['createdAt'];
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  String _dateLabel(Map<String, dynamic> data) {
    final date = data['date']?.toString().trim() ?? '';
    if (date.isNotEmpty) return date;
    final dateKey = data['dateKey']?.toString().trim() ?? '';
    if (dateKey.isNotEmpty) return dateKey;
    final createdAt = _createdAt(data);
    if (createdAt == null) return 'Chưa có ngày khám';
    return '${createdAt.day.toString().padLeft(2, '0')}/'
        '${createdAt.month.toString().padLeft(2, '0')}/${createdAt.year}';
  }

  Future<void> _openRecord(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(18),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 700,
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.84,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 20, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: mintColor,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.medical_information_outlined,
                        color: primaryColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chi tiết kết quả khám',
                            style: TextStyle(
                              color: inkColor,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Thông tin do bác sĩ ghi nhận',
                            style: TextStyle(
                              color: Color(0xFF7B908C),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _VisitDetailField(
                        label: 'Người được khám',
                        value: _value(data, 'patientName'),
                        icon: Icons.person_outline_rounded,
                      ),
                      _VisitDetailField(
                        label: 'Quan hệ với chủ tài khoản',
                        value:
                            data['patientRelationship']
                                    ?.toString()
                                    .trim()
                                    .isNotEmpty ==
                                true
                            ? data['patientRelationship'].toString()
                            : 'Bản thân',
                        icon: Icons.family_restroom_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Ngày khám',
                        value: _dateLabel(data),
                        icon: Icons.calendar_today_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Giờ khám',
                        value: _value(data, 'time'),
                        icon: Icons.access_time_rounded,
                      ),
                      _VisitDetailField(
                        label: 'Chuyên khoa',
                        value: _value(data, 'specialty'),
                        icon: Icons.local_hospital_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Bác sĩ phụ trách',
                        value: _value(data, 'doctorName'),
                        icon: Icons.person_outline_rounded,
                      ),
                      const SizedBox(height: 8),
                      _VisitDetailField(
                        label: 'Lý do khám',
                        value: _value(data, 'chiefComplaint'),
                        icon: Icons.chat_bubble_outline_rounded,
                      ),
                      _VisitDetailField(
                        label: 'Triệu chứng và ghi nhận',
                        value: _value(data, 'symptoms'),
                        icon: Icons.notes_rounded,
                      ),
                      _VisitDetailField(
                        label: 'Chẩn đoán',
                        value: _value(data, 'diagnosis'),
                        icon: Icons.assignment_turned_in_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Kết luận',
                        value: _value(data, 'conclusion'),
                        icon: Icons.fact_check_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Hướng điều trị / chỉ định',
                        value: _value(data, 'treatmentPlan'),
                        icon: Icons.medical_services_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Đơn thuốc / thuốc được kê',
                        value: _value(data, 'prescription'),
                        icon: Icons.medication_outlined,
                      ),
                      _VisitDetailField(
                        label: 'Ngày tái khám',
                        value: _value(data, 'followUpDate'),
                        icon: Icons.event_available_outlined,
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('In / lưu PDF'),
                  onPressed: () async {
                    try {
                      await printHealthRecord(
                        HealthVisitRecord(
                          data['appointmentId']?.toString() ?? '',
                          data,
                        ),
                      );
                    } catch (error) {
                      if (dialogContext.mounted) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text('Không thể mở bản in: $error'),
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stream = FirebaseFirestore.instance
        .collection('visit_records')
        .where('patientId', isEqualTo: widget.patientId)
        .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không tải được hồ sơ khám bệnh.\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final allRecords = snapshot.data?.docs.toList() ?? [];
        final subjects = <String, String>{};
        HealthVisitRecord model(
          QueryDocumentSnapshot<Map<String, dynamic>> doc,
        ) => HealthVisitRecord(
          doc.id,
          doc.data(),
          fallbackDate: _createdAt(doc.data()),
        );
        for (final doc in allRecords) {
          final record = model(doc);
          subjects[record.subjectKey] = record.patientLabel;
        }
        final subject = subjects.containsKey(_subject) ? _subject : '';
        final records = allRecords.where((doc) {
          final record = model(doc);
          return (subject.isEmpty || record.subjectKey == subject) &&
              (!_followUpsOnly || record.field('followUpDate').isNotEmpty);
        }).toList();
        records.sort((a, b) {
          final aDate = model(a).visitDate;
          final bDate = model(b).visitDate;
          if (aDate == null && bDate == null) return a.id.compareTo(b.id);
          if (aDate == null) return 1;
          if (bDate == null) return -1;
          final comparison = bDate.compareTo(aDate);
          return _newestFirst ? comparison : -comparison;
        });

        if (allRecords.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      color: mintColor,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: const Icon(
                      Icons.folder_open_rounded,
                      color: primaryColor,
                      size: 46,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Chưa có kết quả khám',
                    style: TextStyle(
                      color: inkColor,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Sau khi bác sĩ lưu kết quả, hồ sơ sẽ xuất hiện tại đây để bạn xem lại.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54, height: 1.5),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hồ sơ khám bệnh',
                          style: TextStyle(
                            color: inkColor,
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Các kết quả bác sĩ đã lưu cho bạn và người thân được đặt lịch từ tài khoản này.',
                          style: TextStyle(color: Colors.black54, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: mintColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${allRecords.length} hồ sơ',
                      style: const TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(subject),
                    initialValue: subject,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Người được khám',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Tất cả hồ sơ'),
                      ),
                      for (final entry in subjects.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _subject = value ?? ''),
                  ),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        label: const Text('Có lịch tái khám'),
                        selected: _followUpsOnly,
                        onSelected: (value) =>
                            setState(() => _followUpsOnly = value),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _newestFirst = !_newestFirst),
                        icon: const Icon(Icons.sort_rounded, size: 18),
                        label: Text(_newestFirst ? 'Mới nhất' : 'Cũ nhất'),
                      ),
                    ],
                  ),
                  Text(
                    '${records.length} kết quả',
                    style: const TextStyle(color: Colors.black54, fontSize: 11),
                  ),
                ],
              ),
            ),
            Expanded(
              child: records.isEmpty
                  ? const Center(
                      child: Text('Không có kết quả phù hợp bộ lọc.'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 26),
                      itemCount: records.length + (subject.isNotEmpty ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        if (subject.isNotEmpty && index == 0) {
                          final subjectRecords =
                              allRecords
                                  .where(
                                    (doc) => model(doc).subjectKey == subject,
                                  )
                                  .toList()
                                ..sort((a, b) {
                                  final aDate = model(a).visitDate;
                                  final bDate = model(b).visitDate;
                                  if (aDate == null) {
                                    return bDate == null ? 0 : 1;
                                  }
                                  if (bDate == null) return -1;
                                  return bDate.compareTo(aDate);
                                });
                          final latest = model(subjectRecords.first);
                          final diagnoses = subjectRecords
                              .where(
                                (doc) =>
                                    model(doc).field('diagnosis').isNotEmpty,
                              )
                              .length;
                          final prescriptions = subjectRecords
                              .where(
                                (doc) =>
                                    model(doc).field('prescription').isNotEmpty,
                              )
                              .length;
                          final followUps = subjectRecords
                              .where(
                                (doc) =>
                                    model(doc).field('followUpDate').isNotEmpty,
                              )
                              .length;
                          return Card(
                            color: mintColor,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Tổng hợp · ${latest.patientLabel}',
                                    style: const TextStyle(
                                      color: inkColor,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${subjectRecords.length} lượt khám · $diagnoses chẩn đoán · '
                                    '$prescriptions đơn thuốc · $followUps lịch tái khám',
                                    style: const TextStyle(
                                      color: inkColor,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        final data =
                            records[index - (subject.isNotEmpty ? 1 : 0)]
                                .data();
                        final diagnosis =
                            data['diagnosis']?.toString().trim() ?? '';
                        final conclusion =
                            data['conclusion']?.toString().trim() ?? '';
                        return Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _openRecord(context, data),
                            child: Container(
                              padding: const EdgeInsets.all(17),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: softBorderColor),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 43,
                                        height: 43,
                                        decoration: BoxDecoration(
                                          color: mintColor,
                                          borderRadius: BorderRadius.circular(
                                            13,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.medical_information_rounded,
                                          color: primaryColor,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _value(data, 'specialty'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: inkColor,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'BS. ${_value(data, 'doctorName')}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.black54,
                                                fontSize: 11,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              'Người được khám: ${_value(data, 'patientName')} · ${data['patientRelationship']?.toString().trim().isNotEmpty == true ? data['patientRelationship'] : 'Bản thân'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Color(0xFF68847D),
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: Color(0xFF82938E),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 13),
                                  Wrap(
                                    spacing: 14,
                                    runSpacing: 7,
                                    children: [
                                      _VisitMeta(
                                        icon: Icons.calendar_today_outlined,
                                        text: _dateLabel(data),
                                      ),
                                      _VisitMeta(
                                        icon: Icons.access_time_rounded,
                                        text: _value(data, 'time'),
                                      ),
                                    ],
                                  ),
                                  if (diagnosis.isNotEmpty) ...[
                                    const SizedBox(height: 13),
                                    Text(
                                      'Chẩn đoán: $diagnosis',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: inkColor,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                  if (conclusion.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      conclusion,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF687C77),
                                        fontSize: 11,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                  if ((data['followUpDate']
                                              ?.toString()
                                              .trim() ??
                                          '')
                                      .isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    _VisitMeta(
                                      icon: Icons.event_repeat_outlined,
                                      text: 'Tái khám: ${data['followUpDate']}',
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  const Align(
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      'Xem chi tiết hồ sơ',
                                      style: TextStyle(
                                        color: primaryColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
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
        );
      },
    );
  }
}

class _VisitMeta extends StatelessWidget {
  final IconData icon;
  final String text;

  const _VisitMeta({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: primaryColor),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(color: Colors.black54, fontSize: 11)),
      ],
    );
  }
}

class _VisitDetailField extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _VisitDetailField({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: primaryColor),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF71837E),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    color: inkColor,
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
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

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _SummaryCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: softBorderColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x070B4F4D),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    color: inkColor,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  title,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AppointmentInfoRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _AppointmentInfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: primaryColor),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
      ],
    );
  }
}

// ============================================================
// TÀI KHOẢN BỆNH NHÂN - GIAO DIỆN MEDORA
// Thay thế class AccountPage và _AccountDetailRow hiện tại bằng khối này.
// ============================================================

class PatientProfilesPage extends StatefulWidget {
  final String ownerId;

  const PatientProfilesPage({super.key, required this.ownerId});

  @override
  State<PatientProfilesPage> createState() => _PatientProfilesPageState();
}

class _PatientProfilesPageState extends State<PatientProfilesPage> {
  static const _relationships = <String>[
    'Cha',
    'Mẹ',
    'Ông',
    'Bà',
    'Anh',
    'Chị',
    'Em',
    'Vợ',
    'Chồng',
    'Con',
    'Người thân khác',
  ];

  Future<void> _showProfileDialog({
    QueryDocumentSnapshot<Map<String, dynamic>>? profile,
  }) async {
    final data = profile?.data() ?? <String, dynamic>{};
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController(
      text: data['fullName']?.toString() ?? '',
    );
    final phoneController = TextEditingController(
      text: data['phone']?.toString() ?? '',
    );
    final idNumberController = TextEditingController(
      text: data['idNumber']?.toString() ?? '',
    );
    var relationship = data['relationship']?.toString() ?? _relationships.first;
    var saving = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text(
              profile == null
                  ? 'Thêm hồ sơ người thân'
                  : 'Cập nhật hồ sơ người thân',
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Họ và tên *',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Nhập họ và tên.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: relationship,
                        decoration: const InputDecoration(
                          labelText: 'Quan hệ với bạn *',
                          prefixIcon: Icon(Icons.family_restroom_outlined),
                        ),
                        items: _relationships
                            .map(
                              (item) => DropdownMenuItem(
                                value: item,
                                child: Text(item),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value != null) {
                            setDialogState(() => relationship = value);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Số điện thoại *',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                        validator: (value) {
                          final phone = value?.trim() ?? '';
                          return RegExp(r'^\+?[0-9]{9,15}$').hasMatch(phone)
                              ? null
                              : 'Số điện thoại cần có 9–15 chữ số.';
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: idNumberController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'CCCD / CMND (không bắt buộc)',
                          prefixIcon: Icon(Icons.badge_outlined),
                          helperText: 'Chỉ nhập khi cần thiết; thông tin này chỉ chủ tài khoản xem được.',
                        ),
                        validator: (value) {
                          final id = value?.trim() ?? '';
                          if (id.isEmpty ||
                              RegExp(r'^(\d{9}|\d{12})$').hasMatch(id)) {
                            return null;
                          }
                          return 'CCCD/CMND phải gồm 9 hoặc 12 chữ số.';
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Hủy'),
              ),
              FilledButton.icon(
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        final firestore = FirebaseFirestore.instance;
                        final payload = <String, dynamic>{
                          'fullName': nameController.text.trim(),
                          'phone': phoneController.text.trim(),
                          'relationship': relationship,
                          'idNumber': idNumberController.text.trim(),
                          'updatedAt': FieldValue.serverTimestamp(),
                        };
                        try {
                          if (profile == null) {
                            payload['ownerId'] = widget.ownerId;
                            payload['createdAt'] = FieldValue.serverTimestamp();
                            await firestore
                                .collection('patient_profiles')
                                .add(payload);
                          } else {
                            await firestore
                                .collection('patient_profiles')
                                .doc(profile.id)
                                .update(payload);
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  profile == null
                                      ? 'Đã thêm hồ sơ người thân.'
                                      : 'Đã cập nhật hồ sơ người thân.',
                                ),
                              ),
                            );
                          }
                        } on FirebaseException catch (error) {
                          setDialogState(() => saving = false);
                          if (!dialogContext.mounted) return;
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể lưu hồ sơ: ${error.message ?? error.code}',
                              ),
                            ),
                          );
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(saving ? 'Đang lưu...' : 'Lưu hồ sơ'),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameController.dispose();
      phoneController.dispose();
      idNumberController.dispose();
    }
  }

  Future<void> _deleteProfile(
    QueryDocumentSnapshot<Map<String, dynamic>> profile,
  ) async {
    final name = profile.data()['fullName']?.toString() ?? 'hồ sơ này';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa hồ sơ người thân?'),
        content: Text(
          'Xóa hồ sơ $name khỏi danh sách chọn khi đặt lịch? Lịch hẹn và kết quả khám đã lưu vẫn được giữ lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FirebaseFirestore.instance
          .collection('patient_profiles')
          .doc(profile.id)
          .delete();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Đã xóa hồ sơ người thân.')));
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không thể xóa hồ sơ: ${error.message ?? error.code}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageColor,
      appBar: AppBar(
        title: const Text('Hồ sơ người thân'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton.filledTonal(
              tooltip: 'Thêm người thân',
              onPressed: () => _showProfileDialog(),
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('patient_profiles')
            .where('ownerId', isEqualTo: widget.ownerId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Không tải được hồ sơ người thân: ${snapshot.error}',
                ),
              ),
            );
          }
          final profiles = [...?snapshot.data?.docs]
            ..sort(
              (a, b) => (a.data()['fullName']?.toString() ?? '').compareTo(
                b.data()['fullName']?.toString() ?? '',
              ),
            );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: profiles.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.family_restroom_rounded,
                              size: 58,
                              color: primaryColor,
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Chưa có hồ sơ người thân',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: inkColor,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Thêm thông tin người thân để có thể đặt lịch khám thay.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => _showProfileDialog(),
                              icon: const Icon(Icons.add),
                              label: const Text('Thêm hồ sơ đầu tiên'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(20),
                      itemCount: profiles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final profile = profiles[index];
                        final data = profile.data();
                        final name =
                            data['fullName']?.toString() ?? 'Người thân';
                        final relationship =
                            data['relationship']?.toString() ?? 'Người thân';
                        final phone = data['phone']?.toString() ?? '';
                        final hasId =
                            (data['idNumber']?.toString() ?? '').isNotEmpty;
                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: softBorderColor),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: mintColor,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.person_outline_rounded,
                                  color: primaryColor,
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
                                        fontWeight: FontWeight.w900,
                                        color: inkColor,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '$relationship · $phone',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.black54,
                                      ),
                                    ),
                                    if (hasId)
                                      const Text(
                                        'Đã lưu CCCD/CMND',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF718781),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Sửa',
                                onPressed: () =>
                                    _showProfileDialog(profile: profile),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: 'Xóa',
                                onPressed: () => _deleteProfile(profile),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          );
        },
      ),
    );
  }
}

class AccountPage extends StatelessWidget {
  final User user;

  const AccountPage({super.key, required this.user});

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

  Future<void> _sendVerificationEmail(BuildContext context) async {
    try {
      await user.sendEmailVerification();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã gửi email xác minh. Hãy kiểm tra hộp thư của bạn.'),
        ),
      );
    } on FirebaseAuthException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message ?? 'Không thể gửi email xác minh.'),
        ),
      );
    }
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Đăng xuất tài khoản?'),
        content: const Text(
          'Bạn có thể đăng nhập lại bất cứ lúc nào để tiếp tục sử dụng MEDORA.',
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
    if (confirmed != true) return;

    try {
      await FirebaseAuth.instance.signOut();
    } on FirebaseAuthException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Không thể đăng xuất.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final displayName = user.displayName?.trim().isNotEmpty == true
        ? user.displayName!.trim()
        : 'Bệnh nhân';
    final email = user.email?.trim().isNotEmpty == true
        ? user.email!.trim()
        : 'Chưa cập nhật email';
    final initial = displayName.isNotEmpty
        ? displayName.characters.first.toUpperCase()
        : 'B';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        final horizontalPadding = compact ? 18.0 : 30.0;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            25,
            horizontalPadding,
            36,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'HỒ SƠ CÁ NHÂN',
                    style: TextStyle(
                      color: primaryColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Tài khoản của bạn',
                    style: TextStyle(
                      color: inkColor,
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Quản lý thông tin đăng nhập và bảo mật tài khoản MEDORA.',
                    style: TextStyle(
                      color: Color(0xFF7B908C),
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
                          Color(0xFF123F45),
                          Color(0xFF087F8C),
                          Color(0xFF229B91),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(27),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1D123F45),
                          blurRadius: 24,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _PatientAccountIdentity(
                                initial: initial,
                                name: displayName,
                                email: email,
                              ),
                              const SizedBox(height: 18),
                              _PatientAccountRolePill(),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: _PatientAccountIdentity(
                                  initial: initial,
                                  name: displayName,
                                  email: email,
                                ),
                              ),
                              const SizedBox(width: 18),
                              const _PatientAccountRolePill(),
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
                            child: _PatientAccountCard(
                              title: 'Thông tin đăng nhập',
                              subtitle: 'Thông tin được liên kết với tài khoản',
                              icon: Icons.account_circle_outlined,
                              children: [
                                _PatientAccountInfoTile(
                                  icon: Icons.email_outlined,
                                  label: 'Địa chỉ email',
                                  value: email,
                                ),
                                _PatientAccountInfoTile(
                                  icon: Icons.phone_outlined,
                                  label: 'Số điện thoại',
                                  value: user.phoneNumber?.isNotEmpty == true
                                      ? user.phoneNumber!
                                      : 'Chưa liên kết',
                                ),
                                _PatientAccountInfoTile(
                                  icon: Icons.login_rounded,
                                  label: 'Phương thức đăng nhập',
                                  value: _providerLabel(),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: cardWidth,
                            child: _PatientAccountCard(
                              title: 'Bảo mật tài khoản',
                              subtitle:
                                  'Một vài thông tin về trạng thái bảo mật',
                              icon: Icons.shield_outlined,
                              children: [
                                _PatientAccountStatusTile(
                                  icon: user.emailVerified
                                      ? Icons.verified_rounded
                                      : Icons.mark_email_unread_outlined,
                                  title: 'Xác minh email',
                                  detail: user.emailVerified
                                      ? 'Email của bạn đã được xác minh.'
                                      : 'Email chưa được xác minh. Xác minh để tăng độ tin cậy của tài khoản.',
                                  positive: user.emailVerified,
                                ),
                                _PatientAccountStatusTile(
                                  icon: Icons.calendar_today_outlined,
                                  title: 'Ngày tạo tài khoản',
                                  detail: _dateLabel(
                                    user.metadata.creationTime,
                                  ),
                                  positive: true,
                                ),
                                if (!user.emailVerified)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () =>
                                          _sendVerificationEmail(context),
                                      icon: const Icon(
                                        Icons.mark_email_read_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('Gửi email xác minh'),
                                      style: TextButton.styleFrom(
                                        foregroundColor: primaryColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: softBorderColor),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: mintColor,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.family_restroom_rounded,
                          color: primaryColor,
                        ),
                      ),
                      title: const Text(
                        'Hồ sơ người thân',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: inkColor,
                        ),
                      ),
                      subtitle: const Text(
                        'Lưu thông tin người thân để đặt lịch khám thay',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF82918D),
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                PatientProfilesPage(ownerId: user.uid),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: softBorderColor),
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
                                'Đăng xuất an toàn',
                                style: TextStyle(
                                  color: inkColor,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Kết thúc phiên đăng nhập trên thiết bị này.',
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

class _PatientAccountIdentity extends StatelessWidget {
  final String initial;
  final String name;
  final String email;

  const _PatientAccountIdentity({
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

class _PatientAccountRolePill extends StatelessWidget {
  const _PatientAccountRolePill();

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
          Icon(Icons.favorite_rounded, color: Color(0xFFFFC5AE), size: 16),
          SizedBox(width: 7),
          Text(
            'TÀI KHOẢN BỆNH NHÂN',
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

class _PatientAccountCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Widget> children;

  const _PatientAccountCard({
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
        border: Border.all(color: softBorderColor),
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
                  color: mintColor,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: primaryColor, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: inkColor,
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

class _PatientAccountInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _PatientAccountInfoTile({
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
          Icon(icon, size: 18, color: primaryColor),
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
                    color: inkColor,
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

class _PatientAccountStatusTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final bool positive;

  const _PatientAccountStatusTile({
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
                    color: inkColor,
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

class SimplePage extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;

  const SimplePage({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: const Color(0xFFDDF3F2),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(icon, color: primaryColor, size: 48),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// WIDGET TIÊU ĐỀ DÙNG CHUNG
// ============================================================

class SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const SectionTitle({super.key, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 38,
          decoration: BoxDecoration(
            color: primaryColor,
            borderRadius: BorderRadius.circular(5),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: inkColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(color: Color(0xFF84938F), fontSize: 10),
              ),
            ],
          ),
        ),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: mintColor,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.arrow_forward_rounded,
            color: primaryColor,
            size: 17,
          ),
        ),
      ],
    );
  }
}
