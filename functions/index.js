const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const logger = require('firebase-functions/logger');
const { initializeApp } = require('firebase-admin/app');
const {
  getFirestore,
  FieldValue,
  Timestamp,
} = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

initializeApp();

const db = getFirestore();

// Keep this region close to the Firestore database location.
// Change it if your Firestore database is not in asia-southeast1.
const FUNCTION_REGION = 'asia-southeast1';
const DELIVERY_COLLECTION = 'fcm_delivery_logs';

/**
 * Sends an FCM push when the admin dashboard creates an appointment_status
 * notification document. The existing Flutter admin transaction already
 * creates this document together with the appointment status update.
 *
 * The client stores an FCM-registered Firebase Installation ID (FID) at
 * users/{patientId}.fcmInstallationId. Firebase Admin SDK 14.1+ supports
 * targeting this value via the `fid` property.
 */
exports.sendAppointmentStatusPush = onDocumentCreated(
  {
    document: 'notifications/{notificationId}',
    region: FUNCTION_REGION,
    retry: true,
    maxInstances: 5,
    timeoutSeconds: 60,
  },
  async (event) => {
    const notificationSnapshot = event.data;
    if (!notificationSnapshot) {
      logger.warn('Notification event did not include a document snapshot.');
      return;
    }

    const notification = notificationSnapshot.data() || {};
    const notificationId = event.params.notificationId;

    // Push only admin-driven appointment status changes, not booking-created
    // in-app notifications. This avoids sending an extra push at booking time.
    if (notification.type !== 'appointment_status') {
      logger.info('Ignoring non-status notification.', { notificationId });
      return;
    }

    const patientId = String(notification.userId || '').trim();
    const title = String(notification.title || '').trim();
    const body = String(notification.message || '').trim();

    if (!patientId || !title || !body) {
      logger.warn('Status notification is missing required fields.', {
        notificationId,
        hasPatientId: Boolean(patientId),
        hasTitle: Boolean(title),
        hasBody: Boolean(body),
      });
      await notificationSnapshot.ref.set(
        {
          pushStatus: 'skipped',
          pushStatusReason: 'missing_required_fields',
          pushUpdatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      return;
    }

    const deliveryRef = db.collection(DELIVERY_COLLECTION).doc(notificationId);
    const nowMillis = Date.now();
    const leaseUntil = Timestamp.fromMillis(nowMillis + 2 * 60 * 1000);

    // Firestore event delivery is at-least-once. Use a short lease and a
    // per-notification record to avoid sending the same push concurrently.
    const canSend = await db.runTransaction(async (transaction) => {
      const deliverySnapshot = await transaction.get(deliveryRef);

      if (deliverySnapshot.exists) {
        const delivery = deliverySnapshot.data() || {};
        if (delivery.status === 'sent' ||
            delivery.status === 'skipped' ||
            delivery.status === 'failed_permanent') {
          return false;
        }

        const currentLease = delivery.leaseUntil;
        if (delivery.status === 'sending' &&
            currentLease instanceof Timestamp &&
            currentLease.toMillis() > nowMillis) {
          return false;
        }
      }

      transaction.set(
        deliveryRef,
        {
          notificationId,
          userId: patientId,
          status: 'sending',
          attempts: FieldValue.increment(1),
          leaseUntil,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      return true;
    });

    if (!canSend) {
      logger.info('Push already sent or another invocation owns the lease.', {
        notificationId,
      });
      return;
    }

    try {
      const userSnapshot = await db.collection('users').doc(patientId).get();
      const fid = String(userSnapshot.get('fcmInstallationId') || '').trim();


      if (!userSnapshot.exists || !fid) {
        await Promise.all([
          deliveryRef.set(
            {
              status: 'skipped',
              reason: !userSnapshot.exists ? 'user_profile_not_found' : 'fid_not_registered',
              leaseUntil: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true },
          ),
          notificationSnapshot.ref.set(
            {
              pushStatus: 'skipped',
              pushStatusReason: !userSnapshot.exists
                ? 'user_profile_not_found'
                : 'fid_not_registered',
              pushUpdatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true },
          ),
        ]);
        logger.info('Push skipped because the patient has no registered FID.', {
          notificationId,
          patientId,
        });
        return;
      }

      const messageData = {
        notificationId: String(notificationId),
        appointmentId: String(notification.appointmentId || ''),
        type: 'appointment_status',
        appointmentStatus: String(notification.appointmentStatus || ''),
      };

      // Never send real FCM messages when running in the Firebase Emulator.
      if (process.env.FUNCTIONS_EMULATOR === 'true') {
        logger.info('Emulator test: FCM sending is disabled.', {
          notificationId,
          patientId,
        });

        await Promise.all([
          deliveryRef.set(
            {
              status: 'simulated',
              reason: 'functions_emulator_fcm_disabled',
              leaseUntil: null,
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true },
          ),
          notificationSnapshot.ref.set(
            {
              pushStatus: 'simulated',
              pushStatusReason: 'functions_emulator_fcm_disabled',
              pushUpdatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true },
          ),
        ]);

        return;
      }


      const messageId = await getMessaging().send({
        fid,
        notification: {
          title,
          body,
        },
        data: messageData,
        android: {
          priority: 'high',
          notification: {
            sound: 'default',
          },
        },
      });

      await Promise.all([
        deliveryRef.set(
          {
            status: 'sent',
            messageId,
            sentAt: FieldValue.serverTimestamp(),
            leaseUntil: null,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        ),
        notificationSnapshot.ref.set(
          {
            pushStatus: 'sent',
            pushMessageId: messageId,
            pushSentAt: FieldValue.serverTimestamp(),
            pushUpdatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        ),
      ]);

      logger.info('Appointment status push sent.', {
        notificationId,
        patientId,
        messageId,
      });
    } catch (error) {
      const errorCode = String(error && error.code ? error.code : 'unknown');
      const permanentError = new Set([
        'messaging/invalid-argument',
        'messaging/invalid-recipient',
      ]).has(errorCode);

      await Promise.allSettled([
        deliveryRef.set(
          {
            status: permanentError ? 'failed_permanent' : 'retryable_error',
            errorCode,
            errorMessage: String(error && error.message ? error.message : error),
            leaseUntil: null,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        ),
        notificationSnapshot.ref.set(
          {
            pushStatus: permanentError ? 'failed' : 'retrying',
            pushErrorCode: errorCode,
            pushUpdatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true },
        ),
      ]);

      logger.error('Could not send appointment status push.', {
        notificationId,
        patientId,
        errorCode,
        errorMessage: String(error && error.message ? error.message : error),
      });

      if (!permanentError) {
        throw error;
      }
    }
  },
);

