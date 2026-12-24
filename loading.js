// Grey shapes that stand where words are still on their way. The page's own script puts the real content in their place.
// Load it in the <head>, then call shapes('tiles') in a <script> at the spot where they belong. They are then there from the first moment.
// <link rel="expect"> next to it stops the browser from drawing the header alone while the rest of the page is still arriving.
{
  const bar = (w, h, top = 0) => `<i class="sk" style="width:${w};height:${typeof h === 'number' ? h + 'px' : h};margin-top:${top}px"></i>`;
  const times = (n, html) => Array(n).fill(html).join('');
  const lines = (...widths) => widths.map((w, i) => bar(w, 15, i ? 11 : 20)).join('');
  const tile = big => `<li class="tile ${big ? 'big' : 'small'}" aria-hidden="true">${bar('38%', 13, 4)}${big ? bar('92%', 34, 16) + bar('70%', 34, 10) : bar('94%', 20, 14) + bar('60%', 20, 8)}${lines('100%', '96%', '64%')}<div class="ft" style="border-top-color:transparent">${bar('96px', 14, 18)}</div></li>`;
  const row = `<li class="tile row" aria-hidden="true"><div class="when">${bar('52px', 13, 2)}</div><h3>${bar('58%', 20, 2)}</h3><div class="bit">${lines('90%', '66%')}</div><div class="ft">${bar('150px', 13, 14)}</div></li>`;
  const fields = times(3, bar('30%', 14, 28) + bar('100%', 52, 10)) + bar('30%', 14, 28) + bar('100%', 150, 10);
  const SHAPES = {
    tiles: times(2, tile(true)) + times(3, tile(false)),
    rows: `<section aria-hidden="true">${bar('190px', 30, 4)}<ul class="tiles">${times(4, row)}</ul></section>`,
    thought: `<div aria-hidden="true">${bar('96%', 'min(9vw, 48px)', 20)}${bar('84%', 'min(9vw, 48px)', 14)}${bar('150px', 14, 28)}${bar('100%', 17, 34)}${bar('97%', 17, 15)}${bar('60%', 17, 15)}${bar('98%', 17, 34)}${bar('92%', 17, 15)}${bar('44%', 17, 15)}</div>`,
    people: times(3, `<li class="card" aria-hidden="true"><div class="who"><i class="sk face"></i><div style="flex:1">${bar('45%', 17, 4)}${bar('80%', 13, 12)}</div></div><div class="told">${bar('100%', 15, 6)}${lines('97%', '58%')}</div></li>`),
    amount: bar('62%', 84, 6), spots: bar('46%', 16, 6), use: bar('100%', 14, 4) + bar('72%', 14, 11),
    payments: `<li aria-hidden="true"><div>${bar('62%', 17, 4)}${bar('44%', 13, 12)}</div>${bar('84px', 24)}<dl><div style="flex:1">${bar('72%', 13, 6)}</div></dl></li>`,
    names: `<dl class="tags" aria-hidden="true">${times(3, `<div><dt>${bar('70%', 16)}</dt><dd>${bar('84px', 40)}${bar('70px', 40)}</dd></div>`)}</dl>`,
    numbers: times(6, `<li aria-hidden="true">${bar('60%', 16, 3)}${bar('45%', 58, 16)}${bar('85%', 14, 16)}</li>`),
    form: `<div class="col" aria-hidden="true">${bar('64%', 56, 4)}${fields}</div>`, fields: `<div aria-hidden="true">${fields}</div>`,
  };
  window.shapes = kind => document.currentScript.insertAdjacentHTML('beforebegin', SHAPES[kind]);
  // <script src="./loading.js" data-patrons> is for the patrons' pages: someone who isn't logged in goes to the login page before anything shows.
  // The database checks the login again before it gives out anything about patrons.
  if ('patrons' in document.currentScript.dataset) try {
    if (!localStorage.getItem('sb-akekeyjspwqulnjrsopk-auth-token')) {
      document.documentElement.hidden = true;
      location.replace('./account.html?next=' + encodeURIComponent(location.pathname.split('/').pop() + location.search));
    }
  } catch {} // no storage: patrons.js sends them there
}
