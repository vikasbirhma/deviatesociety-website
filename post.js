// Posting a thought: the box at the top of the list, the pop-up on a single thought, and the one that tells visitors it is for patrons
import { sb, el, problem, loginLink } from './thinking.js';

const ASK = ['What would you ask the artists?', 'What made you say yes to a piece you had not seen?', 'What should Deviate Society do next?', 'What does being a patron mean to you?', 'What would you do differently if you were Simeen?'];

function shutButton(run) {
  const shut = el('button', { type: 'button', className: 'shut', ariaLabel: 'Close', onclick: run });
  shut.innerHTML = '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M4 4l12 12M16 4L4 16"/></svg>';
  return shut;
}
function popUp(content, heading) {
  const box = el('dialog', { className: 'post' }, content); box.setAttribute('aria-labelledby', heading);
  document.body.append(box);
  // A press that starts and ends outside the pop-up closes it. Selecting text and letting go outside does not.
  let outside = false;
  box.addEventListener('pointerdown', e => { outside = e.target === box; });
  box.addEventListener('click', e => { if (outside && e.target === box) box.close(); });
  return box;
}

// For visitors: explains that only patrons can post or comment, with a way to log in. Returns the function that opens it.
export function patronsOnly(toComment = false) {
  const box = popUp(el('div', { className: 'in' },
    el('div', { className: 'hd' }, el('h2', { id: 'onlyH', tabIndex: -1, autofocus: true }, `Only patrons can ${toComment ? 'comment' : 'post'}`), shutButton(() => box.close())),
    el('p', {}, `Log in with the email you used to pay, and you can ${toComment ? 'add your comment' : 'post your thought'}. Everyone else is welcome to read.`),
    el('div', { className: 'acts' }, el('a', { className: 'btn', href: loginLink(toComment ? '#comment' : '') }, 'Patron login'), el('button', { type: 'button', className: 'btn line', onclick: () => box.close() }, 'Go back')),
    el('p', { className: 'meta' }, 'Not a patron yet? ', el('a', { href: './waitlist.html' }, 'Join the waitlist'))), 'onlyH');
  return () => box.showModal();
}

// The box at the top of the list. Patrons write straight in it. Visitors see the same box, and a press tells them how to become able to.
// For patrons, call it with their name to show it, and again with { role, name } once the server has confirmed who they are.
export function askBox(me) {
  const ask = document.getElementById('ask'), field = ask.querySelector('.field'), send = ask.querySelector('.btn'), note = ask.querySelector('.meta');
  ask.classList.toggle('shut-out', !me);
  if (!me) {
    note.hidden = true; send.disabled = false; ask.onclick = patronsOnly();
    // Someone whose login has run out may have started writing: keep it for when they are back.
    if (field.value) try { localStorage['ds-writing-patron-new'] ||= JSON.stringify({ body: field.value }); } catch {}
    if (field.localName === 'textarea') field.replaceWith(el('button', { type: 'button', className: 'field' }, field.placeholder));
    return;
  }
  const name = me.name || me;
  note.textContent = `Anyone on the internet can read this. It will show your first name, ${name}.`; note.hidden = false;
  let body = field;
  if (field.localName !== 'textarea') {
    body = el('textarea', { className: 'field', maxLength: 100000, placeholder: field.textContent });
    body.setAttribute('aria-labelledby', 'askH'); field.replaceWith(body);
  }
  if (!me.role) return; // they can start writing while the login is being checked
  if (me.role === 'admin') send.before(el('a', { className: 'lk q', href: './write.html' }, 'Write a draft instead'));
  const msg = ask.querySelector('.msg');
  send.onclick = postBox(me, { body, msg, send }); send.disabled = false;
}

// Builds the pop-up for a signed-in patron and returns the function that opens it.
// With inline (the box at the top of the list), the words are written on the page, and the pop-up only asks for a title.
export function postBox(me, inline) {
  const admin = me.role === 'admin', key = `ds-writing-${me.role}-new`; // the same copy on this device as write.html
  const body = inline?.body || el('textarea', { maxLength: 100000, autofocus: true, placeholder: admin ? 'What are you thinking about?' : ASK[Math.floor(Math.random() * ASK.length)] });
  const title = el('input', { type: 'text', maxLength: 200 });
  const msg = inline?.msg || el('p', { className: 'msg' }), send = inline?.send || el('button', { className: 'btn' }, 'Post'); msg.setAttribute('role', 'alert');
  const form = !inline && el('form', { noValidate: true },
    el('div', { className: 'hd' }, el('h2', { id: 'postH' }, 'Post your thought'), shutButton(() => box.close())),
    el('label', {}, 'Ask, suggest, share an insight or tell a story', body, el('small', {}, 'Paste a link and it will be clickable.')),
    el('label', {}, el('span', {}, 'Title ', el('small', {}, '(optional)')), title, el('small', {}, 'A few words that say what it is about.')),
    el('p', { className: 'meta' }, `Anyone on the internet can read this. It will show your first name, ${me.name}.`), msg,
    el('div', { className: 'acts' }, send, el('button', { type: 'button', className: 'lk q', onclick: () => box.close() }, 'Cancel'),
      admin && el('a', { className: 'lk q', href: './write.html' }, 'Write a draft instead')));
  // Asked once, when someone presses Post without a title.
  const title2 = el('input', { type: 'text', maxLength: 200 }), said = el('p'), msg2 = el('p', { className: 'msg' }); msg2.setAttribute('role', 'alert');
  const withTitle = el('button', { className: 'btn' }, 'Post with title'), without = el('button', { type: 'button', className: 'btn line' }, 'Post without a title');
  const nudge = el('form', { noValidate: true, hidden: true },
    el('div', { className: 'hd' }, el('h2', { id: 'nudgeH' }, 'Add a short title?'), shutButton(() => box.close())),
    el('p', { className: 'meta' }, 'It tells people what your thought is about before they open it.'),
    el('div', { className: 'quote' }, said), el('label', {}, 'Title', title2), msg2,
    el('div', { className: 'acts' }, withTitle, without),
    el('div', { className: 'acts' }, el('button', { type: 'button', className: 'lk q', onclick: () => { if (inline) box.close(); else ask(false); body.focus(); } }, 'Back to writing')));
  const box = popUp(form || nudge, 'postH'); box.append(nudge);
  const ask = yes => { if (form) form.hidden = yes; nudge.hidden = !yes; msg.textContent = msg2.textContent = ''; box.setAttribute('aria-labelledby', yes ? 'nudgeH' : 'postH'); };
  const keep = () => { try { localStorage.setItem(key, JSON.stringify({ title: title.value, body: body.value })); } catch {} };
  async function post(note) {
    const buttons = [send, withTitle, without];
    note.textContent = ''; for (const b of buttons) b.disabled = true;
    try {
      const { data, error } = await sb.rpc('save_thought', { p_id: null, p_title: title.value, p_body: body.value, p_publish: true });
      if (error) throw error;
      try { localStorage.removeItem(key); } catch {}
      body.value = title.value = ''; // so that the Back button doesn't bring the same words to post again
      if (inline) { box.close(); send.disabled = withTitle.disabled = without.disabled = false; }
      location.href = `./thought.html?id=${data}`;
    } catch (err) { note.textContent = problem(err); for (const b of buttons) b.disabled = false; }
  }
  body.addEventListener('input', () => { msg.textContent = ''; keep(); }); title.addEventListener('input', keep);
  nudge.addEventListener('input', () => { msg2.textContent = ''; title.value = title2.value; keep(); });
  function check() {
    msg.textContent = '';
    if (!body.value.trim()) { msg.textContent = 'Please write something first.'; return body.focus(); }
    if (!inline && title.value.trim()) return post(msg);
    said.textContent = body.value.trim(); title2.value = title.value; ask(true); if (inline) box.showModal(); title2.focus();
  }
  if (form) form.addEventListener('submit', e => { e.preventDefault(); check(); });
  nudge.addEventListener('submit', e => {
    e.preventDefault();
    if (!title2.value.trim()) { msg2.textContent = 'Please write a title, or post without one.'; return title2.focus(); }
    post(msg2);
  });
  without.onclick = () => { title.value = ''; post(msg2); };
  const restore = () => { try { const k = JSON.parse(localStorage.getItem(key)); if (k) { title.value = k.title || ''; body.value = k.body || ''; } } catch {} };
  if (inline) {
    const early = body.value; restore(); // written while the login was being checked: goes after the saved copy
    if (early) { body.value = [body.value, early].filter(Boolean).join('\n\n'); keep(); }
    return check;
  }
  return () => { restore(); ask(false); box.showModal(); };
}
