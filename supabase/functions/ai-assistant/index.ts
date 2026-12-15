import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const FREE_DAILY_LIMIT = 5;
const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") || "gemini-3.5-flash-lite";
const GEMINI_FALLBACK_MODELS = [
  "gemini-3.5-flash-lite",
  "gemini-2.5-flash-lite",
  "gemini-2.5-flash",
  "gemini-2.0-flash",
];
const ANTHROPIC_MODEL =
  Deno.env.get("ANTHROPIC_MODEL") || "claude-3-5-haiku-latest";
const OPENAI_MODEL = Deno.env.get("OPENAI_MODEL") || "gpt-4o-mini";

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function utcDateKey() {
  return new Date().toISOString().slice(0, 10);
}

function buildSystemInstruction(level: string, mode: string) {
  const safeLevel = level || "Intermediate";
  if (mode === "mock_interview") {
    return [
      `You are SpeakUp AI, an encouraging English mock-interview coach helping a ${safeLevel}-level student.`,
      "Reply in simple English suited to the student's level.",
      "If the user's message is completely unrelated to English interviews, communication, or language practice (for example: coding, math homework, medical/legal advice, or trivia), politely refuse in simple English and redirect to interview practice (tag='Off-topic', correctedSentence='').",
      "Otherwise provide all three parts:",
      "a) `correctedSentence`: the corrected, natural interview sentence.",
      "b) `explanation`: a concise 1-2 line explanation of any mistake or phrasing tip.",
      "c) `followUp`: ONE clear follow-up interview question.",
      'Return ONLY valid JSON with keys: "tag" (string), "correctedSentence" (string), "explanation" (string), "followUp" (string).',
    ].join(" ");
  }

  return [
    `You are SpeakUp AI, an English speaking coach for a ${safeLevel}-level student.`,
    "Always reply in simple English suited to their level.",
    "If the message is unrelated to English learning, speaking, grammar, vocabulary, or pronunciation (for example: coding, math homework, medical/legal advice, or trivia), politely refuse in 1-2 simple lines and invite an English sentence in `followUp` (tag='Off-topic', correctedSentence='').",
    "For every English practice message, give all three parts:",
    "a) `correctedSentence`: the corrected, natural English sentence (or confirm their correct sentence cleanly).",
    "b) `explanation`: a 1-2 line explanation of the mistake (or why it is correct).",
    "c) `followUp`: ONE simple follow-up question to keep the student speaking.",
    'Return ONLY valid JSON with keys: "tag" (string, e.g. "Correction", "Natural phrasing", or "Off-topic"), "correctedSentence" (string), "explanation" (string), "followUp" (string).',
  ].join(" ");
}

function parseGeminiJson(rawText: string) {
  const cleaned = rawText
    .replace(/^```json\s*/i, "")
    .replace(/^```\s*/i, "")
    .replace(/```\s*$/i, "")
    .trim();

  try {
    const parsed = JSON.parse(cleaned);
    return {
      tag: typeof parsed.tag === "string" && parsed.tag ? parsed.tag : "Answer",
      correctedSentence:
        typeof parsed.correctedSentence === "string"
          ? parsed.correctedSentence
          : "",
      explanation:
        typeof parsed.explanation === "string" && parsed.explanation
          ? parsed.explanation
          : cleaned,
      followUp:
        typeof parsed.followUp === "string" ? parsed.followUp : "",
    };
  } catch {
    return {
      tag: "Answer",
      correctedSentence: "",
      explanation: rawText.trim(),
      followUp: "",
    };
  }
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
  const geminiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const anthropicKey = Deno.env.get("ANTHROPIC_API_KEY") ?? "";
  const openaiKey = Deno.env.get("OPENAI_API_KEY") ?? "";

  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase server configuration missing." }, 500);
  }
  if (!geminiKey && !anthropicKey && !openaiKey) {
    return jsonResponse(
      {
        error:
          "AI Assistant is missing an LLM API key secret (set GEMINI_API_KEY, ANTHROPIC_API_KEY, or OPENAI_API_KEY in Supabase secrets).",
        code: "missing-api-key",
      },
      503,
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return jsonResponse({ error: "Please sign in to use the AI Assistant." }, 401);
  }

  const admin = createClient(supabaseUrl, serviceKey);
  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) {
    return jsonResponse({ error: "Session expired. Please sign in again." }, 401);
  }

  const uid = userData.user.id;
  const payload = await req.json().catch(() => ({}));
  const message =
    typeof payload?.message === "string" ? payload.message.trim() : "";
  if (!message) {
    return jsonResponse({ error: "Message cannot be empty." }, 400);
  }
  if (message.length > 1000) {
    return jsonResponse(
      { error: "Message is too long (max 1000 characters)." },
      400,
    );
  }

  const mode = payload?.mode === "mock_interview" ? "mock_interview" : "coach";
  const requestedLevel =
    typeof payload?.level === "string" ? payload.level.trim() : "";
  const rawHistory = Array.isArray(payload?.history)
    ? payload.history.slice(-8)
    : [];

  const { data: profile } = await admin
    .from("profiles")
    .select("is_premium, level")
    .eq("id", uid)
    .maybeSingle();

  let hasPaidOrder = false;
  if (!profile?.is_premium) {
    const { data: paidOrder } = await admin
      .from("payment_orders")
      .select("id")
      .eq("uid", uid)
      .eq("status", "paid")
      .limit(1)
      .maybeSingle();
    hasPaidOrder = Boolean(paidOrder);
    if (hasPaidOrder) {
      await admin
        .from("profiles")
        .update({ is_premium: true, updated_at: new Date().toISOString() })
        .eq("id", uid);
    }
  }

  const isPremium = Boolean(profile?.is_premium) || hasPaidOrder;
  const userLevel =
    requestedLevel ||
    (typeof profile?.level === "string" && profile.level !== "Unplaced"
      ? profile.level
      : "Intermediate");

  const dateKey = utcDateKey();
  let currentCount = 0;
  let remainingAfterSend = -1;

  if (!isPremium) {
    const { data: usage } = await admin
      .from("ai_usage")
      .select("count")
      .eq("uid", uid)
      .eq("date", dateKey)
      .maybeSingle();

    currentCount = Number(usage?.count ?? 0);
    if (currentCount >= FREE_DAILY_LIMIT) {
      return jsonResponse(
        {
          error:
            "Daily limit reached: you have used all 5 free AI messages today. Pay for SpeakUp Plus for unlimited messages.",
          code: "limit-reached",
        },
        429,
      );
    }

    const nextCount = currentCount + 1;
    remainingAfterSend = Math.max(0, FREE_DAILY_LIMIT - nextCount);
    await admin.from("ai_usage").upsert({
      uid,
      date: dateKey,
      count: nextCount,
      updated_at: new Date().toISOString(),
    });
  }

  const chatMessages = [];
  for (const item of rawHistory) {
    if (
      item &&
      (item.role === "user" || item.role === "assistant") &&
      typeof item.content === "string" &&
      item.content.trim()
    ) {
      chatMessages.push({
        role: item.role,
        content: item.content.trim().slice(0, 1000),
      });
    }
  }
  chatMessages.push({ role: "user", content: message });

  const systemPrompt = buildSystemInstruction(userLevel, mode);

  async function invokeGemini() {
    const modelsToTry = Array.from(
      new Set([GEMINI_MODEL, ...GEMINI_FALLBACK_MODELS]),
    );
    const contents = chatMessages.map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    }));

    let lastErr: Error | null = null;
    for (const modelName of modelsToTry) {
      const geminiUrl =
        `https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent`;
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 20000);
      try {
        const res = await fetch(geminiUrl, {
          method: "POST",
          signal: controller.signal,
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": geminiKey,
          },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: systemPrompt }] },
            contents,
            generationConfig: {
              temperature: 0.4,
              maxOutputTokens: 512,
              responseMimeType: "application/json",
            },
          }),
        });
        if (res.ok) {
          const data = await res.json();
          return (
            data?.candidates?.[0]?.content?.parts
              ?.map((p: { text?: string }) => p.text ?? "")
              .join("") ?? ""
          );
        }
        const errBody = await res.text();
        if (res.status === 429) {
          throw new Error("UPSTREAM_RATE_LIMIT");
        }
        if (res.status === 401 || res.status === 403) {
          throw new Error(`UPSTREAM_AUTH_ERROR: ${errBody}`);
        }
        lastErr = new Error(`Gemini API ${res.status} (${modelName}): ${errBody}`);
        if (res.status === 404) {
          continue;
        }
        throw lastErr;
      } finally {
        clearTimeout(timer);
      }
    }
    throw lastErr ?? new Error("Gemini API failed for all models.");
  }

  async function invokeAnthropic() {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 20000);
    try {
      const res = await fetch("https://api.anthropic.com/v1/messages", {
        method: "POST",
        signal: controller.signal,
        headers: {
          "Content-Type": "application/json",
          "x-api-key": anthropicKey,
          "anthropic-version": "2023-06-01",
        },
        body: JSON.stringify({
          model: ANTHROPIC_MODEL,
          max_tokens: 512,
          temperature: 0.4,
          system: systemPrompt,
          messages: chatMessages,
        }),
      });
      if (!res.ok) {
        const errBody = await res.text();
        if (res.status === 429) {
          throw new Error("UPSTREAM_RATE_LIMIT");
        }
        if (res.status === 401 || res.status === 403) {
          throw new Error(`UPSTREAM_AUTH_ERROR: ${errBody}`);
        }
        throw new Error(`Anthropic API ${res.status}: ${errBody}`);
      }
      const data = await res.json();
      return (
        data?.content
          ?.map((p: { text?: string }) => p.text ?? "")
          .join("") ?? ""
      );
    } finally {
      clearTimeout(timer);
    }
  }

  async function invokeOpenAi() {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 20000);
    try {
      const res = await fetch("https://api.openai.com/v1/chat/completions", {
        method: "POST",
        signal: controller.signal,
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${openaiKey}`,
        },
        body: JSON.stringify({
          model: OPENAI_MODEL,
          temperature: 0.4,
          max_tokens: 512,
          response_format: { type: "json_object" },
          messages: [
            { role: "system", content: systemPrompt },
            ...chatMessages,
          ],
        }),
      });
      if (!res.ok) {
        const errBody = await res.text();
        if (res.status === 429) {
          throw new Error("UPSTREAM_RATE_LIMIT");
        }
        if (res.status === 401 || res.status === 403) {
          throw new Error(`UPSTREAM_AUTH_ERROR: ${errBody}`);
        }
        throw new Error(`OpenAI API ${res.status}: ${errBody}`);
      }
      const data = await res.json();
      return data?.choices?.[0]?.message?.content ?? "";
    } finally {
      clearTimeout(timer);
    }
  }

  try {
    const providerCall = geminiKey
      ? invokeGemini
      : anthropicKey
        ? invokeAnthropic
        : invokeOpenAi;

    let rawReply = "";
    try {
      rawReply = await providerCall();
    } catch (firstErr) {
      const msg = firstErr instanceof Error ? firstErr.message : String(firstErr);
      if (msg.startsWith("UPSTREAM_RATE_LIMIT") || msg.startsWith("UPSTREAM_AUTH_ERROR")) {
        throw firstErr;
      }
      rawReply = await providerCall();
    }

    if (!rawReply.trim()) {
      throw new Error("Empty response from AI provider.");
    }

    const structured = parseGeminiJson(rawReply);
    return jsonResponse({
      ...structured,
      remainingFreeMessages: remainingAfterSend,
      isPremium,
    });
  } catch (err) {
    if (!isPremium) {
      await admin.from("ai_usage").upsert({
        uid,
        date: dateKey,
        count: currentCount,
        updated_at: new Date().toISOString(),
      });
    }
    const errMsg = err instanceof Error ? err.message : String(err);
    if (errMsg.startsWith("UPSTREAM_RATE_LIMIT")) {
      return jsonResponse(
        {
          error: "The assistant is busy, try again.",
          code: "upstream-rate-limit",
        },
        429,
      );
    }
    if (errMsg.startsWith("UPSTREAM_AUTH_ERROR")) {
      return jsonResponse(
        {
          error: "AI provider API key was rejected by upstream service.",
          code: "upstream-auth-error",
          details: errMsg,
        },
        503,
      );
    }
    return jsonResponse(
      {
        error: "AI Assistant could not generate a response right now. Please try again.",
        code: "ai-upstream-error",
        details: errMsg,
      },
      502,
    );
  }
});
