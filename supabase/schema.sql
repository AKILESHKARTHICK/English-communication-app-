-- SpeakUp Supabase Schema & Row Level Security (RLS)
-- Idempotent: safe to re-run in the Supabase Dashboard -> SQL Editor.

-- 1. Student Profiles
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null default 'Student',
  email_or_phone text not null default '',
  age integer not null default 18,
  college text not null default '',
  native_language text not null default 'Other',
  goal text not null default 'General speaking',
  daily_minutes integer not null default 15,
  level text not null default 'Unplaced',
  test_completed boolean not null default false,
  last_placement_at timestamptz,
  streak integer not null default 0,
  last_streak_date text,
  is_premium boolean not null default false,
  photo_url text,
  notification_hour integer not null default 8,
  notification_minute integer not null default 0,
  friend_uids text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles add column if not exists email_or_phone text not null default '';
alter table public.profiles add column if not exists test_completed boolean not null default false;
alter table public.profiles add column if not exists last_placement_at timestamptz;

alter table public.profiles enable row level security;

drop policy if exists "profiles_select_own" on public.profiles;
create policy "profiles_select_own" on public.profiles
  for select using (auth.uid() = id);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert with check (auth.uid() = id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "profiles_delete_own" on public.profiles;
create policy "profiles_delete_own" on public.profiles
  for delete using (auth.uid() = id);

-- 1b. Registered Users Table (visible directory of everyone who registered)
create table if not exists public.registered (
  uid uuid primary key references auth.users (id) on delete cascade,
  name text not null default 'Student',
  email text not null default '',
  phone text not null default '',
  email_or_phone text not null default '',
  age integer not null default 18,
  college text not null default '',
  native_language text not null default 'Other',
  goal text not null default 'General speaking',
  daily_minutes integer not null default 15,
  level text not null default 'Unplaced',
  is_premium boolean not null default false,
  auth_provider text not null default 'email',
  registered_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.registered enable row level security;

drop policy if exists "registered_select_own" on public.registered;
create policy "registered_select_own" on public.registered
  for select using (auth.uid() = uid);

drop policy if exists "registered_upsert_own" on public.registered;
create policy "registered_upsert_own" on public.registered
  for insert with check (auth.uid() = uid);

drop policy if exists "registered_update_own" on public.registered;
create policy "registered_update_own" on public.registered
  for update using (auth.uid() = uid) with check (auth.uid() = uid);

-- 1c. Login Activity Table (records every sign-in)
create table if not exists public.login (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references auth.users (id) on delete cascade,
  name text not null default 'Student',
  email text not null default '',
  phone text not null default '',
  email_or_phone text not null default '',
  login_method text not null default 'password',
  logged_in_at timestamptz not null default now()
);

create index if not exists idx_login_uid_time on public.login (uid, logged_in_at desc);
alter table public.login enable row level security;

drop policy if exists "login_select_own" on public.login;
create policy "login_select_own" on public.login
  for select using (auth.uid() = uid);

drop policy if exists "login_insert_own" on public.login;
create policy "login_insert_own" on public.login
  for insert with check (auth.uid() = uid);

-- Auto-create profile and registered rows from auth.users metadata when a user signs up.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := coalesce(nullif(new.raw_user_meta_data ->> 'name', ''), 'Student');
  v_eop text := coalesce(
    nullif(new.raw_user_meta_data ->> 'email_or_phone', ''),
    nullif(new.email, ''),
    nullif(new.phone, ''),
    ''
  );
  v_age integer := coalesce((new.raw_user_meta_data ->> 'age')::integer, 18);
  v_college text := coalesce(new.raw_user_meta_data ->> 'college', '');
  v_lang text := coalesce(nullif(new.raw_user_meta_data ->> 'native_language', ''), 'Other');
  v_goal text := coalesce(nullif(new.raw_user_meta_data ->> 'goal', ''), 'General speaking');
  v_mins integer := coalesce((new.raw_user_meta_data ->> 'daily_minutes')::integer, 15);
  v_level text := coalesce(nullif(new.raw_user_meta_data ->> 'level', ''), 'Unplaced');
  v_test_done boolean := coalesce((new.raw_user_meta_data ->> 'test_completed')::boolean, false);
  v_provider text := coalesce(nullif(new.raw_app_meta_data ->> 'provider', ''), 'email');
begin
  insert into public.profiles (
    id,
    name,
    email_or_phone,
    age,
    college,
    native_language,
    goal,
    daily_minutes,
    level,
    test_completed
  )
  values (
    new.id,
    v_name,
    v_eop,
    v_age,
    v_college,
    v_lang,
    v_goal,
    v_mins,
    v_level,
    v_test_done
  )
  on conflict (id) do nothing;

  insert into public.registered (
    uid,
    name,
    email,
    phone,
    email_or_phone,
    age,
    college,
    native_language,
    goal,
    daily_minutes,
    level,
    auth_provider,
    registered_at
  )
  values (
    new.id,
    v_name,
    coalesce(new.email, ''),
    coalesce(new.phone, ''),
    v_eop,
    v_age,
    v_college,
    v_lang,
    v_goal,
    v_mins,
    v_level,
    v_provider,
    coalesce(new.created_at, now())
  )
  on conflict (uid) do update set
    name = excluded.name,
    email = excluded.email,
    phone = excluded.phone,
    email_or_phone = excluded.email_or_phone,
    age = excluded.age,
    college = excluded.college,
    native_language = excluded.native_language,
    goal = excluded.goal,
    daily_minutes = excluded.daily_minutes,
    level = excluded.level,
    updated_at = now();

  return new;
end;
$$;

-- Record auth.users sign-ins automatically in public.login whenever last_sign_in_at advances.
create or replace function public.handle_user_login_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := coalesce(nullif(new.raw_user_meta_data ->> 'name', ''), 'Student');
  v_eop text := coalesce(
    nullif(new.raw_user_meta_data ->> 'email_or_phone', ''),
    nullif(new.email, ''),
    nullif(new.phone, ''),
    ''
  );
  v_provider text := coalesce(nullif(new.raw_app_meta_data ->> 'provider', ''), 'password');
begin
  if new.last_sign_in_at is not null
     and (old.last_sign_in_at is null or new.last_sign_in_at > old.last_sign_in_at) then
    insert into public.login (
      uid,
      name,
      email,
      phone,
      email_or_phone,
      login_method,
      logged_in_at
    )
    values (
      new.id,
      v_name,
      coalesce(new.email, ''),
      coalesce(new.phone, ''),
      v_eop,
      v_provider,
      new.last_sign_in_at
    );
  end if;
  return new;
end;
$$;

drop trigger if exists on_auth_user_login on auth.users;
create trigger on_auth_user_login
  after update of last_sign_in_at on auth.users
  for each row execute procedure public.handle_user_login_event();

-- Backfill existing registered users and their latest sign-ins into registered & login tables
insert into public.registered (
  uid, name, email, phone, email_or_phone, age, college, native_language,
  goal, daily_minutes, level, is_premium, auth_provider, registered_at
)
select
  u.id,
  coalesce(nullif(p.name, ''), nullif(u.raw_user_meta_data ->> 'name', ''), 'Student'),
  coalesce(u.email, ''),
  coalesce(u.phone, ''),
  coalesce(nullif(p.email_or_phone, ''), nullif(u.email, ''), nullif(u.phone, ''), ''),
  coalesce(p.age, (u.raw_user_meta_data ->> 'age')::integer, 18),
  coalesce(p.college, u.raw_user_meta_data ->> 'college', ''),
  coalesce(nullif(p.native_language, ''), nullif(u.raw_user_meta_data ->> 'native_language', ''), 'Other'),
  coalesce(nullif(p.goal, ''), nullif(u.raw_user_meta_data ->> 'goal', ''), 'General speaking'),
  coalesce(p.daily_minutes, (u.raw_user_meta_data ->> 'daily_minutes')::integer, 15),
  coalesce(nullif(p.level, ''), nullif(u.raw_user_meta_data ->> 'level', ''), 'Unplaced'),
  coalesce(p.is_premium, false),
  coalesce(nullif(u.raw_app_meta_data ->> 'provider', ''), 'email'),
  coalesce(u.created_at, now())
from auth.users u
left join public.profiles p on p.id = u.id
on conflict (uid) do update set
  name = excluded.name,
  email = excluded.email,
  phone = excluded.phone,
  email_or_phone = excluded.email_or_phone,
  age = excluded.age,
  college = excluded.college,
  native_language = excluded.native_language,
  goal = excluded.goal,
  daily_minutes = excluded.daily_minutes,
  level = excluded.level,
  is_premium = public.registered.is_premium or excluded.is_premium,
  updated_at = now();

insert into public.login (uid, name, email, phone, email_or_phone, login_method, logged_in_at)
select
  u.id,
  coalesce(nullif(p.name, ''), nullif(u.raw_user_meta_data ->> 'name', ''), 'Student'),
  coalesce(u.email, ''),
  coalesce(u.phone, ''),
  coalesce(nullif(p.email_or_phone, ''), nullif(u.email, ''), nullif(u.phone, ''), ''),
  coalesce(nullif(u.raw_app_meta_data ->> 'provider', ''), 'password'),
  u.last_sign_in_at
from auth.users u
left join public.profiles p on p.id = u.id
where u.last_sign_in_at is not null
  and not exists (
    select 1 from public.login l where l.uid = u.id and l.logged_in_at = u.last_sign_in_at
  );

-- Allows a signed-in user to delete their own auth account (e.g., on failed profile rollback or account deletion).
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 2. Lessons Catalog & User Lesson Progress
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

alter table public.user_lesson_progress add column if not exists status text not null default 'unlocked';
alter table public.user_lesson_progress add column if not exists score integer;
alter table public.user_lesson_progress add column if not exists completed_at timestamptz;

alter table public.user_lesson_progress enable row level security;

drop policy if exists "user_lesson_progress_own" on public.user_lesson_progress;
create policy "user_lesson_progress_own" on public.user_lesson_progress
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 3. MCQ Questions Bank (Placement & Section Quizzes)
create table if not exists public.questions (
  id text primary key,
  section text not null,
  question text not null,
  options jsonb not null,
  correct_index integer not null check (correct_index >= 0 and correct_index <= 3),
  explanation text not null,
  marks integer not null default 1,
  audio_text text,
  is_placement boolean not null default false,
  test_category text not null default 'placement',
  question_date text,
  order_index integer not null default 0,
  created_at timestamptz not null default now()
);

alter table public.questions add column if not exists audio_text text;
alter table public.questions add column if not exists test_category text not null default 'placement';
alter table public.questions add column if not exists question_date text;

create index if not exists idx_questions_section on public.questions (section, order_index);
alter table public.questions enable row level security;

drop policy if exists "questions_read_authenticated" on public.questions;
create policy "questions_read_authenticated" on public.questions
  for select using (auth.role() = 'authenticated');

-- 4. Speaking Practice Topics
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

-- 5. Daily Challenges & Completions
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

-- 6. Pronounce & Compare Word Bank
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

-- 7. Daily Personalized Plans
create table if not exists public.daily_plans (
  id text primary key,
  uid uuid not null references auth.users (id) on delete cascade,
  date text not null,
  total_minutes integer not null default 30,
  completed_minutes integer not null default 0,
  is_completed boolean not null default false,
  tasks jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

create index if not exists idx_daily_plans_uid_date on public.daily_plans (uid, date);
alter table public.daily_plans enable row level security;

drop policy if exists "daily_plans_own" on public.daily_plans;
create policy "daily_plans_own" on public.daily_plans
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- Authoritative server UTC timestamp (for Asia/Kolkata IST day keys).
create or replace function public.server_now_utc()
returns timestamptz
language sql
stable
as $$
  select now();
$$;

revoke all on function public.server_now_utc() from public;
grant execute on function public.server_now_utc() to authenticated;

-- Atomic lesson quiz completion (pass mark >= 60%, no duplicate completion writes).
create or replace function public.complete_lesson_quiz(
  p_lesson_id text,
  p_next_lesson_id text,
  p_score integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_existing_status text;
  v_now timestamptz := now();
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  if p_score < 60 then
    return jsonb_build_object(
      'passed', false,
      'alreadyCompleted', false,
      'score', p_score
    );
  end if;

  select status into v_existing_status
  from public.user_lesson_progress
  where uid = v_uid and lesson_id = p_lesson_id
  for update;

  if v_existing_status = 'completed' then
    return jsonb_build_object(
      'passed', true,
      'alreadyCompleted', true,
      'score', p_score
    );
  end if;

  insert into public.user_lesson_progress (
    uid, lesson_id, status, progress, score, completed_at, updated_at
  ) values (
    v_uid, p_lesson_id, 'completed', 100, p_score, v_now, v_now
  )
  on conflict (uid, lesson_id) do update
  set status = 'completed',
      progress = 100,
      score = excluded.score,
      completed_at = coalesce(public.user_lesson_progress.completed_at, v_now),
      updated_at = v_now
  where public.user_lesson_progress.status <> 'completed';

  if p_next_lesson_id is not null and length(trim(p_next_lesson_id)) > 0 then
    insert into public.user_lesson_progress (
      uid, lesson_id, status, progress, updated_at
    ) values (
      v_uid, p_next_lesson_id, 'unlocked', 0, v_now
    )
    on conflict (uid, lesson_id) do update
    set status = case
      when public.user_lesson_progress.status = 'locked' then 'unlocked'
      else public.user_lesson_progress.status
    end,
    updated_at = v_now;
  end if;

  return jsonb_build_object(
    'passed', true,
    'alreadyCompleted', false,
    'score', p_score
  );
end;
$$;

revoke all on function public.complete_lesson_quiz(text, text, integer) from public;
grant execute on function public.complete_lesson_quiz(text, text, integer) to authenticated;

-- Transactional streak evaluation/increment using server Asia/Kolkata date.
create or replace function public.apply_streak_transaction(
  p_is_plan_complete boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_streak integer;
  v_last_raw text;
  v_last_date date;
  v_today_ist date := (now() at time zone 'Asia/Kolkata')::date;
  v_days_elapsed integer;
  v_did_increment boolean := false;
  v_was_reset boolean := false;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select streak, last_streak_date
  into v_streak, v_last_raw
  from public.profiles
  where id = v_uid
  for update;

  v_streak := greatest(coalesce(v_streak, 0), 0);
  if v_last_raw is not null and length(trim(v_last_raw)) >= 10 then
    v_last_date := substr(v_last_raw, 1, 10)::date;
  end if;

  if v_last_date is not null then
    v_days_elapsed := v_today_ist - v_last_date;
    if v_days_elapsed > 1 then
      if v_streak > 0 then
        v_was_reset := true;
      end if;
      v_streak := 0;
    end if;
  end if;

  if p_is_plan_complete then
    if v_last_date is null or v_last_date < v_today_ist then
      v_streak := v_streak + 1;
      v_last_date := v_today_ist;
      v_did_increment := true;
    end if;
  end if;

  if v_was_reset or v_did_increment then
    update public.profiles
    set streak = v_streak,
        last_streak_date = case
          when v_last_date is not null then to_char(v_last_date, 'YYYY-MM-DD')
          else last_streak_date
        end,
        updated_at = now()
    where id = v_uid;
  end if;

  return jsonb_build_object(
    'streak', v_streak,
    'lastStreakDate', case when v_last_date is not null then to_char(v_last_date, 'YYYY-MM-DD') else null end,
    'didIncrement', v_did_increment,
    'wasReset', v_was_reset
  );
end;
$$;

revoke all on function public.apply_streak_transaction(boolean) from public;
grant execute on function public.apply_streak_transaction(boolean) to authenticated;

-- 8. MCQ Placement & Lesson Quiz Results
create table if not exists public.tests (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references auth.users (id) on delete cascade,
  test_id text not null,
  title text not null,
  test_type text not null,
  score integer not null,
  total_marks integer not null,
  level text not null,
  section_scores jsonb not null default '{}'::jsonb,
  answers jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_tests_uid_created on public.tests (uid, created_at desc);
alter table public.tests enable row level security;

drop policy if exists "tests_own" on public.tests;
create policy "tests_own" on public.tests
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 8b. Mid-Test Placement Progress (save & resume)
create table if not exists public.placement_progress (
  uid uuid primary key references auth.users (id) on delete cascade,
  current_index integer not null default 0,
  answers jsonb not null default '{}'::jsonb,
  timed_out_indices jsonb not null default '[]'::jsonb,
  question_ids jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.placement_progress enable row level security;

drop policy if exists "placement_progress_own" on public.placement_progress;
create policy "placement_progress_own" on public.placement_progress
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 9. Speech Assessment Attempts
create table if not exists public.speech_attempts (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references auth.users (id) on delete cascade,
  attempt_id text not null,
  topic_id text not null,
  topic_prompt text not null,
  expected_text text not null default '',
  recognized_text text not null default '',
  accuracy_percentage integer,
  per_word_results jsonb not null default '[]'::jsonb,
  overall_score integer not null,
  scores jsonb not null default '{}'::jsonb,
  words_per_minute double precision not null default 0,
  pause_count integer not null default 0,
  filler_word_count integer not null default 0,
  duration_seconds integer not null default 0,
  transcript text not null default '',
  flagged_words jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

alter table public.speech_attempts add column if not exists expected_text text not null default '';
alter table public.speech_attempts add column if not exists recognized_text text not null default '';
alter table public.speech_attempts add column if not exists accuracy_percentage integer;
alter table public.speech_attempts add column if not exists per_word_results jsonb not null default '[]'::jsonb;

create index if not exists idx_speech_attempts_uid_created on public.speech_attempts (uid, created_at desc);
alter table public.speech_attempts enable row level security;

drop policy if exists "speech_attempts_own" on public.speech_attempts;
create policy "speech_attempts_own" on public.speech_attempts
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 10. Aggregated Progress Snapshot
create table if not exists public.progress (
  uid uuid primary key references auth.users (id) on delete cascade,
  speaking_minutes integer,
  lessons_completed integer,
  streak integer,
  updated_at timestamptz not null default now()
);

alter table public.progress enable row level security;

drop policy if exists "progress_own" on public.progress;
create policy "progress_own" on public.progress
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 11. Pronounce & Compare Leaderboard
create table if not exists public.leaderboard (
  uid uuid primary key references auth.users (id) on delete cascade,
  name text not null default 'Student',
  college text not null default 'All India',
  daily_date text not null,
  daily_score integer not null default 0,
  week_key text not null,
  weekly_score integer not null default 0,
  best_round_score integer not null default 0,
  games_played integer not null default 0,
  updated_at timestamptz not null default now()
);

alter table public.leaderboard enable row level security;

drop policy if exists "leaderboard_read_authenticated" on public.leaderboard;
create policy "leaderboard_read_authenticated" on public.leaderboard
  for select using (auth.role() = 'authenticated');

drop policy if exists "leaderboard_write_own" on public.leaderboard;
create policy "leaderboard_write_own" on public.leaderboard
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 12. Pronounce & Compare 1v1 Challenges
create table if not exists public.challenges (
  id uuid primary key default gen_random_uuid(),
  invite_code text not null unique,
  challenger_uid uuid not null references auth.users (id) on delete cascade,
  challenger_name text not null,
  opponent_uid uuid references auth.users (id) on delete set null,
  opponent_name text,
  word_ids jsonb not null default '[]'::jsonb,
  challenger_word_scores jsonb not null default '{}'::jsonb,
  opponent_word_scores jsonb not null default '{}'::jsonb,
  challenger_total integer not null default 0,
  opponent_total integer not null default 0,
  challenger_submitted boolean not null default false,
  opponent_submitted boolean not null default false,
  status text not null default 'waiting',
  winner_uid text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_challenges_challenger on public.challenges (challenger_uid);
create index if not exists idx_challenges_opponent on public.challenges (opponent_uid);
alter table public.challenges enable row level security;

drop policy if exists "challenges_read_authenticated" on public.challenges;
create policy "challenges_read_authenticated" on public.challenges
  for select using (auth.role() = 'authenticated');

drop policy if exists "challenges_insert_authenticated" on public.challenges;
create policy "challenges_insert_authenticated" on public.challenges
  for insert with check (auth.uid() = challenger_uid);

drop policy if exists "challenges_update_participant" on public.challenges;
create policy "challenges_update_participant" on public.challenges
  for update using (
    auth.uid() = challenger_uid
    or auth.uid() = opponent_uid
    or opponent_uid is null
  );

-- 13. Pronounce Round History
create table if not exists public.pronounce_rounds (
  id uuid primary key default gen_random_uuid(),
  uid uuid not null references auth.users (id) on delete cascade,
  challenge_id uuid references public.challenges (id) on delete set null,
  word_scores jsonb not null default '{}'::jsonb,
  round_total integer not null default 0,
  average_score integer not null default 0,
  daily_date text not null,
  week_key text not null,
  created_at timestamptz not null default now()
);

alter table public.pronounce_rounds enable row level security;

drop policy if exists "pronounce_rounds_own" on public.pronounce_rounds;
create policy "pronounce_rounds_own" on public.pronounce_rounds
  for all using (auth.uid() = uid) with check (auth.uid() = uid);

-- 14. AI Assistant Daily Usage (server-enforced via Edge Function)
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

-- 14b. AI Assistant Chat Messages (load last 20 on open)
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

-- 15. Premium Plans & Razorpay Payment Orders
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

-- 16. Storage Bucket for Profile Avatars
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

drop policy if exists "avatars_public_read" on storage.objects;
create policy "avatars_public_read" on storage.objects
  for select using (bucket_id = 'avatars');

drop policy if exists "avatars_upload_own" on storage.objects;
create policy "avatars_upload_own" on storage.objects
  for insert with check (
    bucket_id = 'avatars'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

drop policy if exists "avatars_update_own" on storage.objects;
create policy "avatars_update_own" on storage.objects
  for update using (
    bucket_id = 'avatars'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

drop policy if exists "avatars_delete_own" on storage.objects;
create policy "avatars_delete_own" on storage.objects
  for delete using (
    bucket_id = 'avatars'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

-- 17. Customer Feedback (submitted in-app; readable by Admin via Supabase Dashboard / service role)
create table if not exists public.customer_feedback (
  id uuid primary key default gen_random_uuid(),
  uid uuid references auth.users (id) on delete set null,
  name text not null default 'Student',
  email_or_phone text not null default '',
  rating integer not null default 5 check (rating >= 1 and rating <= 5),
  category text not null default 'General',
  message text not null,
  status text not null default 'new',
  created_at timestamptz not null default now()
);

create index if not exists idx_customer_feedback_created
  on public.customer_feedback (created_at desc);

alter table public.customer_feedback enable row level security;

drop policy if exists "customer_feedback_insert_own" on public.customer_feedback;
create policy "customer_feedback_insert_own" on public.customer_feedback
  for insert with check (auth.uid() = uid);

drop policy if exists "customer_feedback_select_own" on public.customer_feedback;
create policy "customer_feedback_select_own" on public.customer_feedback
  for select using (auth.uid() = uid);
