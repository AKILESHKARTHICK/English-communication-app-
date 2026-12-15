import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function getIstDateInfo() {
  const istMs = Date.now() + 5.5 * 60 * 60 * 1000;
  const nowIst = new Date(istMs);
  const dateKey = nowIst.toISOString().slice(0, 10);
  const compactDate = dateKey.replace(/-/g, '');
  const epochDays = Math.floor(
    (Date.UTC(nowIst.getUTCFullYear(), nowIst.getUTCMonth(), nowIst.getUTCDate()) -
      Date.UTC(2026, 0, 1)) /
      86400000,
  );
  return { dateKey, compactDate, epochDays, nowIst };
}

async function generateWithClaude({
  apiKey,
  dateKey,
  compactDate,
  epochDays,
}: {
  apiKey: string;
  dateKey: string;
  compactDate: string;
  epochDays: number;
}) {
  const prompt = [
    `Generate fresh English learning content for date ${dateKey} (IST).`,
    'Return ONLY valid JSON with exact shape:',
    '{',
    '  "lessons": [5 objects covering sections "pronunciation", "speaking", "grammar", "vocabulary", "listening", each with "title" (concise 4-7 words), "section", "level" ("All"|"Beginner"|"Intermediate"|"Advanced")],',
    '  "speakingTopics": [4 objects covering levels "Beginner", "Intermediate", "Advanced", "Expert", each with "title" (1 clear speaking prompt), "level", "estimated_minutes" (2-4), "target_seconds" (60-120), "reference_sentence" (1 natural English sentence to read aloud for comparison)],',
    '  "challenge": { "prompt": "short daily tough speaking challenge", "instruction": "1 concise coaching tip" }',
    '}',
  ].join('\n');

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 18000);
  try {
    const res = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      signal: controller.signal,
      headers: {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        model: Deno.env.get('CLAUDE_MODEL') ?? 'claude-3-5-haiku-latest',
        max_tokens: 1400,
        temperature: 0.7,
        messages: [{ role: 'user', content: prompt }],
      }),
    });
    if (!res.ok) throw new Error(`Anthropic HTTP ${res.status}`);
    const payload = await res.json();
    const rawText = (payload?.content ?? [])
      .filter((b: { type?: string }) => b.type === 'text')
      .map((b: { text?: string }) => b.text ?? '')
      .join('\n')
      .replace(/^```json\s*/i, '')
      .replace(/^```\s*/i, '')
      .replace(/```\s*$/i, '')
      .trim();
    const parsed = JSON.parse(rawText);
    const baseOrder = Math.max(0, epochDays) * 10;

    const lessons = (Array.isArray(parsed.lessons) ? parsed.lessons : [])
      .slice(0, 5)
      .map((l: Record<string, unknown>, idx: number) => ({
        id: `lesson_${compactDate}_${idx + 1}`,
        title: String(l.title ?? 'Daily Practice'),
        section: String(l.section ?? 'grammar'),
        level: String(l.level ?? 'All'),
        order_index: baseOrder + idx + 1,
        unlock_threshold: 50,
        lesson_date: dateKey,
      }));

    const topics = (Array.isArray(parsed.speakingTopics) ? parsed.speakingTopics : [])
      .slice(0, 4)
      .map((t: Record<string, unknown>, idx: number) => ({
        id: `topic_${compactDate}_${idx + 1}`,
        title: String(t.title ?? 'Describe your daily goals.'),
        level: String(t.level ?? 'Intermediate'),
        estimated_minutes: Number(t.estimated_minutes ?? 2),
        target_seconds: Number(t.target_seconds ?? 90),
        reference_sentence: String(
          t.reference_sentence ?? 'Consistent daily practice strengthens spoken fluency.',
        ),
        topic_date: dateKey,
        locale: String(t.locale ?? 'All'),
        order_index: idx + 1,
      }));

    const challenge = {
      id: dateKey,
      prompt: String(
        parsed.challenge?.prompt ??
          'Speak for 60 seconds about one skill you improved this week without filler words.',
      ),
      instruction: String(
        parsed.challenge?.instruction ??
          'Pause cleanly at punctuation instead of saying "um" or "uh".',
      ),
    };

    if (lessons.length < 5 || topics.length < 4) {
      throw new Error('Incomplete AI daily content payload.');
    }
    return { lessons, topics, challenge };
  } finally {
    clearTimeout(timeout);
  }
}

/**
 * Scheduled/on-demand Edge Function that runs daily at 00:00 Asia/Kolkata:
 * 1) Ensures `premium_plans` exist.
 * 2) Generates fresh daily lessons, speaking topics, and daily challenge via
 *    Claude AI (if ANTHROPIC_API_KEY is set) or via `generate_daily_speakup_content` SQL RPC.
 */
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!supabaseUrl || !serviceKey) {
    return jsonResponse({ error: 'Missing Supabase service credentials.' }, 500);
  }

  const admin = createClient(supabaseUrl, serviceKey);
  const { dateKey, compactDate, epochDays } = getIstDateInfo();

  // Always ensure premium plans exist.
  await admin.from('premium_plans').upsert(
    [
      {
        id: 'monthly',
        product_id: 'speakup_plus_1m',
        duration_label: '1 month',
        price_label: 'Rs 49',
        price_inr: 49,
        badge_label: null,
        order_index: 1,
        is_active: true,
      },
      {
        id: 'quarterly',
        product_id: 'speakup_plus_3m',
        duration_label: '3 months',
        price_label: 'Rs 99',
        price_inr: 99,
        badge_label: 'Popular',
        order_index: 2,
        is_active: true,
      },
      {
        id: 'yearly',
        product_id: 'speakup_plus_12m',
        duration_label: '12 months',
        price_label: 'Rs 150',
        price_inr: 150,
        badge_label: 'Best value',
        order_index: 3,
        is_active: true,
      },
    ],
    { onConflict: 'id' },
  );

  const anthropicKey = Deno.env.get('ANTHROPIC_API_KEY') ?? '';
  if (anthropicKey) {
    try {
      const generated = await generateWithClaude({
        apiKey: anthropicKey,
        dateKey,
        compactDate,
        epochDays,
      });
      await admin.from('lessons').upsert(generated.lessons, { onConflict: 'id' });
      await admin.from('speaking_topics').upsert(generated.topics, { onConflict: 'id' });
      await admin.from('daily_challenges').upsert(generated.challenge, { onConflict: 'id' });
      const { data: qData } = await admin.rpc('generate_daily_placement_questions', {
        target_date: dateKey,
      });
      return jsonResponse({
        source: 'claude',
        dateKey,
        lessonsUpserted: generated.lessons.length,
        topicsUpserted: generated.topics.length,
        dailyQuestions: qData ?? null,
      });
    } catch (_) {
      // Fall through cleanly to deterministic SQL generator so midnight generation never fails.
    }
  }

  const { data, error } = await admin.rpc('generate_daily_speakup_content');
  if (error) {
    return jsonResponse({ error: error.message }, 500);
  }
  const { data: qData } = await admin.rpc('generate_daily_placement_questions', {
    target_date: dateKey,
  });
  return jsonResponse({
    source: 'sql_rpc',
    result: data,
    dailyQuestions: qData ?? null,
  });
});
