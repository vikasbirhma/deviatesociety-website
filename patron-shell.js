// The top and bottom of every page in the patrons' area. The menu itself is in menu.js, which has to be loaded first.
// <script src="./patron-shell.js"></script> at the top of <body>, and again with data-end at the bottom.
{
  const me = document.currentScript, put = html => me.insertAdjacentHTML('beforebegin', html);
  if ('end' in me.dataset) put(`<footer>
  <div class="fcols">
    <div><a class="logo" href="./">Deviate Society</a><p class="ftag">Art commissioned by commoners.</p></div>
    <nav aria-labelledby="fExplore"><p id="fExplore">Explore</p><a href="./">Home</a><a href="./daraz.html">Daraz</a><a href="./thinking-aloud.html">Thinking aloud</a><a href="./about.html">About Simeen</a></nav>
    <nav aria-labelledby="fPatron"><p id="fPatron">Patron space</p><a href="./patrons.html">Know about patrons</a><a href="./participate.html">Get involved</a><a href="./credits.html">Credits</a><a href="./dashboard.html">Our numbers</a></nav>
    <nav aria-labelledby="fHello"><p id="fHello">Say hello</p><a href="mailto:simeen@deviatesociety.com">Email</a><a href="https://simeenkaleem.substack.com/" target="_blank" rel="noopener">Substack</a><a href="https://www.instagram.com/simeenkaleem/" target="_blank" rel="noopener">Instagram</a></nav>
  </div>
  <p class="flegal">© 2026 H3i Technologies Private Limited <span><a href="./privacy.html">Privacy</a> · <a href="./terms.html">Terms</a></span></p>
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
    <nav></nav>
  </div>
</header>`);
    window.patronMenu();
  }
}
