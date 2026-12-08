'use strict';

// Bezpieczeństwo haseł: wycieki, słabe i powtórzone hasła (projekt w Figmie: plik z grafikami LivePL,
// strona „Bezpieczeństwo haseł”, 8.12.2026).
//
// Wycieki sprawdzamy w Have I Been Pwned:
// - Pwned Passwords (api.pwnedpasswords.com/range): wysyłamy tylko 5 pierwszych znaków skrótu SHA-1 hasła,
//   resztę porównujemy na komputerze (k-anonimowość). Bez klucza i bez limitu. Add-Padding: odpowiedź
//   ma zawsze podobną długość, więc po jej rozmiarze nie da się zgadnąć skrótu.
// - lista znanych wycieków (haveibeenpwned.com/api/v3/breaches): bez klucza, raz na dobę, licencja CC BY 4.0,
//   więc w oknie sprawdzania jest podpis „Have I Been Pwned” z linkiem.
// Sam moduł nie ma Electrona: pobieranie (fetch) i miejsce na kopię listy podaje main.js (i testy).

const crypto = require('crypto');
const fs = require('fs');

const ADRES_HASEL = process.env.LIVEPL_WYCIEKI_HASLA || 'https://api.pwnedpasswords.com/range/';
const ADRES_LISTY = process.env.LIVEPL_WYCIEKI_LISTA || 'https://haveibeenpwned.com/api/v3/breaches';
const NAGLOWKI = { 'User-Agent': 'LivePL', 'Add-Padding': 'true' };
const DOBA = 24 * 60 * 60 * 1000;

const sha1 = (tekst) => crypto.createHash('sha1').update(String(tekst), 'utf8').digest('hex').toUpperCase();

// odpowiedź zakresu: wiersze „RESZTA:LICZBA”; wiersze dopełnienia mają liczbę 0
function liczbaZOdpowiedzi(tekst, skrot) {
  const reszta = skrot.slice(5);
  for (const wiersz of String(tekst).split(/\r?\n/)) {
    const [r, n] = wiersz.trim().split(':');
    if (r && r.toUpperCase() === reszta) return Number(n) || 0;
  }
  return 0;
}

// ile razy hasło pojawiło się w znanych wyciekach (0: nie ma go w bazie)
async function ileRazy(haslo, pobierz, skrot = sha1(haslo)) {
  const odp = await pobierz(ADRES_HASEL + skrot.slice(0, 5), { headers: NAGLOWKI, cache: 'no-store' });
  if (!odp.ok) throw new Error(`baza wycieków odpowiedziała ${odp.status}`);
  return liczbaZOdpowiedzi(await odp.text(), skrot);
}

// z pełnej listy zostawiamy tylko wycieki stron z hasłami, sprawdzone i prawdziwe
function przytnijListe(lista) {
  return (Array.isArray(lista) ? lista : [])
    .filter(w => w && w.Domain && w.IsVerified && !w.IsFabricated && !w.IsSpamList && !w.IsRetired && !w.IsMalware
      && Array.isArray(w.DataClasses) && w.DataClasses.includes('Passwords'))
    .map(w => ({ nazwa: String(w.Name), tytul: String(w.Title || w.Name), domena: String(w.Domain).toLowerCase(), data: String(w.BreachDate || '') }))
    .filter(w => /^\d{4}-\d{2}-\d{2}$/.test(w.data));
}

// lista wycieków stron: z kopii na dysku, a raz na dobę (albo na żądanie) z sieci
async function listaWyciekow(pobierz, plik, { wymus = false } = {}) {
  let kopia = null;
  try { kopia = JSON.parse(fs.readFileSync(plik, 'utf8')); } catch { /* jeszcze nie ma */ }
  if (kopia && !wymus && Date.now() - (kopia.pobrano || 0) < DOBA) return kopia.wycieki || [];
  try {
    const odp = await pobierz(ADRES_LISTY, { headers: { 'User-Agent': 'LivePL' }, cache: 'no-store' });
    if (!odp.ok) throw new Error(`lista wycieków: ${odp.status}`);
    const wycieki = przytnijListe(await odp.json());
    try { fs.writeFileSync(plik, JSON.stringify({ pobrano: Date.now(), wycieki })); } catch { /* trudno */ }
    return wycieki;
  } catch (e) {
    if (kopia) return kopia.wycieki || []; // bez sieci: stara lista jest lepsza niż żadna
    throw e;
  }
}

// wyciek strony, która miała go już po zapisaniu tego hasła w LivePL (hasło jest starsze niż wyciek)
function wyciekStrony(host, odKiedyHaslo, wycieki) {
  const h = String(host || '').toLowerCase().replace(/:\d+$/, '');
  let wynik = null;
  for (const w of wycieki || []) {
    if (h !== w.domena && !h.endsWith('.' + w.domena)) continue;
    const kiedy = Date.parse(w.data + 'T00:00:00Z');
    if (!(kiedy > (odKiedyHaslo || 0))) continue;
    if (!wynik || w.data > wynik.data) wynik = w;
  }
  return wynik;
}

// liczebniki: 1 znak, 2–4 znaki, 5+ znaków (12–14 znaków)
function odmiana(n, jeden, kilka, wiele) {
  if (n === 1) return jeden;
  const d = n % 10;
  const s = n % 100;
  return d >= 2 && d <= 4 && (s < 12 || s > 14) ? kilka : wiele;
}

const PROSTE = new Set(['haslo', 'hasło', 'password', 'qwerty', 'qwertyuiop', 'zaq12wsx', 'polska', 'admin', 'letmein',
  'iloveyou', 'monkey', 'dragon', 'football', 'kochanie', 'misiek', 'abc123', 'qwerty123', 'haslo123', 'password1']);

// słabe hasło: krótkie, z jednego rodzaju znaków albo bardzo proste; zwraca zdanie do okna albo null
function slabeHaslo(haslo) {
  const h = String(haslo || '');
  const n = [...h].length;
  const cyfry = /^\d+$/.test(h);
  const rodzaje = [/[a-ząćęłńóśźż]/, /[A-ZĄĆĘŁŃÓŚŹŻ]/, /\d/, /[^\p{L}\d]/u].filter(r => r.test(h)).length;
  if (n < 8) return `Hasło ma tylko ${n} ${odmiana(n, 'znak', 'znaki', 'znaków')}${cyfry ? ' i same cyfry' : ''}.`;
  if (PROSTE.has(h.toLowerCase())) return 'To jedno z najczęściej używanych haseł.';
  if (/^(.)\1+$/.test(h)) return 'Hasło to ten sam znak powtórzony wiele razy.';
  if ('01234567890123456789'.includes(h) || 'abcdefghijklmnopqrstuvwxyz'.includes(h.toLowerCase()) || 'qwertyuiopasdfghjklzxcvbnm'.includes(h.toLowerCase())) {
    return 'Hasło to prosty ciąg znaków z klawiatury.';
  }
  if (n < 12 && rodzaje <= 1) return cyfry ? 'Hasło ma same cyfry.' : 'Hasło ma tylko jeden rodzaj znaków (np. same małe litery).';
  return null;
}

// nowe silne hasło: 20 znaków, bez znaków łatwych do pomylenia (l, I, O, 0), z każdym rodzajem znaków
const ZNAKI = ['abcdefghijkmnopqrstuvwxyz', 'ABCDEFGHJKLMNPQRSTUVWXYZ', '23456789', '-_!#%*+=?'];
function noweHaslo(dlugosc = 20) {
  const wszystkie = ZNAKI.join('');
  for (;;) {
    let h = '';
    for (let i = 0; i < dlugosc; i++) h += wszystkie[crypto.randomInt(wszystkie.length)];
    if (ZNAKI.every(z => [...h].some(c => z.includes(c))) && !/^[-_!#%*+=?]|[-_!#%*+=?]$/.test(h)) return h;
  }
}

// analiza zapisanych haseł do okna „Sprawdzanie haseł”: bez haseł i bez skrótów, tylko id, strona i powód
// wpisy: [{ id, origin, login, haslo, utworzono, zmieniono, wyciek: { skrot, liczba }, pomin: [] }]
function analiza(wpisy, wycieki, { pokazPominiete = false } = {}) {
  const host = (o) => { try { return new URL(o).host; } catch { return String(o); } };
  const wynik = { wycieki: [], strony: [], powtorzone: [], slabe: [], pominiete: 0, doZmiany: 0, problemy: {} };
  const doZmiany = new Set();
  const zaznacz = (w, rodzaj, klucz, dane) => {
    const pominiety = (w.pomin || []).includes(klucz);
    if (pominiety) wynik.pominiete++;
    if (pominiety && !pokazPominiete) return;
    wynik[rodzaj].push({ id: w.id, host: host(w.origin), login: w.login || '', klucz, pominiety, ...dane });
    if (!pominiety) {
      doZmiany.add(w.id);
      if (!wynik.problemy[w.id]) wynik.problemy[w.id] = rodzaj;
    }
  };
  const skroty = new Map();
  for (const w of wpisy) {
    const s = sha1(w.haslo);
    if (!skroty.has(s)) skroty.set(s, []);
    skroty.get(s).push(w);
  }
  for (const w of wpisy) {
    const s = sha1(w.haslo);
    if (w.wyciek && w.wyciek.skrot === s && w.wyciek.liczba > 0) zaznacz(w, 'wycieki', 'wyciek:' + s, { liczba: w.wyciek.liczba });
    const ws = wyciekStrony(host(w.origin), w.zmieniono || w.utworzono || 0, wycieki);
    if (ws) zaznacz(w, 'strony', 'strona:' + ws.nazwa, { data: ws.data, nazwa: ws.tytul });
  }
  for (const [s, grupa] of skroty) {
    const hosty = [...new Set(grupa.map(w => host(w.origin)))];
    if (hosty.length < 2) continue;
    const klucz = 'powtorzone:' + s;
    const pominiety = grupa.every(w => (w.pomin || []).includes(klucz));
    if (pominiety) wynik.pominiete++;
    if (pominiety && !pokazPominiete) continue;
    wynik.powtorzone.push({ ids: grupa.map(w => w.id), hosty, klucz, pominiety });
    if (!pominiety) for (const w of grupa) {
      doZmiany.add(w.id);
      if (!wynik.problemy[w.id]) wynik.problemy[w.id] = 'powtorzone';
    }
  }
  for (const w of wpisy) {
    const powod = slabeHaslo(w.haslo);
    if (powod) zaznacz(w, 'slabe', 'slabe:' + sha1(w.haslo), { powod });
  }
  wynik.wycieki.sort((a, b) => b.liczba - a.liczba);
  wynik.strony.sort((a, b) => b.data.localeCompare(a.data));
  wynik.doZmiany = doZmiany.size;
  return wynik;
}

module.exports = { sha1, liczbaZOdpowiedzi, ileRazy, przytnijListe, listaWyciekow, wyciekStrony, slabeHaslo, noweHaslo, analiza, odmiana };
