import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import test, { after, before } from 'node:test';

import {
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  Timestamp,
  doc,
  runTransaction,
  serverTimestamp,
  setDoc,
} from 'firebase/firestore';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const patientId = 'promo-rules-patient';
const tomorrowVn = new Date(Date.now() + 7 * 60 * 60 * 1000 + 86400000);
const dateKey = `${tomorrowVn.getUTCFullYear()}-${String(tomorrowVn.getUTCMonth() + 1).padStart(2, '0')}-${String(tomorrowVn.getUTCDate()).padStart(2, '0')}`;
const date = `${String(tomorrowVn.getUTCDate()).padStart(2, '0')}/${String(tomorrowVn.getUTCMonth() + 1).padStart(2, '0')}/${tomorrowVn.getUTCFullYear()}`;
const time = '14:00';
const specialtyId = 'promo-rules-specialty';
const doctorIds = ['promo-rules-doctor-a', 'promo-rules-doctor-b'];
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: process.env.GCLOUD_PROJECT || 'demo-app-dat-lich-phong-kham',
    firestore: {
      host: '127.0.0.1',
      port: 8080,
      rules: await readFile(path.join(root, 'firestore.rules'), 'utf8'),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

test('patient books into a new slot and redeems MEDORA10 atomically', async () => {
  const now = Timestamp.now();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const writes = [
      setDoc(doc(db, 'users', patientId), { role: 'patient' }),
      setDoc(doc(db, 'exam_packages', 'promo-rules-package'), {
        name: 'Gói khám sức khỏe định kỳ cơ bản',
        category: 'Khám tổng quát',
        description: '',
        price: 2000000,
        durationMinutes: 30,
        includes: [],
        isActive: true,
        createdAt: now,
        updatedAt: now,
      }),
      setDoc(doc(db, 'promotions', 'MEDORA10'), {
        code: 'MEDORA10',
        name: 'Giảm giá 10%',
        description: '',
        discountType: 'percent',
        discountValue: 10,
        maxDiscount: 100000,
        minOrderValue: 0,
        startsAt: Timestamp.fromMillis(now.toMillis() - 86400000),
        endsAt: Timestamp.fromMillis(now.toMillis() + 86400000),
        usageLimit: 10,
        usedCount: 0,
        perUserLimit: 1,
        isActive: true,
        lastAppointmentId: '',
        createdAt: now,
        updatedAt: now,
      }),
    ];

    for (const doctorId of doctorIds) {
      writes.push(
        setDoc(doc(db, 'doctors', doctorId), {
          name: `Bác sĩ ${doctorId}`,
          specialtyId,
          specialty: 'Khoa Nội',
          isActive: true,
        }),
        setDoc(doc(db, 'doctor_schedules', `${doctorId}_${dateKey}`), {
          doctorId,
          doctorName: `Bác sĩ ${doctorId}`,
          specialtyId,
          specialty: 'Khoa Nội',
          dateKey,
          date,
          startTime: '08:00',
          endTime: '17:00',
          breakStart: '',
          breakEnd: '',
          slotDurationMinutes: 30,
          validSlots: [time],
          capacityPerSlot: 5,
          isActive: true,
          createdAt: now,
          updatedAt: now,
        }),
      );
    }
    await Promise.all(writes);
  });

  const db = env.authenticatedContext(patientId).firestore();
  const appointmentId = 'promo-rules-appointment';
  const appointmentRef = doc(db, 'appointments', appointmentId);
  const notificationRef = doc(db, 'notifications', 'promo-rules-notification');
  const packageRef = doc(db, 'exam_packages', 'promo-rules-package');
  const promotionRef = doc(db, 'promotions', 'MEDORA10');
  const redemptionRef = doc(db, 'promotions', 'MEDORA10', 'redemptions', patientId);
  const scheduleRefs = doctorIds.map((id) => doc(db, 'doctor_schedules', `${id}_${dateKey}`));
  const doctorRefs = doctorIds.map((id) => doc(db, 'doctors', id));
  const slotRefs = doctorIds.map((id) => doc(db, 'booked_slots', `${id}_${dateKey}_${time}`));
  const timeLockRef = doc(db, 'patient_time_locks', `${patientId}_self_${dateKey}_${time}`);
  const chosenIndex = 0;
  const doctorId = doctorIds[chosenIndex];
  const doctorName = `Bác sĩ ${doctorId}`;
  const scheduleId = `${doctorId}_${dateKey}`;
  const slotId = `${doctorId}_${dateKey}_${time}`;

  await assertSucceeds(runTransaction(db, async (transaction) => {
    await transaction.get(packageRef);
    await transaction.get(promotionRef);
    await transaction.get(redemptionRef);
    await transaction.get(timeLockRef);
    for (const ref of scheduleRefs) await transaction.get(ref);
    for (const ref of doctorRefs) await transaction.get(ref);
    for (const ref of slotRefs) await transaction.get(ref);

    transaction.update(promotionRef, {
      usedCount: 1,
      lastAppointmentId: appointmentId,
      updatedAt: serverTimestamp(),
    });
    transaction.set(redemptionRef, {
      patientId,
      usedCount: 1,
      lastAppointmentId: appointmentId,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }, { merge: true });
    transaction.set(timeLockRef, {
      ownerId: patientId,
      patientId,
      patientProfileId: 'self',
      dateKey,
      time,
      appointmentId,
      status: 'active',
      updatedAt: serverTimestamp(),
    });
    transaction.set(slotRefs[chosenIndex], {
      capacity: 5,
      bookedCount: 1,
      nextQueueNumber: 2,
      status: 'booked',
      lastAppointmentId: appointmentId,
      lastAction: 'book',
      updatedAt: serverTimestamp(),
      doctorId,
      doctorName,
      specialtyId,
      specialty: 'Khoa Nội',
      dateKey,
      date,
      time,
      appointmentId,
      createdAt: serverTimestamp(),
    });
    transaction.set(appointmentRef, {
      appointmentId,
      patientId,
      patientName: 'Người thử nghiệm',
      phone: '0900000000',
      patientProfileId: 'self',
      patientRelationship: 'Bản thân',
      examPackageId: 'promo-rules-package',
      examPackageName: 'Gói khám sức khỏe định kỳ cơ bản',
      examPackagePrice: 2000000,
      examPackageDurationMinutes: 30,
      examPackageIncludes: [],
      promotionId: 'MEDORA10',
      promotionCode: 'MEDORA10',
      promotionName: 'Giảm giá 10%',
      promotionDiscountType: 'percent',
      promotionDiscountValue: 10,
      promotionDiscountAmount: 100000,
      promotionOriginalAmount: 2000000,
      promotionFinalAmount: 1900000,
      specialty: 'Khoa Nội',
      specialtyId,
      doctor: doctorName,
      doctorId,
      date,
      dateKey,
      time,
      note: '',
      scheduleId,
      slotId,
      queueNumber: 1,
      slotCapacity: 5,
      status: 'Chờ xác nhận',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  }));

  await assertSucceeds(setDoc(notificationRef, {
    userId: patientId,
    appointmentId,
    type: 'booking_created',
    appointmentStatus: 'Chờ xác nhận',
    title: 'Đã tiếp nhận yêu cầu đặt lịch',
    message: 'Test booking with promotion',
    isRead: false,
    createdAt: serverTimestamp(),
  }));
});
