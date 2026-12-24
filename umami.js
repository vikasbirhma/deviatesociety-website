// Adds up the file "website_event.csv" from Umami (Settings > Data > Export) for dashboard.html.
// This runs in the browser. Only the totals it returns are sent to the database.
const WEBSITE = '9db4a1d6-e41a-43c8-b4b2-20f673e0765c'; // the same ID as in visits.js
const OURS = /(^|\.)deviatesociety\.com$|^vikasbirhma\.github\.io$/;
const KNOWN = [[/instagram/, 'Instagram'], [/substack/, 'Substack'], [/whatsapp|^wa\.me$/, 'WhatsApp'], [/(^|\.)google\./, 'Google'], [/facebook|^fb$/, 'Facebook'], [/linkedin|^lnkd\.in$/, 'LinkedIn']];
export const DIRECT = 'Direct or unknown';

// The file as plain text. Umami sends it squeezed (.gz), and some browsers open it on the way down.
async function read(file) {
  const start = new Uint8Array(await file.slice(0, 2).arrayBuffer());
  if (start[0] === 0x50 && start[1] === 0x4b) throw new Error('Please open the .zip file first, then choose website_event.csv from it.');
  return start[0] === 0x1f && start[1] === 0x8b ? new Response(file.stream().pipeThrough(new DecompressionStream('gzip'))).text() : file.text();
}

// One row at a time, as a list of values. Values can be in quotes and hold commas, line breaks and "" for a quote.
function* rows(text) {
  const next = /(?:"([^"]*(?:""[^"]*)*)"|([^",\r\n]*))(,|\r?\n|$)/y;
  let row = [];
  while (next.lastIndex < text.length) {
    const m = next.exec(text);
    if (!m) throw new Error("This file couldn't be read. Please export it from Umami again.");
    row.push(m[1] !== undefined ? m[1].replace(/""/g, '"') : m[2]);
    if (m[3] !== ',') { if (row.length > 1) yield row; row = []; }
  }
}

function source(tag, site) {
  const from = (tag || (OURS.test(site) ? '' : site)).toLowerCase().replace(/^www\./, '').slice(0, 40);
  return from && (KNOWN.find(k => k[0].test(from))?.[1] || from);
}

// Takes the chosen files and returns one entry a month, in Indian time:
// { month: '2027-01', visitors, views, until, sources: { Instagram: 12 }, pages: { '/': 30 }, clicks: { 'Explore Daraz': 4 } }
// A visitor is one person's device in one month, as Umami counts it. Sources and pages count visitors; clicks count presses.
export async function addUp(files) {
  let all;
  for (const file of files) {
    const r = rows(await read(file)), head = r.next().value || [];
    if (['website_id', 'session_id', 'url_path', 'utm_source', 'event_type', 'created_at'].every(h => head.includes(h))) { all = { r, head }; break; }
  }
  if (!all) throw new Error("That isn't the right file. Please choose website_event.csv.");
  const at = Object.fromEntries(all.head.map((h, i) => [h, i])), list = [];
  for (const row of all.r) {
    const v = h => row[at[h]] ?? '';
    if (v('website_id') !== WEBSITE) throw new Error('This file is from another website in Umami.');
    if (v('utm_source') === 'setup-test') continue; // the check made when tracking was turned on
    const when = new Date(v('created_at').replace(' ', 'T') + 'Z'); // Umami writes UTC
    if (isNaN(when)) throw new Error("This file couldn't be read. Please export it from Umami again.");
    list.push({ when, who: v('session_id'), type: v('event_type'), page: v('url_path'), name: v('event_name'), from: source(v('utm_source'), v('referrer_domain')) });
  }
  if (!list.length) throw new Error('There are no visits in this file.');
  list.sort((a, b) => a.when - b.when);
  const months = {};
  for (const e of list) {
    const key = new Date(+e.when + 5.5 * 3600e3).toISOString().slice(0, 7);
    const m = months[key] ??= { views: 0, people: new Map(), pages: {}, clicks: {} };
    m.until = e.when.toISOString();
    if (e.type === '1') { m.views++; (m.pages[e.page.slice(0, 80)] ??= new Set()).add(e.who); }
    else if (e.type === '2' && e.name.startsWith('Home: ')) { const n = e.name.slice(6, 86); m.clicks[n] = (m.clicks[n] || 0) + 1; }
    else continue;
    if (!m.people.get(e.who)) m.people.set(e.who, e.from); // the first place we know they came from
  }
  const top = o => Object.fromEntries(Object.entries(o).sort((a, b) => b[1] - a[1]).slice(0, 20));
  return Object.entries(months).filter(([, m]) => m.people.size).map(([month, m]) => {
    const sources = {};
    for (const s of m.people.values()) sources[s || DIRECT] = (sources[s || DIRECT] || 0) + 1;
    return { month, visitors: m.people.size, views: m.views, until: m.until, sources: top(sources),
      pages: top(Object.fromEntries(Object.entries(m.pages).map(([p, s]) => [p, s.size]))), clicks: top(m.clicks) };
  });
}
