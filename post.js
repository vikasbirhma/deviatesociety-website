// The "Post your thought" pop-up, and the photo picker it shares with write.html
import { sb, el, photoUrl, problem } from './thinking.js';

const ASK = ['What would you ask the artists?', 'What made you say yes to a piece you had not seen?', 'What should Deviate Society do next?', 'What does being a patron mean to you?', 'What would you do differently if you were Simeen?'];

// Photos for patrons need supabase/10_thought_photos.sql. Until it is run, only Simeen can add one.
export const photoLimit = me => me.photos ? 4 : me.role === 'admin' ? 1 : 0;
export const photoFields = (me, paths) => me.photos ? { p_photos: paths } : { p_photo_path: paths[0] || null };

// Makes the photo a sensible size. Redrawing it also drops hidden details such as where it was taken.
async function shrink(file) {
  const img = await createImageBitmap(file), k = Math.min(1, 2000 / Math.max(img.width, img.height));
  const c = document.createElement('canvas'); c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
  const x = c.getContext('2d'); x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.drawImage(img, 0, 0, c.width, c.height);
  return new Promise((ok, no) => c.toBlob(b => b ? ok(b) : no(new Error('blob')), 'image/jpeg', .86));
}

// Photos upload as soon as they are picked. `paths` holds their file names, in order.
export function photoPicker(max) {
  const file = el('input', { type: 'file', accept: 'image/*', multiple: max > 1 });
  const add = el('label', { className: 'add' }, 'Add a photo', file), row = el('div', { className: 'pics' }, add);
  const msg = el('p', { className: 'msg' }); msg.setAttribute('role', 'alert');
  const node = el('div', { className: 'picker', role: 'group', ariaLabel: 'Photos' }, el('p', { className: 'cap' }, 'Photos ', el('small', {}, max > 1 ? `(optional, up to ${max})` : '(optional)')), row, msg);
  const p = { node, paths: [], busy: false, set(list) { p.paths = [...list]; draw(); } };
  function draw() {
    row.replaceChildren(...p.paths.map((path, i) => {
      const x = el('button', { type: 'button', ariaLabel: `Remove photo ${i + 1}`, onclick: () => { p.paths.splice(i, 1); msg.textContent = ''; draw(); file.focus(); } });
      x.innerHTML = '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2 2l8 8M10 2L2 10"/></svg>';
      return el('div', { className: 'pic' }, el('img', { src: photoUrl(path), alt: `Photo ${i + 1}` }), x);
    }), add);
    add.hidden = p.paths.length >= max; add.firstChild.data = p.busy ? 'Adding…' : 'Add a photo'; file.disabled = p.busy;
  }
  file.addEventListener('change', async () => {
    const room = max - p.paths.length, picked = [...file.files]; if (!picked.length) return;
    msg.textContent = picked.length > room ? `Only ${max} photos fit, so we took the first ${room}.` : '';
    p.busy = true; draw();
    for (const f of picked.slice(0, room)) {
      let small;
      try { small = await shrink(f); } catch { msg.textContent = 'This photo can\'t be opened here. Please try a JPG or PNG.'; continue; }
      const path = crypto.randomUUID() + '.jpg';
      const { error } = await sb.storage.from('thoughts').upload(path, small, { contentType: 'image/jpeg', cacheControl: '31536000' });
      if (error) msg.textContent = 'The photo didn\'t upload. Please try again.'; else { p.paths.push(path); draw(); }
    }
    p.busy = false; file.value = ''; draw();
  });
  return p;
}

// Builds the pop-up for a signed-in patron and returns the function that opens it.
export function postBox(me) {
  const admin = me.role === 'admin', max = photoLimit(me), key = `ds-writing-${me.role}-new`; // the same copy on this device as write.html
  const body = el('textarea', { maxLength: 100000, autofocus: true, placeholder: admin ? 'What are you thinking about?' : ASK[Math.floor(Math.random() * ASK.length)] });
  const title = el('input', { type: 'text', maxLength: 200 }), photos = photoPicker(max);
  const msg = el('p', { className: 'msg' }), send = el('button', { className: 'btn' }, 'Post'); msg.setAttribute('role', 'alert');
  const shut = el('button', { type: 'button', className: 'shut', ariaLabel: 'Close', onclick: () => box.close() });
  shut.innerHTML = '<svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M4 4l12 12M16 4L4 16"/></svg>';
  const form = el('form', { noValidate: true },
    el('div', { className: 'hd' }, el('h2', { id: 'postH' }, 'Post your thought'), shut),
    el('label', {}, `What's on your mind, ${me.name}?`, body),
    el('label', {}, el('span', {}, 'Title ', el('small', {}, '(optional)')), title),
    max > 0 && photos.node,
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
    if (photos.busy) return void (msg.textContent = 'Please wait for the photo to finish.');
    send.disabled = true;
    try {
      const { data, error } = await sb.rpc('save_thought', { p_id: null, p_title: title.value, p_body: body.value, p_publish: true, ...photoFields(me, photos.paths) });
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
