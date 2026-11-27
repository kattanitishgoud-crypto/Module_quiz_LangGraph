// GET /api/check?uid=...&roll=...  →  { ok: true, taken: false } or { ok: true, taken: true, by: 'uid' | 'roll' }
// The start screen calls this, so a student who already took the exam is stopped before starting.
const { normUid, normRoll, UID_OK, ROLL_OK, supabase, alreadyTaken } = require('./_shared');

module.exports = async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  if (req.method !== 'GET') return res.status(405).json({ ok: false, error: 'Use GET' });
  const uid = normUid(req.query.uid), roll = normRoll(req.query.roll);
  if (!UID_OK.test(uid)) return res.status(400).json({ ok: false, error: 'bad_uid' });
  if (!ROLL_OK.test(roll)) return res.status(400).json({ ok: false, error: 'bad_roll' });
  const db = supabase();
  if (!db) return res.status(500).json({ ok: false, error: 'The server is missing its Supabase settings' });
  try {
    const by = await alreadyTaken(db, uid, roll);
    return res.status(200).json({ ok: true, taken: !!by, by });
  } catch (e) {
    console.error(e);
    return res.status(502).json({ ok: false, error: e.message || 'Could not reach the database' });
  }
};
