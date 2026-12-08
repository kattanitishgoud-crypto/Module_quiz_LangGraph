-- Module quiz (module-quizzes/langgraph-league/ on the site): LangGraph League module exam.
-- Same start as the escape rooms: NIAT ID, full name, email, university and section once, remembered in the browser.
-- Run AFTER schema.sql, accounts.sql, no-password.sql and add-validation.sql:
-- Supabase → SQL Editor → New query → paste → Run. Safe to run again.
--
-- The page writes only through the functions below (security definer). Nobody reads the tables directly
-- except dashboard admins. Test IDs such as TEST-01 take the exam with no limit and save nothing.

alter table public.students add column if not exists university text;

-- one attempt allowed per student; change it here or in the table (test accounts have no limit)
insert into public.room_settings (room, title, max_attempts)
values ('module-quiz-langgraph-league', 'Module quiz · LangGraph League', 1)
on conflict (room) do nothing;

create table if not exists public.exam_runs (
  id            uuid primary key default gen_random_uuid(),
  user_id       text not null references public.students(user_id) on delete cascade,
  exam          text not null,                          -- e.g. 'module-quiz-langgraph-league'
  attempt_no    int  not null,
  status        text not null default 'playing' check (status in ('playing', 'finished', 'terminated')),
  phase         text,                                   -- where the student is: q, labIntro, lab, done
  score         int  not null default 0,
  max_score     int  not null default 0,
  correct       int  not null default 0,                -- questions right
  answered      int  not null default 0,
  total_qs      int  not null default 0,
  coding_score  int  not null default 0,                -- points from the coding missions
  coding_steps  int  not null default 0,                -- coding steps finished
  rank          text,
  warnings      int  not null default 0,                -- full-screen exits
  exits         jsonb not null default '[]'::jsonb,     -- [{at, why}]
  state         jsonb not null default '{}'::jsonb,     -- the latest full snapshot from the page
  started_at    timestamptz not null default now(),
  last_seen     timestamptz not null default now(),
  finished_at   timestamptz,
  unique (user_id, exam, attempt_no)
);
create index if not exists exam_runs_exam_user on public.exam_runs (exam, user_id);

-- pass mark 80%: the database works out the percent and the result from the score itself, for old rows too
alter table public.exam_runs add column if not exists percent int
  generated always as (case when max_score > 0 then score * 100 / max_score else 0 end) stored;      -- rounded down: 79.8% is 79
alter table public.exam_runs add column if not exists passed boolean
  generated always as (max_score > 0 and score * 100 >= max_score * 80) stored;                      -- 400 of 500 passes
-- leagues: Silver 80–84, Gold 85–90, Platinum 91–100; under 80 is 'No league' (Bronze and Diamond are gone)
create or replace function public.exam_league(p_score int, p_max int) returns text language sql immutable as $$
  select case when coalesce(p_max, 0) <= 0 or p_score * 100 < p_max * 80 then 'No league'
              when p_score * 100 < p_max * 85 then 'Silver'
              when p_score * 100 < p_max * 91 then 'Gold'
              else 'Platinum' end
$$;
update public.exam_runs set rank = exam_league(score, max_score)
where exam = 'module-quiz-langgraph-league' and rank is distinct from exam_league(score, max_score);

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

alter table public.exam_runs    enable row level security;
alter table public.exam_answers enable row level security;
drop policy if exists admin_read on public.exam_runs;
drop policy if exists admin_read on public.exam_answers;
create policy admin_read on public.exam_runs    for select to authenticated using (public.is_dashboard_admin());
create policy admin_read on public.exam_answers for select to authenticated using (public.is_dashboard_admin());
revoke all on public.exam_runs, public.exam_answers from anon, authenticated;
grant select on public.exam_runs, public.exam_answers to authenticated;        -- only dashboard admins see rows (policies above)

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

-- save (or update) the student's details (same checks as the escape rooms) and return their exam attempts
drop function if exists public.exam_student_start(text, text, text, text, text, text);   -- the parameter was p_batch
create function public.exam_student_start(p_niat text, p_name text, p_email text, p_university text, p_section text, p_exam text)
returns json language plpgsql security definer set search_path = public as $$
declare d json;
begin
  d := student_start(p_niat, p_name, p_email, p_university, p_section, p_exam);   -- checks the details and saves the student
  return json_build_object('user_id', d->>'user_id', 'name', d->>'name', 'email', d->>'email',
                           'university', coalesce(d->>'university', d->>'batch'), 'section', d->>'section')::jsonb
         || exam_status_of(d->>'user_id', p_exam)::jsonb;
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
  values (v_user, p_exam, v_used + 1, greatest(p_max_score, 0), greatest(p_total_qs, 0))
  returning id into v_id;
  return json_build_object('run_id', v_id, 'attempt_no', v_used + 1, 'attempts_left', v_max - v_used - 1);
end $$;

-- the latest snapshot of a running attempt (after every answer, coding step and full-screen exit).
-- p_state: {phase, score, correct, answered, coding_score, coding_steps, warnings, exits:[...],
--           answers:[{question, position, kind, prompt, correct, points, response}], ...}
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
  update exam_runs set rank = exam_league(score, max_score) where id = p_run_id;   -- the league comes from the saved score, not the page
  for a in select * from jsonb_array_elements(coalesce(p_state->'answers', '[]'::jsonb)) loop
    insert into exam_answers (run_id, user_id, exam, question, position, kind, prompt, correct, points, response)
    values (p_run_id, r.user_id, r.exam, (a->>'question')::int, (a->>'position')::int, left(a->>'kind', 30),
            left(a->>'prompt', 500), coalesce((a->>'correct')::boolean, false), coalesce((a->>'points')::int, 0), left(a->>'response', 1000))
    on conflict (run_id, question) do nothing;                                       -- answers lock in: the first save wins
  end loop;
end $$;

-- the attempt ends: every question and mission done, or the 4th full-screen exit (p_terminated)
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

revoke execute on function public.exam_status_of(text, text)                                from public, anon, authenticated;
revoke execute on function public.exam_student_start(text, text, text, text, text, text)    from public;
revoke execute on function public.exam_start(text, text, int, int)                          from public;
revoke execute on function public.exam_sync(uuid, jsonb)                                    from public;
revoke execute on function public.exam_finish(uuid, jsonb, boolean)                         from public;
grant execute on function public.exam_student_start(text, text, text, text, text, text)     to anon, authenticated;
grant execute on function public.exam_start(text, text, int, int)                           to anon, authenticated;
grant execute on function public.exam_sync(uuid, jsonb)                                     to anon, authenticated;
grant execute on function public.exam_finish(uuid, jsonb, boolean)                          to anon, authenticated;

-- one row per attempt with the student's details (dashboard admins, or the SQL Editor):
--   select * from exam_summary where exam = 'module-quiz-langgraph-league' order by score desc;
drop view if exists public.exam_summary;
create view public.exam_summary with (security_invoker = true) as
select s.user_id as niat_id, s.name, s.email, coalesce(s.university, s.batch) as university, s.section, r.exam, r.attempt_no, r.status,
       r.score, r.max_score, r.percent, r.passed, r.rank, r.correct, r.total_qs, r.coding_score, r.warnings,
       r.started_at, r.finished_at,
       extract(epoch from (coalesce(r.finished_at, r.last_seen) - r.started_at))::int / 60 as minutes,
       r.last_seen
from public.students s
join public.exam_runs r on r.user_id = s.user_id;
grant select on public.exam_summary to authenticated;

-- dashboard button "Let them retake": removes one attempt (and its answers) so the student can start again.
-- Only dashboard admins can call it.
create or replace function public.exam_admin_remove_run(p_run_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_dashboard_admin() then raise exception 'Dashboard admins only'; end if;
  delete from exam_runs where id = p_run_id;
end $$;
revoke execute on function public.exam_admin_remove_run(uuid) from public, anon;
grant execute on function public.exam_admin_remove_run(uuid) to authenticated;

-- live updates on the dashboard (it also refreshes every 15 s without this)
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.exam_runs; exception when duplicate_object then null; end;
  end if;
end $$;
