// The top and bottom of every page in the patrons' area, so tabs are added in one place.
// <script src="./patron-shell.js" data-tab="Home"></script> at the top of <body>, and again with data-end at the bottom.
{
  const me = document.currentScript, put = html => me.insertAdjacentHTML('beforebegin', html);
  const TABS = [['Home', 'patron-home.html'], ['Patrons', 'patrons.html'], ['Credits', 'credits.html']];
  if ('end' in me.dataset) put(`<footer>
  <div class="fcols">
    <div><a class="logo" href="./">Deviate Society</a><p class="ftag">Art commissioned by commoners.</p></div>
    <nav aria-labelledby="fExplore"><p id="fExplore">Explore</p><a href="./">Home</a><a href="https://simeenkaleem.substack.com/p/what-can-we-commoners-do-for-the" target="_blank" rel="noopener">Daraz</a><a href="./thinking-aloud.html">Thinking aloud</a><a href="./patron-home.html">My account</a></nav>
    <nav aria-labelledby="fHello"><p id="fHello">Say hello</p><a href="mailto:simeenkaleem@gmail.com">Email Simeen</a><a href="https://simeenkaleem.substack.com/" target="_blank" rel="noopener">Simeen's Substack</a><a href="https://www.instagram.com/simeenkaleem/" target="_blank" rel="noopener">Simeen's Instagram</a></nav>
  </div>
  <p class="flegal">© 2026 H3i Technologies Private Limited</p>
</footer>`);
  else {
    const row = (y, q, c, o) => `<path d="M0 ${y}q30 ${q} 60 0t60 0t60 0t60 0" stroke="var(--k${c})" stroke-dasharray="8 6" stroke-dashoffset="${o}"/>`;
    put(`<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>
  <pattern id="kantha" width="240" height="72" patternUnits="userSpaceOnUse"><g fill="none" stroke-width="2.2" stroke-linecap="round">${row(10, 5, 1, 0)}${row(22, -5, 2, 4)}${row(36, 5, 3, 8)}${row(50, -5, 2, 12)}${row(62, 5, 1, 16)}</g></pattern>
  <filter id="pencil" x="-3%" y="-8%" width="106%" height="116%"><feTurbulence type="fractalNoise" baseFrequency=".06" numOctaves="2" seed="3" result="w"/><feDisplacementMap in="SourceGraphic" in2="w" scale="2.6" xChannelSelector="R" yChannelSelector="G" result="d"/><feTurbulence type="fractalNoise" baseFrequency=".75" numOctaves="3" seed="8"/><feColorMatrix type="matrix" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 -4.2 3.5" result="m"/><feComposite in="d" in2="m" operator="in"/></filter>
</defs></svg>
<header class="head pad">
  <div class="bar">
    <a class="logo" href="./">Deviate Society</a>
    <nav class="menu" aria-label="Main"><a class="wide" href="./thinking-aloud.html">Thinking aloud</a>
    <details class="um" id="um"><summary><span class="av0" id="umI"></span><span id="umN">Menu</span><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" aria-hidden="true"><path d="M4 6l4 4 4-4"/></svg></summary><ul><li><a href="./patron-home.html">My account</a></li><li><a href="./thinking-aloud.html">Thinking aloud</a></li><li><a href="./account.html#logout">Log out</a></li></ul></details></nav>
  </div>
  <nav class="area" id="area" aria-label="Patrons' area">${TABS.map(([t, u]) => `<a href="./${u}"${t === me.dataset.tab ? ' aria-current="page"' : ''}>${t}</a>`).join('')}</nav>
</header>`);
    const $ = id => document.getElementById(id), here = document.querySelector('#area [aria-current]');
    if (here) $('area').scrollLeft = here.offsetLeft - $('area').offsetLeft - 80;
    document.addEventListener('click', e => { if (!$('um').contains(e.target)) $('um').open = false; });
    window.shownName = n => { $('umN').textContent = n; $('umI').textContent = n[0]?.toUpperCase() || ''; };
    try { const n = localStorage.getItem('ds-name'); if (n) window.shownName(n); } catch {}
  }
}
