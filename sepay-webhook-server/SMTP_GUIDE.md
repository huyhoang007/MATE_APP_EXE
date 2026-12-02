# Huong dan lay SMTP key cho Firebase Auth (MATE)

## Voi sao can SMTP?

- Lien ket email (linkWithCredential) KHONG can SMTP. Da hoat dong sau khi tat
  Email Enumeration Protection.
- Gui email XAC THUC (verify) va email RESET MAT KHAU CAN SMTP neu ban muon
  nhan duoc mail that tren Gmail/Outlook...
- Firebase mac dinh chi gui duoc toi dia chi @*.firebaseapp.com. Mail toi
  Gmail thuong KHONG toi hoac roi vao spam.

## Buoc 1: Tao tai kho SMTP

1. Vao https://console.firebase.google.com/project/mateapp-8d44d/authentication/providers
2. Tab "Email/Password" -> nut "Edit"
3. Trong muc "Email templates (Optional)" -> "Add new provider" -> chon SMTP
4. Dien thong tin SMTP provider cua ban (xem bang duoi)
5. Luu.

## Bang thong tin SMTP theo provider

| Provider | Host | Port | User | Pass |
|---|---|---|---|---|
| Brevo (Sendinblue) | smtp-relay.brevo.com | 587 | (apikey) | (apikey hoac SMTP key) |
| SendGrid | smtp.sendgrid.net | 587 | apikey | SG.xxxxx |
| Mailgun | smtp.mailgun.org | 587 | postmaster@ten-domain | (api key) |
| Amazon SES | email-smtp.<region>.amazonaws.com | 587 | IAM user | (SMTP password) |
| Gmail (Google Account) | smtp.gmail.com | 587 | email@gmail.com | App Password (16 ky tu) |
| MailerSend | smtp.mailersend.com | 587 | smtp | (token) |
| Resend | smtp.resend.com | 587 | resend | re_xxxxx |

## Buoc 2: Lay API key / SMTP key

### Brevo (mien phi, 300 email/ngay) - KHUYEN DUNG
1. Vao https://app.brevo.com/settings/keys/smtp
2. Tao "SMTP & API" moi
3. Copy "SMTP key" (dien vao o Password)
4. Copy "Key" cho API (khong bat buoc)
5. Email/SMTP -> New domain -> xac nhan domain
6. Host: smtp-relay.brevo.com | Port: 587

### SendGrid
1. Vao https://app.sendgrid.com/settings/api_keys
2. "Restricted Access" -> tao key voi quyen "Mail Send"
3. Copy SG.xxx (dien vao o Password)
4. Host: smtp.sendgrid.net | Port: 587 | User: apikey

### Gmail App Password
1. Bat 2FA cho Google Account
2. Vao https://myaccount.google.com/apppasswords
3. Tao App Password (cho "Mail") -> 16 ky tu
4. Host: smtp.gmail.com | Port: 587 | User: gmail cua ban

## Buoc 3: Xac thuc domain (bat buoc cho Gmail/Outlook)

Firebase yeu cau xac minh domain truoc khi gui mail ra ngoai. Vao
Firebase Console > Authentication > Settings > Authorized domains (them domain)
va lam theo huong dan email xac thuc ma Firebase gui.

## Buoc 4: Kiem tra

Chay script test trong thu muc sepay-webhook-server:

    node test-link-email.js

Hai dong quan trong:
- "Gửi email xác thực (verify)" -> HTTP 200
- "Gửi email reset mật khẩu" -> HTTP 200

## Luu y quan trong

- SMTP provider bat buoc xac nhan email/domain truoc. Mail moi gui duoc
  sau khi xac nhan xong.
- Neu van khong nhan duoc mail, kiem tra thu muc spam.
- Khong nen hardcode SMTP key vao code Flutter. Neu can backend gui mail,
  dung Firebase Admin SDK tren server (da co san trong sepay-webhook-server).
