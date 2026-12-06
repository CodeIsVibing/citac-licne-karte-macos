// Email with license keys after a purchase: one email, keys grouped by package,
// each group with what the package includes. Used by the payment flow (not built yet)
// and by the protected preview route, so the design can be checked in a real inbox.

// Page with the package descriptions; each package has its own section (#paket-licni, #paket-poslovni).
// TODO: the page does not exist yet (ROADMAP: stranica za kupovinu na QoC domenu).
export const PACKAGES_URL = "https://queenofcompass.com/eisprava/";

export const PACKAGES = {
  licni: {
    name: "Lični",
    price: 1990,
    color: "#2563eb",
    includes: [
      "Prijava na eUpravu jednim klikom",
      "Potpis dokumenata ličnom kartom, sa pečatom na stranici",
      "Provera potpisa u PDF-u",
      "Ugovori iz šablona",
      "Brojač PIN-a i podsetnik pred istek sertifikata",
    ],
  },
  poslovni: {
    name: "Poslovni",
    price: 5990,
    color: "#7c3aed",
    includes: [
      "Sve iz paketa Lični",
      "Štampa odmah po čitanju kartice",
      "Prijava gosta za eTurista",
      "Potpis više dokumenata odjednom",
      "Lista očitanih i izvoz u Excel",
      "Račun na firmu (eFaktura)",
    ],
  },
};

const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const rsd = (n) => n.toLocaleString("sr-Latn-RS") + " din";

/**
 * order: { app, number, date, validUntil, buyer, items: [{ pkg, keys: [..], discount }], total, invoice }
 * Returns { subject, html, plain }.
 */
export function licenseEmail(order) {
  const font = "-apple-system,BlinkMacSystemFont,'Segoe UI',Helvetica,Arial,sans-serif";
  const mono = "'SF Mono',Menlo,Consolas,monospace";

  const groups = order.items.map((item) => {
    const p = PACKAGES[item.pkg];
    const keys = item.keys.map((k, i) => `
            <tr>
              <td style="padding:10px 0;border-top:1px solid #eef0f3;color:#6b7280;font-size:13px;width:70px">Mac ${i + 1}</td>
              <td style="padding:10px 0;border-top:1px solid #eef0f3;font:600 17px/1.2 ${mono};letter-spacing:.06em;color:#111827">${esc(k)}</td>
            </tr>`).join("");
    return `
      <tr><td style="padding:0 28px 22px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid #e5e7eb;border-radius:12px;overflow:hidden">
          <tr><td style="padding:16px 18px 6px">
            <span style="display:inline-block;background:${p.color};color:#fff;font-size:12px;font-weight:700;letter-spacing:.04em;padding:4px 10px;border-radius:999px">PAKET ${esc(p.name.toUpperCase())}</span>
            <span style="color:#6b7280;font-size:13px;margin-left:8px">${item.keys.length} ${item.keys.length === 1 ? "ključ" : "ključa"} · ${item.keys.length === 1 ? "jedan računar" : item.keys.length + " računara"}</span>
          </td></tr>
          <tr><td style="padding:8px 18px 4px">
            <table role="presentation" width="100%" cellpadding="0" cellspacing="0">${keys}
            </table>
          </td></tr>
          <tr><td style="padding:6px 18px 16px">
            <a href="${PACKAGES_URL}#paket-${item.pkg}" style="display:inline-block;border:1px solid ${p.color};color:${p.color};text-decoration:none;font-size:13px;font-weight:600;padding:7px 14px;border-radius:8px">Šta sadrži paket ${esc(p.name)} →</a>
          </td></tr>
        </table>
      </td></tr>`;
  }).join("");

  const lines = order.items.map((item) => {
    const p = PACKAGES[item.pkg], gross = p.price * item.keys.length;
    const disc = item.discount ? Math.round(gross * item.discount / 100) : 0;
    return `
        <tr><td style="padding:6px 0;color:#374151;font-size:14px">${esc(p.name)} × ${item.keys.length}</td><td align="right" style="padding:6px 0;color:#374151;font-size:14px">${rsd(gross)}</td></tr>` +
      (disc ? `
        <tr><td style="padding:2px 0 6px;color:#059669;font-size:13px">Popust na količinu ${item.discount}%</td><td align="right" style="padding:2px 0 6px;color:#059669;font-size:13px">−${rsd(disc)}</td></tr>` : "");
  }).join("");

  const html = `<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>
<body style="margin:0;padding:0;background:#f5f5f7">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f5f5f7;padding:24px 12px;font-family:${font}">
  <tr><td align="center">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e5e7eb">
      <tr><td style="padding:28px 28px 8px">
        <div style="font-size:15px;font-weight:700;color:#2563eb;letter-spacing:.01em">${esc(order.app)}</div>
        <div style="font-size:26px;font-weight:700;color:#111827;margin-top:6px">Hvala na kupovini</div>
        <div style="font-size:15px;line-height:1.55;color:#4b5563;margin-top:8px">Vaši licencni ključevi su ispod. Svaki ključ važi za jedan računar, do <b>${esc(order.validUntil)}</b>${order.validUntil.endsWith(".") ? "" : "."}</div>
      </td></tr>
      <tr><td style="padding:18px 28px 22px">
        <div style="font-size:12px;font-weight:600;color:#6b7280;letter-spacing:.06em;text-transform:uppercase;margin-bottom:10px">Kako da aktivirate</div>
        <table role="presentation" cellpadding="0" cellspacing="0" style="font-size:14px;color:#374151;line-height:1.5">
          <tr><td style="padding:3px 10px 3px 0;color:#2563eb;font-weight:700;vertical-align:top">1</td><td style="padding:3px 0">Otvorite aplikaciju na računaru.</td></tr>
          <tr><td style="padding:3px 10px 3px 0;color:#2563eb;font-weight:700;vertical-align:top">2</td><td style="padding:3px 0">U meniju izaberite <b>Licenca</b>.</td></tr>
          <tr><td style="padding:3px 10px 3px 0;color:#2563eb;font-weight:700;vertical-align:top">3</td><td style="padding:3px 0">Nalepite jedan ključ. Na svaki računar ide drugi ključ.</td></tr>
        </table>
      </td></tr>${groups}
      <tr><td style="padding:0 28px 24px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f9fafb;border-radius:12px;padding:14px 18px">
          <tr><td colspan="2" style="padding:0 0 6px;font-size:12px;font-weight:600;color:#6b7280;letter-spacing:.06em;text-transform:uppercase">Porudžbina ${esc(order.number)} · ${esc(order.date)}</td></tr>${lines}
          <tr><td style="padding:10px 0 0;border-top:1px solid #e5e7eb;color:#111827;font-size:15px;font-weight:700">Ukupno plaćeno</td><td align="right" style="padding:10px 0 0;border-top:1px solid #e5e7eb;color:#111827;font-size:15px;font-weight:700">${rsd(order.total)}</td></tr>
        </table>
        <div style="font-size:13px;color:#6b7280;line-height:1.5;margin-top:12px">${esc(order.invoice)}</div>
      </td></tr>
      <tr><td style="padding:18px 28px 26px;border-top:1px solid #eef0f3;font-size:13px;color:#6b7280;line-height:1.55">
        Pretplata se obnavlja svake godine. Možete je otkazati u bilo kom trenutku, a ključevi rade do kraja plaćenog perioda.<br>
        Pitanja i predlozi: odgovorite na ovaj email ili pišite iz aplikacije (Predlog ili poruka).
      </td></tr>
    </table>
    <div style="font-size:11px;color:#9ca3af;margin-top:14px;line-height:1.5">${esc(order.seller)}</div>
  </td></tr>
</table>
</body></html>`;

  const plain = [
    `${order.app}: Hvala na kupovini`, "",
    `Vaši licencni ključevi. Svaki ključ važi za jedan računar, do ${order.validUntil}${order.validUntil.endsWith(".") ? "" : "."}`, "",
    "Kako da aktivirate: otvorite aplikaciju, u meniju izaberite Licenca i nalepite jedan ključ.", "",
    ...order.items.flatMap((item) => [
      `PAKET ${PACKAGES[item.pkg].name.toUpperCase()}`,
      ...item.keys.map((k, i) => `Mac ${i + 1}: ${k}`),
      `Šta sadrži paket: ${PACKAGES_URL}#paket-${item.pkg}`, "",
    ]),
    `Porudžbina ${order.number}, ${order.date}. Ukupno plaćeno: ${rsd(order.total)}.`,
    order.invoice, "", order.seller,
  ].join("\n");

  return { subject: `${order.app} · Vaši licencni ključevi`, html, plain };
}
