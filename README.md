# LangGraph League: module exam

The exam page (`index.html`) runs in the browser. When a student finishes, or is stopped after
too many full-screen exits, the page sends the result to `/api/submit`, a small Vercel function
that saves it in Supabase. The Supabase secret key is kept in Vercel's settings, never in the page.

```
index.html            the exam
api/submit.js         saves a result in Supabase
api/check.js          tells the start screen if a student already took the exam
api/_shared.js        helpers used by both
supabase/schema.sql   the results table (run once)
```

## 1. Supabase (once)

1. Create a project at supabase.com.
2. **SQL Editor → New query**: paste all of `supabase/schema.sql` and press **Run**.
3. **Project Settings → API**: you'll need two values for Vercel:
   - **Project URL** (looks like `https://abcd1234.supabase.co`)
   - the **service_role** key (secret: paste it only into Vercel, never into code or chat)

## 2. Vercel (once)

1. **Add New → Project** and import this GitHub repo. Framework preset: **Other**. No build command.
2. **Settings → Environment Variables**, for Production (and Preview if you like):
   - `SUPABASE_URL` = the Project URL
   - `SUPABASE_SERVICE_ROLE_KEY` = the service_role key
3. **Deploy** (or redeploy after adding the variables).

## 3. Check it

Open the site, take the exam with a test name, and finish it. On the results screen you should
see **"Saved to your records"**. In Supabase, **Table Editor → exam_results** has the new row.

## What is saved

One row per attempt in `exam_results`:

| Column | What it holds |
|---|---|
| `uid`, `name`, `roll_no` | typed in on the start screen (the user ID will come from the portal later) |
| `score` / `max_score`, `league` | e.g. 385 / 500, Platinum |
| `correct` / `total_questions` | questions right, out of 30 |
| `coding_points` / `coding_max` | coding missions, out of 200 |
| `warnings`, `terminated` | full-screen exits, and whether the exam was ended by them |
| `by_module` | per module: correct, total, points (intro, cc1, cc2, cc3, voice, coding) |
| `coding_steps` | each coding step: points, hints used |
| `answers` | every question: module, type, right or wrong, the student's answer |
| `exits` | when and why the student left full screen |
| `started_at`, `ended_at`, `duration_min`, `submitted_at` | times |

For a spreadsheet, open the view **`exam_results_summary`** (one column per module) and export CSV.

## Good to know

- The score is worked out in the student's browser. The server checks that every value is in range,
  but a determined student could still send a made-up result. Signing in through the portal later
  makes sure the user ID is real; the score check would need the answer key on the server.
- **One attempt per student.** The start screen checks first, and the table itself refuses a second
  result with the same user ID or roll number (user IDs are stored lowercase, roll numbers uppercase).
  To let a student retake, delete their row in Supabase.
- If saving fails (no internet), the page retries every 10 seconds and shows a **Try now** button.
  Each attempt has its own id, so retries never create duplicates.
- Opening `index.html` straight from your computer works for testing, but nothing is saved.
