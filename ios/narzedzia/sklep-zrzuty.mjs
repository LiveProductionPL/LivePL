// Wgrywa zrzuty z zrzuty-sklep.sh (artefakt „sklep-N” z GitHuba) do App Store Connect, wersja w przygotowaniu, język polski.
// Zastępuje zrzuty, które już tam są, a przy TVML usuwa też stare zestawy z 2019 (inne rozmiary iPhone'a i iPada).
//
//   node ios/narzedzia/sklep-zrzuty.mjs <AuthKey klucza Admin> <Issuer ID> <folder ze zrzutami> [przedrostek …]
//
// W folderze: iphone-69/*.png (1320×2868) i ipad-13/*.png (2064×2752); pliki livepl-* idą do LivePL, poczta-* do Poczty LivePL,
// connect-* do LivePL Connect, tvml-* do TVML, gry-* do Pracowni Gier. Aplikację bez zrzutów w folderze pomija (jej zrzuty w App Store zostają).
// Z przedrostkami (np. tvml-) wgrywa tylko te aplikacje.

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const [plikKlucza, issuerId, folder, ...wybrane] = process.argv.slice(2);
if (!plikKlucza || !issuerId || !folder) { console.error('Użycie: node ios/narzedzia/sklep-zrzuty.mjs <AuthKey_XXXX.p8> <Issuer ID> <folder>'); process.exit(2); }
const keyId = path.basename(plikKlucza).replace(/^AuthKey_/, '').replace(/\.p8$/, '');
const kluczApi = fs.readFileSync(plikKlucza, 'utf8');
const b64url = (b) => Buffer.from(b).toString('base64url');
function token() {
  const t = Math.floor(Date.now() / 1000);
  const d = b64url(JSON.stringify({ alg: 'ES256', kid: keyId, typ: 'JWT' })) + '.' + b64url(JSON.stringify({ iss: issuerId, iat: t, exp: t + 900, aud: 'appstoreconnect-v1' }));
  return d + '.' + b64url(crypto.sign('sha256', Buffer.from(d), { key: kluczApi, dsaEncoding: 'ieee-p1363' }));
}
async function api(metoda, sciezka, cialo) {
  const odp = await fetch('https://api.appstoreconnect.apple.com' + sciezka, {
    method: metoda, headers: { Authorization: 'Bearer ' + token(), 'Content-Type': 'application/json' }, body: cialo ? JSON.stringify(cialo) : undefined
  });
  if (odp.status === 204) return null;
  const j = await odp.json().catch(() => ({}));
  if (!odp.ok) throw new Error(`${metoda} ${sciezka.split('?')[0]} → ${odp.status} ${(j.errors || []).map((e) => e.detail || e.title).join('; ')}`);
  return j;
}

const APLIKACJE = { 'eu.livepl.przegladarka': 'livepl-', 'eu.livepl.poczta': 'poczta-', 'eu.livepl.connect': 'connect-', 'com.LiveProduction.TVML': 'tvml-', 'eu.livepl.gry': 'gry-' };
const URZADZENIA = { 'iphone-69': 'APP_IPHONE_67', 'ipad-13': 'APP_IPAD_PRO_3GEN_129' };
// rodzaj ekranu w App Store Connect według rozmiaru pliku (symulator nie zawsze jest najnowszym modelem);
// Apple przyjmuje iPhone 6,9″ albo 6,5″ jako wymagany zestaw
const WEDLUG_ROZMIARU = {
  '1320x2868': 'APP_IPHONE_67', '1290x2796': 'APP_IPHONE_67',
  '1284x2778': 'APP_IPHONE_65', '1242x2688': 'APP_IPHONE_65',
  '2064x2752': 'APP_IPAD_PRO_3GEN_129', '2048x2732': 'APP_IPAD_PRO_3GEN_129'
};
const rozmiar = (dane) => `${dane.readUInt32BE(16)}x${dane.readUInt32BE(20)}`;

const rodzina = (typ) => (typ.includes('IPAD') ? 'ipad' : typ.includes('IPHONE') ? 'iphone' : typ);

for (const [bundle, przedrostek] of Object.entries(APLIKACJE)) {
  if (wybrane.length && !wybrane.includes(przedrostek)) continue;
  const app = (await api('GET', `/v1/apps?filter[bundleId]=${bundle}`)).data[0];
  if (!app) { console.log(`${bundle}: brak aplikacji w App Store Connect`); continue; }
  const wersja = (await api('GET', `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS`)).data.find((v) => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
  if (!wersja) { console.log(`${bundle}: brak wersji w przygotowaniu`); continue; }
  const lok = (await api('GET', `/v1/appStoreVersions/${wersja.id}/appStoreVersionLocalizations`)).data.find((l) => l.attributes.locale.startsWith('pl'));
  const zestawy = (await api('GET', `/v1/appStoreVersionLocalizations/${lok.id}/appScreenshotSets`)).data;
  for (const [katalog, domyslny] of Object.entries(URZADZENIA)) {
    const dir = path.join(folder, katalog);
    if (!fs.existsSync(dir)) continue;
    const pliki = fs.readdirSync(dir).filter((f) => f.startsWith(przedrostek) && f.endsWith('.png')).sort();
    if (!pliki.length) continue;
    const typ = WEDLUG_ROZMIARU[rozmiar(fs.readFileSync(path.join(dir, pliki[0])))] || domyslny;
    // stare zestawy tej samej rodziny (np. iPhone 5,5″ i iPad Pro 2. generacji z poprzedniej wersji) znikają,
    // żeby w sklepie zostały tylko nowe zrzuty
    for (const z of zestawy.filter((z) => z.attributes.screenshotDisplayType !== typ && rodzina(z.attributes.screenshotDisplayType) === rodzina(typ))) {
      for (const stary of (await api('GET', `/v1/appScreenshotSets/${z.id}/appScreenshots`)).data) await api('DELETE', `/v1/appScreenshots/${stary.id}`);
      await api('DELETE', `/v1/appScreenshotSets/${z.id}`).catch(() => {});
      console.log(`${bundle}: usunięte stare zrzuty ${z.attributes.screenshotDisplayType}`);
    }
    let zestaw = zestawy.find((z) => z.attributes.screenshotDisplayType === typ);
    if (!zestaw) {
      zestaw = (await api('POST', '/v1/appScreenshotSets', { data: { type: 'appScreenshotSets', attributes: { screenshotDisplayType: typ },
        relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: lok.id } } } } })).data;
    }
    for (const stary of (await api('GET', `/v1/appScreenshotSets/${zestaw.id}/appScreenshots`)).data) {
      await api('DELETE', `/v1/appScreenshots/${stary.id}`);
    }
    for (const plik of pliki) {
      const dane = fs.readFileSync(path.join(dir, plik));
      const zrzut = (await api('POST', '/v1/appScreenshots', { data: { type: 'appScreenshots', attributes: { fileName: plik, fileSize: dane.length },
        relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: zestaw.id } } } } })).data;
      for (const op of zrzut.attributes.uploadOperations) {
        const naglowki = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
        const odp = await fetch(op.url, { method: op.method, headers: naglowki, body: dane.subarray(op.offset, op.offset + op.length) });
        if (!odp.ok) throw new Error(`wysyłka ${plik}: ${odp.status}`);
      }
      await api('PATCH', `/v1/appScreenshots/${zrzut.id}`, { data: { type: 'appScreenshots', id: zrzut.id,
        attributes: { uploaded: true, sourceFileChecksum: crypto.createHash('md5').update(dane).digest('hex') } } });
      console.log(`${bundle} ${typ}: ${plik}`);
    }
  }
}
console.log('Gotowe. Apple przetwarza zrzuty kilka minut.');
