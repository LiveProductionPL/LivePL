// TVML 2.15 na Apple TV: profil podpisu „TVML tvOS App Store” (TVOS_APP_STORE, App ID com.LiveProduction.TVML)
// z App Store Connect kluczem API z sekretów ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8. Gdy go nie ma, tworzy go
// z certyfikatami dystrybucyjnymi zespołu (ten sam certyfikat co w APPLE_CERT_P12), jak „TVML App Store” dla iPhone'a.
// Użycie: node ios/narzedzia/profil-tvos.mjs <plik.mobileprovision>
import crypto from 'node:crypto';
import fs from 'node:fs';

const NAZWA = 'TVML tvOS App Store';
const APLIKACJA = 'com.LiveProduction.TVML';
const [plik] = process.argv.slice(2);
const { ASC_KEY_ID: kid, ASC_ISSUER_ID: iss, ASC_KEY_P8: klucz } = process.env;
if (!plik || !kid || !iss || !klucz) {
  console.error('Brak pliku albo klucza API (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8)');
  process.exit(1);
}
const b = (x) => Buffer.from(x).toString('base64url');
const t = Math.floor(Date.now() / 1000);
const dane = b(JSON.stringify({ alg: 'ES256', kid, typ: 'JWT' })) + '.' + b(JSON.stringify({ iss, iat: t, exp: t + 900, aud: 'appstoreconnect-v1' }));
const jwt = dane + '.' + b(crypto.sign('sha256', Buffer.from(dane), { key: klucz, dsaEncoding: 'ieee-p1363' }));

async function api(sciezka, metoda = 'GET', tresc) {
  const odp = await fetch('https://api.appstoreconnect.apple.com/v1/' + sciezka, {
    method: metoda,
    headers: { Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' },
    body: tresc ? JSON.stringify(tresc) : undefined,
  });
  const j = await odp.json().catch(() => ({}));
  if (!odp.ok) {
    console.error(metoda + ' ' + sciezka + ': HTTP ' + odp.status + ' ' + JSON.stringify(j.errors || j));
    process.exit(1);
  }
  return j;
}

const zapisz = (p, skad) => {
  fs.writeFileSync(plik, Buffer.from(p.attributes.profileContent, 'base64'));
  console.log('Profil „' + NAZWA + '” (' + skad + ') ważny do ' + p.attributes.expirationDate);
};

const jest = await api('profiles?filter[name]=' + encodeURIComponent(NAZWA) + '&fields[profiles]=name,profileType,profileState,profileContent,expirationDate');
const aktywny = (jest.data || []).find((x) => x.attributes.name === NAZWA && x.attributes.profileState === 'ACTIVE');
if (aktywny) {
  zapisz(aktywny, 'istniejący');
  process.exit(0);
}

const id = await api('bundleIds?filter[identifier]=' + encodeURIComponent(APLIKACJA) + '&fields[bundleIds]=identifier,platform');
const app = (id.data || []).find((x) => x.attributes.identifier === APLIKACJA);
if (!app) {
  console.error('Nie ma App ID ' + APLIKACJA);
  process.exit(1);
}
const teraz = new Date();
const cert = await api('certificates?limit=50&fields[certificates]=certificateType,expirationDate,displayName');
const certy = (cert.data || []).filter((c) => ['DISTRIBUTION', 'IOS_DISTRIBUTION'].includes(c.attributes.certificateType) && new Date(c.attributes.expirationDate) > teraz);
if (!certy.length) {
  console.error('Brak ważnego certyfikatu dystrybucyjnego');
  process.exit(1);
}
console.log('App ID ' + APLIKACJA + ' (' + app.attributes.platform + '), certyfikaty: ' + certy.map((c) => c.attributes.displayName + ' do ' + c.attributes.expirationDate.slice(0, 10)).join(', '));
const nowy = await api('profiles', 'POST', {
  data: {
    type: 'profiles',
    attributes: { name: NAZWA, profileType: 'TVOS_APP_STORE' },
    relationships: {
      bundleId: { data: { type: 'bundleIds', id: app.id } },
      certificates: { data: certy.map((c) => ({ type: 'certificates', id: c.id })) },
    },
  },
});
zapisz(nowy.data, 'nowy');
