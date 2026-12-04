/**
 * Backend for the learning app.
 *  - registerDevice / requestMove : one-phone-per-account lock
 *  - getNonce / getAccess          : hardware-key challenge, then the content key
 *  - publishPack                   : admin builds and encrypts a new content version
 */
const crypto = require('crypto');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getStorage } = require('firebase-admin/storage');

initializeApp();
const db = getFirestore();
const PACK_KEY = defineSecret('PACK_KEY'); // base64 of 32 random bytes
const REGION = 'asia-south1';
const opts = { region: REGION };

function needAuth(req) {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  return req.auth.uid;
}

async function needAdmin(req) {
  const uid = needAuth(req);
  const a = await db.doc(`admins/${uid}`).get();
  if (!a.exists) throw new HttpsError('permission-denied', 'Admins only.');
  return uid;
}

function str(v, max = 2000) {
  if (typeof v !== 'string' || !v || v.length > max) throw new HttpsError('invalid-argument', 'Bad input.');
  return v;
}

/** First sign-in binds the account to this phone. Same phone (even after reinstall) is accepted. */
exports.registerDevice = onCall(opts, async (req) => {
  const uid = needAuth(req);
  const deviceId = str(req.data?.deviceId, 200);
  const publicKey = str(req.data?.publicKey, 1000);
  const model = String(req.data?.model || 'Android').slice(0, 80);
  const ref = db.doc(`users/${uid}`);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const u = snap.data() || {};
    if (!u.deviceId) {
      tx.set(ref, { deviceId, devicePubKey: publicKey, deviceModel: model, boundAt: FieldValue.serverTimestamp() }, { merge: true });
      return { result: 'ok' };
    }
    if (u.deviceId === deviceId) {
      // Reinstall on the same phone creates a new hardware key: accept it.
      if (u.devicePubKey !== publicKey) tx.update(ref, { devicePubKey: publicKey, deviceModel: model });
      return { result: 'ok' };
    }
    return { result: 'locked', boundModel: u.deviceModel || '' };
  });
});

/** A user on a new phone asks to move the subscription; the admin approves it in the panel. */
exports.requestMove = onCall(opts, async (req) => {
  const uid = needAuth(req);
  const moveRequest = {
    deviceId: str(req.data?.deviceId, 200),
    publicKey: str(req.data?.publicKey, 1000),
    model: String(req.data?.model || 'Android').slice(0, 80),
    at: Timestamp.now(),
  };
  await db.doc(`users/${uid}`).set({ moveRequest }, { merge: true });
  return { ok: true };
});

exports.getNonce = onCall(opts, async (req) => {
  const uid = needAuth(req);
  const nonce = crypto.randomBytes(32).toString('hex');
  await db.doc(`users/${uid}`).set({ nonce, nonceAt: Timestamp.now() }, { merge: true });
  return { nonce };
});

/** Proves the request comes from the bound phone's hardware key, then hands out the content key. */
exports.getAccess = onCall({ ...opts, secrets: [PACK_KEY] }, async (req) => {
  const uid = needAuth(req);
  const deviceId = str(req.data?.deviceId, 200);
  const signature = str(req.data?.signature, 400);
  const ref = db.doc(`users/${uid}`);
  const u = (await ref.get()).data() || {};

  if (u.status !== 'active') throw new HttpsError('failed-precondition', 'Subscription not active.');
  if (u.expiresAt && u.expiresAt.toMillis() < Date.now()) throw new HttpsError('failed-precondition', 'Subscription expired.');
  if (!u.deviceId || u.deviceId !== deviceId) throw new HttpsError('permission-denied', 'device');
  if (!u.nonce || !u.nonceAt || Date.now() - u.nonceAt.toMillis() > 5 * 60 * 1000) {
    throw new HttpsError('failed-precondition', 'Challenge expired, try again.');
  }
  let ok = false;
  try {
    const key = crypto.createPublicKey({ key: Buffer.from(u.devicePubKey, 'base64'), format: 'der', type: 'spki' });
    ok = crypto.verify('sha256', Buffer.from(u.nonce, 'utf8'), key, Buffer.from(signature, 'base64'));
  } catch (e) {
    ok = false;
  }
  await ref.update({ nonce: FieldValue.delete(), nonceAt: FieldValue.delete(), lastSeenAt: Timestamp.now() });
  // permission-denied is reserved for "this phone is no longer the registered one",
  // which makes the app wipe its content; a bad signature is just refused.
  if (!ok) throw new HttpsError('aborted', 'Verification failed, try again.');

  const cfg = (await db.doc('config/app').get()).data() || {};
  const v = cfg.contentVersion || 0;
  if (!v) throw new HttpsError('failed-precondition', 'No content published yet.');
  return { version: v, path: `packs/v${v}.bin`, key: PACK_KEY.value() };
});

/** Builds the content pack from everything marked visible, encrypts it and makes it live. */
exports.publishPack = onCall({ ...opts, secrets: [PACK_KEY], timeoutSeconds: 300, memory: '1GiB' }, async (req) => {
  const adminUid = await needAdmin(req);
  const note = String(req.data?.note || '').slice(0, 200);
  const bucket = getStorage().bucket();

  const modSnap = await db.collection('modules').get();
  const itemSnap = await db.collection('items').where('visible', '==', true).get();
  const items = itemSnap.docs.map((d) => ({ id: d.id, ...d.data() }));
  const byOrder = (a, b) => (a.order || 0) - (b.order || 0) || String(a.id).localeCompare(String(b.id));

  async function images(paths) {
    const out = [];
    for (const p of paths || []) {
      const [buf] = await bucket.file(p).download();
      out.push(buf.toString('base64'));
    }
    return out;
  }

  const modules = [];
  for (const d of modSnap.docs) {
    const m = d.data();
    if (m.visible === false) continue;
    const lessons = [];
    for (const l of items.filter((x) => x.type === 'lesson' && x.module === m.no).sort(byOrder)) {
      lessons.push({ id: l.id, title: l.title || '', body: l.body || '', images: await images(l.images) });
    }
    let html = '';
    if (m.htmlPath) {
      const [buf] = await bucket.file(m.htmlPath).download();
      html = buf.toString('utf8');
    }
    modules.push({ no: m.no, title: m.title || '', summary: m.summary || '', level: m.level || '', hours: m.hours || '', html, lessons });
  }
  modules.sort((a, b) => a.no - b.no);

  const qa = items.filter((x) => x.type === 'qa').sort(byOrder).map((x) => ({
    id: x.id, module: x.module || 0, subject: x.subject || '', kind: x.kind || 'long', q: x.title || '', a: x.body || '',
  }));
  const mcq = items.filter((x) => x.type === 'mcq').sort(byOrder).map((x) => ({
    id: x.id, module: x.module || 0, q: x.title || '', options: x.options || [], correct: x.correct || 0, why: x.body || '',
  }));

  const cfgRef = db.doc('config/app');
  const cfg = (await cfgRef.get()).data() || {};
  const v = (cfg.lastPackVersion || 0) + 1;
  const pack = { v, modules, qa, mcq };

  const key = Buffer.from(PACK_KEY.value(), 'base64');
  if (key.length !== 32) throw new HttpsError('internal', 'PACK_KEY must be 32 bytes, base64.');
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const enc = Buffer.concat([cipher.update(Buffer.from(JSON.stringify(pack), 'utf8')), cipher.final()]);
  const blob = Buffer.concat([iv, enc, cipher.getAuthTag()]); // nonce | ciphertext | tag

  await bucket.file(`packs/v${v}.bin`).save(blob, { contentType: 'application/octet-stream', resumable: false });
  await db.doc(`packs/${v}`).set({
    v, note, publishedAt: Timestamp.now(), by: adminUid,
    counts: { modules: modules.length, lessons: modules.reduce((n, m) => n + m.lessons.length, 0), qa: qa.length, mcq: mcq.length },
    bytes: blob.length,
  });
  await cfgRef.set({ contentVersion: v, lastPackVersion: v, lastPublishedAt: Timestamp.now() }, { merge: true });
  return { version: v, bytes: blob.length };
});
