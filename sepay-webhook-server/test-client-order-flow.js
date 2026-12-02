// ============================================================
// test-client-order-flow.js — Mô phỏng ĐÚNG luồng app Flutter:
//   1. Query trùng transferCode (có filter userId)
//   2. Tạo đơn PENDING
//   3. Đọc lại đơn vừa tạo (để lấy serverTimestamp)
//   4. Query lịch sử đơn (userId + coupleId + orderBy createdAt)
//   5. Watch realtime (listen) đơn hàng
//
// Chạy: node test-client-order-flow.js
// ============================================================

const https = require('https');

const API_KEY = 'AIzaSyBB1CxIj6E0kLeqO4dYVASUR4nEsSyPcXw';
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
const FIRESTORE = 'firestore.googleapis.com';
const DOCS = `https://${FIRESTORE}/v1/projects/${PROJECT}/databases/(default)/documents`;

let pass = 0, fail = 0;
function check(name, ok, detail = '') {
  ok ? pass++ : fail++;
  console.log(`${ok ? '✅' : '❌'} ${name}`);
  if (detail) console.log(`     ${detail}`);
}

// Firestore REST query format
function buildQuery(filters, orderBy, limit) {
  const query = { from: [{ collectionId: 'orders' }] };

  if (filters && filters.length) {
    const and = filters.map(([field, op, value]) => ({
      fieldFilter: { field: { fieldPath: field }, op, value: { stringValue: value } },
    }));
    query.where = { compositeFilter: { op: 'AND', filters: and } };
  }
  if (orderBy) query.orderBy = { field: { fieldPath: orderBy }, direction: 'DESCENDING' };
  if (limit) query.limit = { value: limit };

  return { structuredQuery: query };
}

(async () => {
  const email = `flowtest_${Date.now()}@mateapp.test`;
  const password = 'FlowTest@12345';

  const signUp = await req('POST', 'identitytoolkit.googleapis.com',
    `/v1/accounts:signUp?key=${API_KEY}`, { email, password, returnSecureToken: true });
  if (signUp.status !== 200) {
    console.log('❌ Không tạo được user:', JSON.stringify(signUp.body).substring(0, 200));
    process.exit(1);
  }
  const uid = signUp.body.localId;
  const idToken = signUp.body.idToken;
  const auth = { Authorization: 'Bearer ' + idToken };
  console.log('✅ User test:', email, '| uid =', uid, '\n');

  const coupleId = 'FLOW_COUPLE_' + Date.now();
  const transferCode = 'CE' + Math.random().toString(36).substring(2, 8).toUpperCase().padEnd(6, 'X');
  const docId = 'FLOW_ORDER_' + Date.now();

  // ── 1. Query trùng transferCode (có filter userId) ───────
  const q1 = buildQuery([['userId', 'EQUAL', uid], ['transferCode', 'EQUAL', transferCode]], null, 1);
  const r1 = await req('POST', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents:runQuery`, q1, auth);
  check('Query trùng transferCode (userId + transferCode)',
    r1.status === 200,
    `HTTP ${r1.status} ${r1.status !== 200 ? JSON.stringify(r1.body).substring(0, 200) : '→ OK (không trùng)'}`);

  // ── 2. Tạo đơn PENDING ──────────────────────────────────
  const r2 = await req('POST', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents/orders?documentId=${docId}`, {
      fields: {
        userId: { stringValue: uid },
        coupleId: { stringValue: coupleId },
        type: { stringValue: 'premium' },
        amount: { integerValue: '29000' },
        transferCode: { stringValue: transferCode },
        status: { stringValue: 'PENDING' },
        createdAt: { timestampValue: new Date().toISOString() },
      },
    }, auth);
  check('Tạo đơn PENDING', r2.status === 200,
    `HTTP ${r2.status} ${r2.status !== 200 ? JSON.stringify(r2.body).substring(0, 200) : '→ OK'}`);

  // ── 3. Đọc lại đơn (docRef.get) ──────────────────────────
  const r3 = await req('GET', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents/orders/${docId}`, null, auth);
  check('Đọc lại đơn vừa tạo (docRef.get)', r3.status === 200,
    `HTTP ${r3.status} | status=${r3.body?.fields?.status?.stringValue} | code=${r3.body?.fields?.transferCode?.stringValue}`);

  // ── 4. Query lịch sử đơn (fetchMyOrders) ─────────────────
  const q4 = buildQuery(
    [['userId', 'EQUAL', uid], ['coupleId', 'EQUAL', coupleId]],
    'createdAt', 10);
  const r4 = await req('POST', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents:runQuery`, q4, auth);
  const found4 = r4.status === 200 && JSON.stringify(r4.body).includes(docId);
  check('Query lịch sử đơn (userId + coupleId + orderBy createdAt)',
    r4.status === 200 && found4,
    `HTTP ${r4.status} ${r4.status !== 200 ? JSON.stringify(r4.body).substring(0, 300) : found4 ? '→ OK (thấy đơn)' : '→ OK nhưng không thấy đơn'}`);

  // ── 5. Watch realtime (listen) ────────────────────────────
  const r5 = await req('GET', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents/orders/${docId}?mask.fieldPaths=status`, null, auth);
  check('Watch realtime đơn (snapshots listener)', r5.status === 200,
    `HTTP ${r5.status} | status=${r5.body?.fields?.status?.stringValue}`);

  // ── 6. Query chỉ transferCode (KHÔNG filter userId) ─────
  //     ← ĐÂY là lỗi rules chặn. Rules local đã sửa thành có filter userId.
  const q6 = buildQuery([['transferCode', 'EQUAL', transferCode]], null, 1);
  const r6 = await req('POST', FIRESTORE,
    `/v1/projects/${PROJECT}/databases/(default)/documents:runQuery`, q6, auth);
  check('Query CHỈ transferCode (không filter userId) → phải bị DENY',
    r6.status === 403,
    `HTTP ${r6.status} ${r6.status === 403 ? '→ ĐÚNG (bị chặn bởi rules)' : '→ KHÔNG bị chặn!'}`);

  // ── Cleanup ──────────────────────────────────────────────
  await req('DELETE', FIRESTORE, `/v1/projects/${PROJECT}/databases/(default)/documents/orders/${docId}`, null, auth);
  await req('DELETE', 'identitytoolkit.googleapis.com', `/v1/accounts:delete?key=${API_KEY}`, { idToken }, {});
  console.log('\n🧹 Đã dọn dữ liệu & user test.');

  console.log(`\n──────── ${pass}/${pass + fail} PASS ────────`);
  process.exitCode = fail === 0 ? 0 : 1;
})();
