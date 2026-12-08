# LangGraph League: module exam + dashboard

```
module-quizzes/langgraph-league/   the exam (students open this)
dashboard/                         results dashboard (only emails in dashboard_admins can see data)
shared/config.js                   your Supabase project URL + publishable key
shared/validate.js                 sign-in checks used by the exam page
database/setup.sql                 the whole database: run once in a new Supabase project
index.html, vercel.json            the site's front page sends visitors to the exam
```

## 1. Supabase (once)

1. supabase.com → **New project**. Pick a region near your students (e.g. Mumbai).
2. **SQL Editor → New query** → paste all of `database/setup.sql` → **Run**.
3. **Authentication → Sign In / Providers**: turn **off** "Allow new users to sign up".
   Students never log in; only you do, on the dashboard.
4. **Authentication → Users → Add user → Create new user**: your email + a strong password, tick **Auto Confirm User**.
5. **SQL Editor**, with your email in lowercase:
   ```sql
   insert into public.dashboard_admins (email) values ('you@gmail.com') on conflict do nothing;
   ```
6. **Project Settings → API Keys**: copy the **Project URL** and the **publishable** key (`sb_publishable_…`)
   into `shared/config.js`. Never put the secret / service_role key in any file.

## 2. Vercel

The repo deploys as a static site: Framework preset **Other**, no build command, root directory empty.
Every push to `master` redeploys. The old `SUPABASE_URL` / `SUPABASE_SERVICE_ROLE_KEY` variables are no longer used.

- Exam: `https://<your-site>/` (it redirects to `/module-quizzes/langgraph-league/`)
- Dashboard: `https://<your-site>/dashboard/`

## 3. Check it

- Take the exam with a test ID (`TEST-01`): it works but saves nothing (fine for trying it out).
- Take it with a real NIAT ID: the dashboard shows the attempt within 30 seconds.
- "Let retake" on the dashboard deletes that attempt so the student can start again.
- One attempt per student. To allow more: `update exam_settings set max_attempts = 2;`

## Pass mark and leagues

80% of 500 points (400) passes. Leagues: Silver 80–84%, Gold 85–90%, Platinum 91–100%; under 80% is "No league".
The database works out the percent, pass/fail and league from the saved score.
