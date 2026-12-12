// TVML 2.8 (12.12.2026): profil podpisu pobierany w CI z App Store Connect po nazwie, kluczem API z sekretów
// ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 — bez osobnego sekretu z profilem (np. „TVML Widzety App Store” dla widżetów).
// Użycie: node ios/narzedzia/profil-z-asc.mjs "<nazwa profilu>" <plik.mobileprovision>
import crypto from 'node:crypto';
import fs from 'node:fs';

const [nazwa, plik] = process.argv.slice(2);
const { ASC_KEY_ID: kid, ASC_ISSUER_ID: iss, ASC_KEY_P8: klucz } = process.env;
if (!nazwa || !plik || !kid || !iss || !klucz) {
  console.error('Brak nazwy profilu, pliku albo klucza API (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8)');
  process.exit(1);
}
const b = (x) => Buffer.from(x).toString('base64url');
const t = Math.floor(Date.now() / 1000);
const dane = b(JSON.stringify({ alg: 'ES256', kid, typ: 'JWT' })) + '.' + b(JSON.stringify({ iss, iat: t, exp: t + 600, aud: 'appstoreconnect-v1' }));
const jwt = dane + '.' + b(crypto.sign('sha256', Buffer.from(dane), { key: klucz, dsaEncoding: 'ieee-p1363' }));
const odp = await fetch('https://api.appstoreconnect.apple.com/v1/profiles?filter[name]=' + encodeURIComponent(nazwa) + '&fields[profiles]=name,profileState,profileContent,expirationDate',
  { headers: { Authorization: 'Bearer ' + jwt } });
const j = await odp.json();
const p = (j.data || []).find((x) => x.attributes.name === nazwa && x.attributes.profileState === 'ACTIVE');
if (!p) {
  console.error('Nie ma aktywnego profilu „' + nazwa + '”', JSON.stringify(j.errors || []));
  process.exit(1);
}
fs.writeFileSync(plik, Buffer.from(p.attributes.profileContent, 'base64'));
console.log('Profil „' + nazwa + '” ważny do ' + p.attributes.expirationDate);
