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
const PROJECT_ID = 'app-dat-lich-phong-kham';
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
