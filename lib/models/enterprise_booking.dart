String enterprisePatientId(String bookingId, String employeeId) =>
    'enterprise_${bookingId}_$employeeId';

class EnterpriseOption {
  final String id;
  final String name;
  final int price;

  const EnterpriseOption(this.id, this.name, {this.price = 0});
}

class EnterpriseEmployee {
  final String id;
  final String fullName;
  final String phone;
  final String employeeCode;
  final String specialtyId;
  final String specialty;
  final String packageId;
  final String packageName;
  final int packagePrice;
  final int discountAmount;
  final String preferredDoctorId;
  final String preferredDoctorName;
  final String assignedDoctorName;
  final String appointmentId;
  final String promotionId;
  final String promotionCode;
  final String dateKey;
  final String date;
  final String time;
  final String status;
  final String appointmentStatus;

  const EnterpriseEmployee({
    this.id = '',
    required this.fullName,
    required this.phone,
    required this.employeeCode,
    required this.specialtyId,
    required this.specialty,
    required this.packageId,
    required this.packageName,
    this.packagePrice = 0,
    this.discountAmount = 0,
    this.preferredDoctorId = '',
    this.preferredDoctorName = '',
    this.assignedDoctorName = '',
    this.appointmentId = '',
    this.promotionId = '',
    this.promotionCode = '',
    required this.dateKey,
    required this.date,
    required this.time,
    this.status = 'pending',
    this.appointmentStatus = '',
  });

  int get finalAmount {
    final safePrice = packagePrice < 0 ? 0 : packagePrice;
    return (safePrice - discountAmount).clamp(0, safePrice).toInt();
  }

  EnterpriseEmployee copyWith({
    String? promotionId,
    String? promotionCode,
    int? discountAmount,
  }) => EnterpriseEmployee(
    id: id,
    fullName: fullName,
    phone: phone,
    employeeCode: employeeCode,
    specialtyId: specialtyId,
    specialty: specialty,
    packageId: packageId,
    packageName: packageName,
    packagePrice: packagePrice,
    discountAmount: discountAmount ?? this.discountAmount,
    preferredDoctorId: preferredDoctorId,
    preferredDoctorName: preferredDoctorName,
    assignedDoctorName: assignedDoctorName,
    appointmentId: appointmentId,
    promotionId: promotionId ?? this.promotionId,
    promotionCode: promotionCode ?? this.promotionCode,
    dateKey: dateKey,
    date: date,
    time: time,
    status: status,
    appointmentStatus: appointmentStatus,
  );

  factory EnterpriseEmployee.fromMap(String id, Map<String, dynamic> data) =>
      EnterpriseEmployee(
        id: id,
        fullName: data['fullName']?.toString() ?? '',
        phone: data['phone']?.toString() ?? '',
        employeeCode: data['employeeCode']?.toString() ?? '',
        specialtyId: data['specialtyId']?.toString() ?? '',
        specialty: data['specialty']?.toString() ?? '',
        packageId: data['packageId']?.toString() ?? '',
        packageName: data['packageName']?.toString() ?? '',
        packagePrice: (data['packagePrice'] as num?)?.toInt() ?? 0,
        discountAmount: (data['discountAmount'] as num?)?.toInt() ?? 0,
        preferredDoctorId: data['preferredDoctorId']?.toString() ?? '',
        preferredDoctorName: data['preferredDoctorName']?.toString() ?? '',
        assignedDoctorName: data['doctorName']?.toString() ?? '',
        appointmentId: data['appointmentId']?.toString() ?? '',
        promotionId: data['promotionId']?.toString() ?? '',
        promotionCode: data['promotionCode']?.toString() ?? '',
        dateKey: data['dateKey']?.toString() ?? '',
        date: data['date']?.toString() ?? '',
        time: data['time']?.toString() ?? '',
        status: data['status']?.toString() ?? 'pending',
        appointmentStatus: data['appointmentStatus']?.toString() ?? '',
      );

  Map<String, dynamic> toMap() => {
    'fullName': fullName,
    'phone': phone,
    'employeeCode': employeeCode,
    'specialtyId': specialtyId,
    'specialty': specialty,
    'packageId': packageId,
    'packageName': packageName,
    if (packagePrice > 0) 'packagePrice': packagePrice,
    if (discountAmount > 0) 'discountAmount': discountAmount,
    if (preferredDoctorId.isNotEmpty) 'preferredDoctorId': preferredDoctorId,
    if (preferredDoctorName.isNotEmpty)
      'preferredDoctorName': preferredDoctorName,
    if (promotionId.isNotEmpty) 'promotionId': promotionId,
    if (promotionCode.isNotEmpty) 'promotionCode': promotionCode,
    'dateKey': dateKey,
    'date': date,
    'time': time,
    'status': status,
  };
}

class EnterpriseContact {
  final String companyName;
  final String taxCode;
  final String address;
  final String contactName;
  final String phone;
  final String email;
  final String note;

  const EnterpriseContact({
    required this.companyName,
    required this.taxCode,
    required this.address,
    required this.contactName,
    required this.phone,
    this.email = '',
    this.note = '',
  });

  Map<String, dynamic> toMap() => {
    'companyName': companyName,
    'taxCode': taxCode,
    'address': address,
    'contactName': contactName,
    'contactPhone': phone,
    'contactEmail': email,
    'note': note,
  };
}
