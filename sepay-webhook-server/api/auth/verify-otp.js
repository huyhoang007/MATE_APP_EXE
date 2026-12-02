// ============================================================
// POST /api/auth/verify-otp
//
// Xác thực mã OTP mà user nhập từ email.
//
// Flow:
//   1. Client gửi Firebase ID token (Authorization: Bearer <token>)
//      → server verify bằng Admin SDK → lấy uid chính xác.
//   2. Kiểm tra email + mã OTP.
//   3. Mã đúng → xoá record OTP (mã dùng 1 lần) → trả `verified: true`.
//   4. Mã sai → tăng attempts, tối đa MAX_ATTEMPTS lần.
//
// Mã OTP chỉ chứng minh "user sở hữu email này".
// Client sau đó dùng `linkWithCredential(EmailAuthProvider.credential(...))`
// để gắn email vào UID ẩn danh — giữ nguyên UID & dữ liệu cặp đôi.
//
// Response: { success: true, verified: true, email }
// ============================================================

const { getDb } = require('../../firebase');
const { applyCors, handlePreflight } = require('../../lib/cors');
const {
  OTP_COLLECTION,
  OTP_PURPOSE,
  normalizeEmail,
  isValidEmail,
  requireUid,
  verifyOtpCode,
  sendError,
} = require('../../lib/authApi');

module.exports = async function verifyOtpHandler(req, res) {
  applyCors(res);
  if (req.method === 'OPTIONS') return handlePreflight(req, res);
  try {
    // ── 1. Xác thực Firebase ID token → uid ─────────────────
    const uid = await requireUid(req);

    // ── 2. Validate input ────────────────────────────────────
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

    // ── 3. Kiểm tra mã ──────────────────────────────────────
    const result = await verifyOtpCode(db, {
      collection: OTP_COLLECTION,
      purpose: OTP_PURPOSE.LINK,
      key: uid,
      uid,
      email,
      code,
    });

    if (!result.ok) {
      return res.status(result.status).json({
        success: false,
        error: result.error,
      });
    }

    console.log('[VerifyOTP] ✅ uid=%s xác thực email thành công', uid);

    return res.status(200).json({
      success: true,
      verified: true,
      email,
    });
  } catch (err) {
    return sendError(res, err);
  }
};
