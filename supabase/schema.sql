-- LangGraph League: exam results.
-- Run this once in Supabase: SQL Editor > New query > paste > Run.

create table if not exists public.exam_results (
  id               bigint generated always as identity primary key,
  attempt_id       uuid not null unique,            -- one id per attempt; a retry updates the same row
  exam             text not null default 'langgraph_league',
  uid              text not null,                   -- user id, lowercase (typed in for now, from the portal later)
  name             text not null,
  roll_no          text not null,                   -- uppercase
  score            int  not null,                   -- out of max_score (500)
  max_score        int  not null,
  league           text not null,                   -- Bronze / Silver / Gold / Platinum / Diamond
  correct          int  not null,                   -- questions right
  total_questions  int  not null,
  coding_points    int  not null,
  coding_max       int  not null,
  warnings         int  not null,                   -- times the student left full screen
  terminated       boolean not null default false,  -- true if the exam was ended by too many exits
  best_streak      int,
  duration_min     int,
  started_at       timestamptz,
  ended_at         timestamptz,
  by_module        jsonb not null,                  -- {intro:{module,correct,total,points,max_points}, cc1:..., cc2:..., cc3:..., voice:..., coding:...}
  coding_steps     jsonb not null default '[]',     -- [{step, points, max, hints, done}]
  answers          jsonb not null default '[]',     -- [{n, module, type, question, correct, points, response}]
  exits            jsonb not null default '[]',     -- [{at, why}]
  user_agent       text,
  submitted_at     timestamptz not null default now()
);

-- One attempt per student: a second result with the same user ID or roll number is refused.
-- (The server stores user IDs in lowercase and roll numbers in uppercase, so case doesn't matter.)
create unique index if not exists exam_results_one_per_uid  on public.exam_results (exam, uid);
create unique index if not exists exam_results_one_per_roll on public.exam_results (exam, roll_no);

-- Only our Vercel server (with the secret service_role key) can read or write.
-- RLS on with no policies means the public anon key gets nothing.
alter table public.exam_results enable row level security;

-- Newer Supabase projects don't give new tables to any role automatically.
-- Our server uses the secret key, which acts as service_role, so give that role (only) access.
grant usage on schema public to service_role;
grant select, insert, update, delete on public.exam_results to service_role;
grant usage, select on all sequences in schema public to service_role;

-- An easy table to read or export as CSV: one column per module.
create or replace view public.exam_results_summary
with (security_invoker = true) as
select
  submitted_at, uid, name, roll_no, score, max_score, league,
  correct, total_questions, warnings, terminated,
  (by_module->'intro'->>'correct')::int  as langgraph_basics,      -- out of by_module->'intro'->>'total'
  (by_module->'cc1'->>'correct')::int    as claude_code_part1,
  (by_module->'cc2'->>'correct')::int    as claude_code_part2,
  (by_module->'cc3'->>'correct')::int    as claude_code_part3,
  (by_module->'voice'->>'correct')::int  as voice_agent,
  coding_points, coding_max, duration_min, started_at, ended_at
from public.exam_results
order by submitted_at desc;

-- the summary view, for the same role
grant select on public.exam_results_summary to service_role;
