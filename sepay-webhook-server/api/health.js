// ============================================================
// GET /health — Kiểm tra tình trạng server + Firebase credential
//
// Dùng để:
//   1. Xác nhận webhook đã deploy thành công trên Vercel
//   2. Kiểm tra biến môi trường (env) đã set đầy đủ chưa
//      mà KHÔNG cần gửi giao dịch thật
// ============================================================

const { getDb } = require('../firebase');
const { applyCors, handlePreflight } = require('../lib/cors');

module.exports = async function healthHandler(req, res) {
  applyCors(res);
  if (req.method === 'OPTIONS') return handlePreflight(req, res);
  const checks = {
    service: 'MATE SePay Webhook Server',
    status: 'ok',
    env: process.env.NODE_ENV || 'development',
    timestamp: new Date().toISOString(),
    config: {
      hasWebhookSecret: !!process.env.SEPAY_WEBHOOK_SECRET,
      hasFirebaseCredential: !!(
        process.env.FIREBASE_SERVICE_ACCOUNT_JSON ||
        process.env.GOOGLE_APPLICATION_CREDENTIALS ||
        process.env.FIREBASE_SERVICE_ACCOUNT_FILE
      ),
      hasSmtp: !!(
        (process.env.SMTP_USER || process.env.GMAIL_USER) &&
        (process.env.SMTP_PASS || process.env.GMAIL_APP_PASSWORD)
      ),
      smtpUser: process.env.SMTP_USER || process.env.GMAIL_USER || null,
      vaAccount: process.env.SEPAY_VA_ACCOUNT || null,
      bankCode: process.env.SEPAY_BANK_CODE || null,
    },
  };

  // Thử kết nối Firestore để chắc chắn credential hợp lệ
  try {
    const db = getDb();
    await db.collection('orders').limit(1).get();
    checks.firestore = 'connected';
  } catch (e) {
    checks.firestore = 'error';
    checks.error = e.message;
    // Vẫn trả 200 (server sống) nhưng báo lỗi rõ ràng
    return res.status(200).json(checks);
  }

  return res.status(200).json(checks);
};
