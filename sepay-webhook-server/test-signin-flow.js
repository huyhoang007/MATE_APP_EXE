// ============================================================
// test-signin-flow.js — Test end-to-end luồng ĐĂNG NHẬP LẠI bằng OTP
//
// Mô phỏng app Flutter:
//   1. Tạo user email/password (giống hành động liên kết email)
//   2. POST /api/auth/send-signin-otp   (KHÔNG cần token)
//   3. Đọc mã OTP từ Firestore (brute-force, chỉ dùng trong test)
//   4. POST /api/auth/verify-signin-otp → nhận customToken
//   5. Đổi customToken → ID token → đăng nhập → kiểm tra đúng UID
//   6. Verify lại lần 2 → phải bị từ chối (mã dùng 1 lần)
//
// Chạy: node test-signin-flow.js [email] [base-url]
// ============================================================

const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '.env') });

const { getDb } = require('./firebase');
const { hashCode, OTP_PURPOSE } = require('./lib/authApi');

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

async function post(url, body, idToken) {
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

/** Brute-force mã OTP 6 số từ hash trong Firestore (chỉ dùng trong test). */
async function bruteForceOtp(email) {
  const db = getDb();
  const snap = await db.collection('signin_otps').doc(email).get();
  if (!snap.exists) return null;
  const data = snap.data();
  for (let i = 0; i < 1000000; i++) {
    const code = String(i).padStart(6, '0');
    if (hashCode(email, email, code, OTP_PURPOSE.SIGNIN) === data.codeHash) {
      return code;
    }
  }
  return null;
}

(async () => {
  console.log('══════ TEST ĐĂNG NHẬP LẠI BẰNG OTP ══════\n');
  console.log('Email:', EMAIL);
  console.log('Server:', BASE_URL, '\n');

  // ── 1. Đảm bảo có user email/password ─────────────────────
  const signup = await post(
    `https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=${API_KEY}`,
    { email: EMAIL, password: 'SigninTest@12345', returnSecureToken: true },
  );
  let uid = signup.body.localId;
  let created = signup.status === 200;

  if (!created) {
    // Đã tồn tại → lấy uid từ Firestore `users/{uid}` (nơi app lưu email).
    const db0 = getDb();
    const s = await db0.collection('users')
      .where('email', '==', EMAIL.toLowerCase()).limit(1).get();
    uid = s.empty ? null : s.docs[0].id;
    console.log('ℹ️  Email đã tồn tại, dùng tài khoản có sẵn. uid=', uid);
  } else {
    console.log('ℹ️  Đã tạo tài khoản mới. uid=', uid);
  }
  check('1. Có user email/password', !!uid, `uid=${uid}`);

  // ── 2. Gửi OTP đăng nhập (KHÔNG cần token) ────────────────
  const sent = await post(
    `${BASE_URL}/api/auth/send-signin-otp`,
    { email: EMAIL },
  );
  check('2. Gửi OTP đăng nhập', sent.status === 200 && sent.body.success === true,
    `HTTP ${sent.status} | ${sent.body.error || JSON.stringify(sent.body)}`);

  if (sent.status !== 200) {
    console.log('\n⛔ Dừng — không gửi được OTP.');
    process.exit(1);
  }

  // ── 3. Tìm mã OTP trong Firestore ─────────────────────────
  const code = await bruteForceOtp(EMAIL.toLowerCase());
  check('3. Mã OTP lưu (dạng hash) trong Firestore', !!code,
    code ? `mã = ${code}` : 'không tìm thấy');
  if (!code) {
    console.log('\n⛔ Dừng — không lấy được mã OTP.');
    process.exit(1);
  }

  // ── 4. Verify sai mã ───────────────────────────────────────
  const wrongCode = code.slice(0, 5) + (code[5] === '9' ? '8' : '9');
  const wrong = await post(
    `${BASE_URL}/api/auth/verify-signin-otp`,
    { email: EMAIL, code: wrongCode },
  );
  check('4. Verify sai mã → bị từ chối', wrong.status === 400,
    `HTTP ${wrong.status} | ${wrong.body.error || ''}`);

  // ── 5. Verify đúng mã → nhận custom token ─────────────────
  const verify = await post(
    `${BASE_URL}/api/auth/verify-signin-otp`,
    { email: EMAIL, code },
  );
  const customToken = verify.body.customToken;
  check('5. Verify đúng mã → trả customToken',
    verify.status === 200 && !!customToken,
    `HTTP ${verify.status} | uid=${verify.body.uid}`);
  if (!customToken) {
    console.log('\n⛔ Dừng — không có customToken.');
    process.exit(1);
  }

  // ── 6. Đổi customToken → ID token → đăng nhập ─────────────
  // Lưu ý: signInWithCustomToken KHÔNG trả `localId` — chỉ trả `idToken`.
  // → Phải decode payload của idToken để lấy uid.
  const exchange = await post(
    `https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=${API_KEY}`,
    { token: customToken, returnSecureToken: true },
  );
  const idToken = exchange.body.idToken;
  let signedInUid = null;
  if (idToken) {
    const payload = JSON.parse(
      Buffer.from(idToken.split('.')[1], 'base64').toString('utf8'),
    );
    signedInUid = payload.user_id || payload.sub;
  }
  check('6. signInWithCustomToken → đúng UID',
    exchange.status === 200 && signedInUid === uid,
    `HTTP ${exchange.status} | uid=${signedInUid} (mong đợi ${uid})` +
    (exchange.body.error ? ` | ${exchange.body.error.message}` : ''));

  // ── 7. Dùng lại mã cũ → bị từ chối ───────────────────────
  const reuse = await post(
    `${BASE_URL}/api/auth/verify-signin-otp`,
    { email: EMAIL, code },
  );
  check('7. Dùng lại mã cũ → bị từ chối', reuse.status === 400,
    `HTTP ${reuse.status} | ${reuse.body.error || ''}`);

  console.log(`\n──────── ${pass}/${pass + fail} PASS ────────`);
  process.exit(fail === 0 ? 0 : 1);
})().catch((e) => {
  console.error('❌ Lỗi:', e);
  process.exit(1);
});
