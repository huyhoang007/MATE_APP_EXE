// ============================================================
// POST /api/auth/verify-signin-otp
//
// Xác thực mã OTP đăng nhập → trả về Firebase CUSTOM TOKEN.
//
// Client dùng custom token đó để gọi Firebase `signInWithCustomToken`
// → đăng nhập lại đúng tài khoản cũ (giữ nguyên UID) → nhảy vào
// cặp đôi cũ qua `users/{uid}.coupleCode`.
//
// KHÔNG yêu cầu Firebase ID token (user chưa đăng nhập).
//
// Flow:
//   1. Verify email + mã OTP (collection `signin_otps`).
//   2. Tìm uid theo email trong Firestore `users/{uid}`.
//      [LƯU Ý] KHÔNG dùng `admin.auth().getUserByEmail()` vì service
//      account của MATE chưa được cấp quyền IAM
//      `firebaseauth.users.lookup` → sẽ lỗi insufficient-permission.
//      Firestore là nguồn sự thật của app (email được ghi khi link).
//   3. Tạo custom token (TTL 1 giờ) → trả về client.
// ============================================================

const { getDb, admin } = require('../../firebase');
const { applyCors, handlePreflight } = require('../../lib/cors');
const {
  SIGNIN_OTP_COLLECTION,
  OTP_PURPOSE,
  normalizeEmail,
  isValidEmail,
  verifyOtpCode,
  sendError,
} = require('../../lib/authApi');

/**
 * Tìm uid của user theo email trong Firestore `users/{uid}`.
 * Trả về uid hoặc null.
 */
async function findUidByEmail(db, email) {
  const snap = await db
    .collection('users')
    .where('email', '==', email)
    .limit(1)
    .get();

  if (snap.empty) return null;
  return snap.docs[0].id;
}

module.exports = async function verifySigninOtpHandler(req, res) {
  applyCors(res);
  if (req.method === 'OPTIONS') return handlePreflight(req, res);
  try {
    const email = normalizeEmail(req.body?.email);
    const code = String(req.body?.code || '').trim();

    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        error: 'Email không hợp lệ.',
      });
    }
    if (!/^\d{6}$/.test(code)) {
      return res.status(400).json({
        success: false,
        error: 'Mã xác thực phải gồm 6 chữ số.',
      });
    }

    const db = getDb();

    // ── 1. Kiểm tra mã OTP ──────────────────────────────────
    const result = await verifyOtpCode(db, {
      collection: SIGNIN_OTP_COLLECTION,
      purpose: OTP_PURPOSE.SIGNIN,
      key: email,
      uid: null,
      email,
      code,
    });

    if (!result.ok) {
      return res.status(result.status).json({
        success: false,
        error: result.error,
      });
    }

    // ── 2. Tìm uid theo email (Firestore, không dùng Admin Auth) ─
    const uid = await findUidByEmail(db, email);
    if (!uid) {
      console.warn('[VerifySigninOTP] Không tìm thấy user cho %s trong users/', email);
      return res.status(404).json({
        success: false,
        error: 'Email này chưa được liên kết với tài khoản nào. '
             + 'Hãy tạo mã ghép đôi mới hoặc liên kết email trước.',
      });
    }

    // ── 3. Tạo custom token ─────────────────────────────────
    // TTL 1 giờ — client đổi thành ID token rồi dùng ngay.
    const customToken = await admin.auth().createCustomToken(uid, {
      purpose: 'signin',
    });

    console.log('[VerifySigninOTP] ✅ Đã cấp custom token cho uid=%s', uid);

    return res.status(200).json({
      success: true,
      customToken,
      uid,
      email,
    });
  } catch (err) {
    return sendError(res, err);
  }
};

