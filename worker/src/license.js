// Licenses and the 30-day trial.
// The app identifies a Mac by a hash of its hardware id ("mac"); nothing personal is stored.
// Every answer carries a token signed with Ed25519 (secret LICENSE_PRIVATE_KEY, PKCS#8 base64);
// the app checks it with the public key built into it, so it keeps working offline.
// KV (LICENSES): "mac:<id>" -> { first }  and  "key:<KEY>" -> { pkg, until, email, order, mac }.
import { licenseEmail, PACKAGES } from "./license-email.js";

const DAY = 86400000;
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

// Trial start for this Mac (first time the server saw it) and the license bound to it, if any.
async function token(env, mac, keyName) {
  let seen = await env.LICENSES.get("mac:" + mac, "json");
  if (!seen) {
    seen = { first: Date.now() };
    await env.LICENSES.put("mac:" + mac, JSON.stringify(seen));
  }
  const p = { mac, trialStart: Math.floor(seen.first / 1000), issued: Math.floor(Date.now() / 1000) };
  if (keyName) {
    const lic = await env.LICENSES.get("key:" + keyName, "json");
    if (lic && lic.mac === mac) Object.assign(p, { key: keyName, pkg: lic.pkg, until: Math.floor(lic.until / 1000) });
  }
  return sign(env, p);
}

const json = (o, status = 200) => new Response(JSON.stringify(o), { status, headers: { "content-type": "application/json; charset=utf-8" } });

export async function handleLicense(req, env, path) {
  if (path === "/licenca/izdaj") return issue(req, env);
  const ip = req.headers.get("cf-connecting-ip") || "unknown";
  if (path !== "/licenca/stanje") {
    const { success } = await env.LIMIT.limit({ key: "lic:" + ip });
    if (!success) return json({ ok: false, error: "Previše pokušaja. Pokušajte ponovo za minut." }, 429);
  }
  let m;
  try { m = await req.json(); } catch { return json({ ok: false, error: "Neispravan zahtev." }, 400); }
  if (!validMac(m.mac)) return json({ ok: false, error: "Neispravan zahtev." }, 400);
  const key = normKey(m.key);

  if (path === "/licenca/stanje") return json({ ok: true, token: await token(env, m.mac, key) });

  const lic = key && await env.LICENSES.get("key:" + key, "json");
  if (path === "/licenca/aktiviraj") {
    if (!lic) return json({ ok: false, error: "Ključ ne postoji. Proverite da li je prepisan tačno." }, 404);
    if (lic.until < Date.now()) return json({ ok: false, error: "Ključ je istekao. Obnovite pretplatu." }, 410);
    if (lic.mac && lic.mac !== m.mac) {
      return json({ ok: false, error: "Ključ je već aktiviran na drugom Mac-u. Na tom Mac-u izaberite „Odjavi ovaj Mac“, pa ga aktivirajte ovde." }, 409);
    }
    lic.mac = m.mac;
    lic.activated = Date.now();
    await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    return json({ ok: true, token: await token(env, m.mac, key) });
  }
  if (path === "/licenca/odjavi") {
    if (lic && lic.mac === m.mac) {
      delete lic.mac;
      await env.LICENSES.put("key:" + key, JSON.stringify(lic));
    }
    return json({ ok: true, token: await token(env, m.mac, null) });
  }
  return new Response("Not found", { status: 404 });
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
