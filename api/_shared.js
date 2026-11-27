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
  const headers = { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' };
  return { base, headers };
}

// has this user ID or roll number already submitted? returns 'uid', 'roll' or null
async function alreadyTaken(db, uid, roll) {
  const q = `${db.base}/exam_results?select=uid,roll_no&exam=eq.langgraph_league&or=(uid.eq.${encodeURIComponent(uid)},roll_no.eq.${encodeURIComponent(roll)})&limit=1`;
  const r = await fetch(q, { headers: db.headers });
  if (!r.ok) throw new Error('lookup failed ' + r.status);
  const rows = await r.json();
  if (!rows.length) return null;
  return rows[0].uid === uid ? 'uid' : 'roll';
}

module.exports = { normUid, normRoll, UID_OK, ROLL_OK, supabase, alreadyTaken };
