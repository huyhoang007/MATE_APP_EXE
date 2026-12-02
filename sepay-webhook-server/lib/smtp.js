// ============================================================
// lib/smtp.js — Gửi email qua SMTP (Gmail App Password)
// ============================================================
//
// MATE dùng Gmail làm sender cho:
//   1. Mã OTP xác thực khi liên kết tài khoản ẩn danh → Email
//   2. (Tùy chọn) Email xác minh / Quên mật khẩu của Firebase Auth
//
// Cấu hình qua env (KHÔNG commit):
//   SMTP_HOST=smtp.gmail.com
//   SMTP_PORT=587
//   SMTP_USER=hoangbui317000@gmail.com
//   SMTP_PASS=<App Password 16 ký tự>
//   SMTP_FROM_NAME=MATE
// ============================================================

const nodemailer = require('nodemailer');

let _transporter = null;

function getTransporter() {
  if (_transporter) return _transporter;

  const user = process.env.SMTP_USER || process.env.GMAIL_USER;
  const pass = process.env.SMTP_PASS || process.env.GMAIL_APP_PASSWORD;

  if (!user || !pass) {
    throw new Error(
      'Thiếu cấu hình SMTP. Set SMTP_USER và SMTP_PASS (App Password của Gmail).',
    );
  }

  const host = process.env.SMTP_HOST || 'smtp.gmail.com';
  const port = Number(process.env.SMTP_PORT || 587);

  _transporter = nodemailer.createTransport({
    host,
    port,
    secure: port === 465, // 465 = SSL trực tiếp, 587 = STARTTLS
    auth: { user, pass },
    pool: true,
    maxConnections: 3,
  });

  return _transporter;
}

/**
 * Gửi email chứa mã OTP 6 chữ số.
 * @param {{to: string, code: string, minutes: number, appName?: string,
 *          title?: string, subtitle?: string}} opts
 */
async function sendOtpMail({
  to,
  code,
  minutes,
  appName = 'MATE',
  title = 'Mã xác thực',
  subtitle = 'Mã xác thực liên kết tài khoản',
}) {
  const transporter = getTransporter();
  const fromName = process.env.SMTP_FROM_NAME || appName;
  const from = process.env.SMTP_FROM
    ? `"${fromName}" <${process.env.SMTP_FROM}>`
    : `"${fromName}" <${process.env.SMTP_USER || process.env.GMAIL_USER}>`;

  await transporter.sendMail({
    from,
    to,
    subject: `[${appName}] ${title} ${code} (hết hạn sau ${minutes} phút)`,
    text: [
      `Xin chào!`,
      ``,
      `${title} của bạn với ${appName} là:`,
      ``,
      `    ${code}`,
      ``,
      `Mã này có hiệu lực trong ${minutes} phút.`,
      `Nếu bạn không yêu cầu liên kết tài khoản, hãy bỏ qua email này.`,
    ].join('\n'),
    html: `
      <div style="font-family:-apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;max-width:480px;margin:0 auto;padding:24px">
        <h2 style="margin:0 0 4px;color:#E91E63">${appName}</h2>
        <p style="margin:0 0 20px;color:#8B5E6B;font-size:14px">${subtitle}</p>
        <div style="background:#FFF0F5;border:1px solid #F8BBD0;border-radius:16px;padding:28px;text-align:center">
          <div style="font-size:38px;font-weight:800;letter-spacing:10px;color:#C2185B;font-family:monospace">${code}</div>
        </div>
        <p style="margin:20px 0 0;color:#8B5E6B;font-size:13px;line-height:1.6">
          Mã này có hiệu lực trong <b>${minutes} phút</b>.<br/>
          Nếu bạn không yêu cầu liên kết tài khoản, hãy bỏ qua email này.
        </p>
      </div>
    `,
  });
}

module.exports = { getTransporter, sendOtpMail };
