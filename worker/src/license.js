// Licenses and the 30-day trial.
// The app identifies a Mac by a hash of its hardware id ("mac"); nothing personal is stored.
// Every answer carries a token signed with Ed25519 (secret LICENSE_PRIVATE_KEY, PKCS#8 base64);
// the app checks it with the public key built into it, so it keeps working offline.
// KV (LICENSES): "mac:<id>" -> { first, last, version, os, model, key }  and  "key:<KEY>" -> { pkg, until, email, order, mac }.
// Device data (Mac model, macOS, app version) is kept so trials can be counted and reviewed (/licenca/uredjaji);
// it is also the KV metadata, so the review lists every Mac without reading each entry.
import { licenseEmail, PACKAGES } from "./license-email.js";

const DAY = 86400000;
export const PAGE = "https://citac-licne-karte-kontakt.akl-okidac.workers.dev/licenca";
const KEY_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

export const newKey = () => Array.from({ length: 4 }, () =>
  Array.from(crypto.getRandomValues(new Uint8Array(5)), (b) => KEY_ALPHABET[b % 32]).join("")).join("-");

const normKey = (k) => String(k || "").toUpperCase().replace(/[^A-Z0-9]/g, "").replace(/(.{5})(?=.)/g, "$1-");
const validMac = (m) => /^[a-f0-9]{16,64}$/.test(String(m || ""));

const b64url = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

async function sign(env, payload) {
  const der = Uint8Array.from(atob(env.LICENSE_PRIVATE_KEY), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "Ed25519" }, false, ["sign"]);
  const body = new TextEncoder().encode(JSON.stringify(payload));
  const sig = new Uint8Array(await crypto.subtle.sign({ name: "Ed25519" }, key, body));
  return b64url(body) + "." + b64url(sig);
}

const short = (s) => String(s || "").replace(/[\r\n]+/g, " ").trim().slice(0, 80);

// Trial start for this Mac (first time the server saw it) and the license bound to it, if any.
// Every call also records when the Mac was last seen and what it runs.
async function token(env, mac, keyName, info = {}) {
  const seen = (await env.LICENSES.get("mac:" + mac, "json")) || { first: Date.now() };
  const p = { mac, trialStart: Math.floor(seen.first / 1000), issued: Math.floor(Date.now() / 1000) };
  let pkg = "";
  if (keyName) {
    const lic = await env.LICENSES.get("key:" + keyName, "json");
    if (lic && lic.mac === mac) {
      Object.assign(p, { key: keyName, pkg: lic.pkg, until: Math.floor(lic.until / 1000) });
      pkg = lic.pkg;
    }
  }
  const rec = { first: seen.first, last: Date.now(), version: short(info.version) || seen.version || "",
                os: short(info.os) || seen.os || "", model: short(info.model) || seen.model || "", key: p.key || "", pkg };
  await env.LICENSES.put("mac:" + mac, JSON.stringify(rec), { metadata: rec });
  return sign(env, p);
}

const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });

export async function handleLicense(req, env, path) {
  if (path === "/licenca/izdaj") return issue(req, env);
  if (path === "/licenca/uredjaji") return devices(req, env);
  const ip = req.headers.get("cf-connecting-ip") || "unknown";
  if (path !== "/licenca/stanje") {
    const { success } = await env.LIMIT.limit({ key: "lic:" + ip });
    if (!success) return json({ ok: false, error: "Previše pokušaja. Pokušajte ponovo za minut." }, 429);
  }
  let m;
  try { m = await req.json(); } catch { return json({ ok: false, error: "Neispravan zahtev." }, 400); }
  // Customer page (GET /licenca): the key itself is the proof of ownership, as in the app
  if (path === "/licenca/pregled" || path === "/licenca/oslobodi") return customer(env, path, normKey(m.key));
  if (!validMac(m.mac)) return json({ ok: false, error: "Neispravan zahtev." }, 400);
  const key = normKey(m.key);

  const info = { version: m.version, os: m.os, model: m.model };
  if (path === "/licenca/stanje") return json({ ok: true, token: await token(env, m.mac, key, info) });

  const lic = key && await env.LICENSES.get("key:" + key, "json");
  if (path === "/licenca/aktiviraj") {
    if (!lic) return json({ ok: false, error: "Ključ ne postoji. Proverite da li je prepisan tačno." }, 404);
    if (lic.until < Date.now()) return json({ ok: false, error: "Ključ je istekao. Obnovite pretplatu." }, 410);
    if (lic.mac && lic.mac !== m.mac) {
      return json({ ok: false, error: `Ključ je već aktiviran na drugom računaru. Na tom računaru izaberite „Odjavi ovaj računar“. Ako taj računar više ne koristite, ključ oslobodite na stranici ${PAGE}.` }, 409);
    }
    lic.mac = m.mac;
    lic.activated = Date.now();
    await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    return json({ ok: true, token: await token(env, m.mac, key, info) });
  }
  if (path === "/licenca/obrisi") return removed(env, m.mac, key, lic, info);
  if (path === "/licenca/odjavi") {
    if (lic && lic.mac === m.mac) {
      delete lic.mac;
      await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    }
    return json({ ok: true, token: await token(env, m.mac, null, info) });
  }
  return new Response("Not found", { status: 404 });
}

// "Moja licenca": what a key is, where it is active, and freeing it from a Mac that is gone
// (sold, broken, stolen), where "Odjavi ovaj Mac" can no longer be clicked. Nothing else changes here.
async function customer(env, path, key) {
  const lic = key && await env.LICENSES.get("key:" + key, "json");
  if (!lic) return json({ ok: false, error: "Ključ ne postoji. Proverite da li je prepisan tačno." }, 404);
  const day = (t) => new Date(t).toLocaleDateString("sr-Latn-RS", { timeZone: "Europe/Belgrade", day: "numeric", month: "long", year: "numeric" });
  if (path === "/licenca/oslobodi") {
    if (!lic.mac) return json({ ok: false, error: "Ključ nije aktiviran ni na jednom računaru." }, 409);
    const mac = lic.mac;
    delete lic.mac;
    lic.freed = Date.now();
    await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    try {
      await env.sendMail({
        subject: `${env.APP} · Ključ oslobođen preko stranice (Mac ${mac.slice(0, 8)})`,
        plain: `Ključ ${key} (paket ${PACKAGES[lic.pkg]?.name || lic.pkg}, ${lic.email || "email nije upisan"}) oslobođen je sa Mac-a ${mac.slice(0, 8)} preko stranice Moja licenca.`,
        html: `<p style="font:14px system-ui">Ključ <b>${key}</b> (paket ${PACKAGES[lic.pkg]?.name || lic.pkg}) oslobođen je sa Mac-a ${mac.slice(0, 8)} preko stranice Moja licenca.</p>`,
      });
    } catch { /* freeing must not depend on the email */ }
    return json({ ok: true });
  }
  const seen = lic.mac ? (await env.LICENSES.get("mac:" + lic.mac, "json")) || {} : null;
  const [user, domain] = String(lic.email || "").split("@");
  return json({
    ok: true,
    pkg: PACKAGES[lic.pkg]?.name || lic.pkg,
    until: day(lic.until),
    expired: lic.until < Date.now(),
    email: domain ? user.slice(0, 2) + "•••@" + domain : "",
    mac: seen && { model: seen.model || "Mac", os: seen.os || "", version: seen.version || "", last: seen.last ? day(seen.last) : "" },
  });
}

// The app was removed from a Mac (Podešavanja > Ukloni aplikaciju). Frees the key bound to it,
// marks the Mac as removed and emails us. The trial start ("first") stays, so a reinstall gets no new trial.
async function removed(env, mac, key, lic, info) {
  const seen = (await env.LICENSES.get("mac:" + mac, "json")) || { first: Date.now() };
  let freed = null;
  if (lic && lic.mac === mac) {
    delete lic.mac;
    await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    freed = lic;
  }
  const rec = { ...seen, last: Date.now(), removed: Date.now(), key: "", pkg: "",
                version: short(info.version) || seen.version || "", os: short(info.os) || seen.os || "", model: short(info.model) || seen.model || "" };
  await env.LICENSES.put("mac:" + mac, JSON.stringify(rec), { metadata: rec });
  const when = (t) => new Date(t).toLocaleString("sr-Latn-RS", { timeZone: "Europe/Belgrade", dateStyle: "long", timeStyle: "short" });
  const rows = [
    ["Oznaka Mac-a", mac.slice(0, 8)],
    ["Mac", rec.model || "-"],
    ["macOS", rec.os || "-"],
    ["Verzija aplikacije", rec.version || "-"],
    ["Prvo pokretanje", when(rec.first)],
    ["Uklonjena", when(rec.removed)],
    ["Licenca", freed ? `${key} (paket ${PACKAGES[freed.pkg]?.name || freed.pkg}), oslobođena` : "nije bila aktivirana"],
    ["Vlasnik licence", freed ? (freed.email || "email nije upisan") : "-"],
  ];
  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);
  try {
    await env.sendMail({
      subject: `${env.APP} · Aplikacija uklonjena sa Mac-a ${mac.slice(0, 8)}`,
      plain: ["APLIKACIJA UKLONJENA", "", ...rows.map(([k, v]) => `${k}: ${v}`)].join("\n"),
      html: `<p style="font:600 16px system-ui">Aplikacija uklonjena</p><table style="font:14px system-ui;border-collapse:collapse">${
        rows.map(([k, v]) => `<tr><td style="color:#666;padding:3px 14px 3px 0">${esc(k)}</td><td>${esc(v)}</td></tr>`).join("")}</table>`,
    });
  } catch { /* the removal itself is recorded; a failed email must not block it */ }
  return json({ ok: true });
}

// Every Mac that started the app: trial start, last seen, model, macOS, version, package. Needs ADMIN_KEY.
// Sorted by first day; "trial" is "u toku" for the first 30 days, then "istekla" unless a package is active.
async function devices(req, env) {
  if (!env.ADMIN_KEY || req.headers.get("x-admin-key") !== env.ADMIN_KEY) return new Response("Not found", { status: 404 });
  const rows = [];
  let cursor;
  do {
    const page = await env.LICENSES.list({ prefix: "mac:", cursor });
    for (const k of page.keys) {
      const m = k.metadata || {};
      const day = (t) => t ? new Date(t).toISOString().slice(0, 10) : "";
      rows.push({ mac: k.name.slice(4, 12), first: day(m.first), last: day(m.last), model: m.model || "", os: m.os || "",
                  version: m.version || "", pkg: m.pkg || "", removed: day(m.removed),
                  trial: m.pkg ? "paket" : (Date.now() - (m.first || 0) < 30 * DAY ? "u toku" : "istekla") });
    }
    cursor = page.list_complete ? null : page.cursor;
  } while (cursor);
  rows.sort((a, b) => a.first.localeCompare(b.first));
  const count = (v) => rows.filter((r) => r.trial === v).length;
  return json({ ok: true, total: rows.length, trialActive: count("u toku"), trialExpired: count("istekla"), licensed: count("paket"), devices: rows });
}

// Issues keys (until the payment flow exists). Needs the ADMIN_KEY secret.
// Body: { pkg: "licni" | "poslovni", count, months = 12, email, order, send }.
// With send: true the license email goes to the owner's address (TO), to check it end to end.
async function issue(req, env) {
  if (!env.ADMIN_KEY || req.headers.get("x-admin-key") !== env.ADMIN_KEY) return new Response("Not found", { status: 404 });
  const m = await req.json().catch(() => ({}));
  if (!PACKAGES[m.pkg]) return json({ ok: false, error: "pkg: licni ili poslovni" }, 400);
  const count = Math.min(Math.max(parseInt(m.count) || 1, 1), 100);
  const until = new Date();
  until.setMonth(until.getMonth() + (parseInt(m.months) || 12));
  const keys = [];
  for (let i = 0; i < count; i++) {
    const k = newKey();
    await env.LICENSES.put("key:" + k, JSON.stringify({ pkg: m.pkg, until: until.getTime(), email: m.email || "", order: m.order || "", created: Date.now() }));
    keys.push(k);
  }
  if (m.send) {
    const d = (x) => x.toLocaleDateString("sr-Latn-RS", { timeZone: "Europe/Belgrade" });
    const discount = m.pkg === "poslovni" ? (count >= 10 ? 30 : count >= 5 ? 20 : count >= 3 ? 10 : 0) : 0;
    const total = Math.round(PACKAGES[m.pkg].price * count * (100 - discount) / 100);
    await env.sendMail(licenseEmail({
      app: env.APP, number: m.order || "TEST", date: d(new Date()), validUntil: d(until),
      items: [{ pkg: m.pkg, keys, discount }], total,
      invoice: "Probni ključevi, bez računa.", seller: "Prodavac: Queen of Compass",
    }));
  }
  return json({ ok: true, keys, until: until.toISOString() });
}
