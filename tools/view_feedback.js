/**
 * Admin script to view all customer feedback submissions stored in Supabase.
 *
 * Usage:
 *   node tools/view_feedback.js
 *   node tools/view_feedback.js --limit=20 --status=new
 */
const fs = require('fs');
const path = require('path');

function loadEnv() {
  const envPath = path.resolve(__dirname, '..', '.env');
  const raw = fs.readFileSync(envPath, 'utf8');
  const out = {};
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const eq = trimmed.indexOf('=');
    if (eq > 0) {
      out[trimmed.slice(0, eq).trim()] = trimmed.slice(eq + 1).trim();
    }
  }
  return out;
}

async function main() {
  const env = loadEnv();
  const baseUrl = env.SUPABASE_URL;
  const serviceKey = env.SUPABASE_SECRET_KEY;
  if (!baseUrl || !serviceKey) {
    console.error('Missing SUPABASE_URL or SUPABASE_SECRET_KEY in .env');
    process.exit(1);
  }

  let limit = 50;
  let statusFilter = '';
  for (const arg of process.argv.slice(2)) {
    if (arg.startsWith('--limit=')) limit = Number(arg.split('=')[1]) || 50;
    if (arg.startsWith('--status=')) statusFilter = arg.split('=')[1].trim();
  }

  let url = `${baseUrl}/rest/v1/customer_feedback?select=*&order=created_at.desc&limit=${limit}`;
  if (statusFilter) {
    url += `&status=eq.${encodeURIComponent(statusFilter)}`;
  }

  const res = await fetch(url, {
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
    },
  });

  if (!res.ok) {
    console.error(`HTTP ${res.status}:`, await res.text());
    process.exit(1);
  }

  const rows = await res.json();
  if (!Array.isArray(rows) || rows.length === 0) {
    console.log('No customer feedback submissions found yet.');
    return;
  }

  console.log(`=== Customer Feedback (${rows.length}) ===\n`);
  for (const row of rows) {
    console.log(
      `[${row.created_at}] (${row.status}) ${row.rating}/5 ★ | ${row.category} | ${row.name} (${row.email_or_phone})`
    );
    console.log(`  "${row.message}"\n`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
