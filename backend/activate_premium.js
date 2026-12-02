// ============================================================
// MATE — Script bật Premium thủ công (dùng khi KHÔNG có webhook).
//
// Dành cho:
//   • Test nhanh trong môi trường dev (bật Premium cho cặp để test UI).
//   • Xử lý đơn đã thanh toán thật nhưng webhook chưa chạy.
//
// ⚠️  Script này bypass hoàn toàn Firestore Rules (dùng Admin SDK)
//     ⇒ chỉ chạy thủ công, KHÔNG expose ra internet.
//
// CHẠY:
//   node activate_premium.js <coupleCode>
//   node activate_premium.js --list
// ============================================================

require('dotenv').config();
const admin = require('firebase-admin');

const serviceAccount = require(
  process.env.GOOGLE_APPLICATION_CREDENTIALS || './serviceAccountKey.json'
);

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
  projectId: process.env.FIREBASE_PROJECT_ID || 'mateapp-8d44d',
});

const db = admin.firestore();

async function main() {
  const args = process.argv.slice(2);

  // --list: liệt kê các cặp + trạng thái premium.
  if (args[0] === '--list') {
    const snap = await db.collection('couples').get();
    console.log('Mã cặp đôi          | Premium | Tên thành viên');
    console.log('--------------------|---------|----------------');
    snap.forEach((doc) => {
      const d = doc.data();
      const names = Object.values(d.members || {})
        .map((m) => (m && m.name) || '?')
        .join(', ');
      console.log(
        `${doc.id.padEnd(20)} | ${String(!!d.isPremium).padEnd(7)} | ${names}`
      );
    });
    return;
  }

  const coupleCode = args[0];
  if (!coupleCode) {
    console.error('Cách dùng:');
    console.error('  node activate_premium.js <coupleCode>   # bật Premium');
    console.error('  node activate_premium.js --list          # liệt kê cặp đôi');
    process.exit(1);
  }

  const coupleRef = db.collection('couples').doc(coupleCode.toUpperCase());
  const snap = await coupleRef.get();

  if (!snap.exists) {
    console.error(`❌ Không tìm thấy cặp đôi "${coupleCode}"`);
    process.exit(1);
  }

  // [THỜI HẠN] Ghi `premiumExpiresAt` = +30 ngày (gói mặc định theo tháng).
  // Client dùng field này để biết gói hết hạn lúc nào.
  const expiresAt = new Date();
  expiresAt.setDate(expiresAt.getDate() + 30);

  await coupleRef.update({
    isPremium: true,
    premiumActivatedAt: admin.firestore.FieldValue.serverTimestamp(),
    premiumExpiresAt: admin.firestore.Timestamp.fromDate(expiresAt),
  });

  console.log(
    `✅ Đã bật Premium cho cặp đôi "${coupleCode.toUpperCase()}" (hết hạn ${expiresAt.toISOString()})`
  );
}

main()
  .then(() => process.exit(0))
  .catch((e) => {
    console.error('❌ Lỗi:', e);
    process.exit(1);
  });
