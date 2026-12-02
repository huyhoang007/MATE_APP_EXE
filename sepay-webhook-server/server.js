// ============================================================
// server.js — Express server cho local dev & Render deploy
// Vercel Serverless dùng /api/webhooks/sepay.js trực tiếp.
// ============================================================

require('dotenv').config();

const express = require('express');
const cors    = require('cors');

const sepayWebhookHandler = require('./api/webhooks/sepay');
const healthHandler = require('./api/health');
const sendOtpHandler = require('./api/auth/send-otp');
const verifyOtpHandler = require('./api/auth/verify-otp');
const sendSigninOtpHandler = require('./api/auth/send-signin-otp');
const verifySigninOtpHandler = require('./api/auth/verify-signin-otp');

const app  = express();
const PORT = process.env.PORT || 3000;

// ── Middleware ────────────────────────────────────────────────
app.use(cors());

// QUAN TRỌNG: parse JSON body trước khi vào route
app.use(express.json({ limit: '1mb' }));
app.use(express.urlencoded({ extended: false }));

// ── Health check ──────────────────────────────────────────────
app.get('/', (_req, res) => {
  res.json({
    service: 'MATE SePay Webhook Server',
    status: 'ok',
    env: process.env.NODE_ENV || 'development',
    timestamp: new Date().toISOString(),
  });
});

app.get('/health', healthHandler);

// ── SePay Webhook ─────────────────────────────────────────────
// SePay sẽ POST tới URL này khi có giao dịch
app.post('/api/webhooks/sepay', sepayWebhookHandler);

// ── Auth: OTP xác thực email ──────────────────────────────────
app.post('/api/auth/send-otp', sendOtpHandler);
app.post('/api/auth/verify-otp', verifyOtpHandler);

// ── Auth: đăng nhập lại bằng email (khôi phục tài khoản cũ) ──
app.post('/api/auth/send-signin-otp', sendSigninOtpHandler);
app.post('/api/auth/verify-signin-otp', verifySigninOtpHandler);

// ── 404 ───────────────────────────────────────────────────────
app.use((_req, res) => {
  res.status(404).json({ error: 'Not found' });
});

// ── Global error handler ──────────────────────────────────────
// eslint-disable-next-line no-unused-vars
app.use((err, _req, res, _next) => {
  console.error('[Express] Uncaught error:', err);
  res.status(500).json({ error: 'Internal server error' });
});

// ── Start ─────────────────────────────────────────────────────
app.listen(PORT, () => {
  console.log(`[MATE SePay Webhook] Listening on port ${PORT}`);
  console.log(`[MATE SePay Webhook] NODE_ENV=${process.env.NODE_ENV || 'development'}`);
});

module.exports = app;
