// ============================================================
// MATE — SePay Webhook Server
//
// Nhận callback từ SePay khi người dùng chuyển khoản thành công và
// BẬT PREMIUM cho cặp đôi tương ứng.
//
// VÌ SAO CẦN FILE NÀY?
// --------------------
// Firestore Security Rules đã CHẶN client tự ghi `isPremium: true`:
//   couples/{code}: allow update ... && request.resource.data.isPremium
//                              == resource.data.isPremium
// ⇒ chỉ Admin SDK (bypass rules) mới bật được Premium.
//
// Do đó backend webhook là nơi DUY NHẤT kích hoạt Premium sau khi
// thanh toán thành công.
//
// FLOW:
//   1. Client tạo đơn  → orders/{orderId} (status=PENDING)
//   2. User quét QR VietQR → chuyển khoản
//   3. SePay gọi webhook → POST /webhook/sepay
//   4. Script đối chiếu đơn (theo transferCode) → đánh dấu PAID
//      + bật `isPremium: true` cho couples/{coupleId}
//
// CHẠY:
//   node sepay_webhook.js
//   (hoặc: npm run webhook)
//
// BIẾN MÔI TRƯỜNG:
//   GOOGLE_APPLICATION_CREDENTIALS  → path service account JSON
//   FIREBASE_PROJECT_ID             → mặc định 'mateapp-8d44d'
//   PORT                           → cổng server (mặc định 3000)
//   SEPAY_WEBHOOK_SECRET            → shared secret để xác thực webhook
// ============================================================

require('dotenv').config();
const admin = require('firebase-admin');
const crypto = require('crypto');
const http = require('http');
const express = require('express');

const serviceAccount = require(
  process.env.GOOGLE_APPLICATION_CREDENTIALS || './serviceAccountKey.json'
);

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
  projectId: process.env.FIREBASE_PROJECT_ID || 'mateapp-8d44d',
});

const db = admin.firestore();

const PORT = parseInt(process.env.PORT || '3000', 10);
const WEBHOOK_SECRET = process.env.SEPAY_WEBHOOK_SECRET || '';

// ============================================================
// Helper
// ============================================================

/**
 * Tìm đơn hàng theo mã transferCode.
 * @param {string} transferCode
 * @returns {Promise<admin.firestore.DocumentSnapshot|null>}
 */
async function findOrderByTransferCode(transferCode) {
  const snap = await db
    .collection('orders')
    .where('transferCode', '==', transferCode)
    .limit(1)
    .get();
  return snap.empty ? null : snap.docs[0];
}

/**
 * Đối chiếu số tiền thực nhận với số tiền của đơn.
 * Cho phép sai số ±1.000đ (phí/rounding) nhưng chặn gian lận lớn.
 */
function amountMatches(expected, actual) {
  if (typeof actual !== 'number') return false;
  return Math.abs(expected - actual) <= 1000;
}

/**
 * Bật Premium cho cặp đôi + đánh dấu đơn PAID.
 * Dùng transaction để 2 thao tác là atomic.
 */
async function activatePremiumForOrder(orderDoc, payment) {
  const order = orderDoc.data();
  const coupleId = order.coupleId;

  if (!coupleId) {
    throw new Error(`Đơn ${orderDoc.id} không có coupleId`);
  }

  await db.runTransaction(async (txn) => {
    // Re-read đơn trong transaction (tránh race với request trùng).
    const freshSnap = await txn.get(orderDoc.ref);
    const fresh = freshSnap.data();

    // Đã xử lý rồi → idempotent, không làm gì.
    if (fresh.status === 'PAID') return;

    // Kiểm tra số tiền.
    if (!amountMatches(fresh.amount, payment.amount)) {
      throw new Error(
        `Số tiền không khớp: đơn ${fresh.amount}, nhận ${payment.amount}`
      );
    }

    // [BẮT BUỘC EMAIL] Đơn Premium phải có email đã liên kết (tài khoản
    // ẩn danh không được mua). Firestore Rules đã chặn ở tầng client,
    // nhưng server kiểm tra lại để chắc chắn (defense in depth) + để
    // đảm bảo hoá đơn gửi được.
    const orderEmail = typeof fresh.email === 'string' ? fresh.email.trim() : '';
    if (!orderEmail) {
      throw new Error(
        `Đơn ${orderDoc.id} không có email — tài khoản chưa liên kết email, không được kích hoạt Premium`
      );
    }

    // 1. Đánh dấu đơn đã thanh toán.
    txn.update(orderDoc.ref, {
      status: 'PAID',
      paidAt: admin.firestore.FieldValue.serverTimestamp(),
      paidAmount: payment.amount,
      transactionId: payment.transactionId || null,
    });

    // 2. Bật Premium cho cặp đôi.
    //
    // [THỜI HẠN] Đơn lưu `months` (1 = gói tháng, 12 = gói năm) ⇒ tính
    // `premiumExpiresAt` từ đó. Đơn cũ (không có field) ⇒ mặc định 1 tháng.
    //
    // [GIA HẠN] Nếu cặp đang có Premium còn hạn ⇒ cộng dồn thêm (gia hạn),
    // không phải ghi đè từ đầu.
    const coupleRef = db.collection('couples').doc(coupleId);
    const coupleSnap = await txn.get(coupleRef);

    if (coupleSnap.exists) {
      const months = Number(fresh.months) > 0 ? Number(fresh.months) : 1;
      const now = new Date();

      // [GIA HẠN] Nếu cặp đang có Premium còn hạn ⇒ cộng dồn thêm vào mốc
      // cũ, không phải ghi đè từ đầu.
      const current = coupleSnap.data().premiumExpiresAt;
      const base =
        current && current.toDate() > now ? current.toDate() : now;

      // Thời điểm hết hạn mới = base + `months` tháng.
      //
      // [AN TOÀN] Ngày cuối tháng có thể tràn sang tháng sau
      // (VD: 31/01 + 1 tháng → 03/03). Cách này clamp về ngày hợp lệ.
      const targetMonth = base.getMonth() + months;
      const lastDayOfTarget = new Date(
        base.getFullYear(),
        targetMonth + 1,
        0
      ).getDate();
      const day = Math.min(base.getDate(), lastDayOfTarget);

      const expiresAt = new Date(
        base.getFullYear(),
        targetMonth,
        day,
        base.getHours(),
        base.getMinutes(),
        base.getSeconds(),
      );

      txn.update(coupleRef, {
        isPremium: true,
        premiumActivatedAt: admin.firestore.FieldValue.serverTimestamp(),
        premiumExpiresAt: admin.firestore.Timestamp.fromDate(expiresAt),
      });
    } else {
      console.warn(`[sepay] Không tìm thấy cặp ${coupleId} — bỏ qua bật Premium`);
    }

    // 3. Ghi idempotency record (tránh xử lý 2 lần cùng 1 giao dịch).
    const txId = payment.transactionId
      ? payment.transactionId
      : crypto.randomUUID();
    txn.set(
      db.collection('sepay_transactions').doc(txId),
      {
        orderId: orderDoc.id,
        coupleId,
        amount: payment.amount,
        // Email đã liên kết ⇒ dùng để gửi hoá đơn / đối soát.
        email: orderEmail,
        transactionId: payment.transactionId || null,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });
}

// ============================================================
// HTTP Server
// ============================================================

const app = express();
app.use(express.json());

// Health check.
app.get('/health', (_req, res) => {
  res.json({ ok: true, service: 'mate-sepay-webhook' });
});

/**
 * Webhook chính.
 *
 * Header SePay gửi: `x-apikey` (shared secret) + body JSON.
 * Body mẫu:
 *   {
 *     "amount": 29000,
 *     "content": {"transferCode": "CEXXXXXX"},
 *     "transactionId": "...",
 *     "gateway": "..."
 *   }
 */
app.post('/webhook/sepay', async (req, res) => {
  try {
    // --- Xác thực shared secret ---
    if (WEBHOOK_SECRET) {
      const provided = req.get('x-apikey') || req.body?.apikey;
      if (provided !== WEBHOOK_SECRET) {
        console.warn('[sepay] Sai apikey — từ chối');
        return res.status(401).json({ ok: false, error: 'unauthorized' });
      }
    }

    const body = req.body || {};
    const amount = Number(body.amount);
    const transferCode =
      body.content?.transferCode ||
      body.transferCode ||
      body.data?.content?.transferCode;
    const transactionId =
      body.transactionId || body.data?.transactionId || null;

    if (!transferCode) {
      console.warn('[sepay] Thiếu transferCode');
      return res.status(400).json({ ok: false, error: 'missing_transfer_code' });
    }

    // --- Tìm đơn ---
    const orderDoc = await findOrderByTransferCode(transferCode);
    if (!orderDoc) {
      console.warn(`[sepay] Không tìm thấy đơn cho transferCode ${transferCode}`);
      return res.status(404).json({ ok: false, error: 'order_not_found' });
    }

    // --- Kích hoạt ---
    await activatePremiumForOrder(orderDoc, { amount, transactionId });
    console.log(
      `[sepay] ✅ Đã bật Premium cho đơn ${orderDoc.id} (couple ${orderDoc.data().coupleId})`
    );

    return res.json({ ok: true });
  } catch (e) {
    console.error('[sepay] Lỗi xử lý webhook:', e);
    return res.status(500).json({ ok: false, error: String(e && e.message) });
  }
});

app.listen(PORT, () => {
  console.log(`[sepay] Webhook server đang chạy tại http://localhost:${PORT}`);
  console.log(`[sepay] Endpoint: POST /webhook/sepay`);
  if (!WEBHOOK_SECRET) {
    console.warn(
      '[sepay] ⚠️  CHƯA đặt SEPAY_WEBHOOK_SECRET — webhook không được xác thực!'
    );
  }
});
