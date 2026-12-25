import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import test, { after, before, beforeEach } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  doc,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const PROJECT_ID = process.env.GCLOUD_PROJECT || 'demo-app-dat-lich-phong-kham';
const EMULATOR_HOST = '127.0.0.1';
const EMULATOR_PORT = 8080;

const ADMIN_UID = 'sec-admin';
const PATIENT_UID = 'sec-patient-1';
const OTHER_UID = 'sec-patient-2';
const DOCTOR_ID = 'sec-doctor-1';
const SPECIALTY_ID = 'sec-spec-1';
const PACKAGE_ID = 'sec-pkg-1';
const PROMO_ID = 'SEC10';

function vnDateParts(offsetDays) {
  const vnNow = new Date(Date.now() + 7 * 60 * 60 * 1000 + offsetDays * 86400000);
  const y = vnNow.getUTCFullYear();
  const m = String(vnNow.getUTCMonth() + 1).padStart(2, '0');
  const d = String(vnNow.getUTCDate()).padStart(2, '0');
  return { dateKey: `${y}-${m}-${d}`, date: `${d}/${m}/${y}` };
}

const FUTURE = vnDateParts(5);
const SLOT_TIME = '09:00';
const SCHEDULE_ID = `${DOCTOR_ID}_${FUTURE.dateKey}`;
const SLOT_ID = `${DOCTOR_ID}_${FUTURE.dateKey}_${SLOT_TIME}`;

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      host: EMULATOR_HOST,
      port: EMULATOR_PORT,
      rules: await readFile(path.join(root, 'firestore.rules'), 'utf8'),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  const now = Timestamp.now();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'users', ADMIN_UID), { role: 'admin', displayName: 'Admin' }),
      setDoc(doc(db, 'users', PATIENT_UID), { role: 'patient', displayName: 'Patient 1' }),
      setDoc(doc(db, 'users', OTHER_UID), { role: 'patient', displayName: 'Patient 2' }),
      setDoc(doc(db, 'doctors', DOCTOR_ID), {
        name: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        isActive: true,
      }),
      setDoc(doc(db, 'doctor_schedules', SCHEDULE_ID), {
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        startTime: '08:00',
        endTime: '17:00',
        breakStart: '',
        breakEnd: '',
        slotDurationMinutes: 30,
        capacityPerSlot: 5,
        validSlots: [SLOT_TIME],
        isActive: true,
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'exam_packages', PACKAGE_ID), {
        name: 'Gói khám tiêu chuẩn',
        category: 'Tổng quát',
        description: '',
        price: 500000,
        durationMinutes: 30,
        includes: [],
        isActive: true,
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'promotions', PROMO_ID), {
        code: PROMO_ID,
        name: 'Ưu đãi 10%',
        description: '',
        discountType: 'percent',
        discountValue: 10,
        maxDiscount: 100000,
        minOrderValue: 0,
        startsAt: Timestamp.fromMillis(now.toMillis() - 3600 * 1000),
        endsAt: Timestamp.fromMillis(now.toMillis() + 86400 * 1000 * 10),
        usageLimit: 10,
        usedCount: 0,
        perUserLimit: 5,
        isActive: true,
        lastAppointmentId: '',
        createdAt: now,
        updatedAt: now,
      }),
    ]);
  });
});

// =========================================================================
// 1. validBookedSlotCancellationUpdate — prevent repeated bookedCount decrement
// =========================================================================

test('Bug 1 (blocked): owner of an already-cancelled appointment cannot decrement bookedCount again', async () => {
  const now = Timestamp.now();
  const cancelledApptId = 'sec-appt-already-cancelled';
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'appointments', cancelledApptId), {
        appointmentId: cancelledApptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Đã hủy',
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'booked_slots', SLOT_ID), {
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: cancelledApptId,
        status: 'booked',
        capacity: 5,
        bookedCount: 2,
        nextQueueNumber: 4,
        lastAppointmentId: cancelledApptId,
        lastAction: 'cancel',
        createdAt: now,
        updatedAt: now,
      }),
    ]);
  });

  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  await assertFails(
    updateDoc(doc(patientDb, 'booked_slots', SLOT_ID), {
      capacity: 5,
      bookedCount: 1,
      nextQueueNumber: 4,
      status: 'booked',
      lastAppointmentId: cancelledApptId,
      lastAction: 'cancel',
      updatedAt: serverTimestamp(),
    }),
  );
});

test('Bug 1 (valid): patient cancels active appointment and decrements bookedCount atomically', async () => {
  const now = Timestamp.now();
  const activeApptId = 'sec-appt-active-patient';
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'appointments', activeApptId), {
        appointmentId: activeApptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'booked_slots', SLOT_ID), {
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: activeApptId,
        status: 'booked',
        capacity: 5,
        bookedCount: 2,
        nextQueueNumber: 3,
        lastAppointmentId: activeApptId,
        lastAction: 'book',
        createdAt: now,
        updatedAt: now,
      }),
    ]);
  });

  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      const apptRef = doc(patientDb, 'appointments', activeApptId);
      const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
      await tx.get(apptRef);
      await tx.get(slotRef);
      tx.update(apptRef, { status: 'Đã hủy', updatedAt: serverTimestamp() });
      tx.update(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 3,
        status: 'booked',
        lastAppointmentId: activeApptId,
        lastAction: 'cancel',
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test('Bug 1 (valid): admin rejects active appointment and decrements bookedCount atomically', async () => {
  const now = Timestamp.now();
  const activeApptId = 'sec-appt-active-admin';
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'appointments', activeApptId), {
        appointmentId: activeApptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'booked_slots', SLOT_ID), {
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: activeApptId,
        status: 'booked',
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        lastAppointmentId: activeApptId,
        lastAction: 'book',
        createdAt: now,
        updatedAt: now,
      }),
    ]);
  });

  const adminDb = env.authenticatedContext(ADMIN_UID).firestore();
  await assertSucceeds(
    runTransaction(adminDb, async (tx) => {
      const apptRef = doc(adminDb, 'appointments', activeApptId);
      const slotRef = doc(adminDb, 'booked_slots', SLOT_ID);
      await tx.get(apptRef);
      await tx.get(slotRef);
      tx.update(apptRef, { status: 'Từ chối', updatedAt: serverTimestamp() });
      tx.update(slotRef, {
        capacity: 5,
        bookedCount: 0,
        nextQueueNumber: 2,
        status: 'open',
        lastAppointmentId: activeApptId,
        lastAction: 'cancel',
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

// =========================================================================
// 2. validPromotionUsageUpdate — require newly created matching appointment
// =========================================================================

test('Bug 2 (blocked): signed-in user cannot increment promotion usedCount without creating a real appointment', async () => {
  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  await assertFails(
    updateDoc(doc(patientDb, 'promotions', PROMO_ID), {
      usedCount: 1,
      lastAppointmentId: 'fake-nonexistent-appointment-id',
      updatedAt: serverTimestamp(),
    }),
  );
});

test('Bug 2 (valid): patient books appointment with promotion and increments usedCount atomically', async () => {
  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  const apptId = 'sec-appt-promo-personal';
  const promoRef = doc(patientDb, 'promotions', PROMO_ID);
  const redemptionRef = doc(patientDb, 'promotions', PROMO_ID, 'redemptions', PATIENT_UID);
  const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
  const apptRef = doc(patientDb, 'appointments', apptId);
  const lockRef = doc(patientDb, 'patient_time_locks', `${PATIENT_UID}_self_${FUTURE.dateKey}_${SLOT_TIME}`);

  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      await tx.get(doc(patientDb, 'exam_packages', PACKAGE_ID));
      await tx.get(promoRef);
      await tx.get(redemptionRef);
      await tx.get(doc(patientDb, 'doctor_schedules', SCHEDULE_ID));
      await tx.get(doc(patientDb, 'doctors', DOCTOR_ID));
      await tx.get(slotRef);
      await tx.get(lockRef);

      tx.update(promoRef, {
        usedCount: 1,
        lastAppointmentId: apptId,
        updatedAt: serverTimestamp(),
      });
      tx.set(
        redemptionRef,
        {
          patientId: PATIENT_UID,
          usedCount: 1,
          lastAppointmentId: apptId,
          createdAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        },
        { merge: true },
      );
      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: apptId,
        status: 'active',
        updatedAt: serverTimestamp(),
      });
      tx.set(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: apptId,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: apptId,
        createdAt: serverTimestamp(),
      });
      tx.set(apptRef, {
        appointmentId: apptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        examPackageId: PACKAGE_ID,
        examPackageName: 'Gói khám tiêu chuẩn',
        examPackagePrice: 500000,
        examPackageDurationMinutes: 30,
        examPackageIncludes: [],
        promotionId: PROMO_ID,
        promotionCode: PROMO_ID,
        promotionName: 'Ưu đãi 10%',
        promotionDiscountType: 'percent',
        promotionDiscountValue: 10,
        promotionDiscountAmount: 50000,
        promotionOriginalAmount: 500000,
        promotionFinalAmount: 450000,
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test('Bug 2 (valid): enterprise booking books employee with promotion and increments usedCount atomically', async () => {
  const now = Timestamp.now();
  const bookingId = 'sec-ent-booking-1';
  const employeeId = 'sec-ent-emp-1';
  const apptId = `enterprise_${bookingId}_${employeeId}`;

  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'enterprise_bookings', bookingId), {
        companyName: 'Công ty Test',
        taxCode: '0123456789',
        address: 'HCM',
        contactName: 'Patient 1',
        contactPhone: '0900000000',
        contactEmail: '',
        note: '',
        ownerId: PATIENT_UID,
        employeeCount: 1,
        createdAt: now,
      }),
      setDoc(doc(db, 'enterprise_bookings', bookingId, 'employees', employeeId), {
        fullName: 'Nhân viên A',
        phone: '0901111111',
        employeeCode: 'NV01',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        packageId: PACKAGE_ID,
        packageName: 'Gói khám tiêu chuẩn',
        promotionId: PROMO_ID,
        promotionCode: PROMO_ID,
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        status: 'pending',
      }),
    ]);
  });

  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  const promoRef = doc(patientDb, 'promotions', PROMO_ID);
  const redemptionRef = doc(patientDb, 'promotions', PROMO_ID, 'redemptions', PATIENT_UID);
  const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
  const apptRef = doc(patientDb, 'appointments', apptId);
  const empRef = doc(patientDb, 'enterprise_bookings', bookingId, 'employees', employeeId);
  const lockRef = doc(patientDb, 'patient_time_locks', `${apptId}_${apptId}_${FUTURE.dateKey}_${SLOT_TIME}`);

  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      await tx.get(doc(patientDb, 'enterprise_bookings', bookingId));
      await tx.get(empRef);
      await tx.get(doc(patientDb, 'exam_packages', PACKAGE_ID));
      await tx.get(promoRef);
      await tx.get(redemptionRef);
      await tx.get(doc(patientDb, 'doctor_schedules', SCHEDULE_ID));
      await tx.get(doc(patientDb, 'doctors', DOCTOR_ID));
      await tx.get(slotRef);
      await tx.get(lockRef);

      tx.update(promoRef, {
        usedCount: 1,
        lastAppointmentId: apptId,
        updatedAt: serverTimestamp(),
      });
      tx.set(
        redemptionRef,
        {
          patientId: PATIENT_UID,
          usedCount: 1,
          lastAppointmentId: apptId,
          createdAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        },
        { merge: true },
      );
      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: apptId,
        patientProfileId: apptId,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: apptId,
        status: 'active',
        updatedAt: serverTimestamp(),
      });
      tx.set(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: apptId,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: apptId,
        createdAt: serverTimestamp(),
      });
      tx.set(apptRef, {
        appointmentId: apptId,
        patientId: apptId,
        patientName: 'Nhân viên A',
        phone: '0901111111',
        patientProfileId: apptId,
        patientRelationship: 'Nhân viên doanh nghiệp',
        bookingType: 'enterprise',
        enterpriseBookingId: bookingId,
        enterpriseEmployeeId: employeeId,
        enterpriseCompanyName: 'Công ty Test',
        bookedBy: PATIENT_UID,
        examPackageId: PACKAGE_ID,
        examPackageName: 'Gói khám tiêu chuẩn',
        examPackagePrice: 500000,
        examPackageDurationMinutes: 30,
        examPackageIncludes: [],
        promotionId: PROMO_ID,
        promotionCode: PROMO_ID,
        promotionName: 'Ưu đãi 10%',
        promotionDiscountType: 'percent',
        promotionDiscountValue: 10,
        promotionDiscountAmount: 50000,
        promotionOriginalAmount: 500000,
        promotionFinalAmount: 450000,
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      tx.update(empRef, {
        status: 'booked',
        appointmentId: apptId,
        doctorName: 'BS Bảo Mật',
        queueNumber: 1,
        appointmentStatus: 'Chờ xác nhận',
      });
    }),
  );
});

// =========================================================================
// 3. Block booking appointments in the past (Vietnam time UTC+7)
// =========================================================================

test('Bug 3 (blocked): patient cannot book an appointment in the past (VN UTC+7)', async () => {
  const past = vnDateParts(-1);
  const pastTime = '09:00';
  const pastScheduleId = `${DOCTOR_ID}_${past.dateKey}`;
  const pastSlotId = `${DOCTOR_ID}_${past.dateKey}_${pastTime}`;
  const now = Timestamp.now();

  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'doctor_schedules', pastScheduleId), {
      doctorId: DOCTOR_ID,
      doctorName: 'BS Bảo Mật',
      specialtyId: SPECIALTY_ID,
      specialty: 'Khoa Nội',
      dateKey: past.dateKey,
      date: past.date,
      startTime: '08:00',
      endTime: '17:00',
      breakStart: '',
      breakEnd: '',
      slotDurationMinutes: 30,
      capacityPerSlot: 5,
      validSlots: [pastTime],
      isActive: true,
      createdAt: now,
      updatedAt: now,
    });
  });

  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  const apptId = 'sec-appt-past-day';
  const slotRef = doc(patientDb, 'booked_slots', pastSlotId);
  const apptRef = doc(patientDb, 'appointments', apptId);
  const lockRef = doc(patientDb, 'patient_time_locks', `${PATIENT_UID}_self_${past.dateKey}_${pastTime}`);

  await assertFails(
    runTransaction(patientDb, async (tx) => {
      await tx.get(doc(patientDb, 'doctor_schedules', pastScheduleId));
      await tx.get(doc(patientDb, 'doctors', DOCTOR_ID));
      await tx.get(slotRef);
      await tx.get(lockRef);

      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: past.dateKey,
        time: pastTime,
        appointmentId: apptId,
        status: 'active',
        updatedAt: serverTimestamp(),
      });

      tx.set(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: apptId,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: past.dateKey,
        date: past.date,
        time: pastTime,
        appointmentId: apptId,
        createdAt: serverTimestamp(),
      });
      tx.set(apptRef, {
        appointmentId: apptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: past.date,
        dateKey: past.dateKey,
        time: pastTime,
        note: '',
        scheduleId: pastScheduleId,
        slotId: pastSlotId,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

test('Bug 3 (valid): patient can book an appointment in the future (VN UTC+7)', async () => {
  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  const apptId = 'sec-appt-future-valid';
  const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
  const apptRef = doc(patientDb, 'appointments', apptId);
  const lockRef = doc(patientDb, 'patient_time_locks', `${PATIENT_UID}_self_${FUTURE.dateKey}_${SLOT_TIME}`);

  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      await tx.get(doc(patientDb, 'doctor_schedules', SCHEDULE_ID));
      await tx.get(doc(patientDb, 'doctors', DOCTOR_ID));
      await tx.get(slotRef);
      await tx.get(lockRef);

      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: apptId,
        status: 'active',
        updatedAt: serverTimestamp(),
      });

      tx.set(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: apptId,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: apptId,
        createdAt: serverTimestamp(),
      });
      tx.set(apptRef, {
        appointmentId: apptId,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );
});

// =========================================================================
// 4. Prevent same patient from booking 2 different specialties at same time
// =========================================================================

test('Time lock (blocked): same patient cannot book 2 different specialties at the exact same date & time', async () => {
  const now = Timestamp.now();
  const doctor2Id = 'sec-doctor-2';
  const spec2Id = 'sec-spec-2';
  const schedule2Id = `${doctor2Id}_${FUTURE.dateKey}`;
  const slot2Id = `${doctor2Id}_${FUTURE.dateKey}_${SLOT_TIME}`;

  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'doctors', doctor2Id), {
        name: 'BS Tim Mạch',
        specialtyId: spec2Id,
        specialty: 'Tim Mạch',
        isActive: true,
      }),
      setDoc(doc(db, 'doctor_schedules', schedule2Id), {
        doctorId: doctor2Id,
        doctorName: 'BS Tim Mạch',
        specialtyId: spec2Id,
        specialty: 'Tim Mạch',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        startTime: '08:00',
        endTime: '17:00',
        breakStart: '',
        breakEnd: '',
        slotDurationMinutes: 30,
        capacityPerSlot: 5,
        validSlots: [SLOT_TIME],
        isActive: true,
        createdAt: now,
        updatedAt: now,
      }),
    ]);
  });

  const patientDb = env.authenticatedContext(PATIENT_UID).firestore();
  const lockId = `${PATIENT_UID}_self_${FUTURE.dateKey}_${SLOT_TIME}`;
  const lockRef = doc(patientDb, 'patient_time_locks', lockId);

  // 1st booking: Khoa Nội at 09:00 -> succeeds
  const appt1Id = 'sec-appt-lock-spec1';
  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
      await tx.get(doc(patientDb, 'doctor_schedules', SCHEDULE_ID));
      await tx.get(doc(patientDb, 'doctors', DOCTOR_ID));
      await tx.get(slotRef);
      await tx.get(lockRef);
      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: appt1Id,
        status: 'active',
        updatedAt: serverTimestamp(),
      });
      tx.set(slotRef, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: appt1Id,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: DOCTOR_ID,
        doctorName: 'BS Bảo Mật',
        specialtyId: SPECIALTY_ID,
        specialty: 'Khoa Nội',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: appt1Id,
        createdAt: serverTimestamp(),
      });
      tx.set(doc(patientDb, 'appointments', appt1Id), {
        appointmentId: appt1Id,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Khoa Nội',
        specialtyId: SPECIALTY_ID,
        doctor: 'BS Bảo Mật',
        doctorId: DOCTOR_ID,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: SCHEDULE_ID,
        slotId: SLOT_ID,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );

  // 2nd booking: Tim Mạch at the EXACT same 09:00 -> MUST FAIL!
  const appt2Id = 'sec-appt-lock-spec2';
  await assertFails(
    runTransaction(patientDb, async (tx) => {
      const slot2Ref = doc(patientDb, 'booked_slots', slot2Id);
      await tx.get(doc(patientDb, 'doctor_schedules', schedule2Id));
      await tx.get(doc(patientDb, 'doctors', doctor2Id));
      await tx.get(slot2Ref);
      await tx.get(lockRef);
      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: appt2Id,
        status: 'active',
        updatedAt: serverTimestamp(),
      });
      tx.set(slot2Ref, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: appt2Id,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: doctor2Id,
        doctorName: 'BS Tim Mạch',
        specialtyId: spec2Id,
        specialty: 'Tim Mạch',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: appt2Id,
        createdAt: serverTimestamp(),
      });
      tx.set(doc(patientDb, 'appointments', appt2Id), {
        appointmentId: appt2Id,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Tim Mạch',
        specialtyId: spec2Id,
        doctor: 'BS Tim Mạch',
        doctorId: doctor2Id,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: schedule2Id,
        slotId: slot2Id,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );

  // Cancel 1st booking (releasing lock) -> then 2nd booking at 09:00 SUCCEEDS!
  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      const appt1Ref = doc(patientDb, 'appointments', appt1Id);
      const slotRef = doc(patientDb, 'booked_slots', SLOT_ID);
      await tx.get(appt1Ref);
      await tx.get(slotRef);
      await tx.get(lockRef);
      tx.update(appt1Ref, { status: 'Đã hủy', updatedAt: serverTimestamp() });
      tx.update(lockRef, { status: 'released', updatedAt: serverTimestamp() });
      tx.update(slotRef, {
        capacity: 5,
        bookedCount: 0,
        nextQueueNumber: 2,
        status: 'open',
        lastAppointmentId: appt1Id,
        lastAction: 'cancel',
        updatedAt: serverTimestamp(),
      });
    }),
  );

  await assertSucceeds(
    runTransaction(patientDb, async (tx) => {
      const slot2Ref = doc(patientDb, 'booked_slots', slot2Id);
      await tx.get(doc(patientDb, 'doctor_schedules', schedule2Id));
      await tx.get(doc(patientDb, 'doctors', doctor2Id));
      await tx.get(slot2Ref);
      await tx.get(lockRef);
      tx.set(lockRef, {
        ownerId: PATIENT_UID,
        patientId: PATIENT_UID,
        patientProfileId: 'self',
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        appointmentId: appt2Id,
        status: 'active',
        updatedAt: serverTimestamp(),
      });
      tx.set(slot2Ref, {
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        status: 'booked',
        lastAppointmentId: appt2Id,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
        doctorId: doctor2Id,
        doctorName: 'BS Tim Mạch',
        specialtyId: spec2Id,
        specialty: 'Tim Mạch',
        dateKey: FUTURE.dateKey,
        date: FUTURE.date,
        time: SLOT_TIME,
        appointmentId: appt2Id,
        createdAt: serverTimestamp(),
      });
      tx.set(doc(patientDb, 'appointments', appt2Id), {
        appointmentId: appt2Id,
        patientId: PATIENT_UID,
        patientName: 'Patient 1',
        phone: '0900000000',
        patientProfileId: 'self',
        patientRelationship: 'Bản thân',
        specialty: 'Tim Mạch',
        specialtyId: spec2Id,
        doctor: 'BS Tim Mạch',
        doctorId: doctor2Id,
        date: FUTURE.date,
        dateKey: FUTURE.dateKey,
        time: SLOT_TIME,
        note: '',
        scheduleId: schedule2Id,
        slotId: slot2Id,
        queueNumber: 1,
        slotCapacity: 5,
        status: 'Chờ xác nhận',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }),
  );
});
