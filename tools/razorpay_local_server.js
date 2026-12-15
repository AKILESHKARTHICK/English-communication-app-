/**
 * Local Razorpay checkout relay server for SpeakUp (development / IP-whitelisted Test keys).
 *
 * Reads credentials strictly from the gitignored `.env` file in the project root:
 *   - SUPABASE_URL
 *   - SUPABASE_SECRET_KEY
 *   - RAZORPAY_KEY_ID
 *   - RAZORPAY_KEY_SECRET
 *
 * Outbound requests to https://api.razorpay.com/v1/orders originate directly
 * from this machine's public IPv4 address (matching Razorpay IP whitelisting).
 */
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const path = require('path');

const PORT = Number(process.env.RAZORPAY_LOCAL_PORT || 8787);

function loadEnv() {
  const envPath = path.resolve(__dirname, '..', '.env');
  const raw = fs.readFileSync(envPath, 'utf8');
  const result = {};
  for (const line of raw.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const eq = trimmed.indexOf('=');
    if (eq > 0) {
      result[trimmed.slice(0, eq).trim()] = trimmed.slice(eq + 1).trim();
    }
  }
  return result;
}

const env = loadEnv();
const SUPABASE_URL = env.SUPABASE_URL;
const SUPABASE_SECRET_KEY = env.SUPABASE_SECRET_KEY;
const RAZORPAY_KEY_ID = env.RAZORPAY_KEY_ID;
const RAZORPAY_KEY_SECRET = env.RAZORPAY_KEY_SECRET;

if (!SUPABASE_URL || !SUPABASE_SECRET_KEY || !RAZORPAY_KEY_ID || !RAZORPAY_KEY_SECRET) {
  console.error(
    'Missing required keys in .env (SUPABASE_URL, SUPABASE_SECRET_KEY, RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET).'
  );
  process.exit(1);
}

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function sendJson(res, status, body) {
  res.writeHead(status, { ...corsHeaders, 'Content-Type': 'application/json' });
  res.end(JSON.stringify(body));
}

async function readBody(req) {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  const text = Buffer.concat(chunks).toString('utf8');
  return text ? JSON.parse(text) : {};
}

async function supabaseFetch(pathWithQuery, options = {}) {
  const res = await fetch(`${SUPABASE_URL}${pathWithQuery}`, {
    ...options,
    headers: {
      apikey: SUPABASE_SECRET_KEY,
      Authorization: `Bearer ${SUPABASE_SECRET_KEY}`,
      'Content-Type': 'application/json',
      ...(options.headers || {}),
    },
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = text;
  }
  return { ok: res.ok, status: res.status, data: json };
}

async function verifySupabaseUser(token) {
  const res = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
    headers: {
      apikey: SUPABASE_SECRET_KEY,
      Authorization: `Bearer ${token}`,
    },
  });
  if (!res.ok) return null;
  return res.json();
}

async function handleCheckout(req, res) {
  const authHeader = req.headers.authorization || '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    return sendJson(res, 401, { error: 'Please sign in to subscribe.' });
  }

  const user = await verifySupabaseUser(token);
  if (!user || !user.id) {
    return sendJson(res, 401, { error: 'Session expired. Please sign in again.' });
  }

  const uid = user.id;
  const userEmail = user.email || '';
  const body = await readBody(req).catch(() => ({}));
  const action = body?.action;

  if (action === 'create_order') {
    const planId = typeof body?.planId === 'string' ? body.planId.trim() : '';
    if (!planId) {
      return sendJson(res, 400, { error: 'Please select a premium plan.' });
    }

    const planRes = await supabaseFetch(
      `/rest/v1/premium_plans?id=eq.${encodeURIComponent(planId)}&is_active=eq.true&select=*&limit=1`
    );
    const plan = Array.isArray(planRes.data) ? planRes.data[0] : null;
    if (!planRes.ok || !plan) {
      return sendJson(res, 404, { error: 'Selected subscription plan was not found.' });
    }

    const amountPaise = Number(plan.price_inr) * 100;
    const basicAuth = Buffer.from(`${RAZORPAY_KEY_ID}:${RAZORPAY_KEY_SECRET}`).toString('base64');
    const orderRes = await fetch('https://api.razorpay.com/v1/orders', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${basicAuth}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount: amountPaise,
        currency: 'INR',
        receipt: `spk_${uid.slice(0, 8)}_${Date.now()}`,
        notes: {
          uid,
          plan_id: plan.id,
          product_id: plan.product_id,
        },
      }),
    });

    if (!orderRes.ok) {
      const errText = await orderRes.text();
      return sendJson(res, 502, { error: `Razorpay order creation failed: ${errText}` });
    }

    const rzpOrder = await orderRes.json();
    await supabaseFetch('/rest/v1/payment_orders', {
      method: 'POST',
      body: JSON.stringify({
        uid,
        plan_id: plan.id,
        product_id: plan.product_id,
        amount_paise: amountPaise,
        currency: 'INR',
        razorpay_order_id: rzpOrder.id,
        status: 'created',
      }),
    });

    const profRes = await supabaseFetch(
      `/rest/v1/profiles?id=eq.${encodeURIComponent(uid)}&select=name&limit=1`
    );
    const profile = Array.isArray(profRes.data) ? profRes.data[0] : null;

    return sendJson(res, 200, {
      orderId: rzpOrder.id,
      amountPaise,
      currency: 'INR',
      keyId: RAZORPAY_KEY_ID,
      planId: plan.id,
      productId: plan.product_id,
      durationLabel: plan.duration_label,
      priceLabel: plan.price_label,
      customerName: profile?.name || 'Student',
      customerEmail: userEmail,
    });
  }

  if (action === 'verify_payment') {
    const orderId = String(body?.razorpayOrderId || '').trim();
    const paymentId = String(body?.razorpayPaymentId || '').trim();
    const signature = String(body?.razorpaySignature || '').trim();

    if (!orderId || !paymentId || !signature) {
      return sendJson(res, 400, { error: 'Incomplete payment verification parameters.' });
    }

    const expectedSig = crypto
      .createHmac('sha256', RAZORPAY_KEY_SECRET)
      .update(`${orderId}|${paymentId}`)
      .digest('hex');

    if (expectedSig !== signature) {
      await supabaseFetch(
        `/rest/v1/payment_orders?razorpay_order_id=eq.${encodeURIComponent(orderId)}&uid=eq.${encodeURIComponent(uid)}`,
        { method: 'PATCH', body: JSON.stringify({ status: 'failed' }) }
      );
      return sendJson(res, 400, { error: 'Payment signature verification failed.' });
    }

    const orderLookup = await supabaseFetch(
      `/rest/v1/payment_orders?razorpay_order_id=eq.${encodeURIComponent(orderId)}&uid=eq.${encodeURIComponent(uid)}&select=*&limit=1`
    );
    const orderRow = Array.isArray(orderLookup.data) ? orderLookup.data[0] : null;
    if (!orderRow) {
      return sendJson(res, 404, { error: 'Payment order not found.' });
    }

    const nowIso = new Date().toISOString();
    await supabaseFetch(`/rest/v1/payment_orders?id=eq.${encodeURIComponent(orderRow.id)}`, {
      method: 'PATCH',
      body: JSON.stringify({
        razorpay_payment_id: paymentId,
        status: 'paid',
        paid_at: nowIso,
      }),
    });

    await supabaseFetch(`/rest/v1/profiles?id=eq.${encodeURIComponent(uid)}`, {
      method: 'PATCH',
      body: JSON.stringify({ is_premium: true, updated_at: nowIso }),
    });

    await supabaseFetch(`/rest/v1/registered?uid=eq.${encodeURIComponent(uid)}`, {
      method: 'PATCH',
      body: JSON.stringify({ is_premium: true, updated_at: nowIso }),
    });

    return sendJson(res, 200, {
      isPremium: true,
      activeProductId: orderRow.product_id,
      message: 'Payment verified! SpeakUp Plus is now active.',
    });
  }

  return sendJson(res, 400, { error: 'Unsupported payment action.' });
}

const server = http.createServer((req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(200, corsHeaders);
    return res.end('ok');
  }
  if (req.method === 'POST' && (req.url === '/razorpay-checkout' || req.url === '/')) {
    return handleCheckout(req, res).catch((err) => {
      console.error('[razorpay_local_server]', err);
      sendJson(res, 500, { error: 'Local payment server error.' });
    });
  }
  if (req.method === 'GET' && req.url === '/health') {
    return sendJson(res, 200, { ok: true });
  }
  sendJson(res, 404, { error: 'Not found' });
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`SpeakUp local Razorpay server listening on http://127.0.0.1:${PORT}`);
});
