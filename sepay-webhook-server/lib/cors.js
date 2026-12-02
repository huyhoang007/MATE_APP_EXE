// lib/cors.js — CORS helpers cho serverless (Vercel)
// Serverless handler khong duoc Express nen phai tu set header.
const ALLOWED = { 'Access-Control-Allow-Origin': '*' };

function applyCors(res) {
  for (const [k, v] of Object.entries(ALLOWED)) res.setHeader(k, v);
  res.setHeader('Access-Control-Allow-Methods', 'GET,HEAD,PUT,PATCH,POST,DELETE,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type,Authorization');
}

function handlePreflight(req, res) {
  applyCors(res);
  return res.status(204).end();
}

module.exports = { applyCors, handlePreflight };
