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
const API = 'https://api.appstoreconnect.apple.com/v1/';
const zapytaj = async (adres, tresc) => {
  const odp = await fetch(API + adres, {
    method: tresc ? 'POST' : 'GET',
    headers: { Authorization: 'Bearer ' + jwt, 'Content-Type': 'application/json' },
    body: tresc ? JSON.stringify(tresc) : undefined,
  });
  return odp.json();
};
const szukaj = async () => {
  const j = await zapytaj('profiles?filter[name]=' + encodeURIComponent(nazwa) + '&fields[profiles]=name,profileState,profileContent,expirationDate');
  return { j, p: (j.data || []).find((x) => x.attributes.name === nazwa && x.attributes.profileState === 'ACTIVE') };
};
let { j, p } = await szukaj();

// Panel TVML (14.12.2026): UTWORZ="<bundle id>|<nazwa>" i CERTYFIKAT=<id certyfikatu Apple Distribution>
// zakładają brakujący identyfikator aplikacji i profil App Store (raz, przy pierwszej wysyłce).
if (!p && process.env.UTWORZ && process.env.CERTYFIKAT) {
  const [bundle, nazwaAplikacji] = process.env.UTWORZ.split('|');
  const ist = await zapytaj('bundleIds?filter[identifier]=' + encodeURIComponent(bundle));
  let idBundle = (ist.data || []).find((x) => x.attributes.identifier === bundle)?.id;
  if (!idBundle) {
    const nowy = await zapytaj('bundleIds', { data: { type: 'bundleIds', attributes: { identifier: bundle, name: nazwaAplikacji, platform: 'IOS' } } });
    idBundle = nowy.data?.id;
    if (!idBundle) { console.error('Nie udało się założyć identyfikatora ' + bundle, JSON.stringify(nowy.errors || [])); process.exit(1); }
    console.log('Założony identyfikator aplikacji ' + bundle);
  }
  // POWIADOMIENIA=1: identyfikator aplikacji dostaje uprawnienie push, zanim powstanie profil (profil je przejmuje)
  if (process.env.POWIADOMIENIA === '1') {
    const ma = await zapytaj('bundleIds/' + idBundle + '/bundleIdCapabilities');
    if (!(ma.data || []).some((x) => x.attributes.capabilityType === 'PUSH_NOTIFICATIONS')) {
      const u = await zapytaj('bundleIdCapabilities', { data: { type: 'bundleIdCapabilities', attributes: { capabilityType: 'PUSH_NOTIFICATIONS' },
        relationships: { bundleId: { data: { type: 'bundleIds', id: idBundle } } } } });
      if (!u.data) { console.error('Nie udało się włączyć powiadomień dla ' + bundle, JSON.stringify(u.errors || [])); process.exit(1); }
      console.log('Włączone powiadomienia push dla ' + bundle);
    }
  }
  const prof = await zapytaj('profiles', { data: { type: 'profiles', attributes: { name: nazwa, profileType: 'IOS_APP_STORE' },
    relationships: { bundleId: { data: { type: 'bundleIds', id: idBundle } },
      certificates: { data: [{ type: 'certificates', id: process.env.CERTYFIKAT }] } } } });
  if (!prof.data) { console.error('Nie udało się założyć profilu „' + nazwa + '”', JSON.stringify(prof.errors || [])); process.exit(1); }
  console.log('Założony profil „' + nazwa + '”');
  ({ j, p } = await szukaj());
}
if (!p) {
  console.error('Nie ma aktywnego profilu „' + nazwa + '”', JSON.stringify(j.errors || []));
  process.exit(1);
}
fs.writeFileSync(plik, Buffer.from(p.attributes.profileContent, 'base64'));
console.log('Profil „' + nazwa + '” ważny do ' + p.attributes.expirationDate);
