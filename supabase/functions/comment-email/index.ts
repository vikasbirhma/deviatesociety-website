// Emails Simeen about a new comment or patron conversation, through Brevo.
// Deploy in Supabase: Edge Functions > name it "comment-email" > paste this > turn OFF "Verify JWT".
// Secrets to add: BREVO_API_KEY, SENDER_EMAIL (an address verified in Brevo). Optional: SITE_URL.
//
// It is safe to leave open: it accepts only an id, and the database hands out each
// new comment once, so nobody can use it to send their own text or repeat an email.
import { createClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const secret = env("SUPABASE_SERVICE_ROLE_KEY") || JSON.parse(env("SUPABASE_SECRET_KEYS") || "{}").default;
const site = env("SITE_URL") || "https://vikasbirhma.github.io/deviatesociety-website";
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });
  const { kind, id } = await req.json().catch(() => ({}));
  if (!["comment", "conversation"].includes(kind) || !Number.isSafeInteger(id)) return new Response("Bad request", { status: 400 });
  const key = env("BREVO_API_KEY"), sender = env("SENDER_EMAIL");
  if (!key || !sender) return new Response("Email is not set up", { status: 500 });

  const db = createClient(env("SUPABASE_URL"), secret, { auth: { persistSession: false } });
  const { data: c, error } = await db.rpc("claim_comment_email", { p_kind: kind, p_id: id });
  if (error) { console.error(error); return new Response("Database error", { status: 500 }); }
  if (!c) return new Response("Nothing to send");

  const did = kind === "conversation" ? "started a conversation" : c.reply ? "replied to a comment" : "commented";
  const link = `${site}/thought.html?id=${c.thought_id}`;
  const res = await fetch("https://api.brevo.com/v3/smtp/email", {
    method: "POST",
    headers: { "api-key": key, "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({
      sender: { name: "Deviate Society", email: sender },
      to: [{ email: c.to }],
      subject: `${c.name} ${did}: ${c.about}`.replace(/\s+/g, " ").slice(0, 150),
      textContent: `${c.name} ${did} on "${c.about}":\n\n${c.body}\n\nRead and reply: ${link}`,
      htmlContent: `<p><b>${esc(c.name)}</b> ${did} on “${esc(c.about)}”:</p><p style="white-space:pre-line">${esc(c.body)}</p><p><a href="${link}">Read and reply</a></p>`,
    }),
  });
  if (!res.ok) { console.error(res.status, await res.text()); return new Response("Brevo refused the email", { status: 502 }); }
  return new Response("Sent");
});
