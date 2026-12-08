-- LangGraph League: the whole database, for a NEW Supabase project.
-- Supabase → SQL Editor → New query → paste this whole file → Run. Safe to run again (nothing is deleted).
--
-- What it makes
--   students          one row per student (NIAT ID, name, email, university, section)
--   exam_settings     attempts allowed per student (1) and the pass mark (80%)
--   exam_runs         one row per attempt: status, score, percent, passed, league, time, full-screen exits
--   exam_answers      one row per answered question
--   dashboard_admins  the emails allowed to open the dashboard (add yours at the end of this file)
--
-- Who can do what
--   Students (the exam page, with the public key) can only call exam_student_start, exam_start, exam_sync
--   and exam_finish. They cannot read any table.
--   The dashboard calls exam_dashboard(), which answers only to a signed-in email listed in dashboard_admins.
--   Test IDs (TEST-01 … TEST-999) take the exam with no limit and save nothing.

-- ---------- tables ----------
create table if not exists public.students (
  user_id     text primary key,                       -- the NIAT ID, uppercase
  name        text not null,
  email       text not null,
  university  text,
  section     text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.exam_settings (
  exam          text primary key,
  title         text not null,
  max_attempts  int  not null default 1 check (max_attempts >= 0),
  pass_mark     int  not null default 80                -- shown on the dashboard; the page uses 80 too
);
insert into public.exam_settings (exam, title, max_attempts, pass_mark)
values ('module-quiz-langgraph-league', 'LangGraph League · module exam', 1, 80)
on conflict (exam) do nothing;

create table if not exists public.dashboard_admins (
  email     text primary key,                           -- lowercase; the login email in Supabase → Authentication
  added_at  timestamptz not null default now()
);

create table if not exists public.exam_runs (
  id            uuid primary key default gen_random_uuid(),
  user_id       text not null references public.students(user_id) on delete cascade,
  exam          text not null,
  attempt_no    int  not null,
  status        text not null default 'playing' check (status in ('playing', 'finished', 'terminated')),
  phase         text,                                   -- where the student is: q, hub, lab, done
  score         int  not null default 0,
  max_score     int  not null default 0,
  percent       int  generated always as (case when max_score > 0 then score * 100 / max_score else 0 end) stored,  -- rounded down
  passed        boolean generated always as (max_score > 0 and score * 100 >= max_score * 80) stored,               -- 80% pass mark
  rank          text,                                   -- league: No league / Silver / Gold / Platinum
  correct       int  not null default 0,                -- questions right
  answered      int  not null default 0,
  total_qs      int  not null default 0,
  coding_score  int  not null default 0,                -- points from the coding missions (of 200)
  coding_steps  int  not null default 0,                -- coding steps finished (of 7)
  warnings      int  not null default 0,                -- full-screen exits
  exits         jsonb not null default '[]'::jsonb,     -- [{at, why}]
  state         jsonb not null default '{}'::jsonb,     -- the latest full snapshot from the page (answers, code, hints)
  started_at    timestamptz not null default now(),
  last_seen     timestamptz not null default now(),
  finished_at   timestamptz,
  unique (user_id, exam, attempt_no)
);
create index if not exists exam_runs_exam_user on public.exam_runs (exam, user_id);

create table if not exists public.exam_answers (
  run_id     uuid not null references public.exam_runs(id) on delete cascade,
  user_id    text not null,
  exam       text not null,
  question   int  not null,                             -- the question's id in the bank (same for every student)
  position   int,                                       -- where it came in this student's mixed order (1 = first)
  kind       text,
  prompt     text,
  correct    boolean not null,
  points     int  not null default 0,
  response   text,
  saved_at   timestamptz not null default now(),
  primary key (run_id, question)
);
create index if not exists exam_answers_exam_q on public.exam_answers (exam, question);

-- nobody reads the tables directly: everything goes through the functions below
alter table public.students         enable row level security;
alter table public.exam_settings    enable row level security;
alter table public.dashboard_admins enable row level security;
alter table public.exam_runs        enable row level security;
alter table public.exam_answers     enable row level security;
revoke all on public.students, public.exam_settings, public.dashboard_admins, public.exam_runs, public.exam_answers
  from anon, authenticated;

-- ---------- helpers ----------
create or replace function public.is_test_account(p text) returns boolean language sql immutable as $$
  select coalesce(upper(trim(p)), '') ~ '^TEST-[0-9]{1,3}$'
$$;

create or replace function public.is_dashboard_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from dashboard_admins where email = lower(coalesce(auth.jwt()->>'email', '')))
$$;

create or replace function public.attempts_limit(p_user text, p_exam text) returns int
language sql stable security definer set search_path = public as $$
  select case when is_test_account(p_user) then 999 else coalesce((select max_attempts from exam_settings where exam = p_exam), 1) end
$$;

-- leagues by percent: Silver 80–84, Gold 85–90, Platinum 91–100; under 80 is 'No league'
create or replace function public.exam_league(p_score int, p_max int) returns text language sql immutable as $$
  select case when coalesce(p_max, 0) <= 0 or p_score * 100 < p_max * 80 then 'No league'
              when p_score * 100 < p_max * 85 then 'Silver'
              when p_score * 100 < p_max * 91 then 'Gold'
              else 'Platinum' end
$$;

-- ---------- sign-in checks (the page runs the same ones in shared/validate.js) ----------
create or replace function public.check_niat(p text) returns text language sql stable as $$
  select case
    when coalesce(p, '') = '' then 'Enter your NIAT ID.'
    when p ~ '^NW[0-9]{7}$' then ''                         -- instructor employee IDs (never shown on the page)
    when p !~ '^NIAT[0-9]{2}[A-Z0-9]{3,8}$' then 'Check your NIAT ID: NIAT, the 2-digit year, then 3 to 8 letters or digits (NIAT24A1234).'
    when substr(p, 5, 2)::int < 18 or substr(p, 5, 2)::int > extract(year from now())::int % 100 + 1
      then 'Check the year in your NIAT ID: ' || substr(p, 5, 2) || ' is not a joining year.'
    when p = 'NIAT24A1234' or substr(p, 7) ~ '^(.)\1+$' or substr(p, 7) ~ '(TEST|DUMMY|FAKE|SAMPLE|XXX)'
      or strpos('0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ 9876543210 ZYXWVUTSRQPONMLKJIHGFEDCBA', substr(p, 7)) > 0
      then 'This looks like a sample NIAT ID. Enter your own NIAT ID.'
    else '' end
$$;

create or replace function public.check_name(p text) returns text language sql immutable as $$
  select case
    when coalesce(p, '') = '' then 'Enter your full name.'
    when p ~ '[0-9]' then 'A name has no digits.'
    when length(p) < 3 or length(regexp_replace(p, '[^A-Za-z]', '', 'g')) < 3 then 'Enter your full name, as on your NIAT ID.'
    when length(p) > 60 then 'Keep the name under 60 characters.'
    when p !~ '^[A-Za-z][A-Za-z .''-]*[A-Za-z.]$' or p ~ '[.''-]{2}' then 'Use letters and spaces only in the name (. '' - are allowed).'
    else '' end
$$;

create or replace function public.check_email(p text) returns text language sql immutable as $$
  select case
    when coalesce(p, '') = '' then 'Enter your email.'
    when length(p) > 120 or length(split_part(p, '@', 1)) > 64 then 'This email is too long.'
    when p !~ '^[a-z0-9_%+-]+(\.[a-z0-9_%+-]+)*@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,24}$'
      then 'Enter a valid email, like name@gmail.com.'
    when regexp_replace(p, '^.*\.', '') in ('con', 'cmo', 'comm', 'coom', 'vom', 'xom', 'ocm', 'cpm')
      then 'Check the end of the email (.com).'
    when split_part(p, '@', 2) in ('gmial.com', 'gamil.com', 'gmai.com', 'gmail.co', 'gmaill.com', 'gnail.com', 'gmali.com', 'gmal.com',
                                   'gmail.cm', 'yaho.com', 'yahooo.com', 'yahoo.co', 'hotmial.com', 'hotmal.com', 'hotmail.co',
                                   'outlok.com', 'outllook.com', 'outlook.co', 'icloud.co', 'rediffmail.co')
      then 'Check the spelling after the @ (gmail.com, yahoo.com, outlook.com …).'
    when split_part(p, '@', 2) in ('example.com', 'example.org', 'example.net', 'example.in', 'test.com', 'test.in', 'test.org',
                                   'abc.com', 'xyz.com', 'email.com', 'mail.com', 'domain.com', 'sample.com', 'demo.com', 'none.com',
                                   'noemail.com', 'mailinator.com', 'yopmail.com', 'guerrillamail.com', 'sharklasers.com', 'tempmail.com',
                                   'temp-mail.org', '10minutemail.com', 'throwawaymail.com', 'trashmail.com', 'getnada.com',
                                   'dispostable.com', 'maildrop.cc', 'fakeinbox.com', 'mintemail.com')
      then 'Use your own email, not a sample or throwaway address.'
    when split_part(p, '@', 1) !~ '[a-z]'
      or regexp_replace(replace(split_part(split_part(p, '@', 1), '+', 1), '.', ''), '[0-9_-]+$', '') in (
           'example', 'test', 'testing', 'tester', 'sample', 'demo', 'dummy', 'fake', 'abc', 'abcd', 'abcde', 'abcdef', 'xyz',
           'asdf', 'asdfg', 'asdfgh', 'qwerty', 'qwertyuiop', 'zxcv', 'zxcvbn', 'user', 'username', 'name', 'yourname', 'myname',
           'firstname', 'lastname', 'fullname', 'email', 'mail', 'youremail', 'myemail', 'student', 'admin', 'info', 'none', 'null',
           'noreply', 'nil', 'johndoe', 'janedoe', 'foo', 'bar', 'foobar', 'niat')
      or regexp_replace(replace(split_part(split_part(p, '@', 1), '+', 1), '.', ''), '[0-9_-]+$', '') ~ '^(.)\1{2,}$'
      or (length(regexp_replace(replace(split_part(split_part(p, '@', 1), '+', 1), '.', ''), '[0-9_-]+$', '')) >= 3
          and strpos('0123456789 abcdefghijklmnopqrstuvwxyz 9876543210 zyxwvutsrqponmlkjihgfedcba',
                     regexp_replace(replace(split_part(split_part(p, '@', 1), '+', 1), '.', ''), '[0-9_-]+$', '')) > 0)
      then 'Use your own email, not a sample address like example@gmail.com.'
    when split_part(p, '@', 2) = 'gmail.com' and replace(split_part(split_part(p, '@', 1), '+', 1), '.', '') !~ '^[a-z0-9]{6,30}$'
      then 'A Gmail address has 6 to 30 letters or digits before the @. Check your email.'
    else '' end
$$;

create or replace function public.check_university(p text) returns text language sql immutable as $$
  select case
    when coalesce(p, '') = '' then 'Enter your university.'
    when length(regexp_replace(p, '[^A-Za-z]', '', 'g')) < 3 then 'Enter your university’s name.'
    when length(p) > 100 then 'Keep the university name under 100 characters.'
    when p !~ '^[A-Za-z][A-Za-z0-9 .,&''()-]*[A-Za-z0-9.)]$' then 'Use letters, digits, spaces and . , & ( ) - for the university.'
    else '' end
$$;

create or replace function public.check_section(p text) returns text language sql immutable as $$
  select case
    when coalesce(p, '') = '' then 'Enter your section.'
    when p !~ '^[A-Z0-9]{1,3}$' then 'A section is 1 to 3 letters or digits, like B.'
    else '' end
$$;

-- ---------- the exam page's functions ----------
-- a student's attempts at the exam (internal)
create or replace function public.exam_status_of(p_user text, p_exam text)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object(
    'attempts_used', (select count(*) from exam_runs where user_id = p_user and exam = p_exam),
    'max_attempts',  attempts_limit(p_user, p_exam),
    'attempts_left', greatest(attempts_limit(p_user, p_exam) - (select count(*) from exam_runs where user_id = p_user and exam = p_exam), 0),
    'is_test',       is_test_account(p_user),
    'runs', coalesce((select json_agg(json_build_object('attempt_no', attempt_no, 'status', status, 'score', score, 'max_score', max_score,
                        'rank', rank, 'started_at', started_at, 'finished_at', finished_at) order by attempt_no)
                      from exam_runs where user_id = p_user and exam = p_exam), '[]'::json))
$$;

-- check and save the student's details, and return their attempts
create or replace function public.exam_student_start(p_niat text, p_name text, p_email text, p_university text, p_section text, p_exam text)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_niat text := upper(trim(coalesce(p_niat, '')));
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_mail text := lower(trim(coalesce(p_email, '')));
  v_uni  text := regexp_replace(trim(coalesce(p_university, '')), '\s+', ' ', 'g');
  v_sec  text := upper(regexp_replace(trim(coalesce(p_section, '')), '\s+', '', 'g'));
  v_err  text;
begin
  if not exists (select 1 from exam_settings where exam = p_exam) then raise exception 'Unknown exam'; end if;
  v_err := case when is_test_account(v_niat) then '' else check_niat(v_niat) end;
  if v_err = '' then v_err := check_name(v_name); end if;
  if v_err = '' then v_err := check_email(v_mail); end if;
  if v_err = '' then v_err := check_university(v_uni); end if;
  if v_err = '' then v_err := check_section(v_sec); end if;
  if v_err <> '' then raise exception '%', v_err; end if;
  insert into students (user_id, name, email, university, section)
  values (v_niat, v_name, v_mail, v_uni, v_sec)
  on conflict (user_id) do update set name = excluded.name, email = excluded.email, university = excluded.university,
                                      section = excluded.section, updated_at = now();
  return (json_build_object('user_id', v_niat, 'name', v_name, 'email', v_mail, 'university', v_uni, 'section', v_sec)::jsonb
          || exam_status_of(v_niat, p_exam)::jsonb)::json;
end $$;

-- a new attempt, if the student has one left
create or replace function public.exam_start(p_niat text, p_exam text, p_max_score int, p_total_qs int)
returns json language plpgsql security definer set search_path = public as $$
declare v_user text := upper(trim(coalesce(p_niat, ''))); v_used int; v_max int; v_id uuid;
begin
  if not exists (select 1 from students where user_id = v_user) then raise exception 'Unknown student'; end if;
  if is_test_account(v_user) then return json_build_object('test', true, 'attempt_no', 1); end if;
  perform pg_advisory_xact_lock(hashtext(v_user || '|exam|' || p_exam));   -- two tabs can't both take the last attempt
  select count(*) into v_used from exam_runs where user_id = v_user and exam = p_exam;
  v_max := attempts_limit(v_user, p_exam);
  if v_used >= v_max then return (jsonb_build_object('blocked', true) || exam_status_of(v_user, p_exam)::jsonb)::json; end if;
  insert into exam_runs (user_id, exam, attempt_no, max_score, total_qs)
  values (v_user, p_exam, v_used + 1, least(greatest(p_max_score, 0), 10000), least(greatest(p_total_qs, 0), 1000))
  returning id into v_id;
  return json_build_object('run_id', v_id, 'attempt_no', v_used + 1, 'attempts_left', v_max - v_used - 1);
end $$;

-- the latest snapshot of a running attempt (after every answer, coding step and full-screen exit)
create or replace function public.exam_sync(p_run_id uuid, p_state jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare r exam_runs; a jsonb;
begin
  select * into r from exam_runs where id = p_run_id;
  if not found or r.status <> 'playing' or p_state is null or length(p_state::text) > 300000 then return; end if;
  update exam_runs set
    phase        = left(p_state->>'phase', 20),
    score        = least(greatest(coalesce((p_state->>'score')::int, 0), 0), max_score),
    correct      = greatest(coalesce((p_state->>'correct')::int, 0), 0),
    answered     = greatest(coalesce((p_state->>'answered')::int, 0), 0),
    coding_score = greatest(coalesce((p_state->>'coding_score')::int, 0), 0),
    coding_steps = greatest(coalesce((p_state->>'coding_steps')::int, 0), 0),
    warnings     = greatest(coalesce((p_state->>'warnings')::int, 0), warnings),   -- exits are never taken back
    exits        = coalesce(p_state->'exits', exits),
    state        = p_state,
    last_seen    = now()
  where id = p_run_id;
  update exam_runs set rank = exam_league(score, max_score) where id = p_run_id;   -- the league comes from the saved score
  for a in select * from jsonb_array_elements(coalesce(p_state->'answers', '[]'::jsonb)) loop
    insert into exam_answers (run_id, user_id, exam, question, position, kind, prompt, correct, points, response)
    values (p_run_id, r.user_id, r.exam, (a->>'question')::int, (a->>'position')::int, left(a->>'kind', 30),
            left(a->>'prompt', 500), coalesce((a->>'correct')::boolean, false), coalesce((a->>'points')::int, 0), left(a->>'response', 1000))
    on conflict (run_id, question) do nothing;                                       -- answers lock in: the first save wins
  end loop;
end $$;

-- the attempt ends: everything done, or too many full-screen exits (p_terminated)
create or replace function public.exam_finish(p_run_id uuid, p_state jsonb, p_terminated boolean)
returns json language plpgsql security definer set search_path = public as $$
declare r exam_runs;
begin
  perform exam_sync(p_run_id, p_state);
  update exam_runs set status = case when coalesce(p_terminated, false) then 'terminated' else 'finished' end,
                       phase = 'done', finished_at = now(), last_seen = now()
  where id = p_run_id and status = 'playing' returning * into r;
  if not found then select * into r from exam_runs where id = p_run_id; end if;
  if r.id is null then return null; end if;
  return json_build_object('saved', true, 'score', r.score, 'attempt_no', r.attempt_no);
end $$;

-- ---------- the dashboard's functions (dashboard admins only) ----------
-- everything the dashboard shows, in one call
create or replace function public.exam_dashboard(p_exam text)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  if not is_dashboard_admin() then raise exception 'Dashboard admins only'; end if;
  return json_build_object(
    'now', now(),
    'settings', (select row_to_json(x) from (select exam, title, max_attempts, pass_mark from exam_settings where exam = p_exam) x),
    'runs', coalesce((select json_agg(x order by x.started_at desc) from (
        select r.id as run_id, s.user_id as niat, s.name, s.email, s.university, s.section, r.attempt_no, r.status, r.phase,
               r.score, r.max_score, r.percent, r.passed, r.rank as league, r.correct, r.answered, r.total_qs,
               r.coding_score, r.coding_steps, r.warnings, r.exits, r.started_at, r.last_seen, r.finished_at,
               round(extract(epoch from (coalesce(r.finished_at, r.last_seen) - r.started_at)) / 60.0, 1) as minutes,
               r.state->'coding' as coding, (r.state->>'best_streak')::int as best_streak
        from exam_runs r join students s on s.user_id = r.user_id
        where r.exam = p_exam) x), '[]'::json),
    'waiting', coalesce((select json_agg(x order by x.created_at desc) from (        -- signed in, never started
        select s.user_id as niat, s.name, s.email, s.university, s.section, s.created_at
        from students s
        where not is_test_account(s.user_id) and not exists (select 1 from exam_runs r where r.user_id = s.user_id and r.exam = p_exam)) x), '[]'::json),
    'questions', coalesce((select json_agg(x order by x.question) from (
        select a.question, max(a.kind) as kind, max(a.prompt) as prompt, count(*) as answered, count(*) filter (where a.correct) as correct
        from exam_answers a where a.exam = p_exam group by a.question) x), '[]'::json));
end $$;

-- "Let them retake": removes one attempt (and its answers) so the student can start again
create or replace function public.exam_admin_remove_run(p_run_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_dashboard_admin() then raise exception 'Dashboard admins only'; end if;
  delete from exam_runs where id = p_run_id;
end $$;

-- ---------- who may call what ----------
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.exam_student_start(text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.exam_start(text, text, int, int)                       to anon, authenticated;
grant execute on function public.exam_sync(uuid, jsonb)                                 to anon, authenticated;
grant execute on function public.exam_finish(uuid, jsonb, boolean)                      to anon, authenticated;
grant execute on function public.exam_dashboard(text)                                   to authenticated;
grant execute on function public.exam_admin_remove_run(uuid)                            to authenticated;
grant execute on function public.is_dashboard_admin()                                   to authenticated;

-- ---------- YOUR dashboard login ----------
-- 1. Supabase → Authentication → Users → Add user → Create new user: your email + a strong password, tick "Auto Confirm User".
-- 2. Put the same email below (lowercase) and run this file again, or run just these lines:
-- insert into public.dashboard_admins (email) values ('you@example.com') on conflict do nothing;
