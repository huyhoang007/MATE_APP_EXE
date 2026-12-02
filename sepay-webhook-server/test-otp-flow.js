// ============================================================
// test-otp-flow.js — Test end-to-end luồng OTP xác thực email
//
// Mô phỏng đúng app Flutter:
//   1. Đăng nhập ẩn danh (anonymous) → lấy uid + idToken
//   2. POST /api/auth/send-otp   → server gửi mail OTP tới email
//   3. Đọc mã OTP từ Firestore (chỉ Admin SDK đọc được) — ở đây ta
//      "đánh cắp" mã để test tự động, trong app thật user đọc từ mail.
//   4. POST /api/auth/verify-otp → xác thực thành công
//   5. Thử verify lại lần 2 → phải bị từ chối (mã dùng 1 lần)
//
// Chạy: node test-otp-flow.js [email] [base-url]
// ============================================================

const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '.env') });

const { getDb } = require('./firebase');
const { hashCode } = require('./lib/authApi');

const EMAIL = process.argv[2] || 'hoangbui317000@gmail.com';
const BASE_URL = process.argv[3] || `http://localhost:${process.env.PORT || 3000}`;

const API_KEY = 'AIzaSyBB1CxIj6E0kLeqO4dYVASUR4nEsSyPcXw';

let pass = 0;
let fail = 0;
function check(name, ok, detail = '') {
  ok ? pass++ : fail++;
  console.log(`${ok ? '✅' : '❌'} ${name}`);
  if (detail) console.log(`     ${detail}`);
}

async function post(pathname, body, idToken) {
  // Cho phép truyền URL tuyệt đối (Firebase Identity Toolkit) hoặc
  // đường dẫn nội bộ server (sẽ nối với BASE_URL).
  const url = /^https?:\/\//i.test(pathname) ? pathname : `${BASE_URL}${pathname}`;

  const res = await fetch(url, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
    },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let parsed;
  try {
    parsed = text ? JSON.parse(text) : {};
  } catch {
    parsed = text;
  }
  return { status: res.status, body: parsed };
}

/**
 * Tìm mã OTP trong Firestore bằng cách brute-force 1 triệu mã 6 số
 * (chỉ dùng trong test, để tự động hoá — app thật đọc mã từ email).
 */
async function bruteForceOtp(uid, email) {
  const db = getDb();
  const snap = await db.collection('email_link_otps').doc(uid).get();
  if (!snap.exists) return null;
  const data = snap.data();
  for (let i = 0; i < 1000000; i++) {
    const code = String(i).padStart(6, '0');
    if (hashCode(uid, email, code) === data.codeHash) return code;
  }
  return null;
}

(async () => {
  console.log('════════════ TEST LUỒNG OTP ════════════\n');
  console.log('Email nhận OTP:', EMAIL);
  console.log('Server        :', BASE_URL, '\n');

  // ── 1. Đăng nhập ẩn danh ───────────────────────────────────
  const anon = await post(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
    { returnSecureToken: true },
  );
  const uid = anon.body.localId;
  const idToken = anon.body.idToken;
  check('1. Đăng nhập ẩn danh', anon.status === 200 && !!uid,
    `HTTP ${anon.status} | uid=${uid}`);

  // ── 2. Gửi OTP ─────────────────────────────────────────────
  const sent = await post('/api/auth/send-otp', { email: EMAIL }, idToken);
  check('2. Gửi OTP qua SMTP', sent.status === 200 && sent.body.success === true,
    `HTTP ${sent.status} | ${sent.body.error || JSON.stringify(sent.body)}`);

  if (sent.status !== 200) {
    console.log('\n⛔ Dừng — không gửi được OTP.');
    process.exit(1);
  }

  // ── 2b. Chặn request không có token ────────────────────────
  const noAuth = await post('/api/auth/send-otp', { email: EMAIL });
  check('2b. Chặn request thiếu Firebase ID token',
    noAuth.status === 401, `HTTP ${noAuth.status}`);

  // ── 3. Tìm mã OTP trong Firestore ─────────────────────────
  const code = await bruteForceOtp(uid, EMAIL.toLowerCase());
  check('3. Mã OTP đã lưu (dạng hash) trong Firestore', !!code,
    code ? `mã = ${code}` : 'không tìm thấy mã trong Firestore');

  if (!code) {
    console.log('\n⛔ Dừng — không lấy được mã OTP.');
    process.exit(1);
  }

  // ── 4. Verify sai mã ───────────────────────────────────────
  const wrong = await post('/api/auth/verify-otp',
    { email: EMAIL, code: '000000'.replace(code.slice(-1), code.slice(-1) === '9' ? '8' : '9') },
    idToken);
  check('4. Verify sai mã → bị từ chối',
    wrong.status === 400, `HTTP ${wrong.status} | ${wrong.body.error || ''}`);

  // ── 5. Verify đúng mã ─────────────────────────────────────
  const verify = await post('/api/auth/verify-otp',
    { email: EMAIL, code }, idToken);
  check('5. Verify đúng mã → thành công',
    verify.status === 200 && verify.body.verified === true,
    `HTTP ${verify.status} | ${verify.body.error || JSON.stringify(verify.body)}`);

  // ── 6. Verify lại (mã dùng 1 lần) ─────────────────────────
  const reuse = await post('/api/auth/verify-otp',
    { email: EMAIL, code }, idToken);
  check('6. Dùng lại mã cũ → bị từ chối',
    reuse.status === 400, `HTTP ${reuse.status} | ${reuse.body.error || ''}`);

  console.log(`\n──────── ${pass}/${pass + fail} PASS ────────`);
  console.log('\n📧 Kiểm tra hộp thư đến (và spam) của', EMAIL, 'để xem email OTP.');
  process.exit(fail === 0 ? 0 : 1);
})().catch((e) => {
  console.error('❌ Lỗi:', e);
  process.exit(1);
});
