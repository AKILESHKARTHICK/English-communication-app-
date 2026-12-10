import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const FREE_DAILY_LIMIT = 3;
const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") || "gemini-2.5-flash";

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

  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase server configuration missing." }, 500);
  }
  if (!geminiKey) {
    return jsonResponse(
      {
        error:
          "GEMINI_API_KEY is not configured in Supabase Edge Function secrets.",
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

  const isPremium = Boolean(profile?.is_premium);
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
            "Daily limit reached: you have used all 3 free AI messages today. Upgrade to SpeakUp Plus for unlimited messages.",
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

  const contents = [];
  for (const item of rawHistory) {
    if (
      item &&
      (item.role === "user" || item.role === "assistant") &&
      typeof item.content === "string" &&
      item.content.trim()
    ) {
      contents.push({
        role: item.role === "assistant" ? "model" : "user",
        parts: [{ text: item.content.trim().slice(0, 1000) }],
      });
    }
  }
  contents.push({ role: "user", parts: [{ text: message }] });

  try {
    const geminiUrl =
      `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`;

    async function callOnce() {
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), 20000);
      try {
        return await fetch(geminiUrl, {
          method: "POST",
          signal: controller.signal,
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": geminiKey,
          },
          body: JSON.stringify({
            systemInstruction: {
              parts: [{ text: buildSystemInstruction(userLevel, mode) }],
            },
            contents,
            generationConfig: {
              temperature: 0.4,
              maxOutputTokens: 512,
              responseMimeType: "application/json",
            },
          }),
        });
      } finally {
        clearTimeout(timer);
      }
    }

    let geminiRes = await callOnce();
    if (!geminiRes.ok && geminiRes.status >= 500) {
      geminiRes = await callOnce();
    }

    if (!geminiRes.ok) {
      const errBody = await geminiRes.text();
      if (geminiRes.status === 429) {
        throw new Error("RATE_LIMIT: upstream rate limit exceeded.");
      }
      throw new Error(`Gemini API ${geminiRes.status}: ${errBody}`);
    }

    const data = await geminiRes.json();
    const rawReply =
      data?.candidates?.[0]?.content?.parts
        ?.map((p: { text?: string }) => p.text ?? "")
        .join("") ?? "";

    if (!rawReply.trim()) {
      throw new Error("Empty response from Gemini.");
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
    return jsonResponse(
      {
        error: "AI Assistant could not generate a response right now. Please try again.",
        details: err instanceof Error ? err.message : String(err),
      },
      502,
    );
  }
});
