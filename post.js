// The "Post your thought" pop-up
import { sb, el, problem } from './thinking.js';

const ASK = ['What would you ask the artists?', 'What made you say yes to a piece you had not seen?', 'What should Deviate Society do next?', 'What does being a patron mean to you?', 'What would you do differently if you were Simeen?'];

// Builds the pop-up for a signed-in patron and returns the function that opens it.
export function postBox(me) {
  const admin = me.role === 'admin', key = `ds-writing-${me.role}-new`; // the same copy on this device as write.html
  const body = el('textarea', { maxLength: 100000, autofocus: true, placeholder: admin ? 'What are you thinking about?' : ASK[Math.floor(Math.random() * ASK.length)] });
  const title = el('input', { type: 'text', maxLength: 200 });
  const msg = el('p', { className: 'msg' }), send = el('button', { className: 'btn' }, 'Post'); msg.setAttribute('role', 'alert');
  const shut = el('button', { type: 'button', className: 'shut', ariaLabel: 'Close', onclick: () => box.close() });
  shut.innerHTML = '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M4 4l12 12M16 4L4 16"/></svg>';
  const form = el('form', { noValidate: true },
    el('div', { className: 'hd' }, el('h2', { id: 'postH' }, 'Post your thought'), shut),
    el('label', {}, `What's on your mind, ${me.name}?`, body, el('small', {}, 'Paste a link and it will be clickable.')),
    el('label', {}, el('span', {}, 'Title ', el('small', {}, '(optional)')), title),
    el('p', { className: 'meta' }, `Anyone on the internet can read this. It will show your first name, ${me.name}.`), msg,
    el('div', { className: 'acts' }, send, el('button', { type: 'button', className: 'lk q', onclick: () => box.close() }, 'Cancel'),
      admin && el('a', { className: 'lk q', href: './write.html' }, 'Write a draft instead')));
  const box = el('dialog', { className: 'post' }, form); box.setAttribute('aria-labelledby', 'postH');
  document.body.append(box);
  // A press that starts and ends outside the pop-up closes it. Selecting text and letting go outside does not.
  let outside = false;
  box.addEventListener('pointerdown', e => { outside = e.target === box; });
  box.addEventListener('click', e => { if (outside && e.target === box) box.close(); });
  form.addEventListener('input', () => { msg.textContent = ''; try { localStorage.setItem(key, JSON.stringify({ title: title.value, body: body.value })); } catch {} });
  form.addEventListener('submit', async e => {
    e.preventDefault(); msg.textContent = '';
    if (!body.value.trim()) { msg.textContent = 'Please write something first.'; return body.focus(); }
    send.disabled = true;
    try {
      const { data, error } = await sb.rpc('save_thought', { p_id: null, p_title: title.value, p_body: body.value, p_publish: true });
      if (error) throw error;
      try { localStorage.removeItem(key); } catch {}
      location.href = `./thought.html?id=${data}`;
    } catch (err) { msg.textContent = problem(err); send.disabled = false; }
  });
  return () => {
    try { const k = JSON.parse(localStorage.getItem(key)); if (k) { title.value = k.title || ''; body.value = k.body || ''; } } catch {}
    box.showModal();
  };
}
