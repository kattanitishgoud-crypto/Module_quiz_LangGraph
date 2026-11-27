// POST /api/submit: saves one exam result in Supabase.
// The Supabase URL and secret key come from Vercel's environment variables, so they never reach the browser.
//   SUPABASE_URL               e.g. https://abcd1234.supabase.co
//   SUPABASE_SERVICE_ROLE_KEY  Project Settings > API > service_role (secret)

const { normUid, normRoll, UID_OK, ROLL_OK, supabase, whyNot } = require('./_shared');

const MODULES = ['intro', 'cc1', 'cc2', 'cc3', 'voice', 'coding'];

const str = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const int = (v, lo, hi) => (Number.isInteger(v) && v >= lo && v <= hi ? v : null);
const iso = (v) => (typeof v === 'string' && !Number.isNaN(Date.parse(v)) ? new Date(v).toISOString() : null);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// checks the shape of what the page sent, and keeps only the fields we store
function clean(b) {
  const errors = [];
  const need = (ok, what) => { if (!ok) errors.push(what); };
  const row = {
    attempt_id: str(b.attempt_id, 36),
    uid: normUid(b.uid),
    name: str(b.name, 80),
    roll_no: normRoll(b.roll_no),
    score: int(b.score, 0, 500),
    max_score: int(b.max_score, 1, 500),
    league: str(b.league, 20),
    correct: int(b.correct, 0, 100),
    total_questions: int(b.total_questions, 1, 100),
    coding_points: int(b.coding_points, 0, 500),
    coding_max: int(b.coding_max, 0, 500),
    warnings: int(b.warnings, 0, 50),
    terminated: b.terminated === true,
    best_streak: int(b.best_streak, 0, 100),
    duration_min: int(b.duration_min, 0, 100000),
    started_at: iso(b.started_at),
    ended_at: iso(b.ended_at),
  };
  need(UUID.test(row.attempt_id), 'attempt_id');
  need(UID_OK.test(row.uid), 'uid');
  need(row.name, 'name');
  need(ROLL_OK.test(row.roll_no), 'roll_no');
  for (const k of ['score', 'max_score', 'correct', 'total_questions', 'coding_points', 'coding_max', 'warnings']) need(row[k] !== null, k);
  need(row.score === null || row.max_score === null || row.score <= row.max_score, 'score is more than max_score');

  // the breakdown by module: { intro: {module, correct, total, points, max_points}, ... }
  const bm = b.by_module && typeof b.by_module === 'object' ? b.by_module : null;
  need(bm, 'by_module');
  if (bm) {
    row.by_module = {};
    for (const k of MODULES) {
      const m = bm[k] || {};
      row.by_module[k] = {
        module: str(m.module, 80),
        correct: int(m.correct, 0, 100) ?? 0,
        total: int(m.total, 0, 100) ?? 0,
        points: int(m.points, 0, 500) ?? 0,
        max_points: int(m.max_points, 0, 500) ?? 0,
      };
    }
  }
  const list = (v, max) => (Array.isArray(v) ? v.slice(0, max) : []);
  row.coding_steps = list(b.coding_steps, 20).map((s) => ({
    step: str(s && s.step, 80), points: int(s && s.points, 0, 100) ?? 0, max: int(s && s.max, 0, 100) ?? 0,
    hints: int(s && s.hints, 0, 10) ?? 0, done: !!(s && s.done),
  }));
  row.answers = list(b.answers, 100).map((a) => ({
    n: int(a && a.n, 1, 100), module: str(a && a.module, 20), type: str(a && a.type, 20),
    question: str(a && a.question, 400), correct: !!(a && a.correct), points: int(a && a.points, 0, 100) ?? 0,
    response: a && a.response != null ? str(String(a.response), 400) : null,
  }));
  row.exits = list(b.exits, 50).map((e) => ({ at: iso(e && e.at), why: str(e && e.why, 120) }));
  return { row, errors };
}

module.exports = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Use POST' });

  const db = supabase();
  if (!db) return res.status(500).json({ ok: false, error: 'The server is missing its Supabase settings' });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch { body = null; } }
  if (!body || typeof body !== 'object') return res.status(400).json({ ok: false, error: 'Send the result as JSON' });
  if (JSON.stringify(body).length > 200000) return res.status(413).json({ ok: false, error: 'Result is too large' });

  const { row, errors } = clean(body);
  if (errors.length) return res.status(400).json({ ok: false, error: 'Missing or invalid: ' + errors.join(', ') });
  row.user_agent = str(req.headers['user-agent'] || '', 300);

  // one row per attempt: if the page retries, the same row is updated, not duplicated
  try {
    const r = await fetch(`${db.base}/exam_results?on_conflict=attempt_id`, {
      method: 'POST',
      headers: { ...db.headers, Prefer: 'resolution=merge-duplicates,return=representation' },
      body: JSON.stringify(row),
    });
    const text = await r.text();
    // one attempt per user: the table refuses a second row with the same user ID or roll number
    if (r.status === 409 && /23505/.test(text)) {
      return res.status(409).json({ ok: false, error: 'already_submitted', by: /roll/.test(text) ? 'roll' : 'uid' });
    }
    if (!r.ok) {
      console.error('Supabase error', r.status, text.slice(0, 500));
      return res.status(502).json({ ok: false, error: whyNot(r.status, text) });
    }
    const saved = JSON.parse(text)[0] || {};
    return res.status(200).json({ ok: true, id: saved.id });
  } catch (e) {
    console.error('Supabase request failed', e);
    return res.status(502).json({ ok: false, error: 'Could not reach the database' });
  }
};
module.exports.clean = clean;
