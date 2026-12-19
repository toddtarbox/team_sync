const crypto = require('crypto');
const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {setGlobalOptions} = require('firebase-functions/v2');
const {onValueWritten} = require('firebase-functions/v2/database');
const admin = require('firebase-admin');

// Set global options for all v2 functions
setGlobalOptions({
  region: 'us-central1',
  maxInstances: 10,
});

admin.initializeApp();

// Set ENFORCE_APP_CHECK=true in Functions environment once App Check is registered
// and active on your web/iOS/Android clients.
const ENFORCE_APP_CHECK = process.env.ENFORCE_APP_CHECK === 'true';

const DATABASE_PATH_REGEX = /^subscriptionIds\/([^/]+)\/databases\/([^/]+)$/;
const PIN_MAX_FAILED_ATTEMPTS = 5;
const PIN_LOCKOUT_WINDOW_MS = 15 * 60 * 1000; // 15 minutes
const SCRYPT_KEY_LENGTH = 32;
const HASH_PREFIX = 'scrypt$';

/**
 * Validate client-supplied databasePath and confirm the database is publicly shared.
 * Prevents arbitrary RTDB path access via the Admin SDK.
 */
async function validateSharedDatabasePath(db, databasePath) {
  if (typeof databasePath !== 'string') {
    throw new HttpsError('invalid-argument', 'Invalid databasePath');
  }
  const match = DATABASE_PATH_REGEX.exec(databasePath);
  if (!match) {
    throw new HttpsError(
      'invalid-argument',
      'databasePath must match subscriptionIds/{uid}/databases/{dbKey}'
    );
  }
  const [, uid, dbKey] = match;
  const shareSnap = await db.ref(`${databasePath}/publicShareId`).once('value');
  if (!shareSnap.exists() || !shareSnap.val()) {
    throw new HttpsError(
      'permission-denied',
      'Database is not enabled for public sharing'
    );
  }
  return { uid, dbKey };
}

/**
 * Generate a cryptographically secure numeric PIN (4 digits to match existing UI;
 * consider increasing to 6 digits in a coordinated client/server update).
 */
function generateNewPin() {
  return crypto.randomInt(1000, 10000).toString();
}

/**
 * Hash a PIN with a random per-record salt using scrypt.
 * Format: scrypt$<hexSalt>$<hexDerivedKey>
 */
function hashPin(pin) {
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(String(pin), salt, SCRYPT_KEY_LENGTH).toString('hex');
  return `${HASH_PREFIX}${salt}$${derived}`;
}

/**
 * Constant-time PIN verification supporting both scrypt-hashed PINs and
 * legacy plaintext PINs during migration.
 */
function verifyPin(providedPin, storedPinValue) {
  const provided = String(providedPin || '');
  const stored = String(storedPinValue || '');

  if (!provided || !stored) {
    return false;
  }

  if (stored.startsWith(HASH_PREFIX)) {
    const parts = stored.split('$');
    if (parts.length !== 3) return false;
    const [, salt, storedHex] = parts;
    const derived = crypto.scryptSync(provided, salt, SCRYPT_KEY_LENGTH);
    const storedBuf = Buffer.from(storedHex, 'hex');
    if (derived.length !== storedBuf.length) return false;
    return crypto.timingSafeEqual(derived, storedBuf);
  }

  // Legacy plaintext comparison in constant time.
  // Run a one-time migration script to hash all existing editPin values.
  const providedBuf = Buffer.from(provided, 'utf8');
  const storedBuf = Buffer.from(stored, 'utf8');
  if (providedBuf.length !== storedBuf.length) return false;
  return crypto.timingSafeEqual(providedBuf, storedBuf);
}

/**
 * Locate the player record and RTDB key in a single query.
 */
async function findPlayerRecord(db, databasePath, playerId, seasonId) {
  const playersRef = db.ref(`${databasePath}/Players`);
  const snapshot = await playersRef.orderByChild('id').equalTo(playerId).once('value');

  if (!snapshot.exists()) {
    throw new HttpsError('not-found', 'Player not found');
  }

  let playerData = null;
  let playerKey = null;

  snapshot.forEach((child) => {
    const data = child.val();
    if (data && data.seasonId === seasonId) {
      playerData = data;
      playerKey = child.key;
      return true; // stop iteration
    }
    return false;
  });

  if (!playerData || !playerKey) {
    throw new HttpsError('not-found', 'Player not found for this season');
  }

  return { playerData, playerKey };
}

/**
 * Enforce per-player PIN attempt throttling under subscriptionIds/{uid}/_security
 * (which is denied for all client reads/writes in RTDB rules).
 */
async function verifyPinWithRateLimit(db, uid, dbKey, playerKey, providedPin, storedPin) {
  const attemptRef = db.ref(`subscriptionIds/${uid}/_security/pinAttempts/${dbKey}/${playerKey}`);
  const now = Date.now();

  const attemptSnap = await attemptRef.once('value');
  const attemptData = attemptSnap.val() || {};
  const lockedUntil = Number(attemptData.lockedUntil || 0);

  if (lockedUntil > now) {
    throw new HttpsError(
      'resource-exhausted',
      'Too many failed PIN attempts. Please try again later.'
    );
  }

  const isValid = verifyPin(providedPin, storedPin);
  if (!isValid) {
    const windowStart = Number(attemptData.windowStart || 0);
    const inWindow = now - windowStart < PIN_LOCKOUT_WINDOW_MS;
    const failedCount = inWindow ? Number(attemptData.failedCount || 0) + 1 : 1;
    const update = {
      failedCount,
      windowStart: inWindow ? windowStart : now,
      lockedUntil: failedCount >= PIN_MAX_FAILED_ATTEMPTS ? now + PIN_LOCKOUT_WINDOW_MS : 0,
    };
    await attemptRef.set(update);
    throw new HttpsError('permission-denied', 'Invalid PIN');
  }

  // Clear failure counter on successful verification
  if (attemptSnap.exists()) {
    await attemptRef.remove();
  }
}

// Convert v1 database trigger to v2
exports.onDatabasePublicShareIdChange = onValueWritten(
  '/subscriptionIds/{uid}/databases/{dbKey}/publicShareId',
  async (event) => {
    const before = event.data.before.val();
    const after = event.data.after.val();
    const uid = event.params.uid;
    const dbKey = event.params.dbKey;
    const databasePath = `subscriptionIds/${uid}/databases/${dbKey}`;

    const db = admin.database();

    // If value removed, delete mapping for the previous id
    if (before && before !== after) {
      try {
        await db.ref(`shared_databases/${before}`).remove();
      } catch (e) {
        console.error('Failed to remove old mapping', before, e);
      }
    }

    // If new value set, create mapping
    if (after) {
      try {
        await db.ref(`shared_databases/${after}`).set({ databasePath });
      } catch (e) {
        console.error('Failed to set mapping for', after, e);
      }
    }

    return null;
  });

// When any row under a database's tables is written, update the database
// document's `lastUpdated` with a server timestamp. This allows read-only
// web viewers to show an authoritative last-updated time.
exports.onDatabaseRowWrite = onValueWritten(
  '/subscriptionIds/{uid}/databases/{dbKey}/{table}/{id}',
  async (event) => {
    const uid = event.params.uid;
    const dbKey = event.params.dbKey;
    const databasePath = `subscriptionIds/${uid}/databases/${dbKey}`;

    const db = admin.database();
    const parentRef = db.ref(databasePath);

    try {
      await parentRef.update({ lastUpdated: admin.database.ServerValue.TIMESTAMP });
    } catch (e) {
      console.error('Failed to write lastUpdated for', databasePath, e);
    }

    return null;
  });

// HTTP callable function to update player profile with PIN authentication
// This allows unauthenticated web users to update their own profiles
exports.updatePlayerWithPin = onCall({ enforceAppCheck: ENFORCE_APP_CHECK }, async (request) => {
  const { databasePath, playerId, seasonId, pin, updates, table, operation } = request.data || {};

  // Validate required fields
  if (!databasePath || !playerId || !seasonId || !pin) {
    throw new HttpsError(
      'invalid-argument',
      'Missing required fields: databasePath, playerId, seasonId, pin'
    );
  }

  // Default to Players table if not specified
  const targetTable = table || 'Players';

  // Validate table is allowed
  const allowedTables = ['Players', 'PlayerAwards', 'PlayerHighlights'];
  if (!allowedTables.includes(targetTable)) {
    throw new HttpsError(
      'invalid-argument',
      `Invalid table: ${targetTable}. Allowed tables: ${allowedTables.join(', ')}`
    );
  }

  const db = admin.database();

  try {
    const { uid, dbKey } = await validateSharedDatabasePath(db, databasePath);
    const { playerData, playerKey } = await findPlayerRecord(db, databasePath, playerId, seasonId);
    await verifyPinWithRateLimit(db, uid, dbKey, playerKey, pin, playerData.editPin);

    // PIN is valid - now handle the specific table operation
    if (targetTable === 'Players' && updates) {
      // Whitelist allowed fields for Players table
      const allowedFields = ['profileImage', 'actionPhoto', 'headshot', 'firstName', 'lastName', 'number', 'editPin'];
      const sanitizedUpdates = {};

      for (const field of allowedFields) {
        if (Object.prototype.hasOwnProperty.call(updates, field)) {
          sanitizedUpdates[field] = updates[field];
        }
      }

      // Prevent removal of PIN and hash any newly set PIN
      if (Object.prototype.hasOwnProperty.call(sanitizedUpdates, 'editPin')) {
        if (!sanitizedUpdates.editPin) {
          delete sanitizedUpdates.editPin;
        } else {
          sanitizedUpdates.editPin = hashPin(sanitizedUpdates.editPin);
        }
      }

      await db.ref(`${databasePath}/Players/${playerKey}`).update(sanitizedUpdates);

      return { success: true, message: 'Player profile updated successfully' };

    } else if (targetTable === 'PlayerAwards') {
      const { id, title, description, imageUrl } = updates || {};

      if (!id) {
        throw new HttpsError('invalid-argument', 'Award requires id');
      }

      const awardRef = db.ref(`${databasePath}/PlayerAwards/${id}`);
      const existingSnap = await awardRef.once('value');
      if (existingSnap.exists()) {
        const existing = existingSnap.val();
        if (existing && String(existing.playerId) !== String(playerId)) {
          throw new HttpsError('permission-denied', 'Cannot modify another player\'s award');
        }
      }

      if (operation === 'delete') {
        await awardRef.remove();
        return { success: true, message: 'Player award deleted successfully' };
      }

      if (!title) {
        throw new HttpsError('invalid-argument', 'Award requires title');
      }

      const awardData = {
        id,
        playerId,
        seasonId,
        title,
        description: description || null,
        imageUrl: imageUrl || null,
      };

      await awardRef.set(awardData);

      return { success: true, message: 'Player award saved successfully' };

    } else if (targetTable === 'PlayerHighlights') {
      const { id, title, description, videoUrl, date } = updates || {};

      if (!id) {
        throw new HttpsError('invalid-argument', 'Highlight requires id');
      }

      const highlightRef = db.ref(`${databasePath}/PlayerHighlights/${id}`);
      const existingSnap = await highlightRef.once('value');
      if (existingSnap.exists()) {
        const existing = existingSnap.val();
        if (existing && String(existing.playerId) !== String(playerId)) {
          throw new HttpsError('permission-denied', 'Cannot modify another player\'s highlight');
        }
      }

      if (operation === 'delete') {
        await highlightRef.remove();
        return { success: true, message: 'Player highlight deleted successfully' };
      }

      if (!title || !videoUrl) {
        throw new HttpsError('invalid-argument', 'Highlight requires title and videoUrl');
      }

      // Convert date to ISO8601 string for consistency with mobile saves
      let dateString;
      if (date) {
        if (typeof date === 'number') {
          dateString = new Date(date).toISOString();
        } else if (typeof date === 'string') {
          dateString = date;
        } else {
          dateString = new Date().toISOString();
        }
      } else {
        dateString = new Date().toISOString();
      }

      const highlightData = {
        id,
        playerId,
        title,
        description: description || null,
        videoUrl,
        date: dateString,
      };

      await highlightRef.set(highlightData);

      return { success: true, message: 'Player highlight saved successfully' };
    }

    throw new HttpsError('invalid-argument', 'Invalid operation');

  } catch (error) {
    console.error('Error updating with PIN:', error.code || error.name);

    if (error instanceof HttpsError) {
      throw error;
    }

    throw new HttpsError('internal', 'Failed to update');
  }
});

// Validate a player's PIN (web only)
// This allows web users to authenticate without exposing the PIN to the client
exports.validatePlayerPin = onCall({ enforceAppCheck: ENFORCE_APP_CHECK }, async (request) => {
  const { databasePath, playerId, seasonId, pin } = request.data || {};

  if (!databasePath || !playerId || !seasonId || !pin) {
    throw new HttpsError(
      'invalid-argument',
      'Missing required fields: databasePath, playerId, seasonId, pin'
    );
  }

  const db = admin.database();

  try {
    const { uid, dbKey } = await validateSharedDatabasePath(db, databasePath);
    const { playerData, playerKey } = await findPlayerRecord(db, databasePath, playerId, seasonId);
    await verifyPinWithRateLimit(db, uid, dbKey, playerKey, pin, playerData.editPin);

    return { success: true, valid: true };

  } catch (error) {
    console.error('Error validating PIN:', error.code || error.name);

    if (error instanceof HttpsError) {
      throw error;
    }

    throw new HttpsError('internal', 'Failed to validate PIN');
  }
});

// HTTP callable function to regenerate PIN when user exits edit mode
// This ensures PIN is single-session only
exports.regeneratePlayerPin = onCall({ enforceAppCheck: ENFORCE_APP_CHECK }, async (request) => {
  const { databasePath, playerId, seasonId, currentPin } = request.data || {};

  if (!databasePath || !playerId || !seasonId || !currentPin) {
    throw new HttpsError(
      'invalid-argument',
      'Missing required fields: databasePath, playerId, seasonId, currentPin'
    );
  }

  const db = admin.database();

  try {
    const { uid, dbKey } = await validateSharedDatabasePath(db, databasePath);
    const { playerData, playerKey } = await findPlayerRecord(db, databasePath, playerId, seasonId);
    await verifyPinWithRateLimit(db, uid, dbKey, playerKey, currentPin, playerData.editPin);

    // Generate new PIN with CSPRNG and store only its scrypt hash
    const newPin = generateNewPin();
    const hashedPin = hashPin(newPin);

    await db.ref(`${databasePath}/Players/${playerKey}`).update({ editPin: hashedPin });

    console.log(`PIN regenerated for player ${playerId}`);

    return { success: true, newPin };

  } catch (error) {
    console.error('Error regenerating PIN:', error.code || error.name);

    if (error instanceof HttpsError) {
      throw error;
    }

    throw new HttpsError('internal', 'Failed to regenerate PIN');
  }
});
