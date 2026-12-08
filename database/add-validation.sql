-- Proper checks for every sign-in (escape rooms, module quizzes, classroom quizzes, coding practice).
-- The pages run the same checks while the student types (shared/validate.js); these stop anything that skips the page.
--   NIAT ID   NIAT + 2-digit year (18 to next year) + 3 to 8 letters/digits; no sample IDs (NIAT24A1234, NIAT25AAAA, NIAT2412345)
--             instructors may type their employee ID (NW + 7 digits, e.g. NW0008628); test IDs in test_accounts, like TEST-01, still work
--   Name      letters, spaces and . ' - only, 3 to 60 characters
--   Email     a well-formed address; no sample/throwaway domains (example.com, mailinator.com …) or typos like .con;
--             no sample names (example@, test123@, abcd@, aaaa@); Gmail needs 6 to 30 letters/digits before the @
--   University  letters, digits, spaces and . , & ( ) -, up to 100 (replaces Batch) · Section 1 to 3 letters/digits
--   Password  (new accounts) 8 to 72 characters with A-Z, a-z, 0-9 and a symbol; no spaces; not the NIAT ID
-- Run AFTER schema.sql, accounts.sql and no-password.sql (and again if you re-run either of those):
-- Supabase → SQL Editor → New query → paste → Run. Safe to run again.
-- Students already saved keep their data; a remembered ID that doesn't match is asked to fix it on the next start.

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

-- University replaces Batch on the start form (the old batch column stays for students saved before)
alter table public.students add column if not exists university text;
drop function if exists public.check_batch(text);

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

create or replace function public.check_password(p text, p_niat text) returns text language sql immutable as $$
  select case
    when coalesce(p, '') = '' then 'Create a password.'
    when length(p) < 8 or length(p) > 72 then 'Passwords are 8 to 72 characters.'
    when p !~ '[A-Z]' then 'Add an uppercase letter (A-Z) to the password.'
    when p !~ '[a-z]' then 'Add a lowercase letter (a-z) to the password.'
    when p !~ '[0-9]' then 'Add a digit (0-9) to the password.'
    when p !~ '[^A-Za-z0-9[:space:]]' then 'Add a symbol, like ! @ # $, to the password.'
    when p ~ '[[:space:]]' then 'No spaces in the password.'
    when length(coalesce(p_niat, '')) >= 3 and position(lower(p_niat) in lower(p)) > 0 then 'Don’t use your NIAT ID in the password.'
    else '' end
$$;

revoke execute on function public.check_niat(text), public.check_name(text), public.check_email(text), public.check_university(text),
                           public.check_section(text), public.check_password(text, text) from public, anon, authenticated;

-- no-password start (escape rooms, module quizzes): NIAT ID, name, email, university, section
drop function if exists public.student_start(text, text, text, text, text, text);   -- the parameter was p_batch
create function public.student_start(p_niat text, p_name text, p_email text, p_university text, p_section text, p_room text)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_niat text := upper(trim(coalesce(p_niat, '')));
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_mail text := lower(trim(coalesce(p_email, '')));
  v_uni  text := regexp_replace(trim(coalesce(p_university, '')), '\s+', ' ', 'g');
  v_sec  text := upper(regexp_replace(trim(coalesce(p_section, '')), '\s+', '', 'g'));
  v_err text; v_used int; v_max int;
begin
  v_err := case when is_test_account(v_niat) then '' else check_niat(v_niat) end;
  if v_err = '' then v_err := check_name(v_name); end if;
  if v_err = '' then v_err := check_email(v_mail); end if;
  if v_err = '' then v_err := check_university(v_uni); end if;
  if v_err = '' then v_err := check_section(v_sec); end if;
  if v_err <> '' then raise exception '%', v_err; end if;
  insert into students (user_id, roll_no, name, email, university, section)
  values (v_niat, v_niat, v_name, v_mail, v_uni, v_sec)
  on conflict (user_id) do update set name = excluded.name, email = excluded.email, university = excluded.university,
                                      section = excluded.section, updated_at = now();
  select count(*) into v_used from runs where user_id = v_niat and room = p_room;
  v_max := attempts_limit(v_niat, p_room);
  return json_build_object('user_id', v_niat, 'name', v_name, 'email', v_mail, 'university', v_uni, 'section', v_sec,
                           'attempts_used', v_used, 'max_attempts', v_max, 'attempts_left', greatest(v_max - v_used, 0),
                           'is_test', is_test_account(v_niat), 'runs', runs_of(v_niat, p_room))
         ::jsonb || best_of(v_niat, p_room)::jsonb;
end $$;
revoke execute on function public.student_start(text, text, text, text, text, text) from public;
grant execute on function public.student_start(text, text, text, text, text, text) to anon, authenticated;

-- dashboard list: same as no-password.sql, plus the university
create or replace view public.student_summary with (security_invoker = true) as
select s.user_id, s.roll_no, s.name, r.room,
       count(r.id)                                           as attempts_used,
       count(r.id) filter (where r.status = 'escaped')        as escapes,
       max(r.score) filter (where r.status = 'escaped')       as best_score,
       min(r.elapsed_sec) filter (where r.status = 'escaped') as best_time,
       max(r.total)                                          as total,
       max(r.last_seen)                                      as last_seen,
       bool_or(r.status = 'playing' and r.last_seen > now() - interval '60 seconds') as playing_now,
       exists (select 1 from public.test_accounts t where t.user_id = s.user_id) as is_test,
       s.batch, s.section, s.university
from public.students s
join public.runs r on r.user_id = s.user_id
group by s.user_id, s.roll_no, s.name, s.batch, s.section, s.university, r.room;
grant select on public.student_summary to authenticated;

-- create account (classroom quizzes, coding practice): same as accounts.sql, with the checks above
create or replace function public.create_student_account(p_niat text, p_name text, p_email text, p_password text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_niat text := upper(trim(coalesce(p_niat, '')));
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_mail text := lower(trim(coalesce(p_email, '')));
  v_login text := lower(trim(coalesce(p_niat, ''))) || '@students.escape-rooms.app';
  v_id uuid := gen_random_uuid();
  v_err text;
begin
  v_err := case when is_test_account(v_niat) then '' else check_niat(v_niat) end;
  if v_err = '' then v_err := check_name(v_name); end if;
  if v_err = '' then v_err := check_email(v_mail); end if;
  if v_err = '' then v_err := check_password(p_password, v_niat); end if;
  if v_err <> '' then raise exception '%', v_err; end if;
  if exists (select 1 from auth.users where email = v_login) or exists (select 1 from students where user_id = v_niat and auth_id is not null) then
    raise exception 'An account with this NIAT number already exists. Log in instead.';
  end if;
  if exists (select 1 from students where lower(email) = v_mail and user_id <> v_niat and auth_id is not null) then raise exception 'Another account already uses this email.'; end if;
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_login,
          crypt(p_password, gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}', json_build_object('niat', v_niat, 'name', v_name, 'email', v_mail), now(), now(), '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (v_id::text, v_id, json_build_object('sub', v_id::text, 'email', v_login, 'email_verified', true), 'email', now(), now(), now());
end $$;
