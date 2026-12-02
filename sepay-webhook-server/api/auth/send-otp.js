// ============================================================
// POST /api/auth/send-otp
//
// Gửi mã OTP 6 chữ số về email để xác thực khi liên kết tài khoản.
//
// Flow:
//   1. Client gửi Firebase ID token (Authorization: Bearer <token>)
//      → server verify bằng Admin SDK → lấy uid chính xác.
//   2. Kiểm tra email hợp lệ.
//   3. Rate-limit: tối đa MAX_SEND_PER_HOUR lần / 1 giờ / 1 uid.
//   4. Sinh mã 6 số, lưu HASH vào Firestore (collection `email_link_otps`).
//   5. Gửi mail qua Gmail SMTP (lib/smtp.js).
//
// Response: { success: true, expiresInMinutes, maskedEmail }
// ============================================================

const { getDb } = require('../../firebase');
const { sendOtpMail } = require('../../lib/smtp');
const { applyCors, handlePreflight } = require('../../lib/cors');
const {
  OTP_COLLECTION,
  OTP_PURPOSE,
  OTP_TTL_MINUTES,
  MAX_SEND_PER_HOUR,
  normalizeEmail,
  generateCode,
  isValidEmail,
  requireUid,
  checkSendRate,
  saveOtpCode,
  sendError,
} = require('../../lib/authApi');

/** Che bớt email khi trả về: ho***@gmail.com */
function maskEmail(email) {
  const [name, domain] = String(email).split('@');
  if (!domain) return '***';
  const visible = name.slice(0, 2);
  return `${visible}${'*'.repeat(Math.max(name.length - 2, 1))}@${domain}`;
}

module.exports = async function sendOtpHandler(req, res) {
  applyCors(res);
  if (req.method === 'OPTIONS') return handlePreflight(req, res);
  try {
    // ── 1. Xác thực Firebase ID token → uid ─────────────────
    const uid = await requireUid(req);

    // ── 2. Validate email ────────────────────────────────────
    const email = normalizeEmail(req.body?.email);
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        error: 'Email không hợp lệ. Vui lòng kiểm tra lại địa chỉ.',
      });
    }

    const db = getDb();

    // ── 3. Rate-limit ────────────────────────────────────────
    await checkSendRate(db, uid);

    // ── 4. Sinh mã + lưu hash ───────────────────────────────
    const code = generateCode();
    await saveOtpCode(db, {
      collection: OTP_COLLECTION,
      purpose: OTP_PURPOSE.LINK,
      key: uid,
      uid,
      email,
      code,
    });

    // ── 5. Gửi mail ──────────────────────────────────────────
    await sendOtpMail({
      to: email,
      code,
      minutes: OTP_TTL_MINUTES,
      appName: process.env.SMTP_FROM_NAME || 'MATE',
    });

    console.log(
      '[SendOTP] ✅ uid=%s → %s (còn %s lần/giờ)',
      uid,
      maskEmail(email),
      MAX_SEND_PER_HOUR - 1,
    );

    return res.status(200).json({
      success: true,
      expiresInMinutes: OTP_TTL_MINUTES,
      maskedEmail: maskEmail(email),
    });
  } catch (err) {
    return sendError(res, err);
  }
};
