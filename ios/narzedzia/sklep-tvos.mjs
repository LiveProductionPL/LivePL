// TVML 2.15 na Apple TV: wersja tvOS w App Store Connect (ten sam rekord co TVML na iPhone'a, com.LiveProduction.TVML).
// Działa w CI (zadanie „appletv” w ios.yml po [tv-sklep]) kluczem API z sekretów ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8:
//   1. dodaje platformę tvOS (wersja z sklep/metadane-tvos.json), jeśli jej nie ma;
//   2. wpisuje opis, słowa kluczowe, tekst promocyjny i adresy (polski);
//   3. wgrywa zrzuty z Apple TV (folder z narzedzia/zrzuty-tv.sh, 3840×2160);
//   4. czeka, aż Apple przetworzy budowę o podanym numerze, i wybiera ją do wersji;
//   5. notatka dla App Review; dane kontaktowe przepisuje z wersji na iPhone'a (te same, które Karol wpisał dla TVML);
//   6. z --wyslij: wysyła wersję tvOS do recenzji Apple. Wersji na iPhone'a nie dotyka.
// Użycie: node ios/narzedzia/sklep-tvos.mjs <folder ze zrzutami> <numer budowy> [--wyslij]
//         node ios/narzedzia/sklep-tvos.mjs --tylko-wyslij   (wersja już gotowa: tylko wysyłka do recenzji)
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const APLIKACJA = 'com.LiveProduction.TVML';
const tylkoWyslij = process.argv.includes('--tylko-wyslij');
const [folder, numer] = tylkoWyslij ? ['-', '-'] : process.argv.slice(2);
const wyslij = tylkoWyslij || process.argv.includes('--wyslij');
const { ASC_KEY_ID: kid, ASC_ISSUER_ID: iss, ASC_KEY_P8: klucz } = process.env;
if (!folder || !numer || !kid || !iss || !klucz) {
  console.error('Użycie: node ios/narzedzia/sklep-tvos.mjs <folder ze zrzutami> <numer budowy> [--wyslij] (i klucz API w ASC_*)');
  process.exit(2);
}
const TU = path.dirname(fileURLToPath(import.meta.url));
const META = JSON.parse(fs.readFileSync(path.join(TU, '..', 'sklep', 'metadane.json'), 'utf8'));
const TV = JSON.parse(fs.readFileSync(path.join(TU, '..', 'sklep', 'metadane-tvos.json'), 'utf8'));
const TVML = META.aplikacje[APLIKACJA];

const b64url = (x) => Buffer.from(x).toString('base64url');
function token() {
  const t = Math.floor(Date.now() / 1000);
  const d = b64url(JSON.stringify({ alg: 'ES256', kid, typ: 'JWT' })) + '.' + b64url(JSON.stringify({ iss, iat: t, exp: t + 900, aud: 'appstoreconnect-v1' }));
  return d + '.' + b64url(crypto.sign('sha256', Buffer.from(d), { key: klucz, dsaEncoding: 'ieee-p1363' }));
}
async function api(metoda, sciezka, cialo) {
  const odp = await fetch('https://api.appstoreconnect.apple.com' + sciezka, {
    method: metoda, headers: { Authorization: 'Bearer ' + token(), 'Content-Type': 'application/json' },
    body: cialo ? JSON.stringify(cialo) : undefined,
  });
  if (odp.status === 204) return null;
  const j = await odp.json().catch(() => ({}));
  if (!odp.ok) {
    // Apple przy 409 podaje szczegóły w meta.associatedErrors (kody i opisy pól, bez danych osobowych)
    const powiazane = (j.errors || []).flatMap((e) => Object.entries((e.meta && e.meta.associatedErrors) || {})
      .flatMap(([zasob, lista]) => lista.map((x) => `\n  · ${zasob.replace(/^\/v1\//, '')}: ${x.code} ${x.detail || x.title || ''}`)));
    throw new Error(`${metoda} ${sciezka.split('?')[0]} → ${odp.status} ${(j.errors || []).map((e) => e.detail || e.title).join('; ')}${powiazane.join('')}`);
  }
  return j;
}
const patch = (typ, id, attributes) => api('PATCH', `/v1/${typ}/${id}`, { data: { type: typ, id, attributes } });
const czekaj = (s) => new Promise((r) => setTimeout(r, s * 1000));

const app = (await api('GET', `/v1/apps?filter[bundleId]=${APLIKACJA}`)).data.find((a) => a.attributes.bundleId === APLIKACJA);
if (!app) throw new Error('Brak aplikacji ' + APLIKACJA);

// 1. wersja tvOS
const EDYTOWALNE = ['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'];
const wersjeTv = (await api('GET', `/v1/apps/${app.id}/appStoreVersions?filter[platform]=TV_OS&limit=20`)).data;
let wersja = wersjeTv.find((v) => EDYTOWALNE.includes(v.attributes.appStoreState));
if (!wersja && wersjeTv.some((v) => ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_DEVELOPER_RELEASE', 'READY_FOR_SALE'].includes(v.attributes.appStoreState) && v.attributes.versionString === TV.wersja)) {
  console.log(`tvOS ${TV.wersja} jest już w recenzji albo w sprzedaży: nic do zrobienia`);
  process.exit(0);
}
if (!wersja && tylkoWyslij) throw new Error('Brak wersji tvOS do wysłania (najpierw [tv-sklep])');
if (!wersja) {
  wersja = (await api('POST', '/v1/appStoreVersions', { data: { type: 'appStoreVersions',
    attributes: { platform: 'TV_OS', versionString: TV.wersja, copyright: META.wspolne.copyright, releaseType: 'AFTER_APPROVAL' },
    relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
  console.log(`Dodana platforma tvOS, wersja ${TV.wersja}`);
} else {
  if (wersja.attributes.versionString !== TV.wersja) await patch('appStoreVersions', wersja.id, { versionString: TV.wersja });
  console.log(`Wersja tvOS ${TV.wersja} (${wersja.attributes.appStoreState})`);
}
if (!tylkoWyslij) await przygotuj();

async function przygotuj() {
await patch('appStoreVersions', wersja.id, { copyright: META.wspolne.copyright });

// 2. teksty po polsku
const teksty = {
  description: TV.description, keywords: TVML.keywords, promotionalText: TV.promotionalText,
  supportUrl: TVML.supportUrl || META.wspolne.supportUrl, marketingUrl: TVML.marketingUrl || META.wspolne.marketingUrl,
};
// „Co nowego” tylko przy aktualizacji: Apple wymaga go, gdy na Apple TV jest już wydana wersja, a w pierwszej go nie przyjmuje
if (TV.whatsNew && wersjeTv.some((v) => v.attributes.appStoreState === 'READY_FOR_SALE')) teksty.whatsNew = TV.whatsNew;
let lok = (await api('GET', `/v1/appStoreVersions/${wersja.id}/appStoreVersionLocalizations`)).data.find((l) => l.attributes.locale.startsWith('pl'));
if (!lok) {
  lok = (await api('POST', '/v1/appStoreVersionLocalizations', { data: { type: 'appStoreVersionLocalizations', attributes: { locale: 'pl', ...teksty },
    relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: wersja.id } } } } })).data;
} else {
  await patch('appStoreVersionLocalizations', lok.id, teksty);
}
console.log('Opis, słowa kluczowe i adresy: wpisane (' + lok.attributes.locale + ')');

// 3. zrzuty Apple TV
const pliki = fs.existsSync(folder) ? fs.readdirSync(folder).filter((f) => f.endsWith('.png')).sort() : [];
if (pliki.length) {
  const zestawy = (await api('GET', `/v1/appStoreVersionLocalizations/${lok.id}/appScreenshotSets`)).data;
  let zestaw = zestawy.find((z) => z.attributes.screenshotDisplayType === 'APP_APPLE_TV');
  if (!zestaw) {
    zestaw = (await api('POST', '/v1/appScreenshotSets', { data: { type: 'appScreenshotSets', attributes: { screenshotDisplayType: 'APP_APPLE_TV' },
      relationships: { appStoreVersionLocalization: { data: { type: 'appStoreVersionLocalizations', id: lok.id } } } } })).data;
  }
  for (const stary of (await api('GET', `/v1/appScreenshotSets/${zestaw.id}/appScreenshots`)).data) await api('DELETE', `/v1/appScreenshots/${stary.id}`);
  for (const plik of pliki.slice(0, 10)) {
    const dane = fs.readFileSync(path.join(folder, plik));
    const zrzut = (await api('POST', '/v1/appScreenshots', { data: { type: 'appScreenshots', attributes: { fileName: plik, fileSize: dane.length },
      relationships: { appScreenshotSet: { data: { type: 'appScreenshotSets', id: zestaw.id } } } } })).data;
    for (const op of zrzut.attributes.uploadOperations) {
      const naglowki = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
      const odp = await fetch(op.url, { method: op.method, headers: naglowki, body: dane.subarray(op.offset, op.offset + op.length) });
      if (!odp.ok) throw new Error(`wysyłka ${plik}: ${odp.status}`);
    }
    await patch('appScreenshots', zrzut.id, { uploaded: true, sourceFileChecksum: crypto.createHash('md5').update(dane).digest('hex') });
    console.log('Zrzut: ' + plik);
  }
} else {
  console.log('Brak zrzutów w ' + folder + ' (zostają poprzednie)');
}

// 4. budowa: Apple przetwarza ją zwykle 5–20 minut po wysyłce
let budowa = null;
for (let proba = 0; proba < 90; proba++) {
  const lista = (await api('GET', `/v1/builds?filter[app]=${app.id}&filter[version]=${numer}&filter[preReleaseVersion.platform]=TV_OS&fields[builds]=version,processingState&limit=5`)).data;
  budowa = lista[0];
  const stan = budowa ? budowa.attributes.processingState : 'jeszcze jej nie ma';
  if (budowa && stan === 'VALID') break;
  if (budowa && (stan === 'FAILED' || stan === 'INVALID')) throw new Error(`Budowa ${numer}: ${stan}`);
  if (proba % 4 === 0) console.log(`Budowa ${numer}: ${stan}, czekam…`);
  await czekaj(30);
}
if (!budowa || budowa.attributes.processingState !== 'VALID') throw new Error(`Budowa ${numer} nie jest gotowa po 45 minutach`);
await api('PATCH', `/v1/appStoreVersions/${wersja.id}/relationships/build`, { data: { type: 'builds', id: budowa.id } });
console.log(`Wybrana budowa ${numer}`);

// 5. App Review: notatka i kontakt z wersji na iPhone'a
const kontaktZIos = async () => {
  for (const v of (await api('GET', `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=10`)).data) {
    const r = await api('GET', `/v1/appStoreVersions/${v.id}/appStoreReviewDetail`).catch(() => null);
    const a = r && r.data && r.data.attributes;
    if (a && a.contactEmail) return { contactFirstName: a.contactFirstName, contactLastName: a.contactLastName, contactPhone: a.contactPhone, contactEmail: a.contactEmail };
  }
  return {};
};
const rev = await api('GET', `/v1/appStoreVersions/${wersja.id}/appStoreReviewDetail`).catch(() => null);
const recenzja = { notes: TV.notatka, demoAccountRequired: false };
if (rev && rev.data) {
  if (!rev.data.attributes.contactEmail) Object.assign(recenzja, await kontaktZIos());
  await patch('appStoreReviewDetails', rev.data.id, recenzja);
} else {
  Object.assign(recenzja, await kontaktZIos());
  await api('POST', '/v1/appStoreReviewDetails', { data: { type: 'appStoreReviewDetails', attributes: recenzja,
    relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: wersja.id } } } } });
}
console.log('Notatka dla App Review: wpisana' + (recenzja.contactEmail ? ' (kontakt jak w wersji na iPhone\'a)' : ''));
}

// 5b. tekst polityki prywatności: na Apple TV wymagany (telewizor nie otwiera linków). Pole jest we wspólnych informacjach
// o aplikacji, ale iPhone go nie używa. Zmieniamy tylko informacje w przygotowaniu, nigdy te w recenzji ani w sprzedaży.
for (const info of (await api('GET', `/v1/apps/${app.id}/appInfos?limit=10`)).data) {
  const stan = info.attributes.state || info.attributes.appStoreState;
  if (!EDYTOWALNE.includes(stan)) { console.log(`Informacje o aplikacji w stanie ${stan}: bez zmian`); continue; }
  for (const l of (await api('GET', `/v1/appInfos/${info.id}/appInfoLocalizations`)).data) {
    if (l.attributes.privacyPolicyText === TV.privacyPolicyText) continue;
    await patch('appInfoLocalizations', l.id, { privacyPolicyText: TV.privacyPolicyText });
    console.log(`Tekst polityki prywatności dla Apple TV: wpisany (${l.attributes.locale}, ${stan})`);
  }
}
const ios = (await api('GET', `/v1/apps/${app.id}/appStoreVersions?filter[platform]=IOS&limit=2`)).data;
console.log('iPhone (bez zmian): ' + ios.map((v) => `${v.attributes.versionString} ${v.attributes.appStoreState}`).join(', '));

// 6. recenzja (przed wysyłką krótki stan wersji: same tak/nie, bez danych kontaktowych, bo log CI jest publiczny)
{
  const b = await api('GET', `/v1/appStoreVersions/${wersja.id}/build`).catch(() => null);
  const r = await api('GET', `/v1/appStoreVersions/${wersja.id}/appStoreReviewDetail`).catch(() => null);
  const a = (r && r.data && r.data.attributes) || {};
  const l = (await api('GET', `/v1/appStoreVersions/${wersja.id}/appStoreVersionLocalizations`)).data;
  console.log(`Stan: ${wersja.attributes.appStoreState || '?'}; budowa ${b && b.data ? b.data.attributes.version + ' (' + b.data.attributes.processingState + ')' : 'BRAK'}; ` +
    `kontakt: imię ${a.contactFirstName ? 'tak' : 'NIE'}, nazwisko ${a.contactLastName ? 'tak' : 'NIE'}, telefon ${a.contactPhone ? 'tak' : 'NIE'}, e-mail ${a.contactEmail ? 'tak' : 'NIE'}; ` +
    `języki: ${l.map((x) => x.attributes.locale + (x.attributes.description ? '' : ' (bez opisu)')).join(', ')}`);
}
if (!wyslij) {
  console.log('Gotowe bez wysyłki do recenzji (brak --wyslij).');
  process.exit(0);
}
const otwarte = (await api('GET', `/v1/reviewSubmissions?filter[app]=${app.id}&filter[platform]=TV_OS&filter[state]=READY_FOR_REVIEW`)).data;
const zgloszenie = otwarte[0] || (await api('POST', '/v1/reviewSubmissions', { data: { type: 'reviewSubmissions', attributes: { platform: 'TV_OS' },
  relationships: { app: { data: { type: 'apps', id: app.id } } } } })).data;
const pozycje = (await api('GET', `/v1/reviewSubmissions/${zgloszenie.id}/items`)).data;
if (!pozycje.length) {
  await api('POST', '/v1/reviewSubmissionItems', { data: { type: 'reviewSubmissionItems',
    relationships: { reviewSubmission: { data: { type: 'reviewSubmissions', id: zgloszenie.id } },
      appStoreVersion: { data: { type: 'appStoreVersions', id: wersja.id } } } } });
}
await patch('reviewSubmissions', zgloszenie.id, { submitted: true });
console.log(`Wysłane do recenzji Apple: TVML ${TV.wersja} na Apple TV` + (tylkoWyslij ? '.' : ` (budowa ${numer}).`));
