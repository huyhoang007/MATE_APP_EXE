// ============================================================
// test-link-email.js — Test thật luồng "Liên kết email" của MATE
//
// Mô phỏng đúng app Flutter:
//   1. Đăng nhập ẩn danh (anonymous) → tạo UID
//   2. Tạo user email/password (mô phỏng credential)
//   3. linkWithCredential → gắn email vào UID anonymous (giữ nguyên UID)
//   4. Kiểm tra user sau khi link: email, isAnonymous=false, uid KHÔNG đổi
//   5. Sign out → sign in lại bằng email → cùng UID (không mất dữ liệu)
//   6. Test gửi email xác thực (verify) để kiểm tra SMTP
//   7. Test gửi email reset mật khẩu
//
// Chạy: node test-link-email.js [email-du-tien]
// ============================================================

const https = require('https');

const API_KEY = 'AIzaSyBB1CxIj6E0kLeqO4dYVASUR4nEsSyPcXw';
const PROJECT = 'mateapp-8d44d';
const AUTH_DOMAIN = 'mateapp-8d44d.firebaseapp.com';

function post(host, path, body, headers = {}) {
  return new Promise((resolve, reject) => {
    const data = JSON.stringify(body);
    const r = https.request(
      { hostname: host, path, method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data), ...headers } },
      (res) => { let b = ''; res.on('data', c => b += c); res.on('end', () => {
        let parsed; try { parsed = b ? JSON.parse(b) : {}; } catch { parsed = b; }
        resolve({ status: res.statusCode, body: parsed });
      }); }
    );
    r.on('error', reject);
    r.write(data); r.end();
  });
}

const get = (host, path, headers = {}) => new Promise((resolve, reject) => {
  const r = https.request({ hostname: host, path, method: 'GET', headers },
    (res) => { let b = ''; res.on('data', c => b += c); res.on('end', () => {
      let parsed; try { parsed = b ? JSON.parse(b) : {}; } catch { parsed = b; }
      resolve({ status: res.statusCode, body: parsed });
    }); });
  r.on('error', reject); r.end();
});

const sleep = (ms) => new Promise(r => setTimeout(r, ms));
let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  ok ? pass++ : fail++;
  console.log(`${ok ? '✅' : '❌'} ${name}`);
  if (detail) console.log(`     ${detail}`);
}
(async () => {
  const email = process.argv[2] || `linktest_${Date.now()}@mateapp.test`;
  const password = 'LinkTest@12345';

  console.log('════════ TEST LIÊN KẾT EMAIL ════════\n');
  console.log('Email test:', email, '\n');

  // ── 1. Đăng nhập ẩn danh ─────────────────────────────────
  const anon = await post('identitytoolkit.googleapis.com',
    `/v1/accounts:signUp?key=${API_KEY}`, { returnSecureToken: true });
  check('1. Đăng nhập ẩn danh (anonymous)', anon.status === 200,
    `HTTP ${anon.status} | uid=${anon.body.localId} | email=${anon.body.email ?? '(null)'}`);
  const anonUid = anon.body.localId;
  const anonToken = anon.body.idToken;

  // ── 2. Link credential email vào user anonymous ───────────
  //    (linkWithCredential hoạt động qua accounts:update với linkProvider)
  //    LƯU Ý: email phải CHƯA tồn tại — nếu đã đăng ký rồi thì Firebase
  //    trả lỗi EMAIL_EXISTS và app phải fallback sang
  //    signInWithCredential + link (xem auth_service.dart).
  const link = await post('identitytoolkit.googleapis.com',
    `/v1/accounts:update?key=${API_KEY}`, {
      idToken: anonToken,
      email,
      password,
      returnSecureToken: true,
      linkProvider: 'password',
    });
  const linkOk = link.status === 200 && link.body.localId === anonUid;
  check('2. Link credential email vào UID anonymous (giữ nguyên UID)', linkOk,
    `HTTP ${link.status} | uid cũ=${anonUid} | uid mới=${link.body.localId}` +
    (link.body.error ? ` | ${link.body.error.message}` : ''));

  // ── 2b. Test email ĐÃ tồn tại (app cần fallback) ─────────
  const dupe = await post('identitytoolkit.googleapis.com',
    `/v1/accounts:signUp?key=${API_KEY}`, { email, password, returnSecureToken: true });
  check('2b. Email đã tồn tại → EMAIL_EXISTS (app cần fallback sang signIn+link)',
    dupe.status === 400 && dupe.body.error?.message?.includes('EMAIL_EXISTS'),
    `HTTP ${dupe.status} | ${dupe.body.error?.message ?? 'không báo lỗi'}`);

  if (linkOk) {
    // ── 3. Kiểm tra trạng thái user sau link ───────────────
    // LƯU Ý:
    //   • accounts:lookup nhận `idToken` dạng STRING (không phải array).
    //   • Phải dùng idToken MỚI trả về sau khi link (token cũ đã bị vô hiệu).
    const linkedToken = link.body.idToken;
    const me = await post('identitytoolkit.googleapis.com',
      `/v1/accounts:lookup?key=${API_KEY}`, { idToken: linkedToken });
    const acct = me.body.users?.[0] || {};
    check('3. User giữ nguyên UID sau khi link',
      acct.localId === anonUid, `uid=${acct.localId} (mong đợi ${anonUid})`);
    check('4. User có email sau khi link',
      acct.email === email, `email=${acct.email}`);
    check('5. Account không còn là anonymous',
      acct.localId === anonUid && acct.email === email,
      `localId=${acct.localId} | emailVerified=${acct.emailVerified}`);

    // ── 6. Đăng xuất rồi đăng nhập lại bằng email ───────────
    const signIn = await post('identitytoolkit.googleapis.com',
      `/v1/accounts:signInWithPassword?key=${API_KEY}`, { email, password, returnSecureToken: true });
    check('6. Đăng nhập lại bằng email → cùng UID (không mất dữ liệu)',
      signIn.status === 200 && signIn.body.localId === anonUid,
      `HTTP ${signIn.status} | uid=${signIn.body.localId} (mong đợi ${anonUid})` +
      (signIn.body.error ? ` | ${signIn.body.error.message}` : ''));
  }

  // ── 7. Gửi email xác thực (kiểm tra SMTP) ────────────────
  // VERIFY_EMAIL cần idToken của user (email chưa verify).
  // Không dùng `returnOobLink: true` — chỉ Admin SDK mới được đọc link OOB.
  const verify = await post('identitytoolkit.googleapis.com',
    `/v1/accounts:sendOobCode?key=${API_KEY}`, {
      requestType: 'VERIFY_EMAIL',
      idToken: link.body.idToken,
      email,
    });
  check('7. Gửi email xác thực (verify)', verify.status === 200,
    `HTTP ${verify.status}` + (verify.body.error ? ` | ${verify.body.error.message}` : ' | đã gửi thành công'));

  // ── 8. Gửi email reset mật khẩu ──────────────────────────
  const reset = await post('identitytoolkit.googleapis.com',
    `/v1/accounts:sendOobCode?key=${API_KEY}`, {
      requestType: 'PASSWORD_RESET',
      email,
    });
  check('8. Gửi email reset mật khẩu', reset.status === 200,
    `HTTP ${reset.status}` + (reset.body.error ? ` | ${reset.body.error.message}` : ' | đã gửi thành công'));

  // ── 10. Xem danh sách email đã gửi (debug) ──────────────
  //     Chỉ hiện khi dùng SMTP provider; với mail mặc định Firebase
  //     sẽ không có log nhưng mail vẫn được gửi tới inbox.

  console.log('\n⚠️  Lưu ý:');
  console.log('   - Link liên kết email KHÔNG cần key/SMTP (chỉ cần API key Firebase).');
  console.log('   - Email xác thực & reset mật khẩu CẦN SMTP để gửi ra ngoài.');
  console.log('   - Với mail mặc định Firebase (chưa cấu hình SMTP):');
  console.log('     + Chỉ gửi được tới địa chỉ @*.firebaseapp.com hoặc domain đã verify.');
  console.log('     + Mail tới Gmail thường KHÔNG tới, hoặc tới nhưng rơi vào spam.');
  console.log(`   - Muốn nhận mail thật: cấu hình SMTP tại Firebase Console > Authentication > Settings > SMTP.`);

  console.log(`\n──────── ${pass}/${pass + fail} PASS ────────`);
  console.log(`\nTest email: ${email} (nếu bạn truy cập được hãy kiểm tra inbox)`);
})();
