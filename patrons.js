// Shared by the pages in the patrons' area
import { sb, el, loginLink } from './thinking.js';
const $ = id => document.getElementById(id);

// Returns { role, name, user } for a signed-in patron. Anyone else goes to the login page.
export async function enter() {
  const { data: { session } } = await sb.auth.getSession();
  if (session) {
    const { data, error } = await sb.rpc('thinking_me');
    if (error) { fail(); throw error; }
    if (data.role) {
      try { localStorage.setItem('ds-name', data.name); } catch {}
      window.shownName(data.name);
      return { ...data, user: session.user.id };
    }
  }
  try { localStorage.removeItem('ds-name'); } catch {} // or the login page would send them straight back
  location.replace(loginLink());
  return new Promise(() => {});
}
export const fail = (text = "This didn't load. Please refresh.") => { $('wait').textContent = text; $('wait').hidden = false; $('page').hidden = true; };
export const ready = () => { $('wait').hidden = true; $('page').hidden = false; };
export const rupees = n => '₹' + Number(n).toLocaleString('en-IN', { maximumFractionDigits: 2 });

// A round photo, or the first letter of the name.
export const face = (name, url, admin) => url
  ? el('img', { className: 'face', src: url, alt: '' })
  : el('span', { className: 'face' + (admin ? ' a' : ''), ariaHidden: 'true' }, name[0]?.toUpperCase());

// Photos are private, so each one needs a link that works for an hour. Returns { path: link }.
export async function photoLinks(paths) {
  paths = paths.filter(Boolean);
  if (!paths.length) return {};
  const { data } = await sb.storage.from('patrons').createSignedUrls(paths, 3600);
  return Object.fromEntries((data || []).filter(d => d.signedUrl).map(d => [d.path, d.signedUrl]));
}
