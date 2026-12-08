/* Your Supabase project (used by the exam and the dashboard).
   Supabase → Project Settings → API Keys: copy the Project URL and the publishable key ("sb_publishable_…", or the legacy "anon public" key).
   The publishable key is safe in the page: students can only call the four exam functions in database/setup.sql.
   NEVER put the secret / service_role key here. Until these are filled in, the exam runs but saves nothing. */
window.ESCAPE_DB = window.ESCAPE_DB || {
  url: 'https://YOUR-PROJECT-ID.supabase.co',
  anonKey: 'YOUR-PUBLISHABLE-KEY'
};
