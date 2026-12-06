// Contact form and reader reports from the Mac app, delivered by email.
// The destination address is a secret (TO), never part of this public repository.
import { EmailMessage } from "cloudflare:email";
import { licenseEmail } from "./license-email.js";
import { handleLicense } from "./license.js";
import { LICENSE_PAGE } from "./license-page.js";

const MAX_BODY = 20000;
// Name in the subject and header; change here when the app gets its final name.
const APP = "eIsprava";
const KINDS = {
  message: { label: "Poruka", color: "#2563eb" },
  report: { label: "Izveštaj o čitaču", color: "#d97706" },
  auto: { label: "Automatski izveštaj", color: "#7c3aed" },
};

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (req.method === "POST" && url.pathname === "/licenca-pregled") return previewLicense(req, env);
    if (req.method === "GET" && (url.pathname === "/licenca" || url.pathname === "/licenca/")) {
      return new Response(LICENSE_PAGE, { headers: { "content-type": "text/html; charset=utf-8", "x-frame-options": "DENY" } });
    }
    if (req.method === "POST" && url.pathname.startsWith("/licenca/")) {
      const sendMail = (mail) => env.MAIL.send(new EmailMessage(env.FROM, env.TO,
        mime({ from: env.FROM, to: env.TO, replyTo: "", subject: mail.subject, plain: mail.plain, html: mail.html })));
      return handleLicense(req, { ...env, APP, sendMail }, url.pathname);
    }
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
    const kind = KINDS[m.kind] || KINDS.message;
    const one = (s) => String(s || "").replace(/[\r\n]+/g, " ").trim().slice(0, 120);
    const when = new Date().toLocaleString("sr-Latn-RS", { timeZone: "Europe/Belgrade", dateStyle: "long", timeStyle: "short" });

    const info = [
      ["Od", reply || "Adresa za odgovor nije ostavljena"],
      ["Oznaka instalacije", one(m.install) || "-"],
      ["Verzija aplikacije", one(m.version) || "-"],
      ["macOS", one(m.os) || "-"],
      ["Mac", one(m.model) || "-"],
      ["Primljeno", when],
    ];
    const details = m.details ? String(m.details).slice(0, 8000) : "";
    // Short and personal: "eIsprava · Poruka od kupac" (the part of the email before @, else the installation id)
    const who = reply ? reply.split("@")[0] : `instalacije ${one(m.install) || "nepoznate"}`;
    const subject = `${APP} · ${kind.label} od ${who}`;

    const plain = [
      kind.label.toUpperCase(), "", text, "",
      ...info.map(([k, v]) => `${k}: ${v}`),
      ...(details ? ["", "TEHNIČKI PODACI", details] : []),
    ].join("\n");

    const raw = mime({ from: env.FROM, to: env.TO, replyTo: reply, subject, plain, html: html(kind, text, info, details) });
    try {
      await env.MAIL.send(new EmailMessage(env.FROM, env.TO, raw));
    } catch (e) {
      return json({ ok: false, error: "Slanje nije uspelo. Pokušajte kasnije.", detail: String((e && e.message) || e) }, 502);
    }
    return json({ ok: true });
  },
};

// Sends a sample license email to the owner (TO), to check the design. Needs the PREVIEW_KEY secret.
async function previewLicense(req, env) {
  if (!env.PREVIEW_KEY || req.headers.get("x-preview-key") !== env.PREVIEW_KEY) return new Response("Not found", { status: 404 });
  const key = () => Array.from({ length: 4 }, () =>
    Array.from(crypto.getRandomValues(new Uint8Array(4)), (b) => "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"[b % 32]).join("")).join("-");
  const now = new Date(), next = new Date(now); next.setFullYear(now.getFullYear() + 1);
  const d = (x) => x.toLocaleDateString("sr-Latn-RS", { timeZone: "Europe/Belgrade" });
  const mail = licenseEmail({
    app: APP, number: "2026-0001", date: d(now), validUntil: d(next),
    items: [{ pkg: "poslovni", keys: [key(), key(), key()], discount: 10 }, { pkg: "licni", keys: [key()] }],
    total: Math.round(5990 * 3 * 0.9) + 1990,
    invoice: "Fiskalni račun je u prilogu ove poruke. Za firme je eFaktura poslata preko SEF-a.",
    seller: "Prodavac: Queen of Compass · PIB ________ · Leskovac, Srbija",
  });
  const raw = mime({ from: env.FROM, to: env.TO, replyTo: "", subject: mail.subject, plain: mail.plain, html: mail.html });
  await env.MAIL.send(new EmailMessage(env.FROM, env.TO, raw));
  return json({ ok: true });
}

function json(o, status = 200) {
  return new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });
}

const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

// Table layout and inline styles: what mail apps (Gmail, Apple Mail, Outlook) render reliably.
function html(kind, text, info, details) {
  const font = "-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif";
  const rows = info.map(([k, v]) => `
        <tr>
          <td style="padding:7px 0;color:#6b7280;font-size:13px;width:150px;vertical-align:top">${esc(k)}</td>
          <td style="padding:7px 0;color:#111827;font-size:13px;vertical-align:top">${esc(v)}</td>
        </tr>`).join("");
  const tech = details ? `
      <tr><td style="padding:0 28px 28px">
        <div style="font-size:12px;font-weight:600;color:#6b7280;letter-spacing:.06em;text-transform:uppercase;margin:0 0 8px">Tehnički podaci</div>
        <pre style="margin:0;padding:14px;background:#f3f4f6;border-radius:8px;font:12px/1.5 Menlo,Consolas,monospace;color:#374151;white-space:pre-wrap;word-break:break-word">${esc(details)}</pre>
      </td></tr>` : "";
  return `<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>
<body style="margin:0;padding:0;background:#f5f5f7">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f5f5f7;padding:24px 12px;font-family:${font}">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border-radius:14px;overflow:hidden;border:1px solid #e5e7eb">
      <tr><td style="height:5px;background:${kind.color};font-size:0;line-height:0">&nbsp;</td></tr>
      <tr><td style="padding:24px 28px 6px">
        <div style="font-size:14px;font-weight:700;color:#6b7280;letter-spacing:.01em">${esc(APP)}</div>
        <div style="font-size:22px;font-weight:700;color:#111827;margin-top:4px">${esc(kind.label)}</div>
      </td></tr>
      <tr><td style="padding:16px 28px 24px">
        <div style="font-size:16px;line-height:1.6;color:#111827;white-space:pre-wrap;word-break:break-word;border-left:3px solid ${kind.color};padding:2px 0 2px 14px">${esc(text)}</div>
      </td></tr>
      <tr><td style="padding:0 28px 20px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-top:1px solid #e5e7eb;padding-top:8px">${rows}
        </table>
      </td></tr>${tech}
    </table>
    <div style="font-size:11px;color:#9ca3af;margin-top:14px">Poslato iz aplikacije ${esc(APP)}. Odgovor ide pošiljaocu (Reply).</div>
  </td></tr>
</table>
</body></html>`;
}

function b64(s) {
  const bytes = new TextEncoder().encode(s);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/.{1,76}/g, "$&\r\n");
}

const word = (s) => `=?UTF-8?B?${b64(s).replace(/\r\n/g, "")}?=`;

// multipart/alternative: plain text and HTML, both UTF-8; Email Routing requires a Message-ID.
function mime({ from, to, replyTo, subject, plain, html }) {
  const boundary = "b" + crypto.randomUUID().replace(/-/g, "");
  const headers = [
    `From: ${word(APP)} <${from}>`,
    `To: <${to}>`,
    `Subject: ${word(subject)}`,
    `Message-ID: <${crypto.randomUUID()}@${from.split("@")[1]}>`,
    `Date: ${new Date().toUTCString()}`,
    "MIME-Version: 1.0",
    `Content-Type: multipart/alternative; boundary="${boundary}"`,
  ];
  if (replyTo) headers.push(`Reply-To: <${replyTo}>`);
  const part = (type, content) => [
    `--${boundary}`, `Content-Type: ${type}; charset=utf-8`, "Content-Transfer-Encoding: base64", "", b64(content),
  ].join("\r\n");
  return headers.join("\r\n") + "\r\n\r\n" + part("text/plain", plain) + "\r\n" + part("text/html", html) + `\r\n--${boundary}--\r\n`;
}
