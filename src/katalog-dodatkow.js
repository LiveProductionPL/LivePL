'use strict';

// Katalog naszych wtyczek do zainstalowania jednym kliknięciem: menu ⋮ → Ustawienia → Wtyczki → „Zainstaluj”
// (Karol, 6.12: „klikam i nie pokazuje się nasze okienko z możliwością instalowania naszych wtyczek”).
// Lista wbudowana w LivePL (WBUDOWANY) plus nowsza z serwera (app.livepl.eu/pobierz/dodatki.json), jeśli jest:
// nowa wtyczka albo jej nowa wersja pojawia się wtedy bez nowej wersji LivePL. Pobrany plik i tak przechodzi
// przez src/dodatki.js: bez podpisu Live Production nic się nie zainstaluje, dlatego lista nie ma osobnego podpisu.
// Pliki wtyczek tylko z naszych adresów (ZAUFANE).

const { app, net } = require('electron');
const fs = require('fs');
const path = require('path');
const { porownaj } = require('./aktualizacja-wgraj');

const ADRES = process.env.LIVEPL_KATALOG || 'https://app.livepl.eu/pobierz/dodatki.json';
const ZAUFANE = /^https:\/\/(app|aktualizacje)\.livepl\.eu\//i;
const MAKS_LISTY = 256 * 1024;
const MAKS_PLIKU = 5 * 1024 * 1024; // jak w src/dodatki.js

// systemy: puste = wszystkie; win32, darwin, linux
const WBUDOWANY = [
  {
    id: 'rozszerzenia-chrome',
    nazwa: 'Rozszerzenia Chrome',
    opis: 'Dodawanie rozszerzeń Chrome z pliku .crx / .zip albo z folderu.',
    wersja: '1.0.0',
    plik: 'https://app.livepl.eu/pobierz/LivePL-Rozszerzenia-Chrome-1.0.0.livepl-dodatek',
    systemy: ['win32']
  },
  {
    id: 'dostepnosc',
    nazwa: 'Dostępność',
    opis: 'Dla osób słabowidzących i z niepełnosprawnościami (WCAG 2.1): powiększenie, wysoki kontrast, czytelny tekst, duży kursor, linijka i czytanie na głos.',
    wersja: '1.0.0',
    plik: 'https://app.livepl.eu/pobierz/LivePL-Dostepnosc-1.0.0.livepl-dodatek'
  },
  {
    id: 'dyktowanie',
    nazwa: 'Dyktowanie',
    opis: 'Mikrofon obok pobranych plików: mówisz, a LivePL pisze w polu z kursorem na każdej stronie. Rozpoznawanie mowy na tym komputerze, bez wysyłania głosu do internetu.',
    wersja: '1.0.0',
    plik: 'https://app.livepl.eu/pobierz/LivePL-Dyktowanie-1.0.0.livepl-dodatek'
  }
];

let zSerwera = [];
let stanListy = { sprawdzono: null, blad: null };

function poprawny(d) {
  return d && /^[a-z0-9-]{1,40}$/.test(d.id) && typeof d.nazwa === 'string' && d.nazwa.length <= 60 &&
    typeof d.wersja === 'string' && /^\d+\.\d+\.\d+$/.test(d.wersja) &&
    typeof d.plik === 'string' && ZAUFANE.test(d.plik) &&
    (d.opis == null || (typeof d.opis === 'string' && d.opis.length <= 300)) &&
    (d.systemy == null || (Array.isArray(d.systemy) && d.systemy.every(s => typeof s === 'string')));
}

async function pobierzBufor(url, maks, czas) {
  const przerwij = new AbortController();
  const t = setTimeout(() => przerwij.abort(), czas);
  try {
    const odp = await net.fetch(url, { cache: 'no-store', signal: przerwij.signal });
    if (odp.status === 404) return null;
    if (!odp.ok) throw new Error(`serwer odpowiedział ${odp.status}`);
    const dl = Number(odp.headers.get('content-length') || 0);
    if (dl > maks) throw new Error('plik jest za duży');
    const b = Buffer.from(await odp.arrayBuffer());
    if (b.length > maks) throw new Error('plik jest za duży');
    return b;
  } finally {
    clearTimeout(t);
  }
}

// lista z serwera; brak listy (404) to nie błąd: zostaje wbudowana
async function odswiez() {
  try {
    const b = await pobierzBufor(ADRES, MAKS_LISTY, 10 * 1000);
    if (b) {
      const j = JSON.parse(b.toString('utf8'));
      const wpisy = Array.isArray(j) ? j : (j && Array.isArray(j.dodatki) ? j.dodatki : []);
      zSerwera = wpisy.filter(poprawny);
    }
    stanListy = { sprawdzono: new Date().toISOString(), blad: null };
  } catch (e) {
    stanListy = { sprawdzono: new Date().toISOString(), blad: e.name === 'AbortError' ? 'brak odpowiedzi serwera' : (e.message || String(e)) };
  }
  return lista();
}

// wbudowane i z serwera razem; przy tym samym id wygrywa nowsza wersja; tylko na ten system
function lista() {
  const m = new Map();
  for (const d of [...WBUDOWANY, ...zSerwera]) {
    const byl = m.get(d.id);
    if (!byl || porownaj(d.wersja, byl.wersja) > 0) m.set(d.id, d);
  }
  return [...m.values()].filter(d => !d.systemy || !d.systemy.length || d.systemy.includes(process.platform));
}

// pobiera plik wtyczki do folderu danych LivePL i zwraca ścieżkę (instalację robi src/dodatki.js)
async function pobierz(id) {
  const d = lista().find(x => x.id === id);
  if (!d) throw new Error('nie ma takiej wtyczki w katalogu');
  const b = await pobierzBufor(d.plik, MAKS_PLIKU, 60 * 1000);
  if (!b) throw new Error('pliku wtyczki nie ma na serwerze');
  const folder = path.join(app.getPath('userData'), 'dodatki-pobrane');
  fs.mkdirSync(folder, { recursive: true });
  const sciezka = path.join(folder, d.id + '.livepl-dodatek');
  fs.writeFileSync(sciezka, b);
  return sciezka;
}

const stan = () => stanListy;

module.exports = { odswiez, lista, pobierz, stan, ADRES };
