// Shared by thinking-aloud.html, all-thoughts.html, thought.html, write.html and post.js
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';

export const SUPABASE_URL = 'https://akekeyjspwqulnjrsopk.supabase.co';
export const sb = createClient(SUPABASE_URL, 'sb_publishable_LeecjNweyDPqPlkSId6QmA_VBAv1zOe');

// Who is signed in: { role: 'admin' | 'patron' | null, name }
export async function getMe() {
  const { data: { session } } = await sb.auth.getSession();
  if (!session) return { role: null };
  const { data, error } = await sb.rpc('thinking_me');
  return error ? { role: null } : data;
}

// Builds an element. Text is always set as text, never as HTML.
export function el(tag, props = {}, ...kids) {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...kids.flat().filter(k => k !== null && k !== undefined && k !== false && k !== ''));
  return e;
}

// Text with web addresses turned into links, with or without https:// in front of www.
export function linked(text) {
  return text.split(/((?:https?:\/\/|\bwww\.)[^\s<>"]*[^\s<>".,!?;:)\]'])/i).map((s, i) =>
    i % 2 ? el('a', { href: /^www/i.test(s) ? 'https://' + s : s, target: '_blank', rel: 'noopener nofollow ugc' }, s) : s);
}

export const day = d => {
  const t = new Date(d), o = { timeZone: 'Asia/Kolkata', day: 'numeric', month: 'short' };
  if (t.getFullYear() !== new Date().getFullYear()) o.year = 'numeric';
  return t.toLocaleDateString('en-IN', o);
};
export const plural = (n, w) => `${Number(n).toLocaleString('en-IN')} ${w}${Number(n) === 1 ? '' : 's'}`;
export const photoUrl = p => `${SUPABASE_URL}/storage/v1/object/public/thoughts/${encodeURIComponent(p)}`;
export const problem = e => e?.code === 'P0001' ? e.message : 'Something went wrong. Please try again.';
export const loginLink = (hash = '') => './account.html?next=' + encodeURIComponent(location.pathname.split('/').pop() + location.search + hash);


export const short = (s, n = 140) => { s = s.replace(/\s+/g, ' ').trim(); return s.length > n ? s.slice(0, n).replace(/\s+\S*$/, '') + '…' : s; };

// The published thoughts, fetched 100 at a time and only as far as needed.
// Ask for the first n by 'all' or 'simeen'; done means there are no more on the server.
export function feed() {
  const all = []; let done = false, busy = Promise.resolve();
  const views = sb.rpc('list_views').then(r => new Map((r.data || []).map(v => [v.id, v.views]))); // if it fails, the thoughts show without it
  const fill = async (who, n) => {
    const found = () => all.filter(t => who === 'all' || t.by_admin);
    let error = null;
    while (!done && !error && found().length < n) {
      const r = await sb.rpc('list_thoughts', { p_limit: 100, p_offset: all.length });
      if (r.error) error = r.error; else { const seen = await views; all.push(...r.data.map(t => ({ ...t, views: seen.get(t.id) }))); done = r.data.length < 100; }
    }
    return { items: found(), done, error };
  };
  return (who, n) => busy = busy.then(() => fill(who, n));
}

// One thought in a white box. Shape: 'big', 'small' or 'row' (the full width, with the date at the side).
export function tile(t, shape, signedIn) {
  const href = `./thought.html?id=${t.id}`, name = t.title || short(t.excerpt, 240);
  const facts = (...x) => x.filter(Boolean).join(' · '), row = shape === 'row';
  const extra = [t.views && plural(t.views, 'view'), t.pinned && 'Pinned', t.minutes > 2 && `${t.minutes} min read`];
  return el('li', { className: `tile ${shape}` },
    el('p', { className: 'when' }, row ? day(t.published_at) : facts(t.author, day(t.published_at), ...extra)),
    el('h3', { className: t.title ? '' : 'plain' }, el('a', { href }, name)),
    t.title && el('p', { className: 'bit' }, short(t.excerpt, 240)),
    el('div', { className: 'ft' }, row && el('span', {}, facts(t.author, ...extra)),
      el('a', { href: href + '#comments' }, t.comments ? plural(t.comments, 'comment') : 'No comments yet'),
      signedIn && el('a', { className: 'say', href: href + '#comment' }, t.comments ? 'Add a comment' : 'Be the first')));
}

// The Everyone / Simeen buttons. Calls run with 'all' or 'simeen'.
export function tabs(box, who, run) {
  const mark = () => { for (const b of box.children) b.setAttribute('aria-pressed', b.dataset.who === who); };
  box.addEventListener('click', e => { const b = e.target.closest('button'); if (b) { who = b.dataset.who; mark(); run(who); } });
  mark();
}
