/**
 * Script khởi tạo dữ liệu mẫu Cloud Firestore cho Ứng dụng Đặt Lịch Khám Phòng Khám Đa Khoa.
 *
 * Cách chạy trên Firestore Emulator:
 *   firebase emulators:exec --project demo-app-dat-lich-phong-kham --only firestore "node database/seed_firestore.mjs"
 *
 * Cách chạy lên Firebase Project thật:
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/serviceAccountKey.json node database/seed_firestore.mjs
 */

import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

// Hỗ trợ tìm firebase-admin từ node_modules cục bộ hoặc từ thư mục functions/node_modules
function loadFirebaseAdminModules() {
  const candidates = [
    path.resolve(__dirname, 'package.json'),
    path.resolve(__dirname, '../functions/package.json'),
    path.resolve(__dirname, '../package.json'),
  ];
  for (const candidate of candidates) {
    try {
      const req = createRequire(candidate);
      const appMod = req('firebase-admin/app');
      const firestoreMod = req('firebase-admin/firestore');
      return { appMod, firestoreMod };
    } catch {
      // Thử đường dẫn tiếp theo
    }
  }
  throw new Error(
    'Không tìm thấy gói "firebase-admin". Hãy chạy "npm install firebase-admin" hoặc "npm --prefix functions install".'
  );
}

const { appMod, firestoreMod } = loadFirebaseAdminModules();
const { initializeApp, getApps, applicationDefault } = appMod;
const { getFirestore, Timestamp } = firestoreMod;

const projectId =
  process.env.GCLOUD_PROJECT ||
  process.env.FIREBASE_PROJECT_ID ||
  'demo-app-dat-lich-phong-kham';

if (!getApps().length) {
  if (process.env.FIRESTORE_EMULATOR_HOST) {
    initializeApp({ projectId });
  } else {
    initializeApp({
      credential: applicationDefault(),
      projectId,
    });
  }
}

const db = getFirestore();

function formatDateKeyVn(daysOffset) {
  const nowVnMs = Date.now() + 7 * 60 * 60 * 1000 + daysOffset * 86400 * 1000;
  const d = new Date(nowVnMs);
  const yyyy = d.getUTCFullYear();
  const mm = String(d.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(d.getUTCDate()).padStart(2, '0');
  return {
    dateKey: `${yyyy}-${mm}-${dd}`,
    dateDisplay: `${dd}/${mm}/${yyyy}`,
  };
}

async function seedDatabase() {
  const now = Timestamp.now();
  const tomorrow = formatDateKeyVn(1);
  const nextWeek = formatDateKeyVn(3);
  const yesterday = formatDateKeyVn(-1);

  const batch = db.batch();

  // 1. Chuyên khoa (specialties)
  const specialties = [
    {
      id: 'spec_noi_tong_quat',
      name: 'Khoa Nội',
      description: 'Khám và điều trị các bệnh lý nội khoa tổng quát, hô hấp, tiêu hóa, nội tiết.',
      isActive: true,
    },
    {
      id: 'spec_tim_mach',
      name: 'Tim Mạch',
      description: 'Chẩn đoán và điều trị tăng huyết áp, rối loạn nhịp tim, bệnh mạch vành.',
      isActive: true,
    },
    {
      id: 'spec_nhi_khoa',
      name: 'Nhi Khoa',
      description: 'Chăm sóc sức khỏe toàn diện cho trẻ sơ sinh và trẻ em.',
      isActive: true,
    },
    {
      id: 'spec_da_lieu',
      name: 'Da Liễu',
      description: 'Khám và điều trị các bệnh lý về da, tóc, móng và thẩm mỹ da.',
      isActive: true,
    },
    {
      id: 'spec_tai_mui_hong',
      name: 'Tai Mũi Họng',
      description: 'Nội soi và điều trị các bệnh lý tai, mũi, xoang và hầu họng.',
      isActive: true,
    },
  ];

  for (const s of specialties) {
    batch.set(db.collection('specialties').doc(s.id), {
      name: s.name,
      description: s.description,
      isActive: s.isActive,
      createdAt: now,
      updatedAt: now,
    });
  }

  // 2. Bác sĩ (doctors) & Thông tin riêng bác sĩ (doctor_private)
  const doctors = [
    {
      id: 'doc_nguyen_van_minh',
      name: 'BS. CKII Nguyễn Văn Minh',
      specialtyId: 'spec_noi_tong_quat',
      specialty: 'Khoa Nội',
      title: 'Trưởng khoa Nội tổng quát',
      education: 'Đại học Y Dược TP.HCM',
      description: 'Hơn 15 năm kinh nghiệm khám và quản lý bệnh mãn tính nội khoa.',
      photoUrl: '',
      yearsExperience: 15,
      isActive: true,
      phone: '0901234501',
      email: 'bs.minh@phongkham.vn',
    },
    {
      id: 'doc_tran_thi_lan',
      name: 'ThS. BS Trần Thị Lan',
      specialtyId: 'spec_tim_mach',
      specialty: 'Tim Mạch',
      title: 'Bác sĩ chuyên khoa Tim mạch',
      education: 'Đại học Y Hà Nội',
      description: 'Chuyên sâu về siêu âm tim, điện tâm đồ và điều trị tăng huyết áp.',
      photoUrl: '',
      yearsExperience: 11,
      isActive: true,
      phone: '0901234502',
      email: 'bs.lan@phongkham.vn',
    },
    {
      id: 'doc_le_hoang_nam',
      name: 'BS. CKI Lê Hoàng Nam',
      specialtyId: 'spec_nhi_khoa',
      specialty: 'Nhi Khoa',
      title: 'Bác sĩ Nhi khoa',
      education: 'Đại học Y khoa Phạm Ngọc Thạch',
      description: 'Tư vấn dinh dưỡng, tiêm chủng và điều trị bệnh lý hô hấp nhi.',
      photoUrl: '',
      yearsExperience: 9,
      isActive: true,
      phone: '0901234503',
      email: 'bs.nam@phongkham.vn',
    },
    {
      id: 'doc_pham_thu_ha',
      name: 'BS. CKI Phạm Thu Hà',
      specialtyId: 'spec_da_lieu',
      specialty: 'Da Liễu',
      title: 'Bác sĩ Da liễu',
      education: 'Đại học Y Dược TP.HCM',
      description: 'Điều trị viêm da cơ địa, mụn trứng cá và dị ứng da.',
      photoUrl: '',
      yearsExperience: 8,
      isActive: true,
      phone: '0901234504',
      email: 'bs.ha@phongkham.vn',
    },
  ];

  for (const d of doctors) {
    batch.set(db.collection('doctors').doc(d.id), {
      name: d.name,
      specialtyId: d.specialtyId,
      specialty: d.specialty,
      title: d.title,
      education: d.education,
      description: d.description,
      photoUrl: d.photoUrl,
      yearsExperience: d.yearsExperience,
      isActive: d.isActive,
      createdAt: now,
      updatedAt: now,
    });
    batch.set(db.collection('doctor_private').doc(d.id), {
      phone: d.phone,
      email: d.email,
      createdAt: now,
      updatedAt: now,
    });
  }

  // 3. Tài khoản người dùng (users)
  const users = [
    {
      uid: 'uid_admin_01',
      email: 'admin@phongkham.vn',
      displayName: 'Quản trị viên Hệ thống',
      phone: '0909000001',
      role: 'admin',
    },
    {
      uid: 'uid_doctor_01',
      email: 'bs.minh@phongkham.vn',
      displayName: 'BS. CKII Nguyễn Văn Minh',
      phone: '0901234501',
      role: 'doctor',
      doctorId: 'doc_nguyen_van_minh',
    },
    {
      uid: 'uid_doctor_02',
      email: 'bs.lan@phongkham.vn',
      displayName: 'ThS. BS Trần Thị Lan',
      phone: '0901234502',
      role: 'doctor',
      doctorId: 'doc_tran_thi_lan',
    },
    {
      uid: 'uid_patient_01',
      email: 'benhnhan.test01@gmail.com',
      displayName: 'Nguyễn Văn An',
      phone: '0987654321',
      role: 'patient',
    },
    {
      uid: 'uid_enterprise_01',
      email: 'hr@congtyabc.vn',
      displayName: 'Trần Thị Mai (HR)',
      phone: '0912345678',
      role: 'patient',
    },
  ];

  for (const u of users) {
    const payload = {
      email: u.email,
      displayName: u.displayName,
      phone: u.phone,
      role: u.role,
      createdAt: now,
      updatedAt: now,
    };
    if (u.doctorId) {
      payload.doctorId = u.doctorId;
    }
    batch.set(db.collection('users').doc(u.uid), payload);
  }

  // 4. Hồ sơ người thân (patient_profiles)
  batch.set(db.collection('patient_profiles').doc('profile_an_con'), {
    ownerId: 'uid_patient_01',
    fullName: 'Nguyễn Minh Khôi',
    phone: '0987654321',
    relationship: 'Con',
    idNumber: '',
    createdAt: now,
    updatedAt: now,
  });

  // 5. Gói khám (exam_packages)
  const packages = [
    {
      id: 'pkg_co_ban',
      name: 'Gói khám tổng quát cơ bản',
      category: 'Tổng quát',
      description: 'Đánh giá sức khỏe nền tảng định kỳ 6 tháng/lần.',
      price: 500000,
      durationMinutes: 45,
      includes: [
        'Khám nội tổng quát',
        'Xét nghiệm công thức máu',
        'Đo đường huyết lúc đói',
        'Tổng phân tích nước tiểu',
      ],
      isActive: true,
    },
    {
      id: 'pkg_tim_mach',
      name: 'Gói tầm soát tim mạch chuyên sâu',
      category: 'Tim Mạch',
      description: 'Phát hiện sớm các nguy cơ tim mạch và rối loạn mỡ máu.',
      price: 1200000,
      durationMinutes: 60,
      includes: [
        'Khám chuyên khoa Tim mạch',
        'Điện tâm đồ (ECG)',
        'Siêu âm tim Doppler màu',
        'Bộ xét nghiệm mỡ máu (Lipid)',
      ],
      isActive: true,
    },
    {
      id: 'pkg_doanh_nghiep',
      name: 'Gói khám sức khỏe doanh nghiệp tiêu chuẩn',
      category: 'Doanh nghiệp',
      description: 'Đáp ứng khám sức khỏe định kỳ theo Thông tư Bộ Y tế.',
      price: 800000,
      durationMinutes: 50,
      includes: [
        'Khám lâm sàng tổng quát',
        'Xét nghiệm máu & chức năng gan thận',
        'Chụp X-quang tim phổi thẳng',
        'Siêu âm ổ bụng tổng quát',
      ],
      isActive: true,
    },
  ];

  for (const p of packages) {
    batch.set(db.collection('exam_packages').doc(p.id), {
      name: p.name,
      category: p.category,
      description: p.description,
      price: p.price,
      durationMinutes: p.durationMinutes,
      includes: p.includes,
      isActive: p.isActive,
      createdAt: now,
      updatedAt: now,
    });
  }

  // 6. Mã khuyến mãi (promotions) & Lượt dùng (redemptions)
  const promoStart = Timestamp.fromDate(new Date(Date.now() - 7 * 86400 * 1000));
  const promoEnd = Timestamp.fromDate(new Date(Date.now() + 90 * 86400 * 1000));

  batch.set(db.collection('promotions').doc('KHAM10'), {
    code: 'KHAM10',
    name: 'Giảm 10% gói khám tổng quát',
    description: 'Áp dụng cho đơn khám từ 300.000đ, giảm tối đa 150.000đ.',
    discountType: 'percent',
    discountValue: 10,
    maxDiscount: 150000,
    minOrderValue: 300000,
    startsAt: promoStart,
    endsAt: promoEnd,
    usageLimit: 200,
    usedCount: 1,
    perUserLimit: 3,
    isActive: true,
    lastAppointmentId: 'appt_personal_01',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(
    db.collection('promotions').doc('KHAM10').collection('redemptions').doc('uid_patient_01'),
    {
      patientId: 'uid_patient_01',
      usedCount: 1,
      lastAppointmentId: 'appt_personal_01',
      createdAt: now,
      updatedAt: now,
    }
  );

  batch.set(db.collection('promotions').doc('GIAM50K'), {
    code: 'GIAM50K',
    name: 'Giảm trực tiếp 50.000đ',
    description: 'Ưu đãi dành cho khách hàng đặt lịch trực tuyến.',
    discountType: 'fixed',
    discountValue: 50000,
    maxDiscount: 50000,
    minOrderValue: 200000,
    startsAt: promoStart,
    endsAt: promoEnd,
    usageLimit: 500,
    usedCount: 0,
    perUserLimit: 5,
    isActive: true,
    lastAppointmentId: '',
    createdAt: now,
    updatedAt: now,
  });

  // 7. Lịch làm việc của bác sĩ (doctor_schedules)
  const standardSlots = ['08:00', '08:30', '09:00', '09:30', '10:00', '10:30', '14:00', '14:30', '15:00'];
  const scheduleDates = [tomorrow, nextWeek];

  for (const d of doctors) {
    for (const day of scheduleDates) {
      const scheduleId = `${d.id}_${day.dateKey}`;
      batch.set(db.collection('doctor_schedules').doc(scheduleId), {
        doctorId: d.id,
        doctorName: d.name,
        specialtyId: d.specialtyId,
        specialty: d.specialty,
        dateKey: day.dateKey,
        date: day.dateDisplay,
        startTime: '08:00',
        endTime: '15:30',
        breakStart: '11:30',
        breakEnd: '14:00',
        slotDurationMinutes: 30,
        capacityPerSlot: 5,
        validSlots: standardSlots,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      });
    }
  }

  // 8. Lịch hẹn cá nhân (appointments) + booked_slots + patient_time_locks
  const personalScheduleId = `doc_nguyen_van_minh_${tomorrow.dateKey}`;
  const personalSlotId = `${personalScheduleId}_09:00`;
  const personalLockId = `uid_patient_01_self_${tomorrow.dateKey}_09:00`;

  batch.set(db.collection('appointments').doc('appt_personal_01'), {
    appointmentId: 'appt_personal_01',
    patientId: 'uid_patient_01',
    patientName: 'Nguyễn Văn An',
    phone: '0987654321',
    patientProfileId: 'self',
    patientRelationship: 'Bản thân',
    examPackageId: 'pkg_co_ban',
    examPackageName: 'Gói khám tổng quát cơ bản',
    examPackagePrice: 500000,
    examPackageDurationMinutes: 45,
    examPackageIncludes: packages[0].includes,
    promotionId: 'KHAM10',
    promotionCode: 'KHAM10',
    promotionName: 'Giảm 10% gói khám tổng quát',
    promotionDiscountType: 'percent',
    promotionDiscountValue: 10,
    promotionDiscountAmount: 50000,
    promotionOriginalAmount: 500000,
    promotionFinalAmount: 450000,
    specialtyId: 'spec_noi_tong_quat',
    specialty: 'Khoa Nội',
    doctorId: 'doc_nguyen_van_minh',
    doctor: 'BS. CKII Nguyễn Văn Minh',
    dateKey: tomorrow.dateKey,
    date: tomorrow.dateDisplay,
    time: '09:00',
    note: 'Khám định kỳ, nhịn ăn sáng để xét nghiệm máu.',
    scheduleId: personalScheduleId,
    slotId: personalSlotId,
    queueNumber: 1,
    slotCapacity: 5,
    status: 'Chờ xác nhận',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(db.collection('booked_slots').doc(personalSlotId), {
    doctorId: 'doc_nguyen_van_minh',
    doctorName: 'BS. CKII Nguyễn Văn Minh',
    specialtyId: 'spec_noi_tong_quat',
    specialty: 'Khoa Nội',
    dateKey: tomorrow.dateKey,
    date: tomorrow.dateDisplay,
    time: '09:00',
    appointmentId: 'appt_personal_01',
    status: 'booked',
    capacity: 5,
    bookedCount: 1,
    nextQueueNumber: 2,
    lastAppointmentId: 'appt_personal_01',
    lastAction: 'book',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(db.collection('patient_time_locks').doc(personalLockId), {
    ownerId: 'uid_patient_01',
    patientId: 'uid_patient_01',
    patientProfileId: 'self',
    dateKey: tomorrow.dateKey,
    time: '09:00',
    appointmentId: 'appt_personal_01',
    status: 'active',
    updatedAt: now,
  });

  // 9. Đợt khám doanh nghiệp (enterprise_bookings + employees + appointment)
  const enterpriseBookingId = 'ent_booking_01';
  const enterpriseEmpId = 'emp_01';
  const enterpriseApptId = `enterprise_${enterpriseBookingId}_${enterpriseEmpId}`;
  const entScheduleId = `doc_tran_thi_lan_${nextWeek.dateKey}`;
  const entSlotId = `${entScheduleId}_08:30`;
  const entLockId = `${enterpriseApptId}_${enterpriseApptId}_${nextWeek.dateKey}_08:30`;

  batch.set(db.collection('enterprise_bookings').doc(enterpriseBookingId), {
    companyName: 'Công ty TNHH Công Nghệ ABC',
    taxCode: '0312345678',
    address: '123 Nguyễn Huệ, Quận 1, TP.HCM',
    contactName: 'Trần Thị Mai',
    contactPhone: '0912345678',
    contactEmail: 'hr@congtyabc.vn',
    note: 'Đợt khám sức khỏe định kỳ Quý 4 cho nhân viên.',
    ownerId: 'uid_enterprise_01',
    employeeCount: 1,
    createdAt: now,
  });

  batch.set(
    db.collection('enterprise_bookings').doc(enterpriseBookingId).collection('employees').doc(enterpriseEmpId),
    {
      fullName: 'Lê Văn Bình',
      phone: '0933445566',
      employeeCode: 'NV001',
      specialtyId: 'spec_tim_mach',
      specialty: 'Tim Mạch',
      packageId: 'pkg_doanh_nghiep',
      packageName: 'Gói khám sức khỏe doanh nghiệp tiêu chuẩn',
      packagePrice: 800000,
      discountAmount: 0,
      preferredDoctorId: 'doc_tran_thi_lan',
      preferredDoctorName: 'ThS. BS Trần Thị Lan',
      promotionId: '',
      promotionCode: '',
      dateKey: nextWeek.dateKey,
      date: nextWeek.dateDisplay,
      time: '08:30',
      status: 'booked',
      appointmentId: enterpriseApptId,
      doctorName: 'ThS. BS Trần Thị Lan',
      queueNumber: 1,
      appointmentStatus: 'Đã xác nhận',
    }
  );

  batch.set(db.collection('appointments').doc(enterpriseApptId), {
    appointmentId: enterpriseApptId,
    patientId: enterpriseApptId,
    patientName: 'Lê Văn Bình',
    phone: '0933445566',
    patientProfileId: enterpriseApptId,
    patientRelationship: 'Nhân viên doanh nghiệp',
    bookingType: 'enterprise',
    enterpriseBookingId,
    enterpriseEmployeeId: enterpriseEmpId,
    enterpriseCompanyName: 'Công ty TNHH Công Nghệ ABC',
    bookedBy: 'uid_enterprise_01',
    examPackageId: 'pkg_doanh_nghiep',
    examPackageName: 'Gói khám sức khỏe doanh nghiệp tiêu chuẩn',
    examPackagePrice: 800000,
    examPackageDurationMinutes: 50,
    examPackageIncludes: packages[2].includes,
    promotionId: '',
    promotionCode: '',
    promotionName: '',
    promotionDiscountType: 'none',
    promotionDiscountValue: 0,
    promotionDiscountAmount: 0,
    promotionOriginalAmount: 800000,
    promotionFinalAmount: 800000,
    specialtyId: 'spec_tim_mach',
    specialty: 'Tim Mạch',
    doctorId: 'doc_tran_thi_lan',
    doctor: 'ThS. BS Trần Thị Lan',
    dateKey: nextWeek.dateKey,
    date: nextWeek.dateDisplay,
    time: '08:30',
    note: 'Khám sức khỏe định kỳ theo danh sách công ty.',
    scheduleId: entScheduleId,
    slotId: entSlotId,
    queueNumber: 1,
    slotCapacity: 5,
    status: 'Đã xác nhận',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(db.collection('booked_slots').doc(entSlotId), {
    doctorId: 'doc_tran_thi_lan',
    doctorName: 'ThS. BS Trần Thị Lan',
    specialtyId: 'spec_tim_mach',
    specialty: 'Tim Mạch',
    dateKey: nextWeek.dateKey,
    date: nextWeek.dateDisplay,
    time: '08:30',
    appointmentId: enterpriseApptId,
    status: 'booked',
    capacity: 5,
    bookedCount: 1,
    nextQueueNumber: 2,
    lastAppointmentId: enterpriseApptId,
    lastAction: 'book',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(db.collection('patient_time_locks').doc(entLockId), {
    ownerId: 'uid_enterprise_01',
    patientId: enterpriseApptId,
    patientProfileId: enterpriseApptId,
    dateKey: nextWeek.dateKey,
    time: '08:30',
    appointmentId: enterpriseApptId,
    status: 'active',
    updatedAt: now,
  });

  // 10. Lịch hẹn đã khám + Phiếu kết quả khám (visit_records)
  const completedApptId = 'appt_completed_01';
  const pastScheduleId = `doc_nguyen_van_minh_${yesterday.dateKey}`;
  const pastSlotId = `${pastScheduleId}_10:00`;

  batch.set(db.collection('appointments').doc(completedApptId), {
    appointmentId: completedApptId,
    patientId: 'uid_patient_01',
    patientName: 'Nguyễn Văn An',
    phone: '0987654321',
    patientProfileId: 'self',
    patientRelationship: 'Bản thân',
    examPackageId: '',
    examPackageName: 'Không chọn gói khám',
    examPackagePrice: 0,
    examPackageDurationMinutes: 0,
    examPackageIncludes: [],
    promotionId: '',
    promotionCode: '',
    promotionName: '',
    promotionDiscountType: 'none',
    promotionDiscountValue: 0,
    promotionDiscountAmount: 0,
    promotionOriginalAmount: 0,
    promotionFinalAmount: 0,
    specialtyId: 'spec_noi_tong_quat',
    specialty: 'Khoa Nội',
    doctorId: 'doc_nguyen_van_minh',
    doctor: 'BS. CKII Nguyễn Văn Minh',
    dateKey: yesterday.dateKey,
    date: yesterday.dateDisplay,
    time: '10:00',
    note: 'Đau họng nhẹ, ho khan 2 ngày.',
    scheduleId: pastScheduleId,
    slotId: pastSlotId,
    queueNumber: 1,
    slotCapacity: 5,
    status: 'Đã khám',
    createdAt: now,
    updatedAt: now,
  });

  batch.set(db.collection('visit_records').doc(completedApptId), {
    appointmentId: completedApptId,
    patientId: 'uid_patient_01',
    patientName: 'Nguyễn Văn An',
    patientProfileId: 'self',
    patientRelationship: 'Bản thân',
    doctorId: 'doc_nguyen_van_minh',
    doctorName: 'BS. CKII Nguyễn Văn Minh',
    specialtyId: 'spec_noi_tong_quat',
    specialty: 'Khoa Nội',
    dateKey: yesterday.dateKey,
    date: yesterday.dateDisplay,
    time: '10:00',
    chiefComplaint: 'Đau rát họng, ho khan',
    symptoms: 'Họng đỏ nhẹ, không sốt, phổi trong.',
    diagnosis: 'Viêm họng cấp không biến chứng (J02.9)',
    conclusion: 'Tình trạng nhẹ, điều trị ngoại trú và theo dõi tại nhà.',
    treatmentPlan: 'Uống nhiều nước ấm, súc miệng nước muối sinh lý, nghỉ ngơi.',
    prescription: 'Paracetamol 500mg (khi sốt/đau) + Viên ngậm sát khuẩn họng 3 lần/ngày x 5 ngày.',
    followUpDate: 'Tái khám sau 5 ngày nếu triệu chứng không giảm.',
    createdAt: now,
    updatedAt: now,
  });

  // 11. Thông báo trong ứng dụng (notifications)
  batch.set(db.collection('notifications').doc('notif_01'), {
    userId: 'uid_patient_01',
    appointmentId: 'appt_personal_01',
    type: 'booking_created',
    appointmentStatus: 'Chờ xác nhận',
    title: 'Đặt lịch khám thành công',
    message: `Lịch khám Khoa Nội với BS. CKII Nguyễn Văn Minh vào lúc 09:00 ngày ${tomorrow.dateDisplay} đang chờ xác nhận.`,
    isRead: false,
    createdAt: now,
  });

  batch.set(db.collection('notifications').doc('notif_02'), {
    userId: 'uid_enterprise_01',
    appointmentId: enterpriseApptId,
    type: 'appointment_status',
    appointmentStatus: 'Đã xác nhận',
    title: 'Lịch khám doanh nghiệp đã được xác nhận',
    message: `Lịch khám của nhân viên Lê Văn Bình lúc 08:30 ngày ${nextWeek.dateDisplay} đã được phòng khám xác nhận.`,
    isRead: false,
    createdAt: now,
  });

  await batch.commit();

  console.log('=== KHỞI TẠO DỮ LIỆU MẪU FIRESTORE THÀNH CÔNG ===');
  console.log(`Project ID : ${projectId}`);
  console.log(`Môi trường : ${process.env.FIRESTORE_EMULATOR_HOST ? `Emulator (${process.env.FIRESTORE_EMULATOR_HOST})` : 'Firebase Production'}`);
  console.log('Đã khởi tạo 14 collection + 2 subcollection:');
  console.log('  - specialties (5), doctors (4), doctor_private (4), users (5), patient_profiles (1)');
  console.log('  - exam_packages (3), promotions (2) + redemptions (1), doctor_schedules (8)');
  console.log('  - appointments (3), booked_slots (2), patient_time_locks (2)');
  console.log('  - enterprise_bookings (1) + employees (1), visit_records (1), notifications (2)');
}

seedDatabase()
  .then(() => process.exit(0))
  .catch((err) => {
    console.error('Lỗi khi khởi tạo dữ liệu mẫu Firestore:', err);
    process.exit(1);
  });
