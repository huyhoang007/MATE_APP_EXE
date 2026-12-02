// ============================================================
// test-webhook.js — Script test webhook cục bộ
// Chạy: node test-webhook.js
// (Phải start server trước: npm run dev)
// ============================================================

const http = require('http');

const WEBHOOK_SECRET = process.env.SEPAY_WEBHOOK_SECRET || 'COSTUMEEVENT';
const PORT = process.env.PORT || 3000;

// Payload mẫu từ SePay
const payload = JSON.stringify({
  id: 'SEPAY_TX_' + Date.now(),
  gateway: 'VietinBank',
  transactionDate: new Date().toISOString(),
  accountNumber: '96247COSTUMEEVENT',
  code: null,
  content: 'CHUYEN KHOAN CE' + Math.random().toString(36).substring(2, 8).toUpperCase() + ' THANH TOAN PREMIUM',
  transferType: 'in',
  transferAmount: 29000,
  accumulated: 29000,
  subAccount: null,
  referenceCode: 'FT' + Date.now(),
  description: 'Test webhook từ MATE',
});

const options = {
  hostname: 'localhost',
  port: PORT,
  path: '/api/webhooks/sepay',
  method: 'POST',
  headers: {
    'Content-Type': 'application/json',
    'Content-Length': Buffer.byteLength(payload),
    'Authorization': `Apikey ${WEBHOOK_SECRET}`,
  },
};

console.log('📡 Gửi test webhook tới localhost:' + PORT);
console.log('Payload:', JSON.parse(payload));

const req = http.request(options, (res) => {
  let data = '';
  res.on('data', (chunk) => { data += chunk; });
  res.on('end', () => {
    console.log('\n✅ Response status:', res.statusCode);
    console.log('Response body:', JSON.parse(data));
  });
});

req.on('error', (e) => {
  console.error('❌ Lỗi kết nối:', e.message);
  console.error('Hãy chắc server đang chạy: npm run dev');
});

req.write(payload);
req.end();
