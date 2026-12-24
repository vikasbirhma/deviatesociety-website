// The menu at the top of every page. The HTML holds the visitors' menu; this swaps in the patrons' menu for anyone logged in.
// Load it right after the header, so the wrong menu never shows. Pages in the patrons' area get theirs from patron-shell.js.
{
  // One run of the stitches takes 40s. Starting from the clock keeps them in step from page to page.
  document.documentElement.style.setProperty('--stitch', `-${Date.now() % 40000}ms`);
  const PAGES = [['Thinking aloud', 'thinking-aloud.html', 'all-thoughts.html', 'thought.html', 'write.html'], ['Deviants', 'patrons.html', 'introduce.html'],
    ['Opportunities', 'opportunities.html'], ['Credits', 'credits.html']];
  window.patronMenu = () => {
    const nav = document.querySelector('.bar nav'), here = location.pathname.split('/').pop();
    const links = PAGES.map(([name, ...urls]) => `<a href="./${urls[0]}"${urls.includes(here) ? ` aria-current="${here === urls[0] ? 'page' : 'true'}"` : ''}>${name}</a>`).join('')
      + '<a href="./account.html#logout">Sign out</a>';
    nav.className = 'pmenu'; nav.setAttribute('aria-label', 'Main');
    nav.innerHTML = `<div class="pm-row">${links}</div><details><summary>Menu<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg></summary><div>${links}</div></details>`;
    const box = nav.querySelector('details');
    document.addEventListener('click', e => { if (!box.contains(e.target)) box.open = false; });
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && box.open) { box.open = false; box.firstChild.focus(); } });
  };
  let known = false;
  try { known = localStorage.getItem('sb-akekeyjspwqulnjrsopk-auth-token') && localStorage.getItem('ds-name'); } catch {}
  if (known && document.querySelector('.bar nav')) {
    window.patronMenu();
    document.addEventListener('DOMContentLoaded', () => { const a = document.getElementById('fAcc'); if (a) { a.textContent = 'Credits'; a.href = './credits.html'; } });
  }
}
