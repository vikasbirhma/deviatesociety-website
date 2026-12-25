// Counts visits with Umami (cloud.umami.is). Only the pages anyone can read load this file: home, about, daraz, thinking-aloud, all-thoughts, thought, waitlist.
// Never add it to weekly-updates.html (its address holds a personal key), account.html, write.html or the patrons' pages. Update privacy.html if what is sent changes.
{
  const WEBSITE = '9db4a1d6-e41a-43c8-b4b2-20f673e0765c'; // the website ID from Umami. Leave it empty to stop counting.
  const SITES = 'vikasbirhma.github.io,deviatesociety.com,www.deviatesociety.com'; // copies opened anywhere else are not counted

  // A tagged link such as ?utm_source=instagram says where a visitor came from. Keep the tag for the count and take it
  // out of the address bar, so that a link someone copies from here doesn't carry it on.
  const here = new URL(location.href), tags = new URLSearchParams();
  for (const name of ['utm_source', 'utm_medium', 'utm_campaign']) {
    const value = here.searchParams.get(name);
    if (value && /^[\w-]{1,40}$/.test(value)) tags.set(name, value.toLowerCase());
    here.searchParams.delete(name);
  }
  if (here.href !== location.href) history.replaceState(history.state, '', here);

  // The same page has the same name before and after the move to deviatesociety.com. A thought's number is the only other part kept.
  const page = here.pathname.replace(/^\/deviatesociety-website(?=\/)/, '').replace(/index\.html$/, '');
  const thought = page === '/thought.html' && here.searchParams.get('id');
  if (/^\d+$/.test(thought)) tags.set('id', thought);
  const url = page + (tags.size ? '?' + tags : '');
  // From other websites, only the site's name. From our own pages, nothing, as those addresses can hold private parts.
  let from = '';
  try { const r = new URL(document.referrer); if (r.host !== location.host && /^https?:$/.test(r.protocol)) from = r.origin + '/'; } catch {}

  // Umami calls this before it sends anything. Only what is listed here leaves the page.
  let counted = false;
  window.visitOnly = (type, p) => {
    if (type !== 'event' || (!p.name && counted)) return; // one visit per page opened, also when the address changes later
    if (!p.name) counted = true;
    return { website: p.website, hostname: p.hostname, screen: p.screen, language: p.language, url, referrer: from, title: page, ...(p.name && { name: p.name }) };
  };

  if (WEBSITE) {
    const s = document.createElement('script');
    s.src = 'https://cloud.umami.is/script.js';
    s.dataset.websiteId = WEBSITE; s.dataset.domains = SITES; s.dataset.beforeSend = 'visitOnly';
    document.head.append(s);
  }
}
