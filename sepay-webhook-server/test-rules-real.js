// ============================================================
// test-rules-real.js — Test rules thật bằng Firebase Auth + Firestore REST
//
// 1. Tạo user test qua Identity Toolkit REST (signUp)
// 2. Lấy idToken
// 3. Gọi Firestore REST với idToken → rules được enforce thật
//
// Chạy: node test-rules-real.js
// ============================================================

const https = require('https');

const API_KEY = 'AIzaSyBB1CxIj6E0kLeqO4dYVASUR4nEsSyPcXw'; // web api key
const PROJECT = 'mateapp-8d44d';

function req(method, host, path, body, headers = {}) {
  return new Promise((resolve, reject) => {
    const data = body ? JSON.stringify(body) : null;
    const r = https.request(
      { hostname: host, path, method,
        headers: { 'Content-Type': 'application/json', ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}), ...headers } },
      (res) => { let b = ''; res.on('data', c => b += c); res.on('end', () => {
        let parsed; try { parsed = b ? JSON.parse(b) : {}; } catch { parsed = b; }
        resolve({ status: res.statusCode, body: parsed });
      }); }
    );
    r.on('error', reject);
    if (data) r.write(data);
    r.end();
  });
}

const sleep = (ms) => new Promise(r => setTimeout(r, ms));

(async () => {
  const email = `ruletest_${Date.now()}@mateapp.test`;
  const password = 'RuleTest@12345';

  // ── 1. Tạo user ──────────────────────────────────────────
  const signUp = await req('POST', 'identitytoolkit.googleapis.com',
    `/v1/accounts:signUp?key=${API_KEY}`,
    { email, password, returnSecureToken: true });

  if (signUp.status !== 200) {
    console.log('❌ Không tạo được user test:', JSON.stringify(signUp.body).substring(0, 300));
    process.exit(1);
  }
  const uid = signUp.body.localId;
  const idToken = signUp.body.idToken;
  console.log('✅ Đã tạo user test:', email, '| uid =', uid);

  const docBase = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
  const auth = { Authorization: 'Bearer ' + idToken };

  const cases = [
    {
      name: 'Tạo đơn PENDING (userId = chính mình)',
      expect: 'ALLOW',
      run: () => req('POST', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders?documentId=RT_ORDER_1`, {
        fields: {
          userId: { stringValue: uid },
          coupleId: { stringValue: 'RT_COUPLE' },
          type: { stringValue: 'premium' },
          amount: { integerValue: '29000' },
          transferCode: { stringValue: 'CEABC123' },
          status: { stringValue: 'PENDING' },
        },
      }, auth),
    },
    {
      name: 'Tạo đơn status=PAID (gian lận) → phải DENY',
      expect: 'DENY',
      run: () => req('POST', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders?documentId=RT_ORDER_2`, {
        fields: {
          userId: { stringValue: uid },
          coupleId: { stringValue: 'RT_COUPLE' },
          type: { stringValue: 'premium' },
          amount: { integerValue: '29000' },
          transferCode: { stringValue: 'CEABC124' },
          status: { stringValue: 'PAID' },
        },
      }, auth),
    },
    {
      name: 'Tạo đơn userId = người khác → phải DENY',
      expect: 'DENY',
      run: () => req('POST', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders?documentId=RT_ORDER_3`, {
        fields: {
          userId: { stringValue: 'someone-else' },
          coupleId: { stringValue: 'RT_COUPLE' },
          type: { stringValue: 'premium' },
          amount: { integerValue: '29000' },
          transferCode: { stringValue: 'CEABC125' },
          status: { stringValue: 'PENDING' },
        },
      }, auth),
    },
    {
      name: 'Đọc đơn của chính mình → ALLOW',
      expect: 'ALLOW',
      run: () => req('GET', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders/RT_ORDER_1`, null, auth),
    },
    {
      name: 'Client tự update status → PAID (gian lận) → phải DENY',
      expect: 'DENY',
      run: () => req('PATCH', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders/RT_ORDER_1?updateMask.fieldPaths=status`, {
        fields: { status: { stringValue: 'PAID' } },
      }, auth),
    },
    {
      name: 'Client hủy đơn PENDING → CANCELLED → ALLOW',
      expect: 'ALLOW',
      run: () => req('PATCH', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders/RT_ORDER_1?updateMask.fieldPaths=status`, {
        fields: { status: { stringValue: 'CANCELLED' } },
      }, auth),
    },
    {
      name: 'Ghi sepay_transactions từ client → phải DENY',
      expect: 'DENY',
      run: () => req('POST', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/sepay_transactions?documentId=RT_TX_1`, {
        fields: { orderId: { stringValue: 'RT_ORDER_1' } },
      }, auth),
    },
  ];

  let pass = 0, fail = 0;
  for (const c of cases) {
    const r = await c.run();
    const allowed = r.status >= 200 && r.status < 300;
    const result = allowed ? 'ALLOW' : 'DENY';
    const ok = result === c.expect;
    ok ? pass++ : fail++;
    console.log(`${ok ? '✅' : '❌'} ${c.name}`);
    console.log(`     mong đợi: ${c.expect} | thực tế: ${result} (HTTP ${r.status})`);
    if (!ok) console.log('     detail:', JSON.stringify(r.body).substring(0, 250));
    await sleep(200);
  }

  // ── Cleanup ──────────────────────────────────────────────
  await req('DELETE', 'firestore.googleapis.com', `/v1/projects/${PROJECT}/databases/(default)/documents/orders/RT_ORDER_1`, null, auth);
  await req('DELETE', 'identitytoolkit.googleapis.com', `/v1/accounts:delete?key=${API_KEY}`, { idToken }, {});
  console.log('\n🧹 Đã dọn dữ liệu & user test.');

  console.log(`\n──────── ${pass}/${cases.length} PASS ────────`);
  process.exitCode = fail === 0 ? 0 : 1;
})();
