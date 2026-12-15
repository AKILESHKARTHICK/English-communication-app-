import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, encoder.encode(message));
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const rzpKeyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
  const rzpKeySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";

  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase server configuration missing." }, 500);
  }
  if (!rzpKeyId || !rzpKeySecret) {
    return jsonResponse(
      {
        error:
          "Razorpay is not configured on the server yet (missing RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET).",
        code: "payment-not-configured",
      },
      503,
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return jsonResponse({ error: "Please sign in to subscribe." }, 401);
  }

  const admin = createClient(supabaseUrl, serviceKey);
  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) {
    return jsonResponse({ error: "Session expired. Please sign in again." }, 401);
  }

  const uid = userData.user.id;
  const userEmail = userData.user.email ?? "";
  const body = await req.json().catch(() => ({}));
  const action = body?.action;

  if (action === "create_order") {
    const planId = typeof body?.planId === "string" ? body.planId.trim() : "";
    if (!planId) {
      return jsonResponse({ error: "Please select a premium plan." }, 400);
    }

    const { data: plan, error: planErr } = await admin
      .from("premium_plans")
      .select()
      .eq("id", planId)
      .eq("is_active", true)
      .maybeSingle();

    if (planErr || !plan) {
      return jsonResponse(
        { error: "Selected subscription plan was not found." },
        404,
      );
    }

    const amountPaise = Number(plan.price_inr) * 100;
    const basicAuth = btoa(`${rzpKeyId}:${rzpKeySecret}`);
    const orderRes = await fetch("https://api.razorpay.com/v1/orders", {
      method: "POST",
      headers: {
        Authorization: `Basic ${basicAuth}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        amount: amountPaise,
        currency: "INR",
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
      return jsonResponse(
        { error: `Razorpay order creation failed: ${errText}` },
        502,
      );
    }

    const rzpOrder = await orderRes.json();
    await admin.from("payment_orders").insert({
      uid,
      plan_id: plan.id,
      product_id: plan.product_id,
      amount_paise: amountPaise,
      currency: "INR",
      razorpay_order_id: rzpOrder.id,
      status: "created",
    });

    const { data: profile } = await admin
      .from("profiles")
      .select("name")
      .eq("id", uid)
      .maybeSingle();

    return jsonResponse({
      orderId: rzpOrder.id,
      amountPaise,
      currency: "INR",
      keyId: rzpKeyId,
      planId: plan.id,
      productId: plan.product_id,
      durationLabel: plan.duration_label,
      priceLabel: plan.price_label,
      customerName: profile?.name ?? "Student",
      customerEmail: userEmail,
    });
  }

  if (action === "verify_payment") {
    const orderId = String(body?.razorpayOrderId ?? "").trim();
    const paymentId = String(body?.razorpayPaymentId ?? "").trim();
    const signature = String(body?.razorpaySignature ?? "").trim();

    if (!orderId || !paymentId || !signature) {
      return jsonResponse(
        { error: "Incomplete payment verification parameters." },
        400,
      );
    }

    const expectedSig = await hmacSha256Hex(
      rzpKeySecret,
      `${orderId}|${paymentId}`,
    );
    if (expectedSig !== signature) {
      await admin
        .from("payment_orders")
        .update({ status: "failed" })
        .eq("razorpay_order_id", orderId)
        .eq("uid", uid);
      return jsonResponse({ error: "Payment signature verification failed." }, 400);
    }

    const { data: orderRow } = await admin
      .from("payment_orders")
      .select()
      .eq("razorpay_order_id", orderId)
      .eq("uid", uid)
      .maybeSingle();

    if (!orderRow) {
      return jsonResponse({ error: "Payment order not found." }, 404);
    }

    await admin
      .from("payment_orders")
      .update({
        razorpay_payment_id: paymentId,
        status: "paid",
        paid_at: new Date().toISOString(),
      })
      .eq("id", orderRow.id);

    await admin
      .from("profiles")
      .update({
        is_premium: true,
        updated_at: new Date().toISOString(),
      })
      .eq("id", uid);

    await admin
      .from("registered")
      .update({
        is_premium: true,
        updated_at: new Date().toISOString(),
      })
      .eq("uid", uid);

    return jsonResponse({
      isPremium: true,
      activeProductId: orderRow.product_id,
      message: "Payment verified! SpeakUp Plus is now active.",
    });
  }

  return jsonResponse({ error: "Unsupported payment action." }, 400);
});
