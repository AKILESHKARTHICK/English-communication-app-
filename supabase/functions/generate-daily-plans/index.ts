import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

/**
 * Scheduled/on-demand Edge Function that idempotently pre-generates
 * `daily_plans` (`{uid}_{yyyy-MM-dd}`) in Asia/Kolkata (`UTC+05:30`)
 * at midnight, picking the next uncompleted lessons plus today's challenge.
 */
Deno.serve(async (req) => {
  if (req.method !== 'POST') {
    return new Response(JSON.stringify({ error: 'Method not allowed' }), {
      status: 405,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!supabaseUrl || !serviceKey) {
    return new Response(
      JSON.stringify({ error: 'Missing Supabase service credentials.' }),
      { status: 500, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const admin = createClient(supabaseUrl, serviceKey);

  // Authoritative Asia/Kolkata date key (UTC+05:30, no DST).
  const nowIst = new Date(Date.now() + 5.5 * 60 * 60 * 1000);
  const dateKey = nowIst.toISOString().slice(0, 10);

  const { data: lessons, error: lessonsErr } = await admin
    .from('lessons')
    .select('id, title, section, level, order_index')
    .order('order_index', { ascending: true });

  if (lessonsErr) {
    return new Response(JSON.stringify({ error: lessonsErr.message }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  if (!lessons || lessons.length === 0) {
    return new Response(
      JSON.stringify({ created: 0, dateKey, message: 'No lessons published yet.' }),
      { status: 200, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const { data: challenge } = await admin
    .from('daily_challenges')
    .select('id')
    .eq('id', dateKey)
    .maybeSingle();

  const { data: profiles, error: profilesErr } = await admin
    .from('profiles')
    .select('id, daily_minutes');

  if (profilesErr) {
    return new Response(JSON.stringify({ error: profilesErr.message }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  let created = 0;
  for (const profile of profiles ?? []) {
    const uid = profile.id as string;
    const planId = `${uid}_${dateKey}`;
    const dailyMinutes = Number(profile.daily_minutes ?? 30);

    const { data: existing } = await admin
      .from('daily_plans')
      .select('id')
      .eq('id', planId)
      .maybeSingle();
    if (existing) continue;

    const { data: progressRows } = await admin
      .from('user_lesson_progress')
      .select('lesson_id, status, progress')
      .eq('uid', uid);

    const completedIds = new Set(
      (progressRows ?? [])
        .filter((r) => r.status === 'completed' || Number(r.progress ?? 0) >= 100)
        .map((r) => r.lesson_id as string),
    );

    const uncompleted = lessons.filter((l) => !completedIds.has(l.id as string));
    const hasChallenge = Boolean(challenge);
    const maxLessons =
      dailyMinutes <= 15 ? (hasChallenge ? 2 : 3) : (dailyMinutes >= 45 ? 4 : (hasChallenge ? 3 : 4));
    const picked = uncompleted.slice(0, maxLessons);
    if (picked.length === 0 && !hasChallenge) continue;

    const challengeMinutes = hasChallenge
      ? (dailyMinutes >= 45 ? 7 : (dailyMinutes >= 30 ? 5 : 3))
      : 0;
    const lessonBudget = dailyMinutes - challengeMinutes;
    const baseMinutes =
      picked.length > 0 ? Math.floor(lessonBudget / picked.length) : 0;
    const remainder =
      picked.length > 0 ? lessonBudget % picked.length : 0;

    const tasks = picked.map((l, idx) => ({
      id: `task_${l.id}`,
      section: l.section ?? 'grammar',
      title: l.title ?? 'Lesson',
      minutes: idx < remainder ? baseMinutes + 1 : baseMinutes,
      isCompleted: false,
      lessonUnitId: l.id,
    }));

    if (hasChallenge) {
      tasks.push({
        id: `task_challenge_${dateKey}`,
        section: 'speaking',
        title: "Today's Tough Challenge",
        minutes: challengeMinutes,
        isCompleted: false,
        lessonUnitId: dateKey,
        isChallenge: true,
      });
    }

    const totalMinutes = tasks.reduce((sum, t) => sum + t.minutes, 0);
    const { error: insertErr } = await admin.from('daily_plans').upsert(
      {
        id: planId,
        uid,
        date: dateKey,
        total_minutes: totalMinutes,
        completed_minutes: 0,
        is_completed: false,
        tasks,
      },
      { onConflict: 'id', ignoreDuplicates: true },
    );

    if (!insertErr) created += 1;
  }

  return new Response(
    JSON.stringify({ created, dateKey }),
    { status: 200, headers: { 'Content-Type': 'application/json' } },
  );
});
