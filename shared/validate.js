/* Sign-in checks shared by every page (escape rooms, classroom quizzes, coding practice, module quizzes).
   The database runs the same checks (database/add-validation.sql), so a page can't skip them.
   CHECK.wire(form, {field: kind}) shows a message under each field while the student types,
   and returns an async validate() for the submit button. Kinds: niat, name, email, university, section, newpw, pw, confirm. */
window.CHECK = (() => {
  const NIAT = /^NIAT\d{2}[A-Z0-9]{3,8}$/;            // NIAT + 2-digit year + 3–8 letters/digits, e.g. NIAT24A1234
  const TEST = /^TEST-\d{1,3}$/;                       // instructor test IDs (TEST-01)
  const STAFF = /^NW\d{7}$/;                           // instructor employee IDs (NW + 7 digits, e.g. NW0008628); accepted, never shown on the page
  const SEQ = '0123456789 ABCDEFGHIJKLMNOPQRSTUVWXYZ 9876543210 ZYXWVUTSRQPONMLKJIHGFEDCBA';
  const DUMMY = ['example', 'test', 'testing', 'tester', 'sample', 'demo', 'dummy', 'fake', 'abc', 'abcd', 'abcde', 'abcdef', 'xyz',
    'asdf', 'asdfg', 'asdfgh', 'qwerty', 'qwertyuiop', 'zxcv', 'zxcvbn', 'user', 'username', 'name', 'yourname', 'myname', 'firstname',
    'lastname', 'fullname', 'email', 'mail', 'youremail', 'myemail', 'student', 'admin', 'info', 'none', 'null', 'noreply', 'nil',
    'johndoe', 'janedoe', 'foo', 'bar', 'foobar', 'niat'];
  const NAME = /^[A-Za-z][A-Za-z .'-]*[A-Za-z.]$/;
  const MAIL = /^[a-z0-9_%+-]+(\.[a-z0-9_%+-]+)*@[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,24}$/;
  const POPULAR = ['gmail.com', 'yahoo.com', 'yahoo.co.in', 'yahoo.in', 'outlook.com', 'hotmail.com', 'live.com', 'icloud.com',
    'rediffmail.com', 'protonmail.com', 'proton.me', 'zoho.com', 'aol.com', 'msn.com', 'ymail.com', 'outlook.in'];
  const FAKE = ['example.com', 'example.org', 'example.net', 'example.in', 'test.com', 'test.in', 'test.org', 'abc.com', 'xyz.com',
    'email.com', 'mail.com', 'domain.com', 'sample.com', 'demo.com', 'none.com', 'noemail.com', 'mailinator.com', 'yopmail.com',
    'guerrillamail.com', 'sharklasers.com', 'tempmail.com', 'temp-mail.org', '10minutemail.com', 'throwawaymail.com',
    'trashmail.com', 'getnada.com', 'dispostable.com', 'maildrop.cc', 'fakeinbox.com', 'mintemail.com'];
  const BAD_TLD = ['con', 'cmo', 'comm', 'coom', 'vom', 'xom', 'ocm', 'cpm'];

  const dist = (a, b) => {            // edit distance, for "did you mean gmail.com?"
    const d = Array.from({ length: a.length + 1 }, (_, i) => [i]);
    for (let j = 1; j <= b.length; j++) d[0][j] = j;
    for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++)
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1),
        i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1] ? d[i - 2][j - 2] + 1 : 99);
    return d[a.length][b.length];
  };
  const suggest = dom => {
    if (POPULAR.includes(dom)) return '';
    let best = '', bd = 3;
    for (const p of POPULAR) { const x = dist(dom, p); if (x < bd) { bd = x; best = p; } }
    return bd <= 2 ? best : '';
  };

  const niat = v => {
    v = String(v || '').trim().toUpperCase();
    if (!v) return 'Enter your NIAT ID.';
    if (TEST.test(v) || STAFF.test(v)) return '';
    if (/\s/.test(v)) return 'No spaces in the NIAT ID.';
    if (!v.startsWith('NIAT')) return 'Your NIAT ID starts with NIAT, like NIAT24A1234.';
    if (!/^NIAT\d{2}/.test(v)) return 'After NIAT comes your 2-digit year, like NIAT24A1234.';
    if (/[^A-Z0-9]/.test(v)) return 'Use only letters and digits, like NIAT24A1234.';
    if (!NIAT.test(v)) return 'Check your NIAT ID: NIAT, the 2-digit year, then 3 to 8 letters or digits (NIAT24A1234).';
    const yy = +v.slice(4, 6), now = new Date().getFullYear() % 100, rest = v.slice(6);
    if (yy < 18 || yy > now + 1) return `Check the year in your NIAT ID: ${v.slice(4, 6)} is not a joining year.`;
    if (v === 'NIAT24A1234' || /^(.)\1+$/.test(rest) || SEQ.includes(rest) || /TEST|DUMMY|FAKE|SAMPLE|XXX/.test(rest))
      return 'This looks like a sample NIAT ID. Enter your own NIAT ID.';
    return '';
  };
  const name = v => {
    v = String(v || '').trim().replace(/\s+/g, ' ');
    if (!v) return 'Enter your full name.';
    if (/\d/.test(v)) return 'A name has no digits.';
    if (v.length < 3 || v.replace(/[^A-Za-z]/g, '').length < 3) return 'Enter your full name, as on your NIAT ID.';
    if (v.length > 60) return 'Keep the name under 60 characters.';
    if (!NAME.test(v) || /[.'-]{2}/.test(v)) return 'Use letters and spaces only (. \' - are allowed).';
    return '';
  };
  const email = v => {
    v = String(v || '').trim().toLowerCase();
    if (!v) return 'Enter your email.';
    if (/\s/.test(v)) return 'No spaces in the email.';
    if ((v.match(/@/g) || []).length !== 1) return 'An email has exactly one @, like name@gmail.com.';
    const [user, dom] = v.split('@');
    if (!user) return 'Add your name before the @.';
    if (!dom || !dom.includes('.')) return 'Add the domain after the @, like gmail.com.';
    if (v.length > 120 || user.length > 64) return 'This email is too long.';
    if (!MAIL.test(v)) return 'Check the email: letters, digits and . _ + - only, like name@gmail.com.';
    if (BAD_TLD.includes(dom.split('.').pop())) return `Check the end of the email: did you mean ${user}@${dom.replace(/\.[a-z]+$/, '.com')}?`;
    if (FAKE.includes(dom)) return 'Use your own email, not a sample or throwaway address.';
    const base = user.split('+')[0].replace(/\./g, '').replace(/[\d_-]+$/, '');
    if (!/[a-z]/.test(user) || DUMMY.includes(base) || (base.length >= 3 && (/^(.)\1+$/.test(base) || SEQ.includes(base.toUpperCase()))))
      return 'Use your own email, not a sample address like example@gmail.com.';
    if (dom === 'gmail.com') {
      const g = user.split('+')[0].replace(/\./g, '');
      if (g.length < 6 || g.length > 30 || /[^a-z0-9]/.test(g)) return 'A Gmail address has 6 to 30 letters or digits before the @. Check your email.';
    }
    const s = suggest(dom);
    if (s) return `Did you mean ${user}@${s}?`;
    return '';
  };
  const university = v => {
    v = String(v || '').trim().replace(/\s+/g, ' ');
    if (!v) return 'Enter your university.';
    if (v.replace(/[^A-Za-z]/g, '').length < 3) return 'Enter your university’s name.';
    if (v.length > 100) return 'Keep the university name under 100 characters.';
    if (!/^[A-Za-z][A-Za-z0-9 .,&'()-]*[A-Za-z0-9.)]$/.test(v)) return 'Use letters, digits, spaces and . , & ( ) - for the university.';
    return '';
  };
  const section = v => {
    v = String(v || '').trim();
    if (!v) return 'Enter your section.';
    if (!/^[A-Za-z0-9]{1,3}$/.test(v)) return 'A section is 1 to 3 letters or digits, like B.';
    return '';
  };
  /* new passwords: at least 8 characters with A-Z, a-z, 0-9 and a symbol, no spaces, not the NIAT ID */
  const rules = (pw, id) => {
    pw = String(pw || ''); id = String(id || '').trim().toLowerCase();
    return [
      ['len', 'At least 8 characters', pw.length >= 8 && pw.length <= 72],
      ['up', 'An uppercase letter (A-Z)', /[A-Z]/.test(pw)],
      ['low', 'A lowercase letter (a-z)', /[a-z]/.test(pw)],
      ['dig', 'A digit (0-9)', /\d/.test(pw)],
      ['sym', 'A symbol, like ! @ # $', /[^A-Za-z0-9\s]/.test(pw)],
      ['own', 'No spaces, and not your NIAT ID', !!pw && !/\s/.test(pw) && !(id.length >= 3 && pw.toLowerCase().includes(id))]
    ];
  };
  const newpw = (pw, id) => {
    if (!pw) return 'Create a password.';
    const miss = rules(pw, id).find(r => !r[2]);
    return miss ? 'Password needs: ' + miss[1].charAt(0).toLowerCase() + miss[1].slice(1) + '.' : '';
  };

  /* the email's domain must exist (asks a public DNS service; if it can't be reached, the email is allowed) */
  const seen = {};
  const domainLive = async v => {
    const dom = String(v || '').trim().toLowerCase().split('@')[1];
    if (!dom || POPULAR.includes(dom)) return true;
    if (dom in seen) return seen[dom];
    try {
      const ask = t => fetch(`https://cloudflare-dns.com/dns-query?name=${encodeURIComponent(dom)}&type=${t}`,
        { headers: { accept: 'application/dns-json' }, signal: AbortSignal.timeout ? AbortSignal.timeout(3000) : undefined }).then(r => r.json());
      const mx = await ask('MX');
      if (mx.Status === 3) return (seen[dom] = false);                        // the domain doesn't exist
      if ((mx.Answer || []).some(a => a.type === 15)) return (seen[dom] = true);
      const a = await ask('A');
      return (seen[dom] = (a.Answer || []).length > 0);
    } catch (e) { return true; }
  };

  /* all five details at once (for remembered details): '' or the first problem */
  const details = d => niat(d.niat) || name(d.name) || email(d.email) || university(d.university) || section(d.section);

  if (!document.getElementById('check-css')) {
    const st = document.createElement('style'); st.id = 'check-css';
    st.textContent = `.ferr{display:block;color:#d93636;font-size:12px;font-weight:600;line-height:1.35;margin:4px 0 0;text-align:left;letter-spacing:0;text-transform:none}
.ferr:empty{display:none}.ferr .fix{all:unset;cursor:pointer;text-decoration:underline;color:inherit}
input[aria-invalid="true"]{border-color:#d93636!important;box-shadow:0 0 0 3px rgba(217,54,54,.14)!important}
input.vok{border-color:#1e9b6a!important}
.pwrules{list-style:none;margin:6px 0 0;padding:0;display:grid;grid-template-columns:1fr 1fr;gap:2px 10px;font-size:11.5px;line-height:1.35;text-align:left;text-transform:none;letter-spacing:0;font-weight:500}
.pwrules li{opacity:.75}.pwrules li::before{content:'○ ';}.pwrules li.ok{color:#1e9b6a;opacity:1}.pwrules li.ok::before{content:'✓ ';}`;
    document.head.appendChild(st);
  }

  const FN = { niat, name, email, university, section };
  const DOMAIN_MSG = 'This email domain doesn’t exist. Check the spelling after the @.';
  /* map = {field: kind}, or a function that returns it (forms with Create account / Log in tabs) */
  function wire(form, map, opt = {}) {
    const cur = () => (typeof map === 'function' ? map() : map) || {};
    const el = n => form.elements[n] || form.querySelector(`[name="${n}"]`);
    const idOf = () => (opt.niat ? opt.niat() : (el('niat') ? el('niat').value : ''));
    const slots = {}, touched = {};
    let list = null;
    const slot = n => {
      if (slots[n]) return slots[n];
      const i = el(n), host = i.closest('.pw') || i, s = document.createElement('span');
      s.className = 'ferr'; s.id = 'ferr-' + n; s.setAttribute('aria-live', 'polite');
      host.insertAdjacentElement('afterend', s); i.setAttribute('aria-describedby', s.id);
      return (slots[n] = s);
    };
    const check = n => {
      const k = cur()[n], v = el(n).value;
      if (k === 'newpw') return newpw(v, idOf());
      if (k === 'pw') return v ? '' : 'Enter your password.';
      if (k === 'confirm') return !v ? 'Type the password again.' : v !== el(opt.confirmOf || 'pw').value ? 'The two passwords don’t match.' : '';
      return FN[k] ? FN[k](v) : '';
    };
    const show = (n, m) => {
      const i = el(n), s = slot(n);
      s.textContent = m || '';
      const sug = m && m.match(/did you mean (\S+@\S+)\?$/i);
      if (sug) {
        s.textContent = m.slice(0, m.length - sug[1].length - 1);
        const b = document.createElement('button'); b.type = 'button'; b.className = 'fix'; b.textContent = sug[1];
        b.onclick = () => { i.value = sug[1]; show(n, ''); i.classList.add('vok'); };
        s.append(b, '?');
      }
      i.setAttribute('aria-invalid', m ? 'true' : 'false');
      i.classList.toggle('vok', !m && !!i.value && cur()[n] !== 'pw' && cur()[n] !== 'confirm');
    };
    const drawRules = () => {
      const n = Object.keys(cur()).find(k => cur()[k] === 'newpw');
      if (!n) { if (list) list.hidden = true; return; }
      if (!list) { list = document.createElement('ul'); list.className = 'pwrules'; slot(n).insertAdjacentElement('afterend', list); }
      list.hidden = false;
      list.innerHTML = rules(el(n).value, idOf()).map(r => `<li class="${r[2] ? 'ok' : ''}">${r[1]}</li>`).join('');
    };
    const fixCase = (i, k) => {
      if (k === 'niat') { const p = i.selectionStart; i.value = i.value.toUpperCase().replace(/\s/g, ''); try { i.setSelectionRange(p, p); } catch (e) { } }
      if (k === 'section') i.value = i.value.toUpperCase();
    };
    const names = opt.fields || Object.keys(cur());
    names.forEach(n => {
      const i = el(n); if (!i) return;
      i.addEventListener('input', () => {
        const k = cur()[n]; if (!k) return;
        fixCase(i, k);
        if (k === 'newpw' || k === 'niat') drawRules();
        if (touched[n]) show(n, check(n));
        const c = Object.keys(cur()).find(x => cur()[x] === 'confirm');
        if (c && k === 'newpw' && touched[c]) show(c, check(c));
      });
      i.addEventListener('blur', async () => {
        const k = cur()[n]; if (!k || !i.value) return;          // don't nag on an empty field the student just tabbed past
        touched[n] = true; let m = check(n);
        if (!m && k === 'email' && !(await domainLive(i.value))) m = DOMAIN_MSG;
        if (cur()[n]) show(n, m);
      });
    });
    drawRules();
    /* on submit: check every field, focus the first wrong one */
    async function validate() {
      let first = null;
      for (const n of Object.keys(cur())) {
        if (!el(n)) continue;
        touched[n] = true; let m = check(n);
        if (!m && cur()[n] === 'email' && !(await domainLive(el(n).value))) m = DOMAIN_MSG;
        show(n, m); if (m && !first) first = n;
      }
      if (first) { el(first).focus(); return false; }
      return true;
    }
    /* tab changed: clear the messages and redraw the password checklist */
    validate.reset = () => {
      Object.keys(slots).forEach(n => { slots[n].textContent = ''; el(n).removeAttribute('aria-invalid'); el(n).classList.remove('vok'); delete touched[n]; });
      drawRules();
    };
    return validate;
  }

  return { niat, name, email, university, section, newpw, rules, details, domainLive, wire };
})();
