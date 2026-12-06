// "Moja licenca" (GET /licenca): a customer types the license key, sees the package, the expiry and
// the Mac it is active on, and can free it from a Mac that is gone. Self-contained, no external files.
export const LICENSE_PAGE = `<!DOCTYPE html>
<html lang="sr-Latn">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Moja licenca · eIsprava</title>
<style>
  :root {
    --bg: #f5f5f7; --card: #fff; --text: #1d1d1f; --muted: #6e6e73; --line: #e3e3e8;
    --accent: #3b5bdb; --accent-text: #fff; --danger: #d93025; --ok: #1e8e3e;
    --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
  }
  @media (prefers-color-scheme: dark) {
    :root { --bg: #111113; --card: #1c1c1f; --text: #f5f5f7; --muted: #a1a1a6; --line: #2e2e33; --accent: #5c7cfa; --danger: #ff6b5e; --ok: #4cc76a; }
  }
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; background: var(--bg); color: var(--text);
         font: 16px/1.5 system-ui, -apple-system, sans-serif; display: grid; place-items: start center; padding: 9vh 20px 40px; }
  main { width: 100%; max-width: 460px; }
  h1 { font-size: 30px; line-height: 1.1; letter-spacing: -0.02em; margin: 0 0 8px; }
  p.lead { color: var(--muted); margin: 0 0 28px; }
  .card { background: var(--card); border: 1px solid var(--line); border-radius: 14px; padding: 20px; }
  label { display: block; font-weight: 600; font-size: 14px; margin-bottom: 8px; }
  .row { display: flex; gap: 10px; }
  input { flex: 1; min-width: 0; font: 600 16px ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: 0.04em;
          padding: 11px 12px; border-radius: 10px; border: 1px solid var(--line); background: var(--bg); color: var(--text); text-transform: uppercase; }
  input:focus { outline: 2px solid var(--accent); outline-offset: 1px; }
  button { font: 600 15px system-ui, -apple-system, sans-serif; border: 0; border-radius: 10px; padding: 11px 16px; cursor: pointer;
           background: var(--accent); color: var(--accent-text); transition: transform 160ms var(--ease-out), opacity 160ms ease; }
  button:active { transform: scale(0.97); }
  button:disabled { opacity: 0.5; cursor: default; }
  button.quiet { background: transparent; color: var(--muted); padding: 11px 10px; }
  button.danger { background: var(--danger); }
  .error { color: var(--danger); font-size: 14px; margin: 10px 0 0; min-height: 1em; }
  #result { margin-top: 16px; display: none; }
  #result.show { display: block; animation: enter 220ms var(--ease-out); }
  @keyframes enter { from { opacity: 0; transform: translateY(6px); } }
  dl { display: grid; grid-template-columns: auto 1fr; gap: 8px 16px; margin: 0; }
  dt { color: var(--muted); }
  dd { margin: 0; font-weight: 500; }
  .expired { color: var(--danger); }
  h2 { font-size: 17px; margin: 0 0 12px; }
  .mac { margin-top: 18px; padding-top: 18px; border-top: 1px solid var(--line); }
  .note { color: var(--muted); font-size: 14px; margin: 12px 0 0; }
  .confirm { display: none; margin-top: 14px; padding: 14px; border-radius: 10px; background: var(--bg); }
  .confirm.show { display: block; animation: enter 200ms var(--ease-out); }
  .confirm p { margin: 0 0 12px; font-size: 14px; }
  .done { color: var(--ok); font-weight: 600; }
  footer { color: var(--muted); font-size: 13px; margin-top: 22px; }
  @media (prefers-reduced-motion: reduce) { #result.show, .confirm.show { animation: none; } button { transition: none; } }
</style>
</head>
<body>
<main>
  <h1>Moja licenca</h1>
  <p class="lead">eIsprava za Mac. Upišite licencni ključ iz mejla da vidite paket, rok važenja i računar na kom je ključ aktiviran.</p>

  <form class="card" id="form" autocomplete="off">
    <label for="key">Licencni ključ</label>
    <div class="row">
      <input id="key" name="key" placeholder="XXXXX-XXXXX-XXXXX-XXXXX" maxlength="23" spellcheck="false" required>
      <button id="show" type="submit">Prikaži</button>
    </div>
    <p class="error" id="error" role="alert"></p>
  </form>

  <section class="card" id="result" aria-live="polite">
    <h2>Licenca</h2>
    <dl>
      <dt>Paket</dt><dd id="pkg"></dd>
      <dt>Važi do</dt><dd id="until"></dd>
      <dt id="emailLabel">Email</dt><dd id="email"></dd>
    </dl>
    <div class="mac" id="macBox"></div>
  </section>

  <footer>Promena email adrese na licenci: pišite nam iz aplikacije, preko „Predlog ili poruka“.</footer>
</main>
<script>
  const $ = (id) => document.getElementById(id);
  const keyInput = $("key");
  let key = "";

  // XXXXX-XXXXX-XXXXX-XXXXX while typing or pasting
  keyInput.addEventListener("input", () => {
    const raw = keyInput.value.toUpperCase().replace(/[^A-Z0-9]/g, "").slice(0, 20);
    keyInput.value = raw.replace(/(.{5})(?=.)/g, "$1-");
  });

  async function call(path) {
    const r = await fetch("/licenca/" + path, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ key }) });
    const data = await r.json().catch(() => ({ ok: false, error: "Server trenutno ne odgovara. Pokušajte ponovo." }));
    if (!data.ok) throw new Error(data.error || "Nešto nije u redu. Pokušajte ponovo.");
    return data;
  }

  function text(el, value) { el.textContent = value; return el; }

  function render(d) {
    text($("pkg"), d.pkg);
    text($("until"), d.until + (d.expired ? " (istekla)" : "")).className = d.expired ? "expired" : "";
    $("email").hidden = $("emailLabel").hidden = !d.email;
    text($("email"), d.email);
    const box = $("macBox");
    box.replaceChildren();
    if (!d.mac) {
      const p = document.createElement("p");
      p.className = "note";
      p.style.margin = "0";
      p.textContent = "Ključ nije aktiviran ni na jednom računaru. Aktivirajte ga u aplikaciji: Podešavanja, pa Licenca.";
      box.append(p);
    } else {
      const h = text(document.createElement("h2"), "Aktiviran na računaru");
      const dl = document.createElement("dl");
      for (const [k, v] of [["Mac", d.mac.model], ["macOS", d.mac.os], ["Verzija aplikacije", d.mac.version], ["Poslednji put", d.mac.last]]) {
        if (!v) continue;
        dl.append(text(document.createElement("dt"), k), text(document.createElement("dd"), v));
      }
      const free = text(document.createElement("button"), "Oslobodi ključ sa ovog računara");
      free.type = "button";
      free.style.marginTop = "16px";
      const confirm = document.createElement("div");
      confirm.className = "confirm";
      const warn = text(document.createElement("p"), "Aplikacija na tom računaru prelazi na besplatnu verziju. Ključ zatim aktivirate na novom računaru. Ako je stari računar i dalje kod vas, jednostavnije je da u njegovoj aplikaciji izaberete „Odjavi ovaj računar“.");
      const yes = text(document.createElement("button"), "Oslobodi ključ");
      yes.type = "button"; yes.className = "danger";
      const no = text(document.createElement("button"), "Odustani");
      no.type = "button"; no.className = "quiet";
      confirm.append(warn, yes, no);
      free.onclick = () => { confirm.classList.add("show"); free.hidden = true; yes.focus(); };
      no.onclick = () => { confirm.classList.remove("show"); free.hidden = false; };
      yes.onclick = async () => {
        yes.disabled = no.disabled = true;
        try {
          await call("oslobodi");
          const done = text(document.createElement("p"), "Ključ je oslobođen. Aktivirajte ga u aplikaciji na novom računaru.");
          done.className = "done";
          box.replaceChildren(done);
        } catch (e) {
          text(warn, e.message); yes.disabled = no.disabled = false;
        }
      };
      box.append(h, dl, free, confirm);
    }
    $("result").classList.remove("show");
    void $("result").offsetWidth;   // restart the entrance for a second lookup
    $("result").classList.add("show");
  }

  $("form").addEventListener("submit", async (e) => {
    e.preventDefault();
    key = keyInput.value;
    text($("error"), "");
    $("show").disabled = true;
    try { render(await call("pregled")); }
    catch (err) { $("result").classList.remove("show"); text($("error"), err.message); }
    finally { $("show").disabled = false; }
  });
</script>
</body>
</html>`;
