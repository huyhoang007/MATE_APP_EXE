// ============================================================
// test-rules-orders.js — Test Firestore Rules cho luồng Premium
//
// Dùng Firebase Rules REST API (projects.test.ruleset) để mô phỏng
// client đã đăng nhập tạo/đọc đơn hàng — KHÔNG cần emulator.
//
// Chạy: node test-rules-orders.js
// ============================================================

const https = require('https');
const fs = require('fs');

const PROJECT = 'mateapp-8d44d';
const CFG = `${process.env.USERPROFILE}\\.config\\configstore\\firebase-tools.json`;

function getToken() {
  const cfg = JSON.parse(fs.readFileSync(CFG, 'utf8'));
  return cfg.tokens.access_token;
}

function api(method, path, body, token) {
  return new Promise((resolve, reject) => {
    const data = body ? JSON.stringify(body) : null;
    const req = https.request(
      { hostname: 'firebaserules.googleapis.com', path, method,
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json',
                   ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}) } },
      (res) => { let b = ''; res.on('data', c => b += c); res.on('end', () => {
        try { resolve({ status: res.statusCode, body: b ? JSON.parse(b) : {} }); }
        catch (e) { resolve({ status: res.statusCode, body: b }); }
      }); }
    );
    req.on('error', reject);
    if (data) req.write(data);
    req.end();
  });
}

const AUTH = { uid: 'test-uid-123', token: { email: 'test@example.com' } };

// Một "request" mô phỏng
function req(method, path, resource, auth = AUTH) {
  return {
    auth: auth,
    method,
    path,
    resource,
    time: new Date().toISOString(),
  };
}

(async () => {
  const token = getToken();

  // Lấy ruleset đang release
  const rel = await api('GET', `/v1/projects/${PROJECT}/releases/cloud.firestore`, null, token);
  const rulesetName = rel.body.rulesetName;
  console.log('Ruleset đang release:', rulesetName);
  console.log('');

  const cases = [
    {
      name: 'Tạo đơn PENDING với userId = chính mình',
      req: req('create', '/databases/(default)/documents/orders/ORDER1', {
        data: { userId: 'test-uid-123', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC123', status: 'PENDING' },
      }),
      expect: 'ALLOW',
    },
    {
      name: 'Tạo đơn với status=PAID (gian lận) → phải DENY',
      req: req('create', '/databases/(default)/documents/orders/ORDER2', {
        data: { userId: 'test-uid-123', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC124', status: 'PAID' },
      }),
      expect: 'DENY',
    },
    {
      name: 'Tạo đơn với userId của người khác → phải DENY',
      req: req('create', '/databases/(default)/documents/orders/ORDER3', {
        data: { userId: 'someone-else', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC125', status: 'PENDING' },
      }),
      expect: 'DENY',
    },
    {
      name: 'Đọc đơn của chính mình → ALLOW',
      req: req('get', '/databases/(default)/documents/orders/ORDER1', {
        data: { userId: 'test-uid-123', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC123', status: 'PENDING' },
      }),
      expect: 'ALLOW',
    },
    {
      name: 'Đọc đơn của người khác → phải DENY',
      req: req('get', '/databases/(default)/documents/orders/ORDER_OTHER', {
        data: { userId: 'other-uid', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC999', status: 'PENDING' },
      }),
      expect: 'DENY',
    },
    {
      name: 'Client tự update status → PAID (gian lận) → phải DENY',
      req: req('update', '/databases/(default)/documents/orders/ORDER1', {
        data: { userId: 'test-uid-123', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC123', status: 'PAID' },
      }),
      expect: 'DENY',
    },
    {
      name: 'Client hủy đơn PENDING → CANCELLED → ALLOW',
      req: req('update', '/databases/(default)/documents/orders/ORDER1', {
        data: { userId: 'test-uid-123', coupleId: 'C1', type: 'premium',
                amount: 29000, transferCode: 'CEABC123', status: 'CANCELLED' },
      }),
      expect: 'ALLOW',
    },
    {
      name: 'Ghi sepay_transactions từ client → phải DENY',
      req: req('create', '/databases/(default)/documents/sepay_transactions/TX1', {
        data: { orderId: 'ORDER1', transferCode: 'CEABC123' },
      }),
      expect: 'DENY',
    },
    {
      name: 'Truy cập collection không xác định → phải DENY',
      req: req('list', '/databases/(default)/documents/someRandomCollection', { data: {} }),
      expect: 'DENY',
    },
  ];

  let pass = 0, fail = 0;
  for (const c of cases) {
    const r = await api('POST', `/v1/projects/${PROJECT}/test:ruleset`, {
      test: { auth: c.req.auth, method: c.req.method, path: c.req.path,
              resource: c.req.resource, time: c.req.time },
      ruleset: rulesetName,
    }, token);

    const result = r.body.result?.result === 'ALLOW' ? 'ALLOW' : 'DENY';
    const ok = result === c.expect;
    ok ? pass++ : fail++;
    console.log(`${ok ? '✅' : '❌'} ${c.name}`);
    console.log(`     mong đợi: ${c.expect} | thực tế: ${result}`);
    if (!ok) console.log('     chi tiết:', JSON.stringify(r.body).substring(0, 300));
  }

  console.log(`\n──────── ${pass}/${cases.length} PASS ────────`);
  process.exitCode = fail === 0 ? 0 : 1;
})();
