// ============================================================
// deploy-vercel.js — Helper: đóng gói secret + hướng dẫn deploy Vercel
//
// Chạy: node deploy-vercel.js
//
// Script này KHÔNG tự deploy (cần bạn đăng nhập Vercel).
// Nó chuẩn bị sẵn:
//   1. File .vercel.env.local — chứa các biến môi trường dạng key=value
//      để bạn copy sang Vercel Dashboard
//   2. In ra từng lệnh cần chạy
// ============================================================

const fs = require('fs');
const path = require('path');

const ROOT = __dirname;

function loadDotEnv() {
  const p = path.join(ROOT, '.env');
  if (!fs.existsSync(p)) return {};
  const out = {};
  for (const line of fs.readFileSync(p, 'utf8').split('\n')) {
    const t = line.trim();
    if (!t || t.startsWith('#')) continue;
    const i = t.indexOf('=');
    if (i === -1) continue;
    out[t.slice(0, i).trim()] = t.slice(i + 1).trim();
  }
  return out;
}

const env = loadDotEnv();
const keyFile = path.join(ROOT, 'serviceAccountKey.json');

if (!fs.existsSync(keyFile)) {
  console.error('❌ Thiếu serviceAccountKey.json — xem hướng dẫn tạo key trong README.');
  process.exit(1);
}
const saJson = fs.readFileSync(keyFile, 'utf8');

// ── Tạo .vercel.env.local (file local, KHÔNG commit) ──────────
const lines = [
  '# ============================================================',
  '# MATE SePay Webhook — biến môi trường cho Vercel',
  '# Copy TỪNG cặp key=value sang Vercel Dashboard → Settings → Env Vars',
  '# HOẶC dùng: vercel env add <KEY> < -- .vercel.env.local',
  '# ============================================================',
  '',
  `SEPAY_WEBHOOK_SECRET=${env.SEPAY_WEBHOOK_SECRET || 'COSTUMEEVENT'}`,
  `SEPAY_VA_ACCOUNT=${env.SEPAY_VA_ACCOUNT || '96247COSTUMEEVENT'}`,
  `SEPAY_BANK_CODE=${env.SEPAY_BANK_CODE || 'BIDV'}`,
  `SEPAY_VIETQR_BASE_URL=${env.SEPAY_VIETQR_BASE_URL || 'https://qr.sepay.vn/img'}`,
  'NODE_ENV=production',
  '',
  '# ----- SMTP (Gmail App Password) — gửi OTP xác thực -----',
  `SMTP_HOST=${env.SMTP_HOST || 'smtp.gmail.com'}`,
  `SMTP_PORT=${env.SMTP_PORT || '587'}`,
  `SMTP_USER=${env.SMTP_USER || ''}`,
  `SMTP_PASS=${env.SMTP_PASS || ''}`,
  `SMTP_FROM_NAME=${env.SMTP_FROM_NAME || 'MATE'}`,
  `SMTP_FROM=${env.SMTP_FROM || ''}`,
  '',
  '# ⚠️ QUAN TRỌNG: giá trị phải là JSON service account ĐÃ STRINGIFY (1 dòng)',
  `# Lấy từ: npx json -f serviceAccountKey.json (hoặc dùng file .vercel.env.json bên dưới)`,
  '',
];

const outFile = path.join(ROOT, '.vercel.env.local');
fs.writeFileSync(outFile, lines.join('\n'), 'utf8');

// Ghi riêng file JSON đã stringify 1 dòng (dễ copy/paste vào Vercel)
const oneLine = path.join(ROOT, '.vercel.env.json');
fs.writeFileSync(oneLine, 'FIREBASE_SERVICE_ACCOUNT_JSON=' + JSON.stringify(JSON.parse(saJson)) + '\n', 'utf8');

console.log('✅ Đã tạo:');
console.log('   .vercel.env.local   (biến môi trường thường)');
console.log('   .vercel.env.json    (FIREBASE_SERVICE_ACCOUNT_JSON stringify 1 dòng)');
console.log('');
console.log('📋 CÁC BƯỚC TIẾP THEO:');
console.log('');
console.log('  1) Đăng nhập Vercel:');
console.log('       vercel login');
console.log('');
console.log('  2) Deploy lần đầu (chọn "y" cho các câu hỏi):');
console.log('       vercel');
console.log('');
console.log('  3) Thêm biến môi trường cho từng môi trường (production):');
console.log('       vercel env add SEPAY_WEBHOOK_SECRET production');
console.log('       vercel env add SEPAY_VA_ACCOUNT production');
console.log('       vercel env add SEPAY_BANK_CODE production');
console.log('       vercel env add SEPAY_VIETQR_BASE_URL production');
console.log('       vercel env add FIREBASE_SERVICE_ACCOUNT_JSON production');
console.log('       vercel env add SMTP_USER production');
console.log('       vercel env add SMTP_PASS production');
console.log('       → Khi được hỏi giá trị, dán nội dung tương ứng từ .vercel.env.local / .vercel.env.json');
console.log('');
console.log('  4) Deploy production:');
console.log('       vercel --prod');
console.log('');
console.log('  5) Kiểm tra:');
console.log('       curl https://<your-project>.vercel.app/health');
console.log('       → phải trả về {"firestore":"connected", ...}');
console.log('');
console.log('  6) Vào https://my.sepay.vn → Webhook → URL:');
console.log('       https://<your-project>.vercel.app/api/webhooks/sepay');
console.log('       Secret: giống SEPAY_WEBHOOK_SECRET');
console.log('       Event: Giao dịch vào (transfer_in)');
