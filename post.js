// The "Post your thought" pop-up, and the one that tells visitors it is for patrons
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

// The box at the top of the list. Patrons write in the pop-up; visitors are told how to become able to.
// Call it with a name to show it, and again with what opens on a press once that is known.
export function askBox(name, open) {
  const ask = document.getElementById('ask');
  ask.querySelector('h2').textContent = name ? `What's on your mind, ${name}?` : "What's on your mind?";
  ask.querySelector('button').disabled = !open;
  ask.onclick = open || null; // anywhere on the box, not only the button
}

// Builds the pop-up for a signed-in patron and returns the function that opens it.
export function postBox(me) {
  const admin = me.role === 'admin', key = `ds-writing-${me.role}-new`; // the same copy on this device as write.html
  const body = el('textarea', { maxLength: 100000, autofocus: true, placeholder: admin ? 'What are you thinking about?' : ASK[Math.floor(Math.random() * ASK.length)] });
  const title = el('input', { type: 'text', maxLength: 200 });
  const msg = el('p', { className: 'msg' }), send = el('button', { className: 'btn' }, 'Post'); msg.setAttribute('role', 'alert');
  const form = el('form', { noValidate: true },
    el('div', { className: 'hd' }, el('h2', { id: 'postH' }, 'Post your thought'), shutButton(() => box.close())),
    el('label', {}, `What's on your mind, ${me.name}?`, body, el('small', {}, 'Paste a link and it will be clickable.')),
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
    el('div', { className: 'acts' }, el('button', { type: 'button', className: 'lk q', onclick: () => { ask(false); body.focus(); } }, 'Back to writing')));
  const box = popUp(form, 'postH'); box.append(nudge);
  const ask = yes => { form.hidden = yes; nudge.hidden = !yes; msg.textContent = msg2.textContent = ''; box.setAttribute('aria-labelledby', yes ? 'nudgeH' : 'postH'); };
  const keep = () => { try { localStorage.setItem(key, JSON.stringify({ title: title.value, body: body.value })); } catch {} };
  async function post(note) {
    const buttons = [send, withTitle, without];
    note.textContent = ''; for (const b of buttons) b.disabled = true;
    try {
      const { data, error } = await sb.rpc('save_thought', { p_id: null, p_title: title.value, p_body: body.value, p_publish: true });
      if (error) throw error;
      try { localStorage.removeItem(key); } catch {}
      location.href = `./thought.html?id=${data}`;
    } catch (err) { note.textContent = problem(err); for (const b of buttons) b.disabled = false; }
  }
  form.addEventListener('input', () => { msg.textContent = ''; keep(); });
  nudge.addEventListener('input', () => { msg2.textContent = ''; title.value = title2.value; keep(); });
  form.addEventListener('submit', e => {
    e.preventDefault(); msg.textContent = '';
    if (!body.value.trim()) { msg.textContent = 'Please write something first.'; return body.focus(); }
    if (title.value.trim()) return post(msg);
    said.textContent = body.value.trim(); title2.value = ''; ask(true); title2.focus();
  });
  nudge.addEventListener('submit', e => {
    e.preventDefault();
    if (!title2.value.trim()) { msg2.textContent = 'Please write a title, or post without one.'; return title2.focus(); }
    post(msg2);
  });
  without.onclick = () => { title.value = ''; post(msg2); };
  return () => {
    try { const k = JSON.parse(localStorage.getItem(key)); if (k) { title.value = k.title || ''; body.value = k.body || ''; } } catch {}
    ask(false); box.showModal();
  };
}
