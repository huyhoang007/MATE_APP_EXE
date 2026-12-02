// ============================================================
// lib/authApi.js — Helpers dùng chung cho các endpoint Auth
// ============================================================
//
// Bảo mật:
//   - Mọi endpoint yêu cầu Firebase ID Token của user hiện tại
//     (client lấy qua `user.getIdToken()`).
//   - Server verify bằng Firebase Admin SDK → lấy `uid` chính xác.
//   - Nhờ vậy user KHÔNG thể dùng uid của người khác.
//
// Mã OTP được lưu trong Firestore collection `email_link_otps`
// (chỉ Admin SDK đọc/ghi được → client không đọc được).
// ============================================================

const crypto = require('crypto');
const { getDb, admin } = require('../firebase');

const OTP_COLLECTION = 'email_link_otps';
const SIGNIN_OTP_COLLECTION = 'signin_otps';
const OTP_TTL_MINUTES = 10;
const MAX_ATTEMPTS = 5;
const MAX_SEND_PER_HOUR = 10;

/**
 * Mục đích của mã OTP — dùng để tách bạch các loại mã.
 *
 *   'link'   : liên kết email vào UID ẩn danh hiện tại.
 *   'signin' : đăng nhập lại bằng email (khôi phục tài khoản cũ).
 *
 * Mã của mục đích này KHÔNG dùng được cho mục đích khác → tránh việc
 * user lấy mã "liên kết" rồi dùng để đăng nhập (hoặc ngược lại).
 */
const OTP_PURPOSE = {
  LINK: 'link',
  SIGNIN: 'signin',
};

/** Chuẩn hoá email về dạng lowercase, trim. */
function normalizeEmail(email) {
  return String(email || '').trim().toLowerCase();
}

/**
 * Sinh mã OTP 6 chữ số (crypto.randomInt — an toàn hơn Math.random).
 * Trả về string 6 ký tự để dễ hiển thị/gửi mail.
 */
function generateCode() {
  return String(crypto.randomInt(0, 1000000)).padStart(6, '0');
}

/** Kiểm tra chuỗi có phải email hợp lệ (đủ cho Gmail/Outlook). */
function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(email || '').trim());
}

/**
 * So sánh OTP an toàn (constant-time) tránh timing attack.
 */
function safeEqual(a, b) {
  const bufA = Buffer.from(String(a));
  const bufB = Buffer.from(String(b));
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

/**
 * Băm OTP kèm uid+email → không ai đọc được mã gốc từ Firestore.
 *
 * Muối (salt) lấy từ OTP_SECRET nếu có, không thì dùng project id.
 * `admin.app().options.credential?.projectId` có thể undefined với
 * credential dạng service account file → dùng `options.projectId` làm
 * fallback để hash ổn định giữa các lần chạy.
 */
function hashCode(uid, email, code, purpose = OTP_PURPOSE.LINK) {
  const salt = process.env.OTP_SECRET
    || admin.app().options.projectId
    || 'mate-otp-salt';
  return crypto
    .createHash('sha256')
    .update(`${purpose}|${uid}|${email}|${code}|${salt}`)
    .digest('hex');
}

/**
 * Verify Firebase ID token từ header `Authorization: Bearer <token>`.
 * @returns {Promise<string>} uid
 */
async function requireUid(req) {
  const header = req.headers['authorization'] || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  if (!token) {
    const e = new Error('Thiếu Firebase ID token.');
    e.statusCode = 401;
    throw e;
  }
  try {
    // Admin SDK phải được khởi tạo trước khi verify token.
    // getDb() là hàm khởi tạo singleton → gọi ở đây để endpoint nào
    // cũng hoạt động độc lập, không phụ thuộc thứ tự gọi.
    getDb();
    const decoded = await admin.auth().verifyIdToken(token);
    return decoded.uid;
  } catch (err) {
    const e = new Error('Token không hợp lệ hoặc đã hết hạn. Hãy tải lại app.');
    e.statusCode = 401;
    e.cause = err;
    throw e;
  }
}

/** Doc OTP record theo uid (mỗi uid chỉ có 1 record đang chờ). */
async function getOtpDoc(db, uid) {
  const ref = db.collection(OTP_COLLECTION).doc(uid);
  const snap = await ref.get();
  return { ref, snap };
}

/**
 * Kiểm tra rate-limit gửi mail: tối đa MAX_SEND_PER_HOUR lần / 1 giờ.
 */
async function checkSendRate(db, uid) {
  const { snap } = await getOtpDoc(db, uid);
  const data = snap.data();
  if (!data) return;
  const sentAt = data.sentAt?.toMillis ? data.sentAt.toMillis() : 0;
  const windowMs = 60 * 60 * 1000;
  if (sentAt && Date.now() - sentAt < windowMs) {
    const count = Number(data.sendCount || 0);
    if (count >= MAX_SEND_PER_HOUR) {
      const e = new Error(
        'Bạn đã yêu cầu quá nhiều mã xác thực. Vui lòng thử lại sau 1 giờ.',
      );
      e.statusCode = 429;
      throw e;
    }
  }
}

function sendError(res, err) {
  const status = err && err.statusCode ? err.statusCode : 500;
  if (status >= 500) console.error('[AuthAPI] Lỗi:', err);
  return res.status(status).json({
    success: false,
    error: err && err.message ? err.message : 'Lỗi không xác định',
  });
}

/**
 * Lưu (ghi đè) mã OTP mới cho 1 uid + email.
 *
 * Lưu ý bảo mật:
 *   - Chỉ lưu HASH của mã, không lưu mã gốc → Firestore bị lộ cũng không
 *     dùng được để verify.
 *   - `attempts` reset về 0 mỗi lần gửi mã mới.
 *   - `sendCount` tăng dần để rate-limit theo giờ.
 */
async function saveOtpCode(db, {
  collection,
  purpose,
  key,
  uid,
  email,
  code,
}) {
  const ref = db.collection(collection).doc(key);
  const snap = await ref.get();
  const prev = snap.data() || {};

  const sentAt = prev.sentAt?.toMillis || 0;
  const windowMs = 60 * 60 * 1000;
  const inWindow = sentAt && Date.now() - sentAt < windowMs;
  const sendCount = inWindow ? Number(prev.sendCount || 0) + 1 : 1;

  await ref.set({
    uid: uid || null,
    email,
    purpose,
    // Mã gốc KHÔNG được lưu — chỉ lưu hash.
    codeHash: hashCode(uid || key, email, code, purpose),
    sentAt: admin.firestore.FieldValue.serverTimestamp(),
    expiresAt: admin.firestore.Timestamp.fromMillis(
      Date.now() + OTP_TTL_MINUTES * 60 * 1000,
    ),
    attempts: 0,
    sendCount,
    createdAt: prev.createdAt || admin.firestore.FieldValue.serverTimestamp(),
  });

  return sendCount;
}

/**
 * Kiểm tra mã OTP người dùng nhập.
 *
 * @returns {Promise<{ok: true} | {ok: false, error: string, status: number}>}
 */
async function verifyOtpCode(db, {
  collection,
  purpose,
  key,
  uid,
  email,
  code,
}) {
  const ref = db.collection(collection).doc(key);
  const snap = await ref.get();
  const data = snap.data();

  if (!data) {
    return { ok: false, status: 400, error: 'Chưa có mã xác thực nào được gửi.' };
  }

  if (data.email !== email) {
    return { ok: false, status: 400, error: 'Mã xác thực không khớp email đã gửi.' };
  }

  // Mã gửi cho mục đích khác không dùng được ở đây.
  if (data.purpose && data.purpose !== purpose) {
    return {
      ok: false,
      status: 400,
      error: 'Mã xác thực không đúng loại. Vui lòng gửi lại mã mới.',
    };
  }

  const expiresAt = data.expiresAt?.toMillis ? data.expiresAt.toMillis() : 0;
  if (!expiresAt || Date.now() > expiresAt) {
    await ref.delete();
    return { ok: false, status: 400, error: 'Mã xác thực đã hết hạn. Vui lòng gửi lại.' };
  }

  const attempts = Number(data.attempts || 0);
  if (attempts >= MAX_ATTEMPTS) {
    await ref.delete();
    return {
      ok: false,
      status: 429,
      error: 'Bạn đã nhập sai mã quá nhiều lần. Vui lòng gửi mã mới.',
    };
  }

  const expectedHash = data.codeHash;
  const actualHash = hashCode(uid || key, email, code, purpose);

  if (!safeEqual(expectedHash, actualHash)) {
    await ref.update({
      attempts: attempts + 1,
      lastAttemptAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    const left = MAX_ATTEMPTS - (attempts + 1);
    return {
      ok: false,
      status: 400,
      error: `Mã xác thực không đúng. Còn ${left} lần thử.`,
    };
  }

  // ✅ Đúng mã → xoá record (mã dùng 1 lần)
  await ref.delete();
  return { ok: true };
}

module.exports = {
  OTP_COLLECTION,
  SIGNIN_OTP_COLLECTION,
  OTP_PURPOSE,
  OTP_TTL_MINUTES,
  MAX_ATTEMPTS,
  MAX_SEND_PER_HOUR,
  normalizeEmail,
  hashCode,
  generateCode,
  isValidEmail,
  safeEqual,
  requireUid,
  getOtpDoc,
  checkSendRate,
  saveOtpCode,
  verifyOtpCode,
  sendError,
};
