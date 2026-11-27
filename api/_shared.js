// Shared by the API functions. Files starting with _ are not turned into endpoints by Vercel.

// The same student must always map to the same key, so we tidy what they typed:
// user IDs are lowercase, roll numbers uppercase, no spaces around them.
const normUid = (v) => (typeof v === 'string' ? v.trim().toLowerCase() : '');
const normRoll = (v) => (typeof v === 'string' ? v.trim().toUpperCase() : '');
// Only plain characters, so these can be used safely in database filters.
const UID_OK = /^[a-z0-9._@-]{1,64}$/;
const ROLL_OK = /^[A-Z0-9._\/-]{1,40}$/;

function supabase() {
  const url = process.env.SUPABASE_URL, key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) return null;
  // accept the Project URL with or without a trailing /rest/v1/
  const base = `${url.trim().replace(/\/+$/, '').replace(/\/rest\/v1$/, '')}/rest/v1`;
  const k = key.trim();
  // New Supabase keys (sb_secret_...) go only in the apikey header; old JWT keys (eyJ...) go in both.
  const headers = k.startsWith('sb_')
    ? { apikey: k, 'Content-Type': 'application/json' }
    : { apikey: k, Authorization: `Bearer ${k}`, 'Content-Type': 'application/json' };
  return { base, headers };
}

// has this user ID or roll number already submitted? returns 'uid', 'roll' or null
async function alreadyTaken(db, uid, roll) {
  const q = `${db.base}/exam_results?select=uid,roll_no&exam=eq.langgraph_league&or=(uid.eq.${encodeURIComponent(uid)},roll_no.eq.${encodeURIComponent(roll)})&limit=1`;
  const r = await fetch(q, { headers: db.headers });
  if (!r.ok) throw new Error(whyNot(r.status, await r.text()));
  const rows = await r.json();
  if (!rows.length) return null;
  return rows[0].uid === uid ? 'uid' : 'roll';
}

// a short, plain reason when Supabase refuses, so the problem shows on screen (never includes the key)
function whyNot(status, text) {
  // Supabase's own short message (no secrets in it), so the real cause is visible
  let detail = '';
  try { const j = JSON.parse(text); detail = ` [${j.code || status}: ${String(j.message || '').slice(0, 140)}]`; } catch { detail = ` [${status}]`; }
  return plainWhy(status, text) + detail;
}
function plainWhy(status, text) {
  if (/permission denied for (table|sequence|schema)/i.test(text)) return 'The table exists but the server role has no permission on it: run the GRANT lines from supabase/schema.sql';
  if (/row-level security/i.test(text)) return 'That key can\'t write: use the secret (service_role) key, not the anon/publishable one';
  if (status === 401 || status === 403 || /JWT|apikey|Invalid API key/i.test(text)) return 'Supabase rejected the key: check SUPABASE_SERVICE_ROLE_KEY in Vercel';
  if (/PGRST205|42P01|does not exist|Could not find the table/i.test(text)) return 'Table exam_results not found: run supabase/schema.sql';
  if (/PGRST204|column/i.test(text)) return 'The table is out of date: run supabase/schema.sql again';
  return 'Database error ' + status;
}

module.exports = { normUid, normRoll, UID_OK, ROLL_OK, supabase, alreadyTaken, whyNot };
