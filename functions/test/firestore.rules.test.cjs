
const { test, before, beforeEach, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');

const {
  collection,
  doc,
  getDoc,
  getDocs,
  query,
  where,
  setDoc,
  writeBatch,
  serverTimestamp,
  runTransaction,
} = require('firebase/firestore');

const PROJECT_ID = 'app-dat-lich-phong-kham';
const HOST = '127.0.0.1';
const PORT = 8080;

let testEnv;

const rules = fs.readFileSync(
  path.resolve(__dirname, '../../firestore.rules'),
  'utf8'
);

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      host: HOST,
      port: PORT,
      rules,
    },
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

beforeEach(async () => {
  await testEnv.clearFirestore();

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await Promise.all([
      setDoc(doc(db, 'users', 'owner-1'), { role: 'patient' }),
      setDoc(doc(db, 'users', 'owner-2'), { role: 'patient' }),
      setDoc(doc(db, 'users', 'intruder-1'), { role: 'patient' }),
      setDoc(doc(db, 'users', 'admin-1'), { role: 'admin' }),
    ]);
  });
});

function bookingData(ownerId, companyName = 'MEDORA TEST COMPANY') {
  return {
    companyName,
    taxCode: '0123456789',
    address: 'TP Ho Chi Minh',
    contactName: 'Nguyen Van A',
    contactPhone: '0901234567',
    contactEmail: '',
    note: '',
    ownerId,
    employeeCount: 1,
    createdAt: serverTimestamp(),
  };
}

function employeeData() {
  return {
    fullName: 'Nguyen Van B',
    phone: '0901234567',
    employeeCode: 'NV001',
    specialtyId: 'specialty-1',
    specialty: 'Noi tong quat',
    packageId: '',
    packageName: '',
    dateKey: '2027-01-10',
    date: '10/01/2027',
    time: '08:00',
    status: 'pending',
  };
}

async function seedBooking(bookingId, ownerId) {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(
      doc(db, 'enterprise_bookings', bookingId),
      {
        ...bookingData(ownerId),
        createdAt: new Date(),
      }
    );

    await setDoc(
      doc(
        db,
        'enterprise_bookings',
        bookingId,
        'employees',
        'employee-1'
      ),
      employeeData()
    );
  });
}

// Test 1: Owner can create parent + employee atomically.
test('Owner can create enterprise booking with employee batch', async () => {
  const db = testEnv.authenticatedContext('owner-1').firestore();

  const batch = writeBatch(db);

  const bookingRef = doc(
    db,
    'enterprise_bookings',
    'booking-create'
  );

  const employeeRef = doc(
    db,
    'enterprise_bookings',
    'booking-create',
    'employees',
    'employee-1'
  );

  batch.set(bookingRef, bookingData('owner-1'));
  batch.set(employeeRef, employeeData());

  await assertSucceeds(batch.commit());

  const result = await assertSucceeds(getDoc(bookingRef));

  assert.equal(result.exists(), true);
  assert.equal(result.data().ownerId, 'owner-1');
});

// Test 2: Owner can read only their own booking and employees.
test('Owner can list own bookings and read employees', async () => {
  await seedBooking('booking-owner-1', 'owner-1');
  await seedBooking('booking-owner-2', 'owner-2');

  const db = testEnv.authenticatedContext('owner-1').firestore();

  const ownQuery = query(
    collection(db, 'enterprise_bookings'),
    where('ownerId', '==', 'owner-1')
  );

  const bookings = await assertSucceeds(getDocs(ownQuery));

  assert.equal(bookings.size, 1);
  assert.equal(bookings.docs[0].id, 'booking-owner-1');

  const employees = await assertSucceeds(
    getDocs(
      collection(
        db,
        'enterprise_bookings',
        'booking-owner-1',
        'employees'
      )
    )
  );

  assert.equal(employees.size, 1);
});

// Test 3: Another account cannot read someone else's data.
test('Other account cannot read another owner booking or employees', async () => {
  await seedBooking('booking-private', 'owner-1');

  const db = testEnv.authenticatedContext('intruder-1').firestore();

  await assertFails(
    getDoc(doc(db, 'enterprise_bookings', 'booking-private'))
  );

  await assertFails(
    getDocs(
      collection(
        db,
        'enterprise_bookings',
        'booking-private',
        'employees'
      )
    )
  );
});

// Test 4: Admin can list all enterprise bookings.
test('Admin can list all enterprise bookings', async () => {
  await seedBooking('booking-admin-1', 'owner-1');
  await seedBooking('booking-admin-2', 'owner-2');

  const db = testEnv.authenticatedContext('admin-1').firestore();

  const bookings = await assertSucceeds(
    getDocs(collection(db, 'enterprise_bookings'))
  );

  assert.equal(bookings.size, 2);
});

async function seedEnterpriseFlow(bookingId, ownerId) {
  await seedBooking(bookingId, ownerId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(doc(db, 'doctors', 'doctor-1'), {
      name: 'Doctor A',
      isActive: true,
      specialtyId: 'specialty-1',
      specialty: 'Noi tong quat',
    });

    await setDoc(doc(db, 'doctor_schedules', 'doctor-1_2027-01-10'), {
      doctorId: 'doctor-1',
      doctorName: 'Doctor A',
      specialtyId: 'specialty-1',
      specialty: 'Noi tong quat',
      dateKey: '2027-01-10',
      date: '10/01/2027',
      validSlots: ['08:00'],
      capacityPerSlot: 5,
      isActive: true,
    });
  });
}

function enterpriseAppointmentData(bookingId, ownerId) {
  const patientId = `enterprise_${bookingId}_employee-1`;
  const appointmentId = patientId;

  return {
    appointmentId,
    patientId,
    patientName: 'Nguyen Van B',
    phone: '0901234567',
    patientProfileId: patientId,
    patientRelationship: 'Nhân viên doanh nghiệp',

    bookingType: 'enterprise',
    enterpriseBookingId: bookingId,
    enterpriseEmployeeId: 'employee-1',
    enterpriseCompanyName: 'MEDORA TEST COMPANY',
    bookedBy: ownerId,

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

    specialty: 'Noi tong quat',
    specialtyId: 'specialty-1',
    doctor: 'Doctor A',
    doctorId: 'doctor-1',

    date: '10/01/2027',
    dateKey: '2027-01-10',
    time: '08:00',
    note: '',

    scheduleId: 'doctor-1_2027-01-10',
    slotId: 'doctor-1_2027-01-10_08:00',
    queueNumber: 1,
    slotCapacity: 5,

    status: 'Chờ xác nhận',
    createdAt: new Date(),
    updatedAt: new Date(),
  };
}

async function seedBookedEnterpriseAppointment(bookingId, ownerId) {
  await seedEnterpriseFlow(bookingId, ownerId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    const appointment = enterpriseAppointmentData(bookingId, ownerId);
    const appointmentId = appointment.appointmentId;

    await setDoc(
      doc(db, 'appointments', appointmentId),
      appointment
    );

    await setDoc(
      doc(
        db,
        'enterprise_bookings',
        bookingId,
        'employees',
        'employee-1'
      ),
      {
        ...employeeData(),
        status: 'booked',
        appointmentId,
        doctorName: 'Doctor A',
        queueNumber: 1,
        appointmentStatus: 'Chờ xác nhận',
      }
    );
  });
}

// Test 5: Create appointment, booked slot and employee update atomically.

test('Owner can book enterprise employee in transaction', async () => {
  const bookingId = 'booking-flow';
  const ownerId = 'owner-1';

  await seedEnterpriseFlow(bookingId, ownerId);

  const db = testEnv.authenticatedContext(ownerId).firestore();
  const appointment = enterpriseAppointmentData(bookingId, ownerId);

  const appointmentRef = doc(
    db,
    'appointments',
    appointment.appointmentId
  );

  const bookingRef = doc(
    db,
    'enterprise_bookings',
    bookingId
  );

  const employeeRef = doc(
    db,
    'enterprise_bookings',
    bookingId,
    'employees',
    'employee-1'
  );

  const scheduleRef = doc(
    db,
    'doctor_schedules',
    'doctor-1_2027-01-10'
  );

  const doctorRef = doc(db, 'doctors', 'doctor-1');

  const slotRef = doc(
    db,
    'booked_slots',
    appointment.slotId
  );

  await assertSucceeds(
    runTransaction(db, async (transaction) => {
      const booking = await transaction.get(bookingRef);
      const employee = await transaction.get(employeeRef);
      const schedule = await transaction.get(scheduleRef);
      const doctor = await transaction.get(doctorRef);
      const slot = await transaction.get(slotRef);

      assert.equal(booking.data().ownerId, ownerId);
      assert.equal(employee.data().status, 'pending');
      assert.equal(schedule.data().isActive, true);
      assert.equal(doctor.data().isActive, true);
      assert.equal(slot.exists(), false);

      transaction.set(appointmentRef, appointment);

      transaction.set(slotRef, {
        doctorId: 'doctor-1',
        doctorName: 'Doctor A',
        specialtyId: 'specialty-1',
        specialty: 'Noi tong quat',
        dateKey: '2027-01-10',
        date: '10/01/2027',
        time: '08:00',
        appointmentId: appointment.appointmentId,
        status: 'booked',
        createdAt: serverTimestamp(),
        capacity: 5,
        bookedCount: 1,
        nextQueueNumber: 2,
        lastAppointmentId: appointment.appointmentId,
        lastAction: 'book',
        updatedAt: serverTimestamp(),
      });

      transaction.update(employeeRef, {
        status: 'booked',
        appointmentId: appointment.appointmentId,
        doctorName: 'Doctor A',
        queueNumber: 1,
        appointmentStatus: 'Chờ xác nhận',
      });
    })
  );
});

// Test 6: Admin updates appointment, employee and notification together.
test('Admin can update enterprise appointment and employee status', async () => {
  const bookingId = 'booking-admin-status';
  const ownerId = 'owner-1';

  await seedBookedEnterpriseAppointment(bookingId, ownerId);

  const db = testEnv.authenticatedContext('admin-1').firestore();
  const appointmentId =
    `enterprise_${bookingId}_employee-1`;

  const batch = writeBatch(db);

  batch.update(doc(db, 'appointments', appointmentId), {
    status: 'Đã xác nhận',
    updatedAt: serverTimestamp(),
  });

  batch.update(
    doc(
      db,
      'enterprise_bookings',
      bookingId,
      'employees',
      'employee-1'
    ),
    {
      appointmentStatus: 'Đã xác nhận',
    }
  );

  batch.set(doc(collection(db, 'notifications')), {
    userId: ownerId,
    appointmentId,
    type: 'appointment_status',
    appointmentStatus: 'Đã xác nhận',
    title: 'Lịch khám đã được xác nhận',
    message: 'Thông báo kiểm thử',
    isRead: false,
    createdAt: serverTimestamp(),
  });

  await assertSucceeds(batch.commit());
});

// Test 7: Assigned doctor updates enterprise appointment and employee status.
test('Assigned doctor can update enterprise appointment and employee status', async () => {
  const bookingId = 'booking-doctor-status';
  const ownerId = 'owner-1';

  await seedBookedEnterpriseAppointment(bookingId, ownerId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(
      doc(context.firestore(), 'users', 'doctor-user'),
      {
        role: 'doctor',
        doctorId: 'doctor-1',
      }
    );
  });

  const db = testEnv.authenticatedContext('doctor-user').firestore();
  const appointmentId =
    `enterprise_${bookingId}_employee-1`;

  const batch = writeBatch(db);

  batch.update(doc(db, 'appointments', appointmentId), {
    status: 'Đã xác nhận',
    updatedAt: serverTimestamp(),
  });

  batch.update(
    doc(
      db,
      'enterprise_bookings',
      bookingId,
      'employees',
      'employee-1'
    ),
    {
      appointmentStatus: 'Đã xác nhận',
    }
  );

  batch.set(doc(collection(db, 'notifications')), {
    userId: ownerId,
    appointmentId,
    type: 'appointment_status',
    appointmentStatus: 'Đã xác nhận',
    title: 'Lịch khám đã được xác nhận',
    message: 'Thông báo kiểm thử',
    isRead: false,
    createdAt: serverTimestamp(),
  });

  await assertSucceeds(batch.commit());
});


async function seedPersonalBookingData() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(doc(db, 'doctors', 'doctor-1'), {
      name: 'Doctor A',
      isActive: true,
      specialtyId: 'specialty-1',
      specialty: 'Noi tong quat',
    });

    await setDoc(
      doc(db, 'doctor_schedules', 'doctor-1_2027-01-10'),
      {
        doctorId: 'doctor-1',
        doctorName: 'Doctor A',
        specialtyId: 'specialty-1',
        specialty: 'Noi tong quat',
        dateKey: '2027-01-10',
        date: '10/01/2027',
        validSlots: ['08:00'],
        capacityPerSlot: 5,
        isActive: true,
      }
    );
  });
}

function personalAppointmentData(ownerId) {
  return {
    appointmentId: 'personal-appointment-1',
    patientId: ownerId,
    patientName: 'Nguyen Van A',
    phone: '0901234567',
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

    specialty: 'Noi tong quat',
    specialtyId: 'specialty-1',
    doctor: 'Doctor A',
    doctorId: 'doctor-1',

    date: '10/01/2027',
    dateKey: '2027-01-10',
    time: '08:00',
    note: '',

    scheduleId: 'doctor-1_2027-01-10',
    slotId: 'doctor-1_2027-01-10_08:00',
    queueNumber: 1,
    slotCapacity: 5,

    status: 'Chờ xác nhận',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
}

test('Patient can create personal appointment', async () => {
  await seedPersonalBookingData();

  const db = testEnv.authenticatedContext('owner-1').firestore();
  const appointment = personalAppointmentData('owner-1');
  const batch = writeBatch(db);

  batch.set(
    doc(db, 'appointments', appointment.appointmentId),
    appointment
  );

  batch.set(doc(db, 'booked_slots', appointment.slotId), {
    doctorId: 'doctor-1',
    doctorName: 'Doctor A',
    specialtyId: 'specialty-1',
    specialty: 'Noi tong quat',
    dateKey: '2027-01-10',
    date: '10/01/2027',
    time: '08:00',
    appointmentId: appointment.appointmentId,
    status: 'booked',
    createdAt: serverTimestamp(),
    capacity: 5,
    bookedCount: 1,
    nextQueueNumber: 2,
    lastAppointmentId: appointment.appointmentId,
    lastAction: 'book',
    updatedAt: serverTimestamp(),
  });

  await assertSucceeds(batch.commit());
});

test('Other account cannot create appointment for another patient', async () => {
  await seedPersonalBookingData();

  const db = testEnv.authenticatedContext('intruder-1').firestore();
  const appointment = personalAppointmentData('owner-1');
  const batch = writeBatch(db);

  batch.set(
    doc(db, 'appointments', appointment.appointmentId),
    appointment
  );

  batch.set(doc(db, 'booked_slots', appointment.slotId), {
    doctorId: 'doctor-1',
    doctorName: 'Doctor A',
    specialtyId: 'specialty-1',
    specialty: 'Noi tong quat',
    dateKey: '2027-01-10',
    date: '10/01/2027',
    time: '08:00',
    appointmentId: appointment.appointmentId,
    status: 'booked',
    createdAt: serverTimestamp(),
    capacity: 5,
    bookedCount: 1,
    nextQueueNumber: 2,
    lastAppointmentId: appointment.appointmentId,
    lastAction: 'book',
    updatedAt: serverTimestamp(),
  });

  await assertFails(batch.commit());
});


test('Admin cannot update enterprise appointment without employee sync', async () => {
  const bookingId = 'booking-admin-no-sync';

  await seedBookedEnterpriseAppointment(bookingId, 'owner-1');

  const db = testEnv.authenticatedContext('admin-1').firestore();
  const appointmentId = `enterprise_${bookingId}_employee-1`;

  const batch = writeBatch(db);

  batch.update(doc(db, 'appointments', appointmentId), {
    status: 'Đã xác nhận',
    updatedAt: serverTimestamp(),
  });

  await assertFails(batch.commit());
});

test('Admin cannot update employee status without appointment sync', async () => {
  const bookingId = 'booking-admin-employee-only';

  await seedBookedEnterpriseAppointment(bookingId, 'owner-1');

  const db = testEnv.authenticatedContext('admin-1').firestore();

  const batch = writeBatch(db);

  batch.update(
    doc(
      db,
      'enterprise_bookings',
      bookingId,
      'employees',
      'employee-1'
    ),
    {
      appointmentStatus: 'Đã xác nhận',
    }
  );

  await assertFails(batch.commit());
});

test('Doctor cannot update enterprise appointment without employee sync', async () => {
  const bookingId = 'booking-doctor-no-sync';

  await seedBookedEnterpriseAppointment(bookingId, 'owner-1');

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(
      doc(context.firestore(), 'users', 'doctor-user'),
      {
        role: 'doctor',
        doctorId: 'doctor-1',
      }
    );
  });

  const db = testEnv.authenticatedContext('doctor-user').firestore();
  const appointmentId = `enterprise_${bookingId}_employee-1`;

  const batch = writeBatch(db);

  batch.update(doc(db, 'appointments', appointmentId), {
    status: 'Đã xác nhận',
    updatedAt: serverTimestamp(),
  });

  await assertFails(batch.commit());
});
