import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import test, { after, before, beforeEach } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';

import {
  Timestamp,
  doc,
  getDoc,
  runTransaction,
  serverTimestamp,
  setDoc,
  updateDoc,
  deleteDoc,
} from 'firebase/firestore';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const projectRoot = path.resolve(__dirname, '..');
const rulesPath = path.join(projectRoot, 'firestore.rules');

// Explicit emulator host/port: this test suite must never connect to production.
const PROJECT_ID = 'app-dat-lich-phong-kham';
const EMULATOR_HOST = '127.0.0.1';
const EMULATOR_PORT = 8080;

const ADMIN_UID = 'rules-test-admin';
const PATIENT_UID = 'rules-test-patient-1';
const OTHER_PATIENT_UID = 'rules-test-patient-2';

const DOCTOR_ID = 'rules-test-doctor';
const SPECIALTY_ID = 'rules-test-specialty';
const DATE_KEY = '2026-12-08';
const DATE_LABEL = '08/12/2026';
const SCHEDULE_ID = `${DOCTOR_ID}_${DATE_KEY}`;
const OWN_APPOINTMENT_ID = 'rules-test-existing-patient-1';
const OTHER_APPOINTMENT_ID = 'rules-test-existing-patient-2';
const OWN_TIME = '09:00';
const OTHER_TIME = '09:30';

let testEnv;

function appointmentData({
  appointmentId,
  patientId,
  time,
  createdAt = Timestamp.now(),
  updatedAt = Timestamp.now(),
}) {
  const slotId = `${DOCTOR_ID}_${DATE_KEY}_${time}`;
  return {
    appointmentId,
    patientId,
    patientName: patientId === PATIENT_UID ? 'Test Patient One' : 'Test Patient Two',
    phone: '0900000000',
    specialty: 'Cardiology',
    specialtyId: SPECIALTY_ID,
    doctor: 'Dr. Rules Test',
    doctorId: DOCTOR_ID,
    date: DATE_LABEL,
    dateKey: DATE_KEY,
    time,
    note: '',
    scheduleId: SCHEDULE_ID,
    slotId,
    status: 'Chờ xác nhận',
    createdAt,
    updatedAt,
  };
}

function slotData({ appointmentId, time, createdAt = Timestamp.now() }) {
  return {
    doctorId: DOCTOR_ID,
    doctorName: 'Dr. Rules Test',
    specialtyId: SPECIALTY_ID,
    specialty: 'Cardiology',
    dateKey: DATE_KEY,
    date: DATE_LABEL,
    time,
    appointmentId,
    status: 'booked',
    createdAt,
  };
}

function notificationData({
  appointmentId,
  userId,
  appointmentStatus = 'Chờ xác nhận',
  type = 'booking_created',
  createdAt = serverTimestamp(),
}) {
  return {
    userId,
    appointmentId,
    type,
    appointmentStatus,
    title: 'Test notification',
    message: 'Rules unit test notification',
    isRead: false,
    createdAt,
  };
}

async function seedFixture() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const now = Timestamp.now();

    await Promise.all([
      setDoc(doc(db, 'users', ADMIN_UID), {
        role: 'admin',
        displayName: 'Rules Test Admin',
      }),
      setDoc(doc(db, 'users', PATIENT_UID), {
        role: 'patient',
        displayName: 'Test Patient One',
      }),
      setDoc(doc(db, 'users', OTHER_PATIENT_UID), {
        role: 'patient',
        displayName: 'Test Patient Two',
      }),
      setDoc(doc(db, 'doctors', DOCTOR_ID), {
        name: 'Dr. Rules Test',
        specialtyId: SPECIALTY_ID,
        specialty: 'Cardiology',
        isActive: true,
      }),
      setDoc(doc(db, 'doctor_private', DOCTOR_ID), {
        phone: '0900000000',
        email: 'doctor@example.com',
      }),
      setDoc(doc(db, 'specialties', SPECIALTY_ID), {
        name: 'Cardiology',
        isActive: true,
      }),
      setDoc(doc(db, 'doctor_schedules', SCHEDULE_ID), {
        doctorId: DOCTOR_ID,
        doctorName: 'Dr. Rules Test',
        specialtyId: SPECIALTY_ID,
        specialty: 'Cardiology',
        dateKey: DATE_KEY,
        date: DATE_LABEL,
        startTime: '08:00',
        endTime: '10:00',
        breakStart: '',
        breakEnd: '',
        slotDurationMinutes: 30,
        validSlots: ['08:00', '08:30', '09:00', '09:30'],
        isActive: true,
        createdAt: now,
        updatedAt: now,
      }),
    ]);

    // Seed one appointment for each patient so read, update, cancel, and admin
    // status-change tests can work from realistic existing records.
    await Promise.all([
      setDoc(
        doc(db, 'appointments', OWN_APPOINTMENT_ID),
        appointmentData({
          appointmentId: OWN_APPOINTMENT_ID,
          patientId: PATIENT_UID,
          time: OWN_TIME,
          createdAt: now,
          updatedAt: now,
        }),
      ),
      setDoc(
        doc(db, 'booked_slots', `${DOCTOR_ID}_${DATE_KEY}_${OWN_TIME}`),
        slotData({ appointmentId: OWN_APPOINTMENT_ID, time: OWN_TIME, createdAt: now }),
      ),
      setDoc(
        doc(db, 'appointments', OTHER_APPOINTMENT_ID),
        appointmentData({
          appointmentId: OTHER_APPOINTMENT_ID,
          patientId: OTHER_PATIENT_UID,
          time: OTHER_TIME,
          createdAt: now,
          updatedAt: now,
        }),
      ),
      setDoc(
        doc(db, 'booked_slots', `${DOCTOR_ID}_${DATE_KEY}_${OTHER_TIME}`),
        slotData({ appointmentId: OTHER_APPOINTMENT_ID, time: OTHER_TIME, createdAt: now }),
      ),
    ]);
  });
}

async function attemptBooking({ db, patientId, time, appointmentId, notificationId }) {
  const slotId = `${DOCTOR_ID}_${DATE_KEY}_${time}`;
  const scheduleRef = doc(db, 'doctor_schedules', SCHEDULE_ID);
  const slotRef = doc(db, 'booked_slots', slotId);
  const appointmentRef = doc(db, 'appointments', appointmentId);
  const notificationRef = doc(db, 'notifications', notificationId);

  return runTransaction(db, async (transaction) => {
    // Match the app's read-before-write transaction pattern. Deliberately do
    // not short-circuit on an existing slot: Rules must reject a forged overwrite.
    await transaction.get(scheduleRef);
    await transaction.get(slotRef);

    transaction.set(
      slotRef,
      slotData({ appointmentId, time, createdAt: serverTimestamp() }),
    );
    transaction.set(
      appointmentRef,
      appointmentData({
        appointmentId,
        patientId,
        time,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      }),
    );
    transaction.set(
      notificationRef,
      notificationData({ appointmentId, userId: patientId }),
    );
  });
}

before(async () => {
  const rules = await readFile(rulesPath, 'utf8');
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      host: EMULATOR_HOST,
      port: EMULATOR_PORT,
      rules,
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await seedFixture();
});

after(async () => {
  if (testEnv) await testEnv.cleanup();
});

test('patient can create an appointment, booked slot, and booking notification together', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertSucceeds(
    attemptBooking({
      db,
      patientId: PATIENT_UID,
      time: '08:00',
      appointmentId: 'rules-test-valid-booking',
      notificationId: 'rules-test-valid-booking-notification',
    }),
  );
});

test('patient cannot book a time that is not in validSlots', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    attemptBooking({
      db,
      patientId: PATIENT_UID,
      time: '08:17',
      appointmentId: 'rules-test-invalid-time-booking',
      notificationId: 'rules-test-invalid-time-notification',
    }),
  );
});

test('a second patient cannot overwrite an already booked slot', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    attemptBooking({
      db,
      patientId: PATIENT_UID,
      time: OTHER_TIME,
      appointmentId: 'rules-test-double-booking',
      notificationId: 'rules-test-double-booking-notification',
    }),
  );
});

test('patient cannot read another patient appointment', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    getDoc(doc(db, 'appointments', OTHER_APPOINTMENT_ID)),
  );
});

test('patient cannot change their own appointment to a non-cancel status', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    updateDoc(doc(db, 'appointments', OWN_APPOINTMENT_ID), {
      status: 'Đã xác nhận',
      updatedAt: serverTimestamp(),
    }),
  );
});

test('patient can cancel their own appointment and release its slot atomically', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();
  const appointmentRef = doc(db, 'appointments', OWN_APPOINTMENT_ID);
  const slotRef = doc(db, 'booked_slots', `${DOCTOR_ID}_${DATE_KEY}_${OWN_TIME}`);

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      const appointmentSnapshot = await transaction.get(appointmentRef);
      const slotSnapshot = await transaction.get(slotRef);
      assert.equal(appointmentSnapshot.exists(), true);

      transaction.update(appointmentRef, {
        status: 'Đã hủy',
        updatedAt: serverTimestamp(),
      });

      if (slotSnapshot.exists()) {
        transaction.delete(slotRef);
      }
    }),
  );

  await assertSucceeds(getDoc(appointmentRef));
  const releasedSlot = await assertSucceeds(getDoc(slotRef));
  assert.equal(releasedSlot.exists(), false);
});

test('admin can change appointment status and create the matching notification atomically', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();
  const appointmentRef = doc(db, 'appointments', OWN_APPOINTMENT_ID);
  const notificationRef = doc(db, 'notifications', 'rules-test-admin-status-notification');

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      await transaction.get(appointmentRef);
      transaction.update(appointmentRef, {
        status: 'Đã xác nhận',
        updatedAt: serverTimestamp(),
      });
      transaction.set(
        notificationRef,
        notificationData({
          appointmentId: OWN_APPOINTMENT_ID,
          userId: PATIENT_UID,
          appointmentStatus: 'Đã xác nhận',
          type: 'appointment_status',
        }),
      );
    }),
  );
});

test('patient cannot promote their own account to admin', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    updateDoc(doc(db, 'users', PATIENT_UID), {
      role: 'admin',
    }),
  );
});

test('unauthenticated visitor cannot read doctor schedules', async () => {
  const db = testEnv.unauthenticatedContext().firestore();

  await assertFails(
    getDoc(doc(db, 'doctor_schedules', SCHEDULE_ID)),
  );
});

test('admin can create a valid doctor schedule', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();
  const dateKey = '2026-12-09';
  const scheduleId = `${DOCTOR_ID}_${dateKey}`;

  await assertSucceeds(
    setDoc(doc(db, 'doctor_schedules', scheduleId), {
      doctorId: DOCTOR_ID,
      doctorName: 'Dr. Rules Test',
      specialtyId: SPECIALTY_ID,
      specialty: 'Cardiology',
      dateKey,
      date: '09/12/2026',
      startTime: '08:00',
      endTime: '10:00',
      breakStart: '',
      breakEnd: '',
      slotDurationMinutes: 30,
      validSlots: ['08:00', '08:30', '09:00', '09:30'],
      isActive: true,
      createdAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    }),
  );
});

test('patient cannot create a doctor schedule', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    setDoc(doc(db, 'doctor_schedules', 'forged-schedule'), {
      doctorId: DOCTOR_ID,
      doctorName: 'Dr. Rules Test',
      specialtyId: SPECIALTY_ID,
      specialty: 'Cardiology',
      dateKey: '2026-12-09',
      date: '09/12/2026',
      startTime: '08:00',
      endTime: '10:00',
      breakStart: '',
      breakEnd: '',
      slotDurationMinutes: 30,
      validSlots: ['08:00'],
      isActive: true,
      createdAt: Timestamp.now(),
      updatedAt: Timestamp.now(),
    }),
  );
});

test('patient cannot book when doctor schedule is inactive', async () => {
  const adminDb = testEnv.authenticatedContext(ADMIN_UID).firestore();

  await assertSucceeds(
    updateDoc(doc(adminDb, 'doctor_schedules', SCHEDULE_ID), {
      isActive: false,
      updatedAt: serverTimestamp(),
    }),
  );

  const patientDb = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    attemptBooking({
      db: patientDb,
      patientId: PATIENT_UID,
      time: '08:00',
      appointmentId: 'inactive-schedule-booking',
      notificationId: 'inactive-schedule-notification',
    }),
  );
});

test('patient cannot book with an inactive doctor', async () => {
  const adminDb = testEnv.authenticatedContext(ADMIN_UID).firestore();

  await assertSucceeds(
    updateDoc(doc(adminDb, 'doctors', DOCTOR_ID), {
      isActive: false,
    }),
  );

  const patientDb = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    attemptBooking({
      db: patientDb,
      patientId: PATIENT_UID,
      time: '08:00',
      appointmentId: 'inactive-doctor-booking',
      notificationId: 'inactive-doctor-notification',
    }),
  );
});

test('patient cannot forge the doctor name when booking', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  const appointmentId = 'forged-doctor-booking';
  const notificationId = 'forged-doctor-notification';
  const time = '08:00';
  const slotId = `${DOCTOR_ID}_${DATE_KEY}_${time}`;

  const appointmentRef = doc(db, 'appointments', appointmentId);
  const slotRef = doc(db, 'booked_slots', slotId);
  const scheduleRef = doc(db, 'doctor_schedules', SCHEDULE_ID);

  const forgedAppointment = {
    ...appointmentData({
      appointmentId,
      patientId: PATIENT_UID,
      time,
    }),
    doctor: 'Fake Doctor',
  };

  const forgedSlot = {
    ...slotData({
      appointmentId,
      time,
    }),
    doctorName: 'Fake Doctor',
  };

  await assertFails(
    runTransaction(db, async (transaction) => {
      await transaction.get(scheduleRef);
      await transaction.get(slotRef);

      transaction.set(slotRef, forgedSlot);
      transaction.set(appointmentRef, forgedAppointment);
      transaction.set(
        doc(db, 'notifications', notificationId),
        notificationData({
          appointmentId,
          userId: PATIENT_UID,
        }),
      );
    }),
  );
});

test('patient can read their own notification but not another patient notification', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(
      doc(db, 'notifications', 'own-test-notification'),
      notificationData({
        appointmentId: OWN_APPOINTMENT_ID,
        userId: PATIENT_UID,
        createdAt: Timestamp.now(),
      }),
    );

    await setDoc(
      doc(db, 'notifications', 'other-test-notification'),
      notificationData({
        appointmentId: OTHER_APPOINTMENT_ID,
        userId: OTHER_PATIENT_UID,
        createdAt: Timestamp.now(),
      }),
    );
  });

  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertSucceeds(
    getDoc(doc(db, 'notifications', 'own-test-notification')),
  );

  await assertFails(
    getDoc(doc(db, 'notifications', 'other-test-notification')),
  );
});

test('patient can mark their notification as read but cannot edit its content', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(
      doc(db, 'notifications', 'notification-update-test'),
      notificationData({
        appointmentId: OWN_APPOINTMENT_ID,
        userId: PATIENT_UID,
        createdAt: Timestamp.now(),
      }),
    );
  });

  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();
  const notificationRef = doc(db, 'notifications', 'notification-update-test');

  await assertSucceeds(
    updateDoc(notificationRef, {
      isRead: true,
      readAt: serverTimestamp(),
    }),
  );

  await assertFails(
    updateDoc(notificationRef, {
      title: 'Forged notification',
    }),
  );
});

test('admin can update an existing doctor schedule', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();

  await assertSucceeds(
    updateDoc(doc(db, 'doctor_schedules', SCHEDULE_ID), {
      validSlots: ['08:00', '08:30', '09:00'],
      updatedAt: serverTimestamp(),
    }),
  );
});

test('patient cannot modify validSlots of a doctor schedule', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    updateDoc(doc(db, 'doctor_schedules', SCHEDULE_ID), {
      validSlots: ['09:17'],
      updatedAt: serverTimestamp(),
    }),
  );
});

test('admin cannot delete a booked slot while appointment remains active', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();
  const slotRef = doc(
    db,
    'booked_slots',
    `${DOCTOR_ID}_${DATE_KEY}_${OWN_TIME}`,
  );

  await assertFails(deleteDoc(slotRef));
});

test('admin can reject appointment and release its slot atomically', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();

  const appointmentRef = doc(
    db,
    'appointments',
    OWN_APPOINTMENT_ID,
  );

  const slotRef = doc(
    db,
    'booked_slots',
    `${DOCTOR_ID}_${DATE_KEY}_${OWN_TIME}`,
  );

  const notificationRef = doc(
    db,
    'notifications',
    'admin-rejection-test-notification',
  );

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      const appointmentSnapshot = await transaction.get(appointmentRef);
      const slotSnapshot = await transaction.get(slotRef);

      assert.equal(appointmentSnapshot.exists(), true);
      assert.equal(slotSnapshot.exists(), true);

      transaction.update(appointmentRef, {
        status: 'Từ chối',
        updatedAt: serverTimestamp(),
      });

      transaction.delete(slotRef);

      transaction.set(
        notificationRef,
        notificationData({
          appointmentId: OWN_APPOINTMENT_ID,
          userId: PATIENT_UID,
          appointmentStatus: 'Từ chối',
          type: 'appointment_status',
        }),
      );
    }),
  );
});
test('unauthenticated visitor cannot read doctor profiles', async () => {
  const db = testEnv.unauthenticatedContext().firestore();

  await assertFails(
    getDoc(doc(db, 'doctors', DOCTOR_ID)),
  );
});
test('patient can read public doctor profiles', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertSucceeds(
    getDoc(doc(db, 'doctors', DOCTOR_ID)),
  );
});

test('patient cannot read private doctor contact details', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    getDoc(doc(db, 'doctor_private', DOCTOR_ID)),
  );
});

test('patient cannot modify private doctor contact details', async () => {
  const db = testEnv.authenticatedContext(PATIENT_UID).firestore();

  await assertFails(
    updateDoc(doc(db, 'doctor_private', DOCTOR_ID), {
      phone: '0912345678',
    }),
  );
});

test('admin can read and update private doctor contact details', async () => {
  const db = testEnv.authenticatedContext(ADMIN_UID).firestore();

  await assertSucceeds(
    getDoc(doc(db, 'doctor_private', DOCTOR_ID)),
  );

  await assertSucceeds(
    updateDoc(doc(db, 'doctor_private', DOCTOR_ID), {
      phone: '0912345678',
    }),
  );
});

test('unauthenticated visitor cannot read private doctor details', async () => {
  const db = testEnv.unauthenticatedContext().firestore();

  await assertFails(
    getDoc(doc(db, 'doctor_private', DOCTOR_ID)),
  );
});