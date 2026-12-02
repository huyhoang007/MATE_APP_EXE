// ============================================================
// POST /api/webhooks/sepay
//
// Nhận webhook từ SePay khi có giao dịch chuyển khoản vào.
// Flow:
//   1. Xác thực Authorization header
//   2. Chỉ xử lý transferType === "in"
//   3. Bóc tách transferCode (tiền tố CE) từ trường content
//   4. Tìm đơn hàng PENDING trong Firestore khớp transferCode
//   5. Idempotency: skip nếu sepayTransactionId đã xử lý
//   6. Kiểm tra số tiền >= order.amount
//   7. Cập nhật order: status = "PAID"
//   8. Trả về { "success": true }
// ============================================================

const { getDb, admin } = require('../../firebase');

// Regex bóc tách mã đơn hàng: CE + 6 ký tự chữ/số in hoa
const TRANSFER_CODE_REGEX = /CE[A-Z0-9]{6}/g;

/**
 * Xác thực Authorization header từ SePay.
 * SePay gửi: Authorization: Apikey <secret>
 */
function isAuthorized(req) {
  const authHeader = req.headers['authorization'] || '';
  const expected = `Apikey ${process.env.SEPAY_WEBHOOK_SECRET}`;
  return authHeader === expected;
}

/**
 * Bóc tách transferCode từ trường content hoặc code của SePay payload.
 * Ưu tiên trường `code` (nếu có), fallback sang `content`.
 */
function extractTransferCode(payload) {
  // Thử trường code trước
  if (payload.code && TRANSFER_CODE_REGEX.test(payload.code)) {
    TRANSFER_CODE_REGEX.lastIndex = 0;
    const match = payload.code.match(TRANSFER_CODE_REGEX);
    if (match && match[0]) return match[0];
  }

  // Fallback: quét toàn bộ nội dung chuyển khoản
  TRANSFER_CODE_REGEX.lastIndex = 0;
  const content = (payload.content || '').toUpperCase();
  const matches = content.match(TRANSFER_CODE_REGEX);
  if (matches && matches.length > 0) return matches[0];

  return null;
}

/**
 * Handler chính cho POST /api/webhooks/sepay
 */
async function sepayWebhookHandler(req, res) {
  // ── 1. Auth ──────────────────────────────────────────────
  if (!isAuthorized(req)) {
    console.warn('[SePay Webhook] 401 — sai Authorization header');
    return res.status(401).json({ success: false, error: 'Unauthorized' });
  }

  const payload = req.body;

  // ── Log payload gốc (che bớt trong production) ───────────
  if (process.env.NODE_ENV !== 'production') {
    console.log('[SePay Webhook] Payload:', JSON.stringify(payload, null, 2));
  } else {
    console.log('[SePay Webhook] id=%s type=%s amount=%s',
      payload.id, payload.transferType, payload.transferAmount);
  }

  // ── 2. Chỉ xử lý giao dịch "in" (tiền vào) ───────────────
  if (payload.transferType !== 'in') {
    console.log('[SePay Webhook] Bỏ qua — transferType=%s', payload.transferType);
    return res.status(200).json({ success: true, skipped: 'not_incoming' });
  }

  // ── 3. Bóc tách transferCode ──────────────────────────────
  const transferCode = extractTransferCode(payload);
  if (!transferCode) {
    console.warn('[SePay Webhook] Không tìm thấy mã đơn hàng CE* trong content:', payload.content);
    return res.status(200).json({ success: true, skipped: 'no_transfer_code' });
  }

  console.log('[SePay Webhook] transferCode=%s sepayId=%s', transferCode, payload.id);

  // ⚠️ getDb() có thể throw (thiếu/sai FIREBASE_SERVICE_ACCOUNT_JSON).
  // Phải nằm TRONG try để không crash process — nếu crash, SePay mất kết nối
  // và không retry ⇒ đơn hàng thật bị kẹt PENDING vĩnh viễn.
  const sepayTxId = String(payload.id);
  const transferAmount = Number(payload.transferAmount) || 0;

  try {
    const db = getDb();

    // ── 4 + 5 + 6 + 7: Dùng Firestore Transaction để atomic ──
    await db.runTransaction(async (tx) => {

      // ── Idempotency: kiểm tra đã xử lý sepayTransactionId chưa ──
      const txDocRef = db.collection('sepay_transactions').doc(sepayTxId);
      const txDoc = await tx.get(txDocRef);
      if (txDoc.exists) {
        console.log('[SePay Webhook] Trùng lặp — sepayId=%s đã xử lý', sepayTxId);
        // Throw với signal đặc biệt để xử lý bên ngoài
        throw { code: 'DUPLICATE', sepayTxId };
      }

      // ── 4. Tìm đơn hàng PENDING khớp transferCode ───────────
      const ordersSnap = await tx.get(
        db.collection('orders')
          .where('transferCode', '==', transferCode)
          .where('status', '==', 'PENDING')
          .limit(1)
      );

      if (ordersSnap.empty) {
        console.warn('[SePay Webhook] Không tìm thấy đơn PENDING với code=%s', transferCode);
        throw { code: 'ORDER_NOT_FOUND', transferCode };
      }

      const orderDoc = ordersSnap.docs[0];
      const orderData = orderDoc.data();
      const orderRef = orderDoc.ref;

      // ── 6. Kiểm tra số tiền ───────────────────────────────────
      const expectedAmount = Number(orderData.amount) || 0;
      if (transferAmount < expectedAmount) {
        console.warn(
          '[SePay Webhook] Thiếu tiền — cần %s nhận %s cho order %s',
          expectedAmount, transferAmount, orderDoc.id
        );
        throw {
          code: 'INSUFFICIENT_AMOUNT',
          expected: expectedAmount,
          received: transferAmount,
          orderId: orderDoc.id,
        };
      }

      // ── 7. Cập nhật order → PAID ──────────────────────────────
      tx.update(orderRef, {
        status:        'PAID',
        paidAt:        admin.firestore.FieldValue.serverTimestamp(),
        transactionId: sepayTxId,
        paidAmount:    transferAmount,
        // Lưu thêm raw payload để debug
        _sepayPayload: {
          id:              payload.id,
          gateway:         payload.gateway,
          bankCode:        payload.bankCode || null,
          accountNumber:   payload.accountNumber || null,
          content:         payload.content,
          code:            payload.code || null,
          transferAmount:  payload.transferAmount,
          accumulatedAmount: payload.accumulatedAmount ?? payload.accumulated ?? null,
          referenceCode:   payload.referenceCode,
          transactionDate: payload.transactionDate || null,
          processedAt:     new Date().toISOString(),
        },
      });

      // ── Ghi idempotency record ────────────────────────────────
      tx.set(txDocRef, {
        orderId:        orderDoc.id,
        transferCode:   transferCode,
        transferAmount: transferAmount,
        processedAt:    admin.firestore.FieldValue.serverTimestamp(),
        status:         'processed',
      });

      // ── Nếu đây là đơn Premium → cập nhật couple.isPremium ───
      if (orderData.type === 'premium' && orderData.coupleId) {
        const coupleRef = db.collection('couples').doc(orderData.coupleId);
        // Tính ngày hết hạn: 30 ngày kể từ hôm nay
        const expiresAt = new Date();
        expiresAt.setDate(expiresAt.getDate() + 30);

        tx.update(coupleRef, {
          isPremium:         true,
          premiumExpiresAt:  admin.firestore.Timestamp.fromDate(expiresAt),
          premiumActivatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }

      console.log('[SePay Webhook] ✅ Order %s → PAID | amount=%s | sepayId=%s',
        orderDoc.id, transferAmount, sepayTxId);
    });

    // ── 8. Trả về 200 success ─────────────────────────────────
    return res.status(200).json({ success: true });

  } catch (err) {
    // Trường hợp đặc biệt — không phải lỗi server
    if (err && err.code === 'DUPLICATE') {
      return res.status(200).json({ success: true, skipped: 'duplicate' });
    }
    if (err && err.code === 'ORDER_NOT_FOUND') {
      return res.status(200).json({ success: true, skipped: 'order_not_found' });
    }
    if (err && err.code === 'INSUFFICIENT_AMOUNT') {
      // Vẫn trả 200 để SePay không retry — đây là lỗi business, không lỗi server
      return res.status(200).json({
        success: true,
        skipped: 'insufficient_amount',
        detail: `Cần ${err.expected}đ, nhận ${err.received}đ`,
      });
    }

    // Lỗi thực sự (Firestore down, v.v.) → trả 500 để SePay retry
    console.error('[SePay Webhook] ❌ Lỗi server:', err);
    return res.status(500).json({ success: false, error: 'Internal server error' });
  }
}

module.exports = sepayWebhookHandler;
