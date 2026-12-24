// The menu at the top of every page: one for visitors, one for patrons. The home page keeps its own short visitors' menu, which is in its HTML.
// Load it right after the header, so the wrong menu never shows. Pages in the patrons' area get theirs from patron-shell.js.
{
  // One run of the stitches takes 40s. Starting from the clock keeps them in step from page to page.
  document.documentElement.style.setProperty('--stitch', `-${Date.now() % 40000}ms`);
  // Name, address, and any other pages that belong to it.
  const THINKING = ['Thinking aloud', 'thinking-aloud.html', 'all-thoughts.html', 'thought.html', 'write.html'];
  const VISITORS = [['Home', ''], THINKING, ['Daraz', 'daraz.html'], ['Waitlist', 'waitlist.html'], ['Patron login', 'account.html']];
  const PATRONS = [THINKING, ['Patrons', 'patrons.html', 'introduce.html'], ['Participate', 'participate.html'], ['Credits', 'credits.html'], ['Sign out', 'account.html#logout']];
  // Only for people who have opened it before. The database decides who can see the numbers.
  try { if (localStorage.getItem('ds-dashboard')) PATRONS.splice(-1, 0, ['Dashboard', 'dashboard.html']); } catch {}
  const here = location.pathname.split('/').pop().replace('index.html', '');
  const build = pages => {
    const nav = document.querySelector('.bar nav');
    const links = pages.map(([name, ...urls]) => `<a href="./${urls[0]}"${urls.includes(here) ? ` aria-current="${here === urls[0] ? 'page' : 'true'}"` : ''}>${name}</a>`).join('');
    nav.className = 'pmenu'; nav.setAttribute('aria-label', 'Main');
    nav.innerHTML = `<div class="pm-row">${links}</div><details><summary>Menu<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg></summary><div>${links}</div></details>`;
    const box = nav.querySelector('details');
    document.addEventListener('click', e => { if (!box.contains(e.target)) box.open = false; });
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && box.open) { box.open = false; box.firstChild.focus(); } });
  };
  window.patronMenu = () => build(PATRONS);
  let known = false;
  try { known = localStorage.getItem('sb-akekeyjspwqulnjrsopk-auth-token') && localStorage.getItem('ds-name'); } catch {}
  if (document.querySelector('.bar nav')) {
    if (known) {
      build(PATRONS);
    } else if (here) build(VISITORS);
  }
}
