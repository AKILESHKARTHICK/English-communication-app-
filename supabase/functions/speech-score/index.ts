import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const FILLER_WORDS = new Set(["um", "uh", "uhm", "erm", "ah", "like"]);
const GRAMMAR_PATTERNS = [
  /\bi is\b/gi,
  /\bshe go\b/gi,
  /\bhe go\b/gi,
  /\bthey was\b/gi,
  /\bwe was\b/gi,
  /\bhe don't\b/gi,
  /\bshe don't\b/gi,
  /\bdidn't went\b/gi,
  /\ba ([aeiou][a-z]+)\b/gi,
];

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function scoreWpm(wpm: number): number {
  if (wpm <= 0) return 25;
  if (wpm >= 105 && wpm <= 155) return 96;
  if (wpm >= 80 && wpm < 105) {
    return Math.round(75 + ((wpm - 80) / 25) * 21);
  }
  if (wpm > 155 && wpm <= 190) {
    return Math.round(96 - ((wpm - 155) / 35) * 18);
  }
  if (wpm < 80) {
    return Math.max(35, Math.round((wpm / 80) * 75));
  }
  return 70;
}

function clamp(val: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, val));
}

function levenshtein(s: string, t: string): number {
  const m = s.length;
  const n = t.length;
  const prev = Array.from({ length: n + 1 }, (_, j) => j);
  const curr = new Array<number>(n + 1).fill(0);
  for (let i = 1; i <= m; i++) {
    curr[0] = i;
    for (let j = 1; j <= n; j++) {
      const cost = s[i - 1] === t[j - 1] ? 0 : 1;
      curr[j] = Math.min(curr[j - 1] + 1, prev[j] + 1, prev[j - 1] + cost);
    }
    for (let j = 0; j <= n; j++) prev[j] = curr[j];
  }
  return prev[n];
}

function similarity(a: string, b: string): number {
  if (a === b) return 1;
  const maxLen = Math.max(a.length, b.length);
  if (maxLen === 0) return 1;
  return clamp(1 - levenshtein(a, b) / maxLen, 0, 1);
}

function bestTokenSimilarity(target: string, transcript: string): number {
  const tokens = transcript
    .toLowerCase()
    .replace(/[^a-z\s]/g, " ")
    .split(/\s+/)
    .filter(Boolean);
  if (tokens.length === 0) return 0;
  let best = 0;
  for (const token of tokens) {
    best = Math.max(best, similarity(target, token));
  }
  best = Math.max(best, similarity(target, tokens.join("")));
  return best;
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
  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: "Supabase server configuration missing." }, 500);
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return jsonResponse({ error: "Sign in to score speaking attempts." }, 401);
  }

  const admin = createClient(supabaseUrl, serviceKey);
  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) {
    return jsonResponse({ error: "Session expired. Please sign in again." }, 401);
  }

  const payload = await req.json().catch(() => ({}));
  const mode = payload?.mode === "pronounce_word" ? "pronounce_word" : "speech";
  const transcript =
    typeof payload?.transcript === "string" ? payload.transcript.trim() : "";
  const durationSeconds = Math.max(
    1,
    Number(payload?.durationSeconds ?? 1) || 1,
  );
  const pauseCount = Math.max(0, Number(payload?.pauseCount ?? 0) || 0);
  const overallConfidence =
    typeof payload?.overallConfidence === "number"
      ? payload.overallConfidence
      : null;
  const wordConfidences: Record<string, number> =
    payload?.wordConfidences && typeof payload.wordConfidences === "object"
      ? payload.wordConfidences
      : {};

  if (!transcript) {
    if (mode === "pronounce_word") {
      return jsonResponse({ wordScore: 0 });
    }
    return jsonResponse({
      attemptId: `spk_${Date.now()}`,
      topicId: String(payload?.topicId ?? ""),
      topicPrompt: String(payload?.topicPrompt ?? ""),
      overallScore: 0,
      pronunciationScore: 0,
      fluencyScore: 0,
      grammarScore: 0,
      vocabularyScore: 0,
      confidenceScore: 0,
      wordsPerMinute: 0,
      pauseCount,
      fillerWordCount: 0,
      durationSeconds: Number(payload?.durationSeconds ?? 0) || 0,
      transcript: "",
      tokens: [],
      flaggedWords: [],
      createdAt: new Date().toISOString(),
    });
  }

  const rawTokens = transcript.split(/\s+/);
  let fillerWordCount = 0;
  const cleanContentWords: string[] = [];
  const flaggedSet = new Set<string>();
  const tokens = [];

  for (const raw of rawTokens) {
    const clean = raw.replace(/^[^\w]+|[^\w]+$/g, "").toLowerCase();
    const isFiller = Boolean(clean) && FILLER_WORDS.has(clean);
    if (isFiller) {
      fillerWordCount += 1;
    } else if (clean) {
      cleanContentWords.push(clean);
    }

    const wordConf =
      typeof wordConfidences[clean] === "number" ? wordConfidences[clean] : null;
    const lowWordConf = wordConf !== null && wordConf < 0.72;
    const heuristicHardWord =
      !isFiller &&
      clean.length >= 8 &&
      overallConfidence !== null &&
      overallConfidence < 0.85 &&
      flaggedSet.size < 3;

    const isMispronounced =
      !isFiller && Boolean(clean) && (lowWordConf || heuristicHardWord);
    if (isMispronounced) {
      flaggedSet.add(clean);
    }

    tokens.push({
      rawText: raw,
      cleanWord: clean,
      isMispronounced,
      isFiller,
    });
  }

  const totalWords = rawTokens.length;
  const wpm = totalWords / (durationSeconds / 60);
  const fluencyScore = clamp(
    scoreWpm(wpm) - Math.min(28, pauseCount * 5) - Math.min(24, fillerWordCount * 4),
    25,
    100,
  );

  const baseConf = Math.round((overallConfidence ?? 0.82) * 100);
  const flaggedPenalty =
    totalWords === 0 ? 0 : Math.round((flaggedSet.size / totalWords) * 45);
  const pronunciationScore = clamp(baseConf - flaggedPenalty, 35, 100);

  let grammarDeductions = 0;
  for (const pattern of GRAMMAR_PATTERNS) {
    const matches = transcript.match(pattern);
    if (matches) grammarDeductions += matches.length * 8;
  }
  for (let i = 1; i < cleanContentWords.length; i++) {
    if (cleanContentWords[i] === cleanContentWords[i - 1]) {
      grammarDeductions += 5;
    }
  }
  const lengthBonus = totalWords >= 12 ? 0 : -12;
  const grammarScore = clamp(86 + lengthBonus - grammarDeductions, 30, 100);

  const uniqueWords = new Set(cleanContentWords);
  const ttr =
    cleanContentWords.length === 0
      ? 0
      : uniqueWords.size / cleanContentWords.length;
  const longWords = cleanContentWords.filter((w) => w.length >= 6).length;
  const vocabularyScore = clamp(
    Math.round(48 + ttr * 38 + Math.min(14, longWords * 3)),
    30,
    100,
  );

  const fillerRatio = totalWords === 0 ? 0 : fillerWordCount / totalWords;
  const confidenceScore = clamp(
    88 -
      Math.round(fillerRatio * 80) -
      Math.min(20, pauseCount * 4) +
      (totalWords >= 15 ? 4 : -8),
    30,
    100,
  );

  const overallScore = clamp(
    Math.round(
      (pronunciationScore +
        fluencyScore +
        grammarScore +
        vocabularyScore +
        confidenceScore) /
        5,
    ),
    0,
    100,
  );

  if (mode === "pronounce_word") {
    const targetWord = String(payload?.targetWord ?? "").trim().toLowerCase();
    const matchScore = bestTokenSimilarity(targetWord, transcript);
    const wordScore =
      matchScore < 0.35
        ? clamp(Math.round(matchScore * 50 + confidenceScore * 0.12), 0, 28)
        : clamp(
            Math.round(
              matchScore * 68 +
                pronunciationScore * 0.17 +
                confidenceScore * 0.15,
            ),
            0,
            100,
          );
    return jsonResponse({ wordScore });
  }

  return jsonResponse({
    attemptId: `spk_${Date.now()}`,
    topicId: String(payload?.topicId ?? ""),
    topicPrompt: String(payload?.topicPrompt ?? ""),
    overallScore,
    pronunciationScore,
    fluencyScore,
    grammarScore,
    vocabularyScore,
    confidenceScore,
    wordsPerMinute: Number(wpm.toFixed(1)),
    pauseCount,
    fillerWordCount,
    durationSeconds: Number(payload?.durationSeconds ?? 0) || 0,
    transcript,
    tokens,
    flaggedWords: Array.from(flaggedSet),
    createdAt: new Date().toISOString(),
  });
});
