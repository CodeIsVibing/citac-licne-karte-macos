// Contact form and reader reports from the Mac app, delivered by email.
// The destination address is a secret (TO), never part of this public repository.
import { EmailMessage } from "cloudflare:email";

const MAX_BODY = 20000;

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (req.method !== "POST" || url.pathname !== "/poruka") return new Response("Not found", { status: 404 });

    const ip = req.headers.get("cf-connecting-ip") || "unknown";
    const { success } = await env.LIMIT.limit({ key: ip });
    if (!success) return json({ ok: false, error: "Previše poruka za kratko vreme. Pokušajte ponovo za minut." }, 429);

    const body = await req.text();
    if (body.length > MAX_BODY) return json({ ok: false, error: "Poruka je preduga." }, 413);
    let m;
    try { m = JSON.parse(body); } catch { return json({ ok: false, error: "Neispravan zahtev." }, 400); }

    const text = String(m.text || "").slice(0, 10000).trim();
    if (!text) return json({ ok: false, error: "Poruka je prazna." }, 400);
    const reply = /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(m.email || "") ? m.email : "";
    const kind = m.kind === "report" ? "Izveštaj o čitaču ili kartici" : "Poruka";
    const clean = (s) => String(s || "-").replace(/[\r\n]+/g, " ").slice(0, 120);

    const lines = [
      text, "", "---",
      `Vrsta: ${kind}`,
      `Verzija aplikacije: ${clean(m.version)}`,
      `macOS: ${clean(m.os)}`,
      `Mac: ${clean(m.model)}`,
      `Oznaka instalacije: ${clean(m.install)}`,
      reply ? `Odgovor na: ${reply}` : "Adresa za odgovor nije ostavljena",
    ];
    if (m.details) lines.push("", "Tehnički podaci:", String(m.details).slice(0, 8000));

    const raw = mime({
      from: env.FROM, to: env.TO, replyTo: reply,
      subject: `[Čitač] ${kind}${m.version ? " v" + clean(m.version) : ""}`,
      text: lines.join("\n"),
    });
    try {
      await env.MAIL.send(new EmailMessage(env.FROM, env.TO, raw));
    } catch (e) {
      return json({ ok: false, error: "Slanje nije uspelo. Pokušajte kasnije.", detail: String(e && e.message || e) }, 502);
    }
    return json({ ok: true });
  },
};

function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });
}

function b64(s) {
  const bytes = new TextEncoder().encode(s);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

// Plain-text UTF-8 message; Email Routing requires a Message-ID.
function mime({ from, to, replyTo, subject, text }) {
  const headers = [
    `From: "Čitač lične karte" <${from}>`.replace("Čitač lične karte", `=?UTF-8?B?${b64("Čitač lične karte")}?=`),
    `To: <${to}>`,
    `Subject: =?UTF-8?B?${b64(subject)}?=`,
    `Message-ID: <${crypto.randomUUID()}@${from.split("@")[1]}>`,
    `Date: ${new Date().toUTCString()}`,
    "MIME-Version: 1.0",
    "Content-Type: text/plain; charset=utf-8",
    "Content-Transfer-Encoding: base64",
  ];
  if (replyTo) headers.push(`Reply-To: <${replyTo}>`);
  const body = b64(text).replace(/.{1,76}/g, "$&\r\n");
  return headers.join("\r\n") + "\r\n\r\n" + body;
}
