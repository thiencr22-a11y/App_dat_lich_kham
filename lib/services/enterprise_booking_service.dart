import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/enterprise_booking.dart';
import '../models/enterprise_availability.dart';

String enterpriseBookingFailureMessage(Object error) {
  if (error is StateError) {
    return switch (error.message) {
      'SESSION_FULL' ||
      'SCHEDULE_UNAVAILABLE' ||
      'SELECTED_DOCTOR_UNAVAILABLE' ||
      'NO_DOCTOR_AVAILABLE' => 'Không còn bác sĩ phù hợp ở giờ đã chọn.',
      'PATIENT_TIME_CONFLICT' => 'Nhân viên đã có lịch khám khác trùng giờ này.',
      'EXAM_PACKAGE_UNAVAILABLE' ||
      'EXAM_PACKAGE_INVALID' => 'Gói khám hiện không khả dụng.',
      'PROMOTION_UNAVAILABLE' => 'Mã ưu đãi hiện không khả dụng.',
      'PROMOTION_EXPIRED' => 'Mã ưu đãi chưa bắt đầu hoặc đã hết hạn.',
      'PROMOTION_EXHAUSTED' => 'Mã ưu đãi đã hết lượt sử dụng.',
      'PROMOTION_USER_LIMIT' => 'Tài khoản đã dùng hết lượt của mã ưu đãi này.',
      'PROMOTION_MIN_ORDER' => 'Gói khám chưa đạt giá trị tối thiểu của mã ưu đãi.',
      'PROMOTION_REQUIRES_PACKAGE' => 'Mã ưu đãi chỉ áp dụng khi chọn gói khám có giá.',
      'PROMOTION_INVALID' => 'Mã ưu đãi không hợp lệ.',
      _ => 'Chưa đặt được lịch. Vui lòng kiểm tra lại thông tin.',
    };
  }
  return 'Chưa xác nhận được kết quả. Vui lòng thử lại sau.';
}

class EnterpriseBookingService {
  final FirebaseFirestore firestore;

  EnterpriseBookingService({FirebaseFirestore? firestore})
    : firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get bookings =>
      firestore.collection('enterprise_bookings');

  Future<String> create(
    String ownerId,
    EnterpriseContact contact,
    List<EnterpriseEmployee> employees,
  ) async {
    if (employees.isEmpty || employees.length > 50) {
      throw ArgumentError('Mỗi đợt cần từ 1 đến 50 nhân viên.');
    }
    final booking = bookings.doc();
    final batch = firestore.batch();
    batch.set(booking, {
      ...contact.toMap(),
      'ownerId': ownerId,
      'employeeCount': employees.length,
      'createdAt': FieldValue.serverTimestamp(),
    });
    for (final employee in employees) {
      batch.set(booking.collection('employees').doc(), employee.toMap());
    }
    await batch.commit();
    return booking.id;
  }

  Future<List<EnterpriseEmployee>> employees(String bookingId) async {
    final snapshot = await bookings
        .doc(bookingId)
        .collection('employees')
        .get();
    return snapshot.docs
        .map((doc) => EnterpriseEmployee.fromMap(doc.id, doc.data()))
        .toList();
  }

  Future<({Map<String, Map<String, int>> slots, Map<String, String> doctorNames})>
  availableSlotsWithDoctors(String specialtyId, String dateKey) async {
    final results = await Future.wait([
      firestore
          .collection('doctor_schedules')
          .where('dateKey', isEqualTo: dateKey)
          .get(),
      firestore
          .collection('booked_slots')
          .where('dateKey', isEqualTo: dateKey)
          .get(),
    ]);
    final schedules = results[0].docs.where((doc) {
      final data = doc.data();
      return data['isActive'] == true &&
          data['specialtyId'] == specialtyId &&
          (data['doctorId']?.toString().isNotEmpty ?? false) &&
          data['validSlots'] is List;
    }).toList();
    final ids = schedules
        .map((doc) => doc.data()['doctorId'].toString())
        .toSet();
    final doctors = await Future.wait(
      ids.map((id) => firestore.collection('doctors').doc(id).get()),
    );
    final doctorNames = <String, String>{};
    for (final doc in doctors) {
      final name = doc.data()?['name']?.toString().trim() ?? '';
      if (doc.exists &&
          doc.data()?['isActive'] != false &&
          doc.data()?['specialtyId'] == specialtyId &&
          name.isNotEmpty) {
        doctorNames[doc.id] = name;
      }
    }
    final slots = calculateEnterpriseAvailability(
      specialtyId: specialtyId,
      schedules: schedules.map((doc) => doc.data()),
      activeDoctorIds: doctorNames.keys.toSet(),
      bookedSlots: results[1].docs.map((doc) => doc.data()),
    );
    return (slots: slots, doctorNames: doctorNames);
  }

  Future<Map<String, Map<String, int>>> availableSlots(
    String specialtyId,
    String dateKey,
  ) async {
    final result = await availableSlotsWithDoctors(specialtyId, dateKey);
    return result.slots;
  }

  // The shared booking transaction checks capacity again at confirmation.
  Future<List<String>> doctorCandidates(EnterpriseEmployee employee) async {
    final slots = await availableSlots(employee.specialtyId, employee.dateKey);
    return slots[employee.time]?.keys.toList() ?? const [];
  }

  Future<List<String>> bookPending(
    String bookingId,
    Future<void> Function(String, EnterpriseEmployee) book,
  ) async {
    final failures = <String>[];
    for (final employee in await employees(bookingId)) {
      if (employee.status == 'booked') continue;
      try {
        await book(bookingId, employee);
      } catch (error) {
        failures.add(
          '${employee.fullName}: ${enterpriseBookingFailureMessage(error)}',
        );
      }
    }
    return failures;
  }

  Future<void> cancelEmployeeAppointment({
    required String bookingId,
    required EnterpriseEmployee employee,
  }) async {
    final appointmentId = employee.appointmentId.isNotEmpty
        ? employee.appointmentId
        : enterprisePatientId(bookingId, employee.id);
    final appointmentRef = firestore
        .collection('appointments')
        .doc(appointmentId);
    final employeeRef = bookings
        .doc(bookingId)
        .collection('employees')
        .doc(employee.id);

    await firestore.runTransaction((transaction) async {
      final appointmentSnapshot = await transaction.get(appointmentRef);
      if (!appointmentSnapshot.exists) {
        throw StateError('APPOINTMENT_NOT_FOUND');
      }
      final data = appointmentSnapshot.data() ?? <String, dynamic>{};
      final currentStatus = data['status']?.toString() ?? '';
      if (currentStatus == 'Đã hủy' || currentStatus == 'Từ chối') {
        return;
      }
      if (currentStatus != 'Chờ xác nhận' && currentStatus != 'Đã xác nhận') {
        throw StateError('CANNOT_CANCEL_STATUS');
      }

      final slotId = data['slotId']?.toString() ?? '';
      DocumentReference<Map<String, dynamic>>? slotRef;
      DocumentSnapshot<Map<String, dynamic>>? slotSnapshot;
      if (slotId.isNotEmpty) {
        slotRef = firestore.collection('booked_slots').doc(slotId);
        slotSnapshot = await transaction.get(slotRef);
      }

      final lockPatientId = data['patientId']?.toString() ?? '';
      final lockProfileId = data['patientProfileId']?.toString() ?? '';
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
            .doc('${lockPatientId}_${lockProfileId}_${lockDateKey}_$lockTime');
        timeLockSnapshot = await transaction.get(timeLockRef);
      }

      transaction.update(appointmentRef, {
        'status': 'Đã hủy',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      transaction.update(employeeRef, {'appointmentStatus': 'Đã hủy'});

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

      if (slotRef != null && slotSnapshot != null && slotSnapshot.exists) {
        final slotData = slotSnapshot.data() ?? <String, dynamic>{};
        final currentCount =
            (slotData['bookedCount'] as num?)?.toInt() ??
            (slotData['status'] == 'booked' ? 1 : 0);
        final nextCount = (currentCount - 1).clamp(0, 999999).toInt();
        final nextQueue =
            (slotData['nextQueueNumber'] as num?)?.toInt() ?? currentCount + 1;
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
    });
  }
}
