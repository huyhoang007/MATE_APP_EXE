// ============================================================
// test_smtp.js — Kiểm tra cấu hình SMTP (gửi 1 email thử)
//
// KHÔNG hardcode App Password trong file này.
// Cấu hình được đọc từ `.env` (đã nằm trong .gitignore):
//   SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, SMTP_FROM
//
// Chạy: node test_smtp.js [email-nhan]
// ============================================================

require('dotenv').config();

const nodemailer = require('nodemailer');

const user = process.env.SMTP_USER;
const pass = process.env.SMTP_PASS;
const host = process.env.SMTP_HOST || 'smtp.gmail.com';
const port = Number(process.env.SMTP_PORT || 587);
const from = process.env.SMTP_FROM || user;
const to = process.argv[2] || user;

if (!user || !pass) {
  console.error(
    '❌ Thiếu SMTP_USER / SMTP_PASS.\n'
    + '   Hãy copy .env.example → .env và điền App Password.',
  );
  process.exit(1);
}

(async () => {
  const transporter = nodemailer.createTransport({
    host,
    port,
    secure: port === 465,
    auth: { user, pass },
  });

  try {
    await transporter.verify();
    console.log('✅ Kết nối SMTP OK  (host=%s port=%s user=%s)', host, port, user);

    const info = await transporter.sendMail({
      from: `"MATE" <${from}>`,
      to,
      subject: '[MATE] Test SMTP',
      text: 'SMTP Gmail hoat dong OK.',
    });
    console.log('✅ Đã gửi mail tới %s', to);
    console.log('   messageId: %s', info.messageId);
  } catch (e) {
    console.error('❌ FAIL:', e.message);
    process.exitCode = 1;
  }
})();
