// Sends Deviate Society's emails through Brevo:
//   - to Simeen, about a new comment or patron conversation
//   - to patrons, once a week, with Simeen's thoughts from that week
// Deploy in Supabase: Edge Functions > name it "send-emails" > paste this > turn OFF "Verify JWT".
// Secrets to add: BREVO_API_KEY, SENDER_EMAIL (an address verified in Brevo). Optional: SITE_URL.
//
// SENDER_EMAIL must NOT be the address that sends login codes. Brevo adds its own unsubscribe
// button, which blocks that one sender: with a shared address, unsubscribing would also stop login codes.
//
// It is safe to leave open: callers can only say "look for waiting emails". The database decides
// what goes to whom and hands out each email once.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const secret = env("SUPABASE_SERVICE_ROLE_KEY") || JSON.parse(env("SUPABASE_SECRET_KEYS") || "{}").default;
const site = env("SITE_URL") || "https://vikasbirhma.github.io/deviatesociety-website";
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const line = (s: string, n: number) => { s = s.replace(/\s+/g, " ").trim(); return s.length > n ? s.slice(0, n).replace(/\s+\S*$/, "") + "…" : s; };

const brevo = (path: string, method = "GET", body?: unknown) =>
  fetch(`https://api.brevo.com/v3/smtp/${path}`, {
    method,
    headers: { "api-key": env("BREVO_API_KEY"), "content-type": "application/json", accept: "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
const send = (mail: Record<string, unknown>) => brevo("email", "POST", mail);

// Copies opt-outs from Brevo's own list to the database, and unblocks people there who switched
// the emails back on from our opt-out page. If this fails, Brevo still won't deliver to anyone on its list.
// deno-lint-ignore no-explicit-any
async function syncOptOuts(db: any) {
  try {
    const sender = env("SENDER_EMAIL"), list: { email: string; at: string }[] = [];
    for (let offset = 0; ; offset += 100) {
      const res = await brevo(`blockedContacts?limit=100&offset=${offset}&senders=${encodeURIComponent(sender)}`);
      if (!res.ok) throw new Error(`Brevo list: ${res.status} ${await res.text()}`);
      const page = (await res.json()).contacts ?? [];
      for (const c of page) {
        const optedOut = /^unsubscribed|^contactFlaggedAsSpam$/.test(c.reason?.code ?? ""); // not bounces: those aren't a choice
        if (optedOut && c.senderEmail?.toLowerCase() === sender.toLowerCase()) list.push({ email: c.email, at: c.blockedAt });
      }
      if (page.length < 100) break;
    }
    const { data, error } = await db.rpc("sync_opt_outs", { p_list: list });
    if (error) throw error;
    for (const email of data) {
      const res = await brevo(`blockedContacts/${encodeURIComponent(email)}`, "DELETE");
      if (!res.ok && res.status !== 404) console.error("unblock", res.status, await res.text());
    }
    return `Brevo list: ${list.length}, unblocked ${data.length}`;
  } catch (x) { console.error(x); return "Could not read Brevo's list"; }
}

// The weekly email. Change the words here; they are in Simeen's voice.
const SUBJECT = "What I was thinking about this week";
const OPENING = "Here is what I was thinking aloud about this week.";

// deno-lint-ignore no-explicit-any
function weeklyMail(e: any) {
  const stop = `${site}/weekly-updates.html?key=${e.key}`, all = `${site}/thinking-aloud.html`;
  const why = `You're getting this because you're ${e.patron ? "a patron of Deviate Society" : "on the Deviate Society waitlist"}.`;
  const serif = "'Instrument Serif',Georgia,'Times New Roman',serif", thread = (c: string) => `<div style="border-top:2px dashed ${c};margin:0 0 5px;font-size:0;line-height:0">&nbsp;</div>`;
  // deno-lint-ignore no-explicit-any
  const items = e.thoughts.map((t: any) => {
    const n = t.comments, by = t.author === e.from ? "" : t.author;
    return { by, title: t.title || line(t.body, 80), brief: t.title || t.body.length > 80 ? line(t.body, 240) : "",
      link: `${site}/thought.html?id=${t.id}`, go: n ? `Read and reply (${n} ${n === 1 ? "comment" : "comments"} so far)` : "Read and reply" };
  });
  type Item = { by: string; title: string; brief: string; link: string; go: string };
  return {
    sender: { name: `${e.from}, Deviate Society`, email: env("SENDER_EMAIL") },
    to: [{ email: e.to }],
    replyTo: { email: e.reply_to },
    subject: (e.test ? "[Test] " : "") + SUBJECT,
    textContent: `Hello ${e.name},\n\n${OPENING}\n\n${items.map((t: Item) => `${t.title}${t.by ? `\nFrom ${t.by}` : ""}${t.brief ? `\n${t.brief}` : ""}\n${t.go}: ${t.link}`).join("\n\n")}\n\nRead all thoughts: ${all}\n\n${e.from}\n\n${why}\nUnsubscribe: ${stop}`,
    htmlContent: `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>
<body style="margin:0;background:#ffffff"><div style="max-width:560px;margin:0 auto;padding:28px 20px;font:17px/1.6 Helvetica,Arial,sans-serif;color:#17131a">
<p style="margin:0 0 32px;font:28px/1 ${serif}">Deviate Society</p>
<p style="margin:0 0 16px">Hello ${esc(e.name)},</p>
<p style="margin:0 0 30px">${esc(OPENING)}</p>
${items.map((t: Item) => `<div style="border-top:1px dashed #c2213f;padding:22px 0 24px">
<h2 style="margin:0 0 8px;font:400 27px/1.18 ${serif}"><a href="${t.link}" style="color:#17131a;text-decoration:none">${esc(t.title)}</a></h2>
${t.by ? `<p style="margin:0 0 8px;color:#6b6470;font-size:15px">${esc(t.by)}</p>` : ""}${t.brief ? `<p style="margin:0 0 10px">${esc(t.brief)}</p>` : ""}
<p style="margin:0"><a href="${t.link}" style="color:#b01c38;font-weight:bold;font-size:16px">${t.go}</a></p></div>`).join("\n")}
<p style="margin:6px 0 30px"><a href="${all}" style="display:inline-block;padding:14px 26px;border-radius:999px;background:#17131a;color:#ffffff;font-weight:bold;font-size:16px;line-height:1.3;text-decoration:none">Read all thoughts</a></p>
<p style="margin:0 0 36px">${esc(e.from)}</p>
${thread("#c2213f")}${thread("#26357a")}${thread("#d9961a")}
<p style="margin:14px 0 0;color:#6b6470;font-size:13px">${why} <a href="${stop}" style="color:#6b6470">Unsubscribe</a></p>
</div></body></html>`,
  };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });
  const { kind, id } = await req.json().catch(() => ({}));
  if (!["weekly", "sync"].includes(kind) && (!["comment", "conversation"].includes(kind) || !Number.isSafeInteger(id))) return new Response("Bad request", { status: 400 });
  if (!env("BREVO_API_KEY") || !env("SENDER_EMAIL")) return new Response("Email is not set up", { status: 500 });
  const db = createClient(env("SUPABASE_URL"), secret, { auth: { persistSession: false } });

  if (kind === "sync") return new Response(await syncOptOuts(db));
  if (kind === "weekly") {
    await syncOptOuts(db);
    let sent = 0, refused = 0;
    while (!refused) { // after a refusal, stop and let the next run try again
      const { data, error } = await db.rpc("claim_weekly_emails", { p_max: 25 });
      if (error) { console.error(error); return new Response("Database error", { status: 500 }); }
      if (!data.length) break;
      // deno-lint-ignore no-explicit-any
      await Promise.all(data.map(async (e: any) => {
        const res = await send(weeklyMail(e)).catch((x) => new Response(String(x), { status: 599 }));
        if (res.ok) return void sent++;
        refused++; console.error(res.status, await res.text());
        await db.rpc("release_weekly_email", { p_weekly: e.weekly_id, p_email: e.to });
      }));
    }
    return new Response(`Sent ${sent}, refused ${refused}`);
  }

  const { data: c, error } = await db.rpc("claim_comment_email", { p_kind: kind, p_id: id });
  if (error) { console.error(error); return new Response("Database error", { status: 500 }); }
  if (!c) return new Response("Nothing to send");
  const did = kind === "conversation" ? "started a conversation" : c.reply ? "replied to a comment" : "commented";
  const link = `${site}/thought.html?id=${c.thought_id}`;
  const res = await send({
    sender: { name: "Deviate Society", email: env("SENDER_EMAIL") },
    to: [{ email: c.to }],
    subject: line(`${c.name} ${did}: ${c.about}`, 150),
    textContent: `${c.name} ${did} on "${c.about}":\n\n${c.body}\n\nRead and reply: ${link}`,
    htmlContent: `<p><b>${esc(c.name)}</b> ${did} on “${esc(c.about)}”:</p><p style="white-space:pre-line">${esc(c.body)}</p><p><a href="${link}">Read and reply</a></p>`,
  });
  if (!res.ok) { console.error(res.status, await res.text()); return new Response("Brevo refused the email", { status: 502 }); }
  return new Response("Sent");
});
