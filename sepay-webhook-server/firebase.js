// ============================================================
// firebase.js — Khởi tạo Firebase Admin SDK (singleton)
// ============================================================

const admin = require('firebase-admin');

let _db = null;

function getDb() {
  if (_db) return _db;

  if (!admin.apps.length) {
    let credential;

    // Ưu tiên 1: biến môi trường FIREBASE_SERVICE_ACCOUNT_JSON (Vercel/Render secrets)
    if (process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
      try {
        const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
        credential = admin.credential.cert(serviceAccount);
      } catch (e) {
        throw new Error(
          'FIREBASE_SERVICE_ACCOUNT_JSON không hợp lệ: ' + e.message
        );
      }
    }
    // Ưu tiên 1b: file JSON (dev local / test) — path tương đối hoặc tuyệt đối
    else if (process.env.FIREBASE_SERVICE_ACCOUNT_FILE) {
      const fs = require('fs');
      const p = process.env.FIREBASE_SERVICE_ACCOUNT_FILE;
      try {
        const serviceAccount = JSON.parse(fs.readFileSync(p, 'utf8'));
        credential = admin.credential.cert(serviceAccount);
      } catch (e) {
        throw new Error(
          'FIREBASE_SERVICE_ACCOUNT_FILE không đọc được (' + p + '): ' + e.message
        );
      }
    }
    // Ưu tiên 2: file path (dev local)
    else if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
      credential = admin.credential.applicationDefault();
    } else {
      throw new Error(
        'Thiếu Firebase credential. Set FIREBASE_SERVICE_ACCOUNT_JSON hoặc GOOGLE_APPLICATION_CREDENTIALS.'
      );
    }

    admin.initializeApp({ credential });
  }

  _db = admin.firestore();
  return _db;
}

module.exports = { getDb, admin };
