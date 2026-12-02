# MATE App — SePay Webhook Server

Backend trung gian nhận webhook từ SePay và cập nhật Firestore khi có thanh toán VietQR thành công.

## Kiến trúc tổng quan

```
[User app]  →  Tạo đơn PENDING trong Firestore
[User app]  →  Hiển thị QR (ảnh từ SePay CDN)
[User app]  →  Lắng nghe realtime Firestore order status

[Ngân hàng] →  User quét QR, chuyển khoản
[SePay]     →  Nhận notification từ ngân hàng
[SePay]     →  POST /api/webhooks/sepay  →  [Server này]
[Server]    →  Xác thực → Tìm đơn → Cập nhật PAID → Firestore
[Firestore] →  realtime push → [User app] hiển thị "Thành công!"
```

## Cài đặt local

```bash
cd sepay-webhook-server
npm install
cp .env.example .env
# Điền các biến môi trường vào .env
npm run dev
```

## Biến môi trường bắt buộc

| Biến | Giá trị | Mô tả |
|------|---------|-------|
| `SEPAY_VA_ACCOUNT` | `96247COSTUMEEVENT` | Số tài khoản ảo SePay |
| `SEPAY_BANK_CODE` | `BIDV` | Mã ngân hàng |
| `SEPAY_WEBHOOK_SECRET` | `COSTUMEEVENT` | Secret key xác thực webhook |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | `{...}` | JSON key Firebase Admin SDK (stringify) |

### Lấy Firebase Service Account Key

1. Vào [Firebase Console](https://console.firebase.google.com)
2. Project Settings → Service Accounts
3. Click "Generate new private key" → tải file JSON
4. Stringify JSON: `cat serviceAccountKey.json | python3 -m json.tool -c`
5. Paste vào biến `FIREBASE_SERVICE_ACCOUNT_JSON`

## Gửi OTP xác thực email (Gmail SMTP)

Backend hỗ trợ gửi mã OTP 6 số khi user liên kết tài khoản email.

### Biến môi trường

| Biến | Giá trị | Mô tả |
|------|---------|-------|
| `SMTP_HOST` | `smtp.gmail.com` | Host SMTP (mặc định) |
| `SMTP_PORT` | `587` | Port (465 = SSL trực tiếp) |
| `SMTP_USER` | email của bạn | Tài khoản gửi mail |
| `SMTP_PASS` | App Password 16 ký tự | Mật khẩu ứng dụng Gmail |
| `SMTP_FROM_NAME` | `MATE` | Tên hiển thị trong email |
| `SMTP_FROM` | email của bạn | Địa chỉ người gửi |
| `OTP_SECRET` | (tuỳ chọn) | Muối băm OTP — đặt để hash ổn định |

> Lấy App Password: bật 2FA → https://myaccount.google.com/apppasswords

### Endpoints

| Method | Path | Body | Mô tả |
|--------|------|------|-------|
| POST | `/api/auth/send-otp` | `{ email }` | Gửi mã OTP 6 số về email (liên kết tài khoản) |
| POST | `/api/auth/verify-otp` | `{ email, code }` | Xác thực mã OTP (liên kết tài khoản) |
| POST | `/api/auth/send-signin-otp` | `{ email }` | Gửi mã OTP đăng nhập (khôi phục tài khoản cũ) |
| POST | `/api/auth/verify-signin-otp` | `{ email, code }` | Xác thực → trả Firebase custom token |

`send-otp` / `verify-otp` yêu cầu header:
`Authorization: Bearer <Firebase ID Token>` → server verify bằng Admin SDK
để lấy `uid` chính xác, không ai dùng được uid của người khác.

`send-signin-otp` / `verify-signin-otp` **KHÔNG** cần token (user chưa
đăng nhập) → rate-limit theo email, mã lưu trong collection `signin_otps`.
Sau khi verify thành công, server trả **custom token**; client gọi
`signInWithCustomToken` để đăng nhập lại đúng UID cũ → khôi phục cặp đôi
cũ qua `users/{uid}.coupleCode`.

### Bảo mật

- Mã OTP **không** lưu dạng rõ trong Firestore — chỉ lưu SHA-256 hash.
- Mã hết hạn sau **10 phút**, tối đa **5 lần** nhập sai, dùng 1 lần là xoá.
- Rate-limit gửi mail: tối đa **10 lần/giờ** cho mỗi uid (link) / email (đăng nhập).
- Mã "link" và mã "đăng nhập" tách riêng — mã của mục đích này không
  dùng được cho mục đích khác.

### Test

```bash
node test-otp-flow.js hoangbui317000@gmail.com     # liên kết tài khoản
node test-signin-flow.js hoangbui317000@gmail.com  # đăng nhập lại
```

## Deploy lên Vercel (khuyến nghị)

```bash
# Cài Vercel CLI
npm i -g vercel

# Login
vercel login

# Deploy (lần đầu)
cd sepay-webhook-server
vercel

# Set environment variables
vercel env add SEPAY_WEBHOOK_SECRET
vercel env add FIREBASE_SERVICE_ACCOUNT_JSON
vercel env add SEPAY_VA_ACCOUNT
vercel env add SEPAY_BANK_CODE

# Deploy production
vercel --prod
```

**Webhook URL trên Vercel:** `https://your-project.vercel.app/api/webhooks/sepay`

## Deploy lên Render (thay thế miễn phí)

1. Push code lên GitHub
2. Vào [render.com](https://render.com) → New Web Service
3. Connect repo `sepay-webhook-server`
4. Settings:
   - **Build Command:** `npm install`
   - **Start Command:** `node server.js`
   - **Environment:** Node
5. Add Environment Variables (giống bảng trên)
6. Deploy

**Webhook URL trên Render:** `https://your-service.onrender.com/api/webhooks/sepay`

## Cấu hình SePay Dashboard

1. Đăng nhập [SePay Dashboard](https://my.sepay.vn)
2. Vào **Webhook** → Thêm webhook mới
3. Điền:
   - **URL:** `https://your-domain.vercel.app/api/webhooks/sepay`
   - **Secret/API Key:** `COSTUMEEVENT` (phải khớp `SEPAY_WEBHOOK_SECRET`)
   - **Events:** Chọn "Giao dịch vào" (transfer_in)
4. Lưu và test

## Test webhook cục bộ

```bash
# Terminal 1: start server
npm run dev

# Terminal 2: gửi test webhook
node test-webhook.js
```

Để test từ internet (SePay gọi vào máy local):
```bash
# Dùng ngrok
npx ngrok http 3000
# Copy URL ngrok → cấu hình vào SePay Dashboard
```

## Cấu trúc Firestore

### Collection `orders/{orderId}`
```json
{
  "userId": "firebase-uid",
  "coupleId": "ABC123",
  "type": "premium",
  "amount": 29000,
  "transferCode": "CEA3B2Z9",
  "status": "PENDING | PAID | EXPIRED | CANCELLED",
  "createdAt": "Timestamp",
  "paidAt": "Timestamp (khi PAID)",
  "transactionId": "sepay-tx-id (khi PAID)",
  "paidAmount": 29000
}
```

### Collection `sepay_transactions/{sepayTxId}`
```json
{
  "orderId": "order-doc-id",
  "transferCode": "CEA3B2Z9",
  "transferAmount": 29000,
  "processedAt": "Timestamp",
  "status": "processed"
}
```
> Collection này chỉ Admin SDK được ghi — dùng cho idempotency (chống xử lý trùng).

## Security checklist

- [x] Authorization header xác thực với `Apikey <secret>`
- [x] Chỉ xử lý `transferType === "in"`
- [x] Idempotency: không xử lý cùng `sepayTransactionId` 2 lần
- [x] Kiểm tra `transferAmount >= order.amount`
- [x] Firestore Rules: client không thể tự đổi status thành PAID
- [x] Admin SDK bypass Firestore Rules hoàn toàn (server an toàn)
- [x] Trả 200 với `{ success: true }` kể cả khi skip → SePay không retry

## Logs & monitoring

```bash
# Xem logs Vercel
vercel logs

# Xem logs Render
# Vào dashboard → Logs tab
```

Log format:
```
[SePay Webhook] id=12345 type=in amount=29000
[SePay Webhook] transferCode=CEA3B2 sepayId=12345
[SePay Webhook] ✅ Order abc123 → PAID | amount=29000 | sepayId=12345
```
