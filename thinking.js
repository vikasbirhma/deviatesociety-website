// Shared by thinking-aloud.html, thought.html and write.html
import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';

export const SUPABASE_URL = 'https://akekeyjspwqulnjrsopk.supabase.co';
export const sb = createClient(SUPABASE_URL, 'sb_publishable_LeecjNweyDPqPlkSId6QmA_VBAv1zOe');

// Who is signed in: { role: 'simeen' | 'patron' | null, name, named }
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

// Text with web addresses turned into links.
export function linked(text) {
  return text.split(/(https?:\/\/[^\s<>"]*[^\s<>".,!?;:)\]'])/).map((s, i) =>
    i % 2 ? el('a', { href: s, target: '_blank', rel: 'noopener nofollow ugc' }, s) : s);
}

export const day = d => {
  const t = new Date(d), o = { timeZone: 'Asia/Kolkata', day: 'numeric', month: 'short' };
  if (t.getFullYear() !== new Date().getFullYear()) o.year = 'numeric';
  return t.toLocaleDateString('en-IN', o);
};
export const plural = (n, w) => `${Number(n).toLocaleString('en-IN')} ${w}${Number(n) === 1 ? '' : 's'}`;
export const photoUrl = p => `${SUPABASE_URL}/storage/v1/object/public/thoughts/${encodeURIComponent(p)}`;
export const problem = e => e?.code === 'P0001' ? e.message : 'Something went wrong. Please try again.';
export const loginLink = () => './account.html?next=' + encodeURIComponent(location.pathname.split('/').pop() + location.search);

// The first time a patron writes, they confirm the first name everyone will see.
export function nameField(me) {
  if (me.role !== 'patron' || me.named) return null;
  const input = el('input', { type: 'text', maxLength: 40, value: me.name || '', autocomplete: 'given-name' });
  const box = el('label', {}, 'Your first name, as everyone will see it', input);
  box.save = async () => {
    const { data, error } = await sb.rpc('set_public_name', { p_name: input.value });
    if (error) throw error;
    me.name = data; me.named = true;
  };
  return box;
}
