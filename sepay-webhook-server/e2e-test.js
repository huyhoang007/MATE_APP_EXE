// ============================================================
// e2e-test.js — Test end-to-end luồng thanh toán SePay (local)
//   1. Tạo đơn PENDING trong Firestore (giống PaymentService.createPremiumOrder)
//   2. POST payload webhook vào server local (giống SePay gọi)
//   3. Kiểm tra order.status === 'PAID' + couple.isPremium === true
//
// Chạy: node e2e-test.js
// Yêu cầu: server.js đang chạy ở port 3000 + .env có SEPAY_WEBHOOK_SECRET
// ============================================================

const http = require('http');
const fs = require('fs');
const { getDb, admin } = require('./firebase');

const PORT = process.env.PORT || 3000;
const SECRET = process.env.SEPAY_WEBHOOK_SECRET || 'COSTUMEEVENT';
const AMOUNT = 29000;
// Mã đơn hàng đúng format: CE + 6 ký tự (8 ký tự tổng) — giống PaymentService
const TRANSFER_CODE = 'CE' + Math.random().toString(36).substring(2, 8).toUpperCase().padEnd(6, 'X');

function postWebhook(payload) {
  return new Promise((resolve, reject) => {
    const data = JSON.stringify(payload);
    const req = http.request(
      { hostname: 'localhost', port: PORT, path: '/api/webhooks/sepay', method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data),
                   Authorization: `Apikey ${SECRET}` } },
      (res) => { let b = ''; res.on('data', c => b += c); res.on('end', () => resolve({ status: res.statusCode, body: b })); }
    );
    req.on('error', reject);
    req.write(data);
    req.end();
  });
}

const sleep = (ms) => new Promise(r => setTimeout(r, ms));

(async () => {
  const db = getDb();

  // ── Chuẩn bị: tạo couple test + order PENDING ─────────────
  const coupleRef = db.collection('couples').doc('E2E_TEST_COUPLE');
  await coupleRef.set({
    members: {}, isPremium: false, createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const orderRef = db.collection('orders').doc();
  await orderRef.set({
    userId: 'e2e-test-user',
    coupleId: 'E2E_TEST_COUPLE',
    type: 'premium',
    amount: AMOUNT,
    transferCode: TRANSFER_CODE,
    status: 'PENDING',
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log('1️⃣  Đã tạo order PENDING:', orderRef.id, '| code =', TRANSFER_CODE);

  // ── 2. Gửi webhook (như SePay) ────────────────────────────
  const payload = {
    id: 'E2E_TX_' + Date.now(),
    gateway: 'VietinBank',
    transactionDate: new Date().toISOString(),
    accountNumber: '96247COSTUMEEVENT',
    code: null,
    content: `CHUYEN KHOAN ${TRANSFER_CODE} THANH TOAN PREMIUM`,
    transferType: 'in',
    transferAmount: AMOUNT,
    accumulated: AMOUNT,
    subAccount: null,
    referenceCode: 'FT' + Date.now(),
    description: 'E2E test',
  };
  const res = await postWebhook(payload);
  console.log('2️⃣  Webhook response:', res.status, res.body);

  // ── 3. Verify ──────────────────────────────────────────────
  await sleep(1200);
  const orderSnap = await orderRef.get();
  const order = orderSnap.data();
  const coupleSnap = await coupleRef.get();
  const couple = coupleSnap.data();

  console.log('\n──────── KẾT QUẢ ────────');
  console.log('order.status      =', order.status);
  console.log('order.paidAmount  =', order.paidAmount);
  console.log('order.transactionId=', order.transactionId);
  console.log('couple.isPremium  =', couple.isPremium);
  console.log('couple.premiumExpiresAt =', couple.premiumExpiresAt
    ? couple.premiumExpiresAt.toDate().toISOString() : null);

  // ── 4. Test idempotency: gửi lại cùng payload ─────────────
  const res2 = await postWebhook(payload);
  console.log('\n3️⃣  Gửi lại cùng giao dịch (idempotency):', res2.status, res2.body);

  // ── 5. Test thiếu tiền ─────────────────────────────────────
  const payload3 = { ...payload, id: 'E2E_TX_LOW_' + Date.now(), transferAmount: 1000,
                     content: `CHUYEN KHOAN ${TRANSFER_CODE} THIEU TIEN` };
  const res3 = await postWebhook(payload3);
  console.log('4️⃣  Webhook thiếu tiền:', res3.status, res3.body);

  // ── 6. Test transferType = out ─────────────────────────────
  const payload4 = { ...payload, id: 'E2E_TX_OUT_' + Date.now(), transferType: 'out' };
  const res4 = await postWebhook(payload4);
  console.log('5️⃣  Webhook transferType=out:', res4.status, res4.body);

  // ── 7. Test sai secret ─────────────────────────────────────
  const res5 = await new Promise((resolve, reject) => {
    const data = JSON.stringify(payload);
    const req = http.request(
      { hostname: 'localhost', port: PORT, path: '/api/webhooks/sepay', method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data),
                   Authorization: 'Apikey WRONG_SECRET' } },
      (r) => { let b=''; r.on('data', c=>b+=c); r.on('end', ()=>resolve({status:r.statusCode, body:b})); }
    );
    req.on('error', reject); req.write(data); req.end();
  });
  console.log('6️⃣  Sai secret:', res5.status, res5.body);

  // ── Cleanup ────────────────────────────────────────────────
  await orderRef.delete();
  await coupleRef.delete();
  console.log('\n🧹 Đã dọn dữ liệu test.');

  const pass = order.status === 'PAID' && couple.isPremium === true;
  console.log(pass ? '\n✅ E2E PASS' : '\n❌ E2E FAIL');
  process.exitCode = pass ? 0 : 1;
})();
