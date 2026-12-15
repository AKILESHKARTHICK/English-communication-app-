-- SpeakUp Daily Content Generator (Lessons, Speaking Topics, Daily Challenge),
-- Premium Plans Seed, and Automatic Midnight (Asia/Kolkata) Scheduler.
-- Run this script in Supabase Dashboard -> SQL Editor. Safe & idempotent to re-run.

-- 1. Ensure required tables & columns exist
create table if not exists public.lessons (
  id text primary key,
  title text not null,
  section text not null,
  level text not null default 'All',
  order_index integer not null default 0,
  unlock_threshold integer not null default 50,
  lesson_date text,
  created_at timestamptz not null default now()
);
alter table public.lessons add column if not exists level text not null default 'All';
alter table public.lessons add column if not exists lesson_date text;
alter table public.lessons enable row level security;
drop policy if exists "lessons_read_authenticated" on public.lessons;
create policy "lessons_read_authenticated" on public.lessons
  for select using (auth.role() = 'authenticated');

create table if not exists public.user_lesson_progress (
  uid uuid not null references auth.users (id) on delete cascade,
  lesson_id text not null references public.lessons (id) on delete cascade,
  status text not null default 'unlocked' check (status in ('locked', 'unlocked', 'completed')),
  progress integer not null default 0 check (progress >= 0 and progress <= 100),
  score integer,
  completed_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (uid, lesson_id)
);
alter table public.user_lesson_progress enable row level security;
drop policy if exists "user_lesson_progress_own" on public.user_lesson_progress;
create policy "user_lesson_progress_own" on public.user_lesson_progress
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

create table if not exists public.speaking_topics (
  id text primary key,
  title text not null,
  level text not null,
  estimated_minutes integer not null default 2,
  target_seconds integer not null default 90,
  reference_sentence text,
  topic_date text,
  locale text not null default 'All',
  order_index integer not null default 0,
  created_at timestamptz not null default now()
);
alter table public.speaking_topics add column if not exists reference_sentence text;
alter table public.speaking_topics add column if not exists topic_date text;
alter table public.speaking_topics add column if not exists locale text not null default 'All';
alter table public.speaking_topics enable row level security;
drop policy if exists "speaking_topics_read_authenticated" on public.speaking_topics;
create policy "speaking_topics_read_authenticated" on public.speaking_topics
  for select using (auth.role() = 'authenticated');

create table if not exists public.daily_challenges (
  id text primary key,
  prompt text not null,
  instruction text not null default '',
  created_at timestamptz not null default now()
);
alter table public.daily_challenges enable row level security;
drop policy if exists "daily_challenges_read_authenticated" on public.daily_challenges;
create policy "daily_challenges_read_authenticated" on public.daily_challenges
  for select using (auth.role() = 'authenticated');

create table if not exists public.user_challenge_completions (
  uid uuid not null references auth.users (id) on delete cascade,
  challenge_id text not null references public.daily_challenges (id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (uid, challenge_id)
);
alter table public.user_challenge_completions enable row level security;
drop policy if exists "user_challenge_completions_own" on public.user_challenge_completions;
create policy "user_challenge_completions_own" on public.user_challenge_completions
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

create table if not exists public.pronounce_words (
  id text primary key,
  word text not null,
  phonetic text not null,
  tip text not null,
  example text not null,
  order_index integer not null default 0,
  created_at timestamptz not null default now()
);
alter table public.pronounce_words enable row level security;
drop policy if exists "pronounce_words_read_authenticated" on public.pronounce_words;
create policy "pronounce_words_read_authenticated" on public.pronounce_words
  for select using (auth.role() = 'authenticated');

create table if not exists public.premium_plans (
  id text primary key,
  product_id text not null unique,
  duration_label text not null,
  price_label text not null,
  price_inr integer not null check (price_inr > 0),
  badge_label text,
  order_index integer not null default 0,
  is_active boolean not null default true
);
alter table public.premium_plans enable row level security;
drop policy if exists "premium_plans_read_authenticated" on public.premium_plans;
create policy "premium_plans_read_authenticated" on public.premium_plans
  for select using (auth.role() = 'authenticated');

create table if not exists public.payment_orders (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references auth.users (id) on delete cascade,
  plan_id text not null references public.premium_plans (id),
  product_id text not null,
  amount_paise integer not null,
  currency text not null default 'INR',
  razorpay_order_id text not null unique,
  razorpay_payment_id text,
  status text not null default 'created',
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
alter table public.payment_orders enable row level security;
drop policy if exists "payment_orders_select_own" on public.payment_orders;
create policy "payment_orders_select_own" on public.payment_orders
  for select using (auth.uid() = uid);

create table if not exists public.ai_usage (
  uid uuid not null references auth.users (id) on delete cascade,
  date text not null,
  count integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (uid, date)
);
alter table public.ai_usage enable row level security;
drop policy if exists "ai_usage_select_own" on public.ai_usage;
create policy "ai_usage_select_own" on public.ai_usage
  for select using (auth.uid() = uid);

create table if not exists public.ai_chat_messages (
  id text primary key,
  uid uuid not null references auth.users (id) on delete cascade,
  role text not null check (role in ('user', 'assistant')),
  raw_text text not null default '',
  tag text,
  corrected_sentence text,
  explanation text,
  follow_up text,
  created_at timestamptz not null default now()
);
create index if not exists idx_ai_chat_messages_uid_created
  on public.ai_chat_messages (uid, created_at desc);
alter table public.ai_chat_messages enable row level security;
drop policy if exists "ai_chat_messages_own" on public.ai_chat_messages;
create policy "ai_chat_messages_own" on public.ai_chat_messages
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- Ensure questions supports daily auto-generated 50-question sets
alter table public.questions add column if not exists audio_text text;
alter table public.questions add column if not exists test_category text not null default 'placement';
alter table public.questions add column if not exists question_date text;
create index if not exists idx_questions_daily_lookup
  on public.questions (test_category, question_date, order_index);

-- 2. Ensure Premium Plans are always present
insert into public.premium_plans (id, product_id, duration_label, price_label, price_inr, badge_label, order_index, is_active)
values
  ('monthly', 'speakup_plus_1m', '1 month', 'Rs 49', 49, null, 1, true),
  ('quarterly', 'speakup_plus_3m', '3 months', 'Rs 99', 99, 'Popular', 2, true),
  ('yearly', 'speakup_plus_12m', '12 months', 'Rs 150', 150, 'Best value', 3, true)
on conflict (id) do update set
  product_id = excluded.product_id,
  duration_label = excluded.duration_label,
  price_label = excluded.price_label,
  price_inr = excluded.price_inr,
  badge_label = excluded.badge_label,
  order_index = excluded.order_index,
  is_active = excluded.is_active;

-- 3. Server-side Daily Content Generator (Asia/Kolkata date)
-- Idempotently generates 5 daily lessons, 4 speaking topics, and 1 daily challenge
-- for `target_date` without modifying or breaking completed user progress.
create or replace function public.generate_daily_speakup_content(
  target_date date default (timezone('Asia/Kolkata', now()))::date
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_date_key text := to_char(target_date, 'YYYY-MM-DD');
  v_compact_date text := to_char(target_date, 'YYYYMMDD');
  v_day_label text := to_char(target_date, 'Mon DD');
  v_epoch_days integer := (target_date - date '2026-01-01');
  v_theme_idx integer := ((v_epoch_days % 7) + 7) % 7;
  v_base_order integer := greatest(0, v_epoch_days) * 10;

  v_themes text[] := array[
    'Workplace Introductions & Clarity',
    'Interview Storytelling & Impact',
    'Daily Conversation & Active Listening',
    'Clear Accent & Sentence Stress',
    'Academic & Presentation Fluency',
    'Phone & Video Meeting Confidence',
    'Real-World Opinions & Polite Debate'
  ];

  v_pron_titles text[] := array[
    'Word Stress & Vowel Clarity',
    'TH, V & W Contrast Drill',
    'Linking Words Naturally',
    'Intonation for Politeness',
    'Consonant Cluster Precision',
    'Clear Ending Consonants',
    'Sentence Rhythm & Pacing'
  ];

  v_speak_titles text[] := array[
    '60-Second Self Introduction',
    'STAR Method Project Story',
    'Describing a Daily Routine',
    'Explaining a Problem & Solution',
    'Structuring a 2-Minute Opinion',
    'Handling Unexpected Questions',
    'Summarizing Key Takeaways'
  ];

  v_gram_titles text[] := array[
    'Present Simple vs Continuous',
    'Past Simple & Present Perfect',
    'Prepositions of Time & Place',
    'Subject-Verb Agreement Mastery',
    'Modal Verbs for Polite Requests',
    'Conditionals for Real Scenarios',
    'Active vs Passive Voice Clarity'
  ];

  v_vocab_titles text[] := array[
    'Everyday Office Phrasal Verbs',
    'Impact Action Verbs for Interviews',
    'Natural Transition Phrases',
    'Common Collocations in Speech',
    'Precision Adjectives & Adverbs',
    'Polite Disagreement Expressions',
    'High-Frequency Academic Words'
  ];

  v_list_titles text[] := array[
    'Catching Key Details in Dialogue',
    'Understanding Rapid Instructions',
    'Speaker Tone & Attitude Clues',
    'Numbers, Dates & Schedules Check',
    'Following Multi-Step Conversations',
    'Distinguishing Similar Sounding Words',
    'Listening for Summary & Intent'
  ];

  v_topic_beginner text[] := array[
    'Introduce yourself, your college or work, and one hobby you enjoy.',
    'Describe your typical morning routine and how you prepare for the day.',
    'Talk about your favorite meal and explain how it is prepared.',
    'Describe a place in your hometown you recommend visitors see.',
    'Share what motivated you to start improving your English speaking.',
    'Talk about a friend or family member who inspires you.',
    'Describe what you usually do on weekends to relax and recharge.'
  ];
  v_ref_beginner text[] := array[
    'Hello everyone, my name is Akil and I enjoy learning new technology every week.',
    'I usually wake up at six thirty in the morning and review my study plan.',
    'My favorite weekend dish uses fresh vegetables, rice, and warm spices.',
    'If you visit my hometown, you should definitely walk through the central park.',
    'Practicing English for thirty minutes daily helps me speak with greater confidence.',
    'My older sister always encourages me to stay calm and solve problems step by step.',
    'On Sunday afternoons I read a book and prepare my schedule for Monday.'
  ];

  v_topic_intermediate text[] := array[
    'Explain a recent project or assignment you completed and what you learned.',
    'Compare studying alone versus working in a small group.',
    'Describe a mistake you fixed recently and how you approached it.',
    'Talk about a useful app or tool that improves your daily productivity.',
    'Share how you stay focused when you have multiple deadlines.',
    'Describe an event you organized or helped plan for your team or class.',
    'Explain one skill you want to master over the next six months.'
  ];
  v_ref_intermediate text[] := array[
    'During our team project, clear communication helped us finish two days before the deadline.',
    'Working in small groups allows us to exchange ideas while staying focused on one goal.',
    'When the build failed, I checked the error logs carefully and tested the fix step by step.',
    'Setting clear daily goals makes complex tasks much easier to track and complete.',
    'Breaking a large assignment into small milestones keeps me calm under pressure.',
    'We assigned each member a clear role so everyone knew what to deliver on time.',
    'Over the next six months, I plan to practice fluent speaking in mock interviews.'
  ];

  v_topic_advanced text[] := array[
    'Walk an interviewer through a difficult trade-off you had to defend with data.',
    'Explain a complex technical concept to someone without a technical background.',
    'Respond politely to a teammate who disagrees with your proposed timeline.',
    'Summarize how emerging technology is changing entry-level careers in your field.',
    'Discuss why clear documentation and spoken updates are equally vital for teams.',
    'Present a two-minute pitch for an initiative you would launch at your campus or company.',
    'Reflect on constructive feedback that changed how you approach collaboration.'
  ];
  v_ref_advanced text[] := array[
    'Although the simpler design launched faster, our benchmarks showed the second option scaled reliably.',
    'Think of an index like a book table of contents that lets the database jump directly to the page.',
    'I understand your concern about the timeline, so let us test the core feature before committing.',
    'Automated tools speed up routine work, which makes critical thinking and clear communication even more valuable.',
    'Written documentation preserves decisions long term, while concise spoken updates keep teammates aligned.',
    'Our campus initiative pairs first-year students with mentors to improve practical communication skills.',
    'After receiving feedback to slow down my pace, my presentation clarity improved noticeably.'
  ];

  v_topic_expert text[] := array[
    'Deliver an executive summary evaluating risks, costs, and expected impact of a major change.',
    'Debate both sides of remote versus in-office collaboration for early-career professionals.',
    'Handle a skeptical stakeholder question with poise, structure, and measurable evidence.',
    'Articulate a five-year vision combining continuous learning and leadership.',
    'Analyze a communication breakdown across teams and outline your recovery protocol.',
    'Persuade a panel to adopt a sustainable practice despite higher initial cost.',
    'Synthesize three lessons from your hardest challenge into actionable advice for peers.'
  ];
  v_ref_expert text[] := array[
    'While initial migration costs are measurable, reducing operational downtime yields a net positive return within two quarters.',
    'Hybrid collaboration preserves deep focus time while protecting spontaneous mentorship for newer colleagues.',
    'That is an insightful question; let me walk through the exact pilot metrics before addressing edge cases.',
    'Sustained leadership requires pairing technical competence with empathetic, transparent communication.',
    'By establishing shared checkpoints and explicit ownership, we eliminated recurring handoff delays across teams.',
    'Investing in durable infrastructure today lowers maintenance overhead and strengthens long-term resilience.',
    'Clarity under uncertainty begins with listening closely, stating constraints honestly, and testing assumptions quickly.'
  ];

  v_challenges text[] := array[
    'Speak for 60 seconds without using "um" or "uh" about one goal for this week.',
    'Answer "Tell me about yourself" in 45 seconds using a clear past-present-future structure.',
    'Explain your favorite subject to a friend in simple, energetic English.',
    'Read today''s Advanced sentence aloud three times with steady pauses at every comma.',
    'Describe a challenge you overcame in 3 crisp sentences: situation, action, result.',
    'Ask and answer two polite follow-up questions as if in a job interview.',
    'Summarize what you practiced today in 40 seconds with zero filler words.'
  ];

  v_theme text;
  v_lessons_count integer := 0;
  v_topics_count integer := 0;
  v_questions_result jsonb;
begin
  v_theme := v_themes[v_theme_idx + 1];

  -- Ensure daily 50-question assessment bank is also up-to-date
  v_questions_result := public.generate_daily_placement_questions(target_date);

  -- Ensure premium plans exist
  insert into public.premium_plans (id, product_id, duration_label, price_label, price_inr, badge_label, order_index, is_active)
  values
    ('monthly', 'speakup_plus_1m', '1 month', 'Rs 49', 49, null, 1, true),
    ('quarterly', 'speakup_plus_3m', '3 months', 'Rs 99', 99, 'Popular', 2, true),
    ('yearly', 'speakup_plus_12m', '12 months', 'Rs 150', 150, 'Best value', 3, true)
  on conflict (id) do nothing;

  -- Upsert today's 5 lessons (idempotent per date)
  insert into public.lessons (id, title, section, level, order_index, unlock_threshold, lesson_date)
  values
    ('lesson_' || v_compact_date || '_1', v_day_label || ': ' || v_pron_titles[v_theme_idx + 1], 'pronunciation', 'All', v_base_order + 1, 50, v_date_key),
    ('lesson_' || v_compact_date || '_2', v_day_label || ': ' || v_speak_titles[v_theme_idx + 1], 'speaking', 'All', v_base_order + 2, 50, v_date_key),
    ('lesson_' || v_compact_date || '_3', v_day_label || ': ' || v_gram_titles[v_theme_idx + 1], 'grammar', 'All', v_base_order + 3, 50, v_date_key),
    ('lesson_' || v_compact_date || '_4', v_day_label || ': ' || v_vocab_titles[v_theme_idx + 1], 'vocabulary', 'All', v_base_order + 4, 50, v_date_key),
    ('lesson_' || v_compact_date || '_5', v_day_label || ': ' || v_list_titles[v_theme_idx + 1], 'listening', 'All', v_base_order + 5, 50, v_date_key)
  on conflict (id) do update set
    title = excluded.title,
    section = excluded.section,
    level = excluded.level,
    order_index = excluded.order_index,
    lesson_date = excluded.lesson_date;
  get diagnostics v_lessons_count = row_count;

  -- Upsert today's speaking topics across all 4 placement levels & 3 English locales (en-IN, en-US, en-GB)
  insert into public.speaking_topics (id, title, level, estimated_minutes, target_seconds, reference_sentence, topic_date, locale, order_index)
  values
    ('topic_' || v_compact_date || '_beg_in_1', v_topic_beginner[v_theme_idx + 1] || ' (Indian English context)', 'Beginner', 2, 60, v_ref_beginner[v_theme_idx + 1], v_date_key, 'en-IN', 1),
    ('topic_' || v_compact_date || '_beg_in_2', v_topic_beginner[((v_theme_idx + 1) % 7) + 1] || ' (Indian English context)', 'Beginner', 2, 60, v_ref_beginner[((v_theme_idx + 1) % 7) + 1], v_date_key, 'en-IN', 2),
    ('topic_' || v_compact_date || '_beg_us_1', v_topic_beginner[v_theme_idx + 1] || ' (US English context)', 'Beginner', 2, 60, v_ref_beginner[v_theme_idx + 1], v_date_key, 'en-US', 3),
    ('topic_' || v_compact_date || '_beg_us_2', v_topic_beginner[((v_theme_idx + 2) % 7) + 1] || ' (US English context)', 'Beginner', 2, 60, v_ref_beginner[((v_theme_idx + 2) % 7) + 1], v_date_key, 'en-US', 4),
    ('topic_' || v_compact_date || '_beg_gb_1', v_topic_beginner[v_theme_idx + 1] || ' (British English context)', 'Beginner', 2, 60, v_ref_beginner[v_theme_idx + 1], v_date_key, 'en-GB', 5),
    ('topic_' || v_compact_date || '_beg_gb_2', v_topic_beginner[((v_theme_idx + 3) % 7) + 1] || ' (British English context)', 'Beginner', 2, 60, v_ref_beginner[((v_theme_idx + 3) % 7) + 1], v_date_key, 'en-GB', 6),

    ('topic_' || v_compact_date || '_int_in_1', v_topic_intermediate[v_theme_idx + 1] || ' (Indian workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[v_theme_idx + 1], v_date_key, 'en-IN', 7),
    ('topic_' || v_compact_date || '_int_in_2', v_topic_intermediate[((v_theme_idx + 1) % 7) + 1] || ' (Indian workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[((v_theme_idx + 1) % 7) + 1], v_date_key, 'en-IN', 8),
    ('topic_' || v_compact_date || '_int_us_1', v_topic_intermediate[v_theme_idx + 1] || ' (US workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[v_theme_idx + 1], v_date_key, 'en-US', 9),
    ('topic_' || v_compact_date || '_int_us_2', v_topic_intermediate[((v_theme_idx + 2) % 7) + 1] || ' (US workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[((v_theme_idx + 2) % 7) + 1], v_date_key, 'en-US', 10),
    ('topic_' || v_compact_date || '_int_gb_1', v_topic_intermediate[v_theme_idx + 1] || ' (UK workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[v_theme_idx + 1], v_date_key, 'en-GB', 11),
    ('topic_' || v_compact_date || '_int_gb_2', v_topic_intermediate[((v_theme_idx + 3) % 7) + 1] || ' (UK workplace focus)', 'Intermediate', 3, 90, v_ref_intermediate[((v_theme_idx + 3) % 7) + 1], v_date_key, 'en-GB', 12),

    ('topic_' || v_compact_date || '_adv_in_1', v_topic_advanced[v_theme_idx + 1] || ' (Indian English precision)', 'Advanced', 3, 90, v_ref_advanced[v_theme_idx + 1], v_date_key, 'en-IN', 13),
    ('topic_' || v_compact_date || '_adv_in_2', v_topic_advanced[((v_theme_idx + 1) % 7) + 1] || ' (Indian English precision)', 'Advanced', 3, 90, v_ref_advanced[((v_theme_idx + 1) % 7) + 1], v_date_key, 'en-IN', 14),
    ('topic_' || v_compact_date || '_adv_us_1', v_topic_advanced[v_theme_idx + 1] || ' (US English precision)', 'Advanced', 3, 90, v_ref_advanced[v_theme_idx + 1], v_date_key, 'en-US', 15),
    ('topic_' || v_compact_date || '_adv_us_2', v_topic_advanced[((v_theme_idx + 2) % 7) + 1] || ' (US English precision)', 'Advanced', 3, 90, v_ref_advanced[((v_theme_idx + 2) % 7) + 1], v_date_key, 'en-US', 16),
    ('topic_' || v_compact_date || '_adv_gb_1', v_topic_advanced[v_theme_idx + 1] || ' (UK English precision)', 'Advanced', 3, 90, v_ref_advanced[v_theme_idx + 1], v_date_key, 'en-GB', 17),
    ('topic_' || v_compact_date || '_adv_gb_2', v_topic_advanced[((v_theme_idx + 3) % 7) + 1] || ' (UK English precision)', 'Advanced', 3, 90, v_ref_advanced[((v_theme_idx + 3) % 7) + 1], v_date_key, 'en-GB', 18),

    ('topic_' || v_compact_date || '_exp_in_1', v_topic_expert[v_theme_idx + 1] || ' (en-IN executive brief)', 'Expert', 4, 120, v_ref_expert[v_theme_idx + 1], v_date_key, 'en-IN', 19),
    ('topic_' || v_compact_date || '_exp_in_2', v_topic_expert[((v_theme_idx + 1) % 7) + 1] || ' (en-IN executive brief)', 'Expert', 4, 120, v_ref_expert[((v_theme_idx + 1) % 7) + 1], v_date_key, 'en-IN', 20),
    ('topic_' || v_compact_date || '_exp_us_1', v_topic_expert[v_theme_idx + 1] || ' (en-US executive brief)', 'Expert', 4, 120, v_ref_expert[v_theme_idx + 1], v_date_key, 'en-US', 21),
    ('topic_' || v_compact_date || '_exp_us_2', v_topic_expert[((v_theme_idx + 2) % 7) + 1] || ' (en-US executive brief)', 'Expert', 4, 120, v_ref_expert[((v_theme_idx + 2) % 7) + 1], v_date_key, 'en-US', 22),
    ('topic_' || v_compact_date || '_exp_gb_1', v_topic_expert[v_theme_idx + 1] || ' (en-GB executive brief)', 'Expert', 4, 120, v_ref_expert[v_theme_idx + 1], v_date_key, 'en-GB', 23),
    ('topic_' || v_compact_date || '_exp_gb_2', v_topic_expert[((v_theme_idx + 3) % 7) + 1] || ' (en-GB executive brief)', 'Expert', 4, 120, v_ref_expert[((v_theme_idx + 3) % 7) + 1], v_date_key, 'en-GB', 24)
  on conflict (id) do update set
    title = excluded.title,
    level = excluded.level,
    estimated_minutes = excluded.estimated_minutes,
    target_seconds = excluded.target_seconds,
    reference_sentence = excluded.reference_sentence,
    topic_date = excluded.topic_date,
    locale = excluded.locale,
    order_index = excluded.order_index;
  get diagnostics v_topics_count = row_count;

  -- Upsert today's tough challenge
  insert into public.daily_challenges (id, prompt, instruction)
  values (
    v_date_key,
    v_challenges[v_theme_idx + 1],
    'Focus theme: ' || v_theme || '. Aim for steady pace and clear word endings.'
  )
  on conflict (id) do update set
    prompt = excluded.prompt,
    instruction = excluded.instruction;

  return jsonb_build_object(
    'dateKey', v_date_key,
    'theme', v_theme,
    'lessonsUpserted', v_lessons_count,
    'topicsUpserted', v_topics_count,
    'dailyQuestions', v_questions_result
  );
end;
$$;

-- 3b. Daily 50-Question Bank Generator (15 Pronunciation, 10 Speaking, 10 Grammar, 5 Vocabulary, 10 Listening)
create or replace function public.generate_daily_placement_questions(
  target_date date default (timezone('Asia/Kolkata', now()))::date
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_date_key text := to_char(target_date, 'YYYY-MM-DD');
  v_compact_date text := to_char(target_date, 'YYYYMMDD');
  v_epoch_days integer := greatest(0, (target_date - date '2026-01-01'));
  v_existing_count integer := 0;
  v_inserted integer := 0;

  -- Pool of 30 Pronunciation questions -> picks 15 rotated daily
  v_p_pool jsonb := '[
    {"q":"Which letter is silent in the word \"subtle\"?","opts":["s","u","b","t"],"ans":2,"exp":"The letter \"b\" is silent in \"subtle\", pronounced /ˈsʌt.əl/."},
    {"q":"Which syllable is stressed in \"photography\"?","opts":["PHO-to-graph-y","pho-TO-graph-y","pho-to-GRAPH-y","pho-to-graph-Y"],"ans":1,"exp":"In \"photography\", primary stress falls on the second syllable: pho-TO-gra-phy."},
    {"q":"Which word has a silent \"k\"?","opts":["keep","knight","kite","kind"],"ans":1,"exp":"Words beginning with \"kn-\" like \"knight\" have a silent \"k\"."},
    {"q":"How is the \"-ed\" ending pronounced in \"worked\"?","opts":["/d/","/t/","/ɪd/","silent"],"ans":1,"exp":"After the voiceless consonant /k/, the \"-ed\" ending sounds like /t/."},
    {"q":"How is the \"-ed\" ending pronounced in \"decided\"?","opts":["/t/","/d/","/ɪd/","/s/"],"ans":2,"exp":"After /d/ or /t/, \"-ed\" adds an extra syllable pronounced /ɪd/."},
    {"q":"How is the \"-ed\" ending pronounced in \"played\"?","opts":["/t/","/d/","/ɪd/","/z/"],"ans":1,"exp":"After a vowel or voiced consonant, \"-ed\" is pronounced /d/."},
    {"q":"Which word rhymes with \"through\"?","opts":["cough","rough","blue","though"],"ans":2,"exp":"\"Through\" (/θruː/) rhymes with \"blue\" (/bluː/)."},
    {"q":"Which pair uses the long vowel sound /iː/ in the first word?","opts":["ship / sheep","seat / sit","bit / beat","live / leave"],"ans":1,"exp":"\"Seat\" contains the long /iː/ sound, while \"sit\" has short /ɪ/."},
    {"q":"Which letter is silent in \"honest\"?","opts":["h","o","n","t"],"ans":0,"exp":"The initial \"h\" is silent in \"honest\", \"hour\", and \"honor\"."},
    {"q":"Where is the primary stress in the noun \"PREsent\" vs verb \"preSENT\"?","opts":["Second syllable in both","First syllable for noun","Third syllable for verb","Equal stress in both"],"ans":1,"exp":"Two-syllable noun/verb pairs stress the first syllable for nouns (PREsent) and second for verbs."},
    {"q":"Which word starts with a voiced \"th\" sound /ð/ like \"this\"?","opts":["think","three","thank","there"],"ans":3,"exp":"\"There\" starts with voiced /ð/, while \"think\", \"three\", and \"thank\" start with voiceless /θ/."},
    {"q":"Which letter is silent in \"receipt\"?","opts":["r","c","p","t"],"ans":2,"exp":"The letter \"p\" is silent in \"receipt\" (/rɪˈsiːt/)."},
    {"q":"Which word contains a silent \"w\"?","opts":["wait","write","win","west"],"ans":1,"exp":"In \"wr-\" words such as \"write\" and \"wrong\", the \"w\" is silent."},
    {"q":"Which syllable is stressed in \"inFORmation\"?","opts":["IN","for","MA","tion"],"ans":2,"exp":"Words ending in \"-tion\" always place primary stress right before \"-tion\": in-for-MA-tion."},
    {"q":"How is the \"ch\" pronounced in \"chemistry\"?","opts":["/tʃ/ like chair","/ʃ/ like shoe","/k/ like cat","/s/ like sun"],"ans":2,"exp":"In Greek-origin words like \"chemistry\" and \"school\", \"ch\" sounds like /k/."},
    {"q":"Which word has a different vowel sound from the others?","opts":["food","moon","good","soon"],"ans":2,"exp":"\"Good\" has the short vowel /ʊ/, while \"food\", \"moon\", and \"soon\" use long /uː/."},
    {"q":"Which letter is silent in \"Wednesday\"?","opts":["W","d","s","y"],"ans":1,"exp":"The first \"d\" is normally silent in \"Wednesday\" (/ˈwenz.deɪ/)."},
    {"q":"How is the final \"-s\" pronounced in \"watches\"?","opts":["/s/","/z/","/ɪz/","silent"],"ans":2,"exp":"After sibilants like /tʃ/, the plural/verb ending is pronounced /ɪz/."},
    {"q":"Which pair sounds identical (homophones)?","opts":["advice / advise","flower / flour","desert / dessert","quiet / quite"],"ans":1,"exp":"\"Flower\" and \"flour\" are both pronounced /ˈflaʊ.ər/."},
    {"q":"Which syllable is stressed in \"deVELopment\"?","opts":["DE","VEL","op","MENT"],"ans":1,"exp":"In \"development\", primary stress is on the second syllable: de-VEL-op-ment."},
    {"q":"Which word starts with /v/ (top teeth gently on bottom lip)?","opts":["west","very","wait","wear"],"ans":1,"exp":"\"Very\" begins with /v/ (teeth-to-lip contact), whereas \"west\" uses rounded lips /w/."},
    {"q":"Which letter is silent in \"plumber\"?","opts":["p","u","m","b"],"ans":3,"exp":"The \"b\" is silent after \"m\" in \"plumber\", \"climb\", and \"thumb\"."},
    {"q":"Which intonation is normally used for yes/no questions like \"Are you ready?\"?","opts":["Rising at the end","Falling sharply early","Monotone throughout","Whispered ending"],"ans":0,"exp":"English yes/no questions typically use rising intonation on the final stressed word."},
    {"q":"Which word contains the /ʃ/ (\"sh\") sound?","opts":["measure","sugar","choose","vision"],"ans":1,"exp":"\"Sugar\" starts with the /ʃ/ sound (/ˈʃʊɡ.ər/)."},
    {"q":"Which letter is silent in \"castle\"?","opts":["c","a","t","l"],"ans":2,"exp":"The \"t\" is silent in \"castle\" and \"listen\"."},
    {"q":"Where is primary stress in \"comMUnicate\"?","opts":["COM","MU","ni","CATE"],"ans":1,"exp":"\"Communicate\" places primary stress on the second syllable: com-MU-ni-cate."},
    {"q":"Which word ends with an /ŋ/ (\"ng\") nasal sound without a hard /g/ release?","opts":["finger","singer","anger","longer"],"ans":1,"exp":"\"Singer\" ends the root verb \"sing\" with smooth /ŋ/, unlike \"finger\" (/ŋɡ/)."},
    {"q":"Which syllable reduces to a weak schwa /ə/ in \"aBOUT\"?","opts":["First syllable (a-)","Second syllable (-bout)","Neither syllable","Both syllables"],"ans":0,"exp":"The unstressed prefix \"a-\" in \"about\" is pronounced as a short schwa /ə/."},
    {"q":"Which word uses the /ʒ/ sound (like in \"television\")?","opts":["passion","decision","mission","session"],"ans":1,"exp":"\"Decision\" uses the voiced /ʒ/ consonant sound (/dɪˈsɪʒ.ən/)."},
    {"q":"Which syllable is stressed in \"ecoNOmic\"?","opts":["e","co","NOM","ic"],"ans":2,"exp":"Words ending in \"-ic\" place stress on the syllable directly before \"-ic\": e-co-NOM-ic."}
  ]'::jsonb;

  -- Pool of 20 Speaking questions -> picks 10 rotated daily
  v_s_pool jsonb := '[
    {"q":"Which is the most polite way to ask a manager to repeat something?","opts":["Repeat it now.","What did you say?","Could you please repeat that?","I didn''t hear nothing."],"ans":2,"exp":"\"Could you please repeat that?\" uses a polite modal \"Could\" and \"please\"."},
    {"q":"When answering \"Tell me about yourself\" in an interview, which order works best?","opts":["Childhood hobbies first","Current role, key experience, future goal","Salary demand first","List every school grade"],"ans":1,"exp":"Present-past-future keeps your interview introduction concise and relevant."},
    {"q":"How should you soften disagreement politely in a team meeting?","opts":["You are completely wrong.","I see your point, though we might also consider...","That makes zero sense.","No, listen to me."],"ans":1,"exp":"Acknowledging the other view before offering yours keeps dialogue constructive."},
    {"q":"If you need a moment to think while speaking, what sounds most natural?","opts":["Silence for 10 seconds","Saying \"um uh um\"","\"That''s a great question—let me think for a second.\"","Changing the topic immediately"],"ans":2,"exp":"Brief transitional phrases avoid filler words and keep listener confidence."},
    {"q":"Which closing line is best after finishing a formal presentation?","opts":["Okay, I am done now.","Thank you for listening. I''d be happy to take your questions.","Bye everyone!","Next slide does not exist."],"ans":1,"exp":"Thanking the audience and inviting questions ends professionally."},
    {"q":"How do you show active listening during a conversation?","opts":["Look at your phone","Interrupt with your story","Nod and say \"I see\" or ask a brief follow-up","Stay completely motionless"],"ans":2,"exp":"Back-channel cues and follow-up questions show engagement."},
    {"q":"Which sentence uses the STAR method \"Result\" clearly?","opts":["I was very busy that week.","Our fix cut page load time by 40% before launch.","We used computers in the lab.","The team liked coding."],"ans":1,"exp":"A strong STAR Result gives a concrete, measurable outcome."},
    {"q":"Which phrase politely asks for clarification on a vague instruction?","opts":["Explain properly!","What does this even mean?","Just to make sure I understood correctly, do you mean...?","Forget it, I''ll guess."],"ans":2,"exp":"Paraphrasing confirms shared understanding without sounding abrupt."},
    {"q":"Which speed is clearest when giving a spoken technical explanation?","opts":["Speaking as fast as possible","Rushing past numbers","Moderate pace with short pauses between key ideas","Stopping after every single word"],"ans":2,"exp":"Chunking ideas with brief pauses improves listener comprehension."},
    {"q":"Which opener works best for starting a phone call with a client?","opts":["Yeah, who is this?","Good morning, this is Akil calling from SpeakUp. How are you today?","Listen quickly.","Hold on."],"ans":1,"exp":"Greeting, identifying yourself, and checking availability sets a warm professional tone."},
    {"q":"How can you transition smoothly to a second supporting point?","opts":["Anyway, whatever.","In addition to that, another key advantage is...","Wait, I forgot.","Done with part one."],"ans":1,"exp":"Signposting phrases like \"In addition to that\" help listeners follow your structure."},
    {"q":"Which response is best when you do not know an interview answer?","opts":["Invent fake statistics","Say \"I don''t know\" and stop talking","Admit it honestly and explain how you would find or learn the answer","Blame the question"],"ans":2,"exp":"Honesty paired with problem-solving shows maturity and coachability."},
    {"q":"Which phrase politely checks if everyone on a video call can hear you?","opts":["Can you hear me now? Hey!","Hi everyone, could you confirm my audio is clear before I start?","Why is nobody replying?","Turn your speakers up."],"ans":1,"exp":"A calm, polite audio check avoids interrupting the flow of the call."},
    {"q":"How do you ask someone to speak slightly slower?","opts":["Slow down!","You talk too fast for me.","Sorry to interrupt—could you speak a little slower, please?","Stop talking fast."],"ans":2,"exp":"Using \"Sorry to interrupt\" + \"could you\" keeps the request courteous."},
    {"q":"Which sentence sounds most natural in everyday small talk?","opts":["What is your occupation status?","How has your week been going so far?","Tell me your daily tasks now.","State your weekend plan."],"ans":1,"exp":"\"How has your week been going so far?\" is warm and idiomatic."},
    {"q":"When summarizing a meeting, what should come first?","opts":["Unrelated jokes","Main decisions and clear next action items","Every pause anyone took","Old grievances"],"ans":1,"exp":"Lead summaries with decisions and owners so everyone knows what comes next."},
    {"q":"Which response graciously accepts praise for team work?","opts":["I did everything alone.","Thanks! It was really a great team effort by everyone.","No, it was terrible.","Whatever."],"ans":1,"exp":"Thanking the speaker and crediting teammates builds trust."},
    {"q":"How should you handle making a small grammar slip mid-sentence?","opts":["Freeze and apologize five times","Simply rephrase smoothly or continue cleanly without panicking","Quit the conversation","Whisper the rest"],"ans":1,"exp":"Natural speakers self-correct briefly or keep going so communication stays fluid."},
    {"q":"Which phrase invites a quiet teammate into a discussion?","opts":["Why are you silent?","Speak up right now.","Priya, I''d love to hear your perspective on this idea.","Nobody cares unless you talk."],"ans":2,"exp":"Inviting someone by name warmly gives them space to contribute."},
    {"q":"What makes spoken persuasion more convincing?","opts":["Speaking louder without evidence","Combining one clear claim with a concrete real example","Repeating one word ten times","Using complex jargon only"],"ans":1,"exp":"A concise point backed by a real example is memorable and persuasive."}
  ]'::jsonb;

  -- Pool of 20 Grammar questions -> picks 10 rotated daily
  v_g_pool jsonb := '[
    {"q":"Each of the students ___ submitted their assignment on time.","opts":["have","has","are","were"],"ans":1,"exp":"\"Each\" is singular, so it takes the singular auxiliary verb \"has\"."},
    {"q":"Neither the teacher nor the students ___ ready for the sudden drill.","opts":["was","is","were","has been"],"ans":2,"exp":"With \"neither...nor\", the verb agrees with the nearer noun phrase (\"students\" -> \"were\")."},
    {"q":"If I ___ more time tomorrow, I will review every speaking recording.","opts":["had","have","will have","having"],"ans":1,"exp":"First conditional uses present simple (\"have\") in the \"if\" clause + \"will\" in the main clause."},
    {"q":"She has been practicing daily ___ six months.","opts":["since","for","from","during"],"ans":1,"exp":"Use \"for\" with a duration (six months) and \"since\" with a starting point."},
    {"q":"By the time the train arrived, we ___ waiting for thirty minutes.","opts":["are","were","had been","will be"],"ans":2,"exp":"Past perfect continuous (\"had been waiting\") describes an action ongoing before another past event."},
    {"q":"Could you tell me where the conference room ___?","opts":["is located","located is","does locate","is locate"],"ans":0,"exp":"Indirect embedded questions use statement word order: \"where the conference room is located\"."},
    {"q":"He suggested ___ early to avoid traffic.","opts":["to leave","leaving","left","leave"],"ans":1,"exp":"The verb \"suggest\" is followed by a gerund (-ing form), never \"suggest to leave\"."},
    {"q":"Despite ___ tired, she delivered a clear presentation.","opts":["she was","of being","being","although"],"ans":2,"exp":"\"Despite\" is a preposition followed directly by a noun or gerund (\"being\"), without \"of\"."},
    {"q":"The report, along with two charts, ___ shared before the call.","opts":["were","are","was","have been"],"ans":2,"exp":"\"Along with\" is parenthetical; the subject \"The report\" is singular (\"was\")."},
    {"q":"You had better ___ your microphone before joining the session.","opts":["to test","testing","test","tested"],"ans":2,"exp":"\"Had better\" takes the bare infinitive (\"test\") without \"to\"."},
    {"q":"I look forward to ___ from your team next week.","opts":["hear","hearing","heard","hears"],"ans":1,"exp":"In \"look forward to\", \"to\" is a preposition, so it requires the gerund \"hearing\"."},
    {"q":"Rarely ___ such clear feedback during a mock interview.","opts":["I have received","have I received","I received","did I received"],"ans":1,"exp":"Starting a sentence with a negative adverb like \"Rarely\" triggers subject-auxiliary inversion."},
    {"q":"She speaks English much ___ than she did last year.","opts":["fluent","more fluent","more fluently","most fluently"],"ans":2,"exp":"Modifying the verb \"speaks\" requires the comparative adverb \"more fluently\"."},
    {"q":"Would you mind ___ the window? It is quite warm inside.","opts":["open","to open","opening","opened"],"ans":2,"exp":"\"Would you mind\" is followed by a gerund (\"opening\")."},
    {"q":"Not only did he pass the quiz, ___ he also helped his classmates.","opts":["and","but","so","for"],"ans":1,"exp":"The correlative pair is \"Not only ... but also\"."},
    {"q":"The new policy applies ___ all full-time employees.","opts":["at","on","to","with"],"ans":2,"exp":"The standard preposition paired with \"apply\" for rules/people is \"to\"."},
    {"q":"Had we left ten minutes earlier, we ___ missed the bus.","opts":["would not have","will not","did not","have not"],"ans":0,"exp":"Inverted third conditional uses \"would not have + past participle\" for past hypotheticals."},
    {"q":"Everyone in the lab ___ excited about the upcoming demo.","opts":["are","were","is","have"],"ans":2,"exp":"Indefinite pronouns like \"Everyone\" take a singular verb (\"is\")."},
    {"q":"Please let me know when the updated file ___ ready.","opts":["will be","is","being","been"],"ans":1,"exp":"In time clauses beginning with \"when\", present simple (\"is\") expresses future time."},
    {"q":"That is the mentor ___ advice transformed my interview confidence.","opts":["who","whom","whose","which"],"ans":2,"exp":"\"Whose\" is the possessive relative pronoun meaning \"the mentor''s advice\"."}
  ]'::jsonb;

  -- Pool of 15 Vocabulary questions -> picks 5 rotated daily
  v_v_pool jsonb := '[
    {"q":"Choose the closest synonym for \"concise\":","opts":["wordy","brief and clear","confusing","repetitive"],"ans":1,"exp":"\"Concise\" means giving lots of information clearly in few words."},
    {"q":"What does the phrasal verb \"follow up\" mean in workplace English?","opts":["Walk behind someone","Check back or take action after an earlier step","Cancel a project","Leave early"],"ans":1,"exp":"\"Follow up\" means checking on progress or sending a reminder after an initial message."},
    {"q":"Which word completes the collocation: \"___ an important decision\"?","opts":["do","make","say","put"],"ans":1,"exp":"English uses the collocation \"make a decision\" (not \"do a decision\")."},
    {"q":"What is the closest meaning of \"resilient\"?","opts":["Fragile","Able to recover quickly from setbacks","Unwilling to try","Always anxious"],"ans":1,"exp":"\"Resilient\" describes bouncing back strongly after difficulty."},
    {"q":"Which word means \"happening every day\"?","opts":["weekly","annual","daily","occasional"],"ans":2,"exp":"\"Daily\" means occurring once every day."},
    {"q":"In \"Her presentation was compelling\", \"compelling\" means:","opts":["boring","convincing and engaging","too quiet","incomplete"],"ans":1,"exp":"\"Compelling\" means holding attention and convincing the audience."},
    {"q":"What does \"call off\" mean in \"They decided to call off the outdoor event\"?","opts":["Celebrate","Schedule","Cancel","Attend"],"ans":2,"exp":"\"Call off\" is a phrasal verb meaning to cancel a planned event."},
    {"q":"Choose the best formal replacement for \"get\" in \"I expect to get a reply soon\":","opts":["grab","receive","take","catch"],"ans":1,"exp":"\"Receive\" is more formal and natural in written or professional English."},
    {"q":"Which word completes: \"Please pay close ___ to the safety instructions\"?","opts":["focus","attention","mind","listen"],"ans":1,"exp":"The fixed collocation is \"pay attention to\"."},
    {"q":"What does \"ambiguous\" mean?","opts":["Crystal clear","Open to more than one interpretation","Short and sweet","Mathematically proven"],"ans":1,"exp":"\"Ambiguous\" means unclear because two or more meanings are possible."},
    {"q":"What does \"brush up on\" mean in \"I want to brush up on my grammar\"?","opts":["Clean a desk","Refresh a skill you studied before","Ignore a subject","Delete old files"],"ans":1,"exp":"\"Brush up on\" means reviewing and improving a skill."},
    {"q":"Which adjective describes speech that flows smoothly without awkward stops?","opts":["hesitant","fluent","broken","mumbled"],"ans":1,"exp":"\"Fluent\" describes smooth, effortless language delivery."},
    {"q":"Choose the opposite (antonym) of \"scarce\":","opts":["rare","abundant","tiny","hidden"],"ans":1,"exp":"\"Abundant\" (plentiful) is the opposite of \"scarce\" (very limited)."},
    {"q":"What does \"mitigate\" mean in \"This step helps mitigate risk\"?","opts":["Increase sharply","Make less severe","Delay forever","Hide completely"],"ans":1,"exp":"\"Mitigate\" means reducing the severity or impact of something negative."},
    {"q":"Which phrase means \"in summary / overall\"?","opts":["On the whole","By accident","Out of order","At random"],"ans":0,"exp":"\"On the whole\" summarizes a general evaluation cleanly."}
  ]'::jsonb;

  -- Pool of 20 Listening questions (every entry has real audio_text) -> picks 10 rotated daily
  v_l_pool jsonb := '[
    {"q":"When does the morning workshop now begin?","opts":["8:30 AM","9:15 AM","9:45 AM","10:30 AM"],"ans":2,"exp":"The speaker announced the workshop moved from 9:15 AM to 9:45 AM.","audio":"Attention everyone: today''s communication workshop originally set for 9:15 AM has been shifted by thirty minutes and will now begin at 9:45 AM in Hall B."},
    {"q":"Which gate should passengers for Flight 402 proceed to?","opts":["Gate 12","Gate 18","Gate 24","Gate 30"],"ans":2,"exp":"Boarding was reassigned from Gate 18 to Gate 24.","audio":"Airline update for passengers traveling on Flight 402 to Bengaluru: please note your boarding gate has changed from Gate 18 to Gate 24."},
    {"q":"What did Riya forget to attach to her email?","opts":["Her phone number","The budget spreadsheet","The hotel invoice","Her resume"],"ans":1,"exp":"Riya called back saying she forgot the budget spreadsheet attachment.","audio":"Hi Dev, this is Riya calling back. I just sent you the project summary email, but I realized I forgot to attach the updated budget spreadsheet. I''ll resend it in two minutes."},
    {"q":"How much will the customer pay after the discount?","opts":["Rs 400","Rs 450","Rs 500","Rs 550"],"ans":0,"exp":"A Rs 100 discount on Rs 500 comes to Rs 400.","audio":"Thank you for visiting Campus Books. The workbook is listed at 500 rupees, and with today''s 100 rupee student discount your total comes to 400 rupees."},
    {"q":"Which day is the library closed for system maintenance?","opts":["Monday","Wednesday","Friday","Sunday"],"ans":1,"exp":"The automated announcement states maintenance takes place this Wednesday.","audio":"Please note that the central library study hall will remain open all weekend, but will close this Wednesday from 1 PM to 5 PM for electrical maintenance."},
    {"q":"What size and milk option did the customer order?","opts":["Small latte with regular milk","Medium latte with oat milk","Large espresso with almond milk","Medium tea without sugar"],"ans":1,"exp":"The customer ordered one medium hot latte with oat milk.","audio":"Good morning! Could I please get one medium hot latte made with oat milk, and no extra syrup? Thank you."},
    {"q":"What should listeners bring to tomorrow''s outdoor session?","opts":["Laptops only","An umbrella and waterproof shoes","Formal suits","Heavy textbooks"],"ans":1,"exp":"The weather note advises rain gear because afternoon showers are expected.","audio":"Campus advisory: tomorrow starts sunny around 28 degrees, but steady afternoon showers are forecast, so bring an umbrella and waterproof shoes for the outdoor drill."},
    {"q":"Which bus number goes directly to the Technology Park?","opts":["Route 14","Route 27","Route 42","Route 55"],"ans":2,"exp":"The attendant directed commuters to Route 42.","audio":"Excuse me, if you''re heading straight to the Technology Park, skip Route 14 because it stops downtown, and take Express Bus Route 42 from platform two."},
    {"q":"Who will present first at the Friday review?","opts":["Arjun","Meena","Karthik","Nisha"],"ans":1,"exp":"Arjun starts second after Meena opens the review.","audio":"Quick update for Friday''s project demo: Meena will open with the UI walkthrough at ten, followed by Arjun covering backend metrics at ten fifteen."},
    {"q":"Why did the caller reschedule the dentist appointment?","opts":["Feeling unwell","Train delay in the morning","Exam schedule conflict","Clinic closed"],"ans":2,"exp":"The caller mentioned an unexpected university exam scheduled at 3 PM.","audio":"Hello, this is Kiran. May I move my Tuesday 3 PM dental checkup to Thursday morning? My department just scheduled a practical exam at three on Tuesday."},
    {"q":"Which floor holds the quiet reading rooms?","opts":["First floor","Second floor","Third floor","Fourth floor"],"ans":2,"exp":"The guide states quiet reading rooms are on the third floor.","audio":"Welcome to the Learning Center. Group discussion tables are on the second floor, while silent individual reading rooms are upstairs on the third floor."},
    {"q":"What is the final deadline to submit the feedback survey?","opts":["5:00 PM today","Noon tomorrow","6:00 PM Friday","Midnight Sunday"],"ans":2,"exp":"Responses close at 6:00 PM this Friday.","audio":"Reminder for all interns: please complete the short training survey before 6:00 PM this Friday so HR can finalize next week''s schedule."},
    {"q":"Which item is temporarily out of stock?","opts":["Blue notebooks","Black gel pens","Highlighters","Sticky notes"],"ans":1,"exp":"The store clerk notes black gel pens are sold out until Monday.","audio":"Hi there, we just restocked blue notebooks and sticky notes today, though black gel pens won''t arrive back in stock until Monday afternoon."},
    {"q":"How should applicants submit their portfolio link?","opts":["By postal letter","On the online application portal","In a text message","By phone call"],"ans":1,"exp":"Applicants must paste the link in the online portal form.","audio":"Thank you for applying to the internship cohort. Rather than emailing attachments, please paste your portfolio URL directly inside the online application portal."},
    {"q":"How many minutes early should candidates arrive for the lab assessment?","opts":["5 minutes","15 minutes","30 minutes","45 minutes"],"ans":1,"exp":"Candidates are asked to arrive 15 minutes prior to their slot.","audio":"Important note for tomorrow''s speaking assessment: please arrive at Room 204 fifteen minutes before your assigned slot to check your headset."},
    {"q":"What topic is covered in Session Two?","opts":["Time management","Handling behavioral interview questions","Spreadsheet shortcuts","Graphic design"],"ans":1,"exp":"Session Two focuses specifically on behavioral interview answers.","audio":"Today''s bootcamp includes two workshops: Session One covers clear pronunciation, and after lunch Session Two focuses on answering behavioral interview questions."},
    {"q":"Which train platform is experiencing a 10-minute delay?","opts":["Platform 1","Platform 3","Platform 5","Platform 7"],"ans":1,"exp":"The station announcer reported Platform 3 is delayed 10 minutes.","audio":"Transit announcement: local service on Platform 1 is running on schedule, while trains arriving at Platform 3 are delayed by approximately ten minutes."},
    {"q":"What must guests show at the front security desk?","opts":["A college or photo ID","A bank statement","A train ticket","Two passport photos"],"ans":0,"exp":"Security requires a valid photo ID upon arrival.","audio":"When you reach the main office lobby tomorrow morning, please show a valid college or government photo ID at the security desk to collect your visitor pass."},
    {"q":"Why is the office Wi-Fi restarting at midnight?","opts":["Power outage","Router security firmware upgrade","New cable installation in morning","Weather storm"],"ans":1,"exp":"IT scheduled a 15-minute firmware security upgrade at midnight.","audio":"IT notice: the office Wi-Fi will restart briefly at midnight tonight for a routine security firmware upgrade and should return within fifteen minutes."},
    {"q":"Which refreshment will be served during the afternoon break?","opts":["Pizza and soda","Fresh fruit and herbal tea","Ice cream only","Burgers and fries"],"ans":1,"exp":"The organizer arranged fresh fruit and herbal tea for the break.","audio":"We will pause for a twenty-minute afternoon break at three thirty; fresh fruit platters and warm herbal tea will be waiting right outside the auditorium."}
  ]'::jsonb;

  v_idx integer;
  v_item jsonb;
  v_order integer := 0;
  v_p_base integer := (v_epoch_days * 5) % 30;
  v_s_base integer := (v_epoch_days * 3) % 20;
  v_g_base integer := (v_epoch_days * 3) % 20;
  v_v_base integer := (v_epoch_days * 2) % 15;
  v_l_base integer := (v_epoch_days * 3) % 20;
begin
  select count(*) into v_existing_count
  from public.questions
  where test_category = 'daily_placement'
    and question_date = v_date_key;

  if v_existing_count >= 50 then
    return jsonb_build_object(
      'dateKey', v_date_key,
      'alreadyGenerated', true,
      'count', v_existing_count
    );
  end if;

  -- Prune old daily sets (>7 days) to keep table compact without touching onboarding placement questions
  delete from public.questions
  where test_category = 'daily_placement'
    and question_date < to_char(target_date - 7, 'YYYY-MM-DD');

  -- 1. 15 Pronunciation
  for i in 0..14 loop
    v_idx := (v_p_base + i) % jsonb_array_length(v_p_pool);
    v_item := v_p_pool -> v_idx;
    v_order := v_order + 1;
    insert into public.questions (id, section, question, options, correct_index, explanation, marks, audio_text, is_placement, test_category, question_date, order_index)
    values (
      'dq_' || v_compact_date || '_p' || lpad((i + 1)::text, 2, '0'),
      'pronunciation',
      v_item ->> 'q',
      v_item -> 'opts',
      (v_item ->> 'ans')::integer,
      v_item ->> 'exp',
      1,
      null,
      false,
      'daily_placement',
      v_date_key,
      v_order
    )
    on conflict (id) do update set
      question = excluded.question,
      options = excluded.options,
      correct_index = excluded.correct_index,
      explanation = excluded.explanation,
      question_date = excluded.question_date,
      order_index = excluded.order_index;
    v_inserted := v_inserted + 1;
  end loop;

  -- 2. 10 Speaking
  for i in 0..9 loop
    v_idx := (v_s_base + i) % jsonb_array_length(v_s_pool);
    v_item := v_s_pool -> v_idx;
    v_order := v_order + 1;
    insert into public.questions (id, section, question, options, correct_index, explanation, marks, audio_text, is_placement, test_category, question_date, order_index)
    values (
      'dq_' || v_compact_date || '_s' || lpad((i + 1)::text, 2, '0'),
      'speaking',
      v_item ->> 'q',
      v_item -> 'opts',
      (v_item ->> 'ans')::integer,
      v_item ->> 'exp',
      1,
      null,
      false,
      'daily_placement',
      v_date_key,
      v_order
    )
    on conflict (id) do update set
      question = excluded.question,
      options = excluded.options,
      correct_index = excluded.correct_index,
      explanation = excluded.explanation,
      question_date = excluded.question_date,
      order_index = excluded.order_index;
    v_inserted := v_inserted + 1;
  end loop;

  -- 3. 10 Grammar
  for i in 0..9 loop
    v_idx := (v_g_base + i) % jsonb_array_length(v_g_pool);
    v_item := v_g_pool -> v_idx;
    v_order := v_order + 1;
    insert into public.questions (id, section, question, options, correct_index, explanation, marks, audio_text, is_placement, test_category, question_date, order_index)
    values (
      'dq_' || v_compact_date || '_g' || lpad((i + 1)::text, 2, '0'),
      'grammar',
      v_item ->> 'q',
      v_item -> 'opts',
      (v_item ->> 'ans')::integer,
      v_item ->> 'exp',
      1,
      null,
      false,
      'daily_placement',
      v_date_key,
      v_order
    )
    on conflict (id) do update set
      question = excluded.question,
      options = excluded.options,
      correct_index = excluded.correct_index,
      explanation = excluded.explanation,
      question_date = excluded.question_date,
      order_index = excluded.order_index;
    v_inserted := v_inserted + 1;
  end loop;

  -- 4. 5 Vocabulary
  for i in 0..4 loop
    v_idx := (v_v_base + i) % jsonb_array_length(v_v_pool);
    v_item := v_v_pool -> v_idx;
    v_order := v_order + 1;
    insert into public.questions (id, section, question, options, correct_index, explanation, marks, audio_text, is_placement, test_category, question_date, order_index)
    values (
      'dq_' || v_compact_date || '_v' || lpad((i + 1)::text, 2, '0'),
      'vocabulary',
      v_item ->> 'q',
      v_item -> 'opts',
      (v_item ->> 'ans')::integer,
      v_item ->> 'exp',
      1,
      null,
      false,
      'daily_placement',
      v_date_key,
      v_order
    )
    on conflict (id) do update set
      question = excluded.question,
      options = excluded.options,
      correct_index = excluded.correct_index,
      explanation = excluded.explanation,
      question_date = excluded.question_date,
      order_index = excluded.order_index;
    v_inserted := v_inserted + 1;
  end loop;

  -- 5. 10 Listening (with TTS audio_text)
  for i in 0..9 loop
    v_idx := (v_l_base + i) % jsonb_array_length(v_l_pool);
    v_item := v_l_pool -> v_idx;
    v_order := v_order + 1;
    insert into public.questions (id, section, question, options, correct_index, explanation, marks, audio_text, is_placement, test_category, question_date, order_index)
    values (
      'dq_' || v_compact_date || '_l' || lpad((i + 1)::text, 2, '0'),
      'listening',
      v_item ->> 'q',
      v_item -> 'opts',
      (v_item ->> 'ans')::integer,
      v_item ->> 'exp',
      1,
      v_item ->> 'audio',
      false,
      'daily_placement',
      v_date_key,
      v_order
    )
    on conflict (id) do update set
      question = excluded.question,
      options = excluded.options,
      correct_index = excluded.correct_index,
      explanation = excluded.explanation,
      audio_text = excluded.audio_text,
      question_date = excluded.question_date,
      order_index = excluded.order_index;
    v_inserted := v_inserted + 1;
  end loop;

  return jsonb_build_object(
    'dateKey', v_date_key,
    'alreadyGenerated', false,
    'count', v_inserted
  );
end;
$$;

revoke all on function public.generate_daily_placement_questions(date) from public;
grant execute on function public.generate_daily_placement_questions(date) to authenticated, service_role;

revoke all on function public.generate_daily_speakup_content(date) from public;
grant execute on function public.generate_daily_speakup_content(date) to authenticated, service_role;

-- 4. Immediately generate today's IST lessons, speaking topics, challenge, premium plans & 50 daily questions
select public.generate_daily_speakup_content();

-- 5. Schedule automatic daily midnight (00:00 Asia/Kolkata = 18:30 UTC) refresh
-- when `pg_cron` is available on this Supabase project.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('speakup-daily-content-ist')
    where exists (
      select 1 from cron.job where jobname = 'speakup-daily-content-ist'
    );
    perform cron.schedule(
      'speakup-daily-content-ist',
      '30 18 * * *',
      'select public.generate_daily_speakup_content();'
    );
  end if;
exception
  when others then
    raise notice 'pg_cron not enabled on this project; daily RPC fallback remains active: %', sqlerrm;
end;
$$;
