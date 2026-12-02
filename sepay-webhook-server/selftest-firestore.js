// Test script: verify service account can read/write Firestore
const { getDb, admin } = require('./firebase');
const fs = require('fs');

const keyPath = process.env.SA_KEY_PATH || 'serviceAccountKey.json';
const raw = fs.readFileSync(keyPath, 'utf8');
const key = JSON.parse(raw);
console.log('SA email:', key.client_email);
console.log('Project:', key.project_id);

(async () => {
  try {
    const db = getDb();
    const snap = await db.collection('orders').limit(3).get();
    console.log('READ orders OK, docs:', snap.size);
    snap.forEach(d => console.log('  -', d.id, JSON.stringify(d.data())));

    const coupleSnap = await db.collection('couples').limit(3).get();
    console.log('READ couples OK, docs:', coupleSnap.size);

    // write test
    const testRef = db.collection('_sepay_selftest').doc('ping');
    await testRef.set({ ok: true, at: admin.firestore.FieldValue.serverTimestamp() });
    console.log('WRITE _sepay_selftest OK');
    await testRef.delete();
    console.log('DELETE OK');
  } catch (e) {
    console.error('FIRESTORE ERROR:', e.message);
    process.exitCode = 1;
  }
})();
