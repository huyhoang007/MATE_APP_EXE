// ============================================================
// POST /api/auth/send-signin-otp
//
// Gửi mã OTP để ĐĂNG NHẬP LẠI bằng email (không cần mật khẩu).
//
// Dùng khi user đã từng liên kết email nhưng đang ở máy mới /
// vừa xoá app → cần lấy lại tài khoản cũ (và cặp đôi cũ).
//
// KHÔNG yêu cầu Firebase ID token: user chưa đăng nhập nên chưa có token.
// Mã được lưu theo EMAIL (không theo uid) trong collection `signin_otps`.
//
// Rate-limit: tối đa MAX_SEND_PER_HOUR lần / 1 giờ / 1 email.
// ============================================================

const { getDb } = require('../../firebase');
const { sendOtpMail } = require('../../lib/smtp');
const { applyCors, handlePreflight } = require('../../lib/cors');
const {
  SIGNIN_OTP_COLLECTION,
  OTP_PURPOSE,
  OTP_TTL_MINUTES,
  MAX_SEND_PER_HOUR,
  normalizeEmail,
  generateCode,
  isValidEmail,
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

module.exports = async function sendSigninOtpHandler(req, res) {
  applyCors(res);
  if (req.method === 'OPTIONS') return handlePreflight(req, res);
  try {
    const email = normalizeEmail(req.body?.email);
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        error: 'Email không hợp lệ. Vui lòng kiểm tra lại địa chỉ.',
      });
    }

    const db = getDb();
    const key = email; // collection theo email
    const ref = db.collection(SIGNIN_OTP_COLLECTION).doc(key);
    const prev = await ref.get();
    const prevData = prev.data();

    // ── Rate-limit theo email ────────────────────────────────
    const sentAt = prevData?.sentAt?.toMillis || 0;
    const inWindow = sentAt && Date.now() - sentAt < 60 * 60 * 1000;
    if (inWindow && Number(prevData.sendCount || 0) >= MAX_SEND_PER_HOUR) {
      return res.status(429).json({
        success: false,
        error: 'Bạn đã yêu cầu quá nhiều mã xác thực. Vui lòng thử lại sau 1 giờ.',
      });
    }

    // ── Sinh mã + lưu hash ──────────────────────────────────
    const code = generateCode();
    await saveOtpCode(db, {
      collection: SIGNIN_OTP_COLLECTION,
      purpose: OTP_PURPOSE.SIGNIN,
      key,
      uid: null,
      email,
      code,
    });

    // ── Gửi mail ────────────────────────────────────────────
    await sendOtpMail({
      to: email,
      code,
      minutes: OTP_TTL_MINUTES,
      appName: process.env.SMTP_FROM_NAME || 'MATE',
      title: 'Mã đăng nhập',
      subtitle: 'Mã xác thực để đăng nhập lại tài khoản MATE',
    });

    console.log('[SendSigninOTP] ✅ %s (mã đăng nhập)', maskEmail(email));

    return res.status(200).json({
      success: true,
      expiresInMinutes: OTP_TTL_MINUTES,
      maskedEmail: maskEmail(email),
    });
  } catch (err) {
    return sendError(res, err);
  }
};
