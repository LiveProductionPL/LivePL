'use strict';

// Język LivePL i pakiety języka (Karol, 22.12: „przydałoby się coś jak pakiet języka do instalacji i wykrywanie języka”).
// Polski jest wbudowany. Inny język to dodatek .livepl-dodatek o id „jezyk-<kod>” (np. jezyk-en), podpisany jak każdy dodatek
// (src/dodatki.js); jego moduł eksportuje { jezyk: { kod, nazwa, locale, slownik, wzory } }. Tłumaczy ui/jezyk.js.
//
// Ustawienie „jezyk”: auto (język Windows, jeśli jest jego pakiet), pl albo kod pakietu (np. en).
// Kto miał LivePL przed pakietami języka (plik ustawień już jest), zostaje przy polskim, nawet na angielskim Windows.
// Język wybiera się przy starcie, przed oknami: Chromium dostaje --lang (strony widzą ten język w Accept-Language,
// a pola daty, przeglądarka PDF i słowniki pisowni mówią tym samym językiem). Zmiana języka: po ponownym uruchomieniu.

const { app, ipcMain } = require('electron');
const fs = require('fs');
const path = require('path');
const Module = require('module');
const { utworz } = require('../ui/jezyk');

// znane pakiety: kod języka → id dodatku i nazwa języka w tym języku (do wyboru w ustawieniach i propozycji po starcie)
const PAKIETY = {
  en: { id: 'jezyk-en', nazwa: 'English', locale: 'en-GB' }
};

let dane = null; // słownik aktywnego pakietu (null: polski)
let L = utworz(null);
let ustawienie = 'auto';
let bladPakietu = null;

const plikUstawien = () => path.join(app.getPath('userData'), 'ustawienia.json');
const plikPakietu = (id) => path.join(app.getPath('userData'), 'dodatki', id + '.livepl-dodatek');

// język Windows (macOS, Linuxa): pierwszy z preferowanych, np. „en-GB” → „en”
function jezykSystemu() {
  let s = process.env.LIVEPL_JEZYK_SYSTEMU || ''; // do testów: udaje język systemu, np. en-GB
  if (!s) { try { s = String((app.getPreferredSystemLanguages() || [])[0] || ''); } catch { /* starszy Electron */ } }
  if (!s) { try { s = Intl.DateTimeFormat().resolvedOptions().locale || ''; } catch { /* bez ICU */ } }
  return s.toLowerCase().split(/[-_]/)[0] || 'pl';
}

// pakiet z dysku: ten sam sprawdzony podpis co dla innych dodatków, kod uruchamiany z pamięci
function wczytajPakiet(kod) {
  const p = PAKIETY[kod];
  if (!p) throw new Error('nie ma pakietu języka „' + kod + '”');
  const { odczytaj } = require('./dodatki');
  const d = odczytaj(fs.readFileSync(plikPakietu(p.id)));
  if (d.id !== p.id) throw new Error('plik pakietu języka ma inną nazwę niż jego zawartość');
  const m = new Module(path.join(path.dirname(plikPakietu(p.id)), p.id + '.js'), module);
  m.filename = m.id;
  m._compile(d.kod, m.filename);
  const j = m.exports && m.exports.jezyk;
  if (!j || j.kod !== kod || typeof j.slownik !== 'object') throw new Error('pakiet języka ma zły format');
  return { kod, nazwa: j.nazwa || p.nazwa, locale: j.locale || p.locale, slownik: j.slownik, wzory: Array.isArray(j.wzory) ? j.wzory : [], wersja: d.wersja };
}

const zainstalowany = (kod) => !!PAKIETY[kod] && fs.existsSync(plikPakietu(PAKIETY[kod].id));

// Przed app.ready (z src/main.js): który język, wczytanie pakietu i --lang dla Chromium.
function ustalNaStarcie() {
  let u = null;
  try { u = JSON.parse(fs.readFileSync(plikUstawien(), 'utf8')); } catch { /* pierwszy start */ }
  // LIVEPL_JEZYK (do testów): pl, en albo auto, bez zmiany ustawień
  ustawienie = process.env.LIVEPL_JEZYK || (u && typeof u.jezyk === 'string' ? u.jezyk : (u ? 'pl' : 'auto'));
  const kod = ustawienie === 'auto' ? jezykSystemu() : ustawienie;
  dane = null;
  bladPakietu = null;
  if (kod !== 'pl' && zainstalowany(kod)) {
    try { dane = wczytajPakiet(kod); } catch (e) { bladPakietu = e.message || String(e); }
  }
  L = utworz(dane);
  if (dane) app.commandLine.appendSwitch('lang', dane.locale);
  return L;
}

// Instalator (src/instalator.js): tylko teksty instalatora, wbudowane, według języka systemu
function ustalDlaInstalatora() {
  const kod = process.env.LIVEPL_JEZYK && process.env.LIVEPL_JEZYK !== 'auto' ? process.env.LIVEPL_JEZYK : jezykSystemu();
  dane = null;
  if (kod !== 'pl') {
    try { dane = require('../ui/jezyk-instalator-en.js'); } catch { /* bez tłumaczenia */ }
  }
  L = utworz(dane);
  if (dane) app.commandLine.appendSwitch('lang', dane.locale);
  return L;
}

// Okna LivePL pytają o słownik (preload, ipcRenderer.sendSync) tylko z flagą --livepl-jezyk=<kod> w webPreferences.additionalArguments.
// Po polsku flagi nie ma i żadne okno nie czeka przy starcie na odpowiedź, jak w 0.1.39
// (Karol 22.12: po aktualizacji do 0.1.40 okno raz zostało puste, bo strony czekały na tę odpowiedź).
const argumenty = () => (dane ? ['--livepl-jezyk=' + dane.kod] : []);

// strony LivePL dostają słownik przez preload (ipcRenderer.sendSync), zanim zaczną się rysować
ipcMain.on('livepl:jezyk', (e) => {
  const u = e.sender && e.sender.getURL ? e.sender.getURL() : '';
  // tylko nasze pliki (ui/…), nie zwykłe strony
  e.returnValue = dane && /^file:/i.test(u)
    ? { kod: dane.kod, nazwa: dane.nazwa, locale: dane.locale, slownik: dane.slownik, wzory: dane.wzory, braki: !!process.env.LIVEPL_JEZYK_BRAKI }
    : null;
});

// Czy po starcie zaproponować pakiet: Windows w innym języku, jest pakiet, nie ma go jeszcze i nikt nie odmówił.
function propozycja(ust) {
  const kod = jezykSystemu();
  if (kod === 'pl' || dane || !PAKIETY[kod]) return null;
  if (ust && ust.jezykPropozycja === kod) return null; // „Nie teraz” albo „Zostaw polski”: nie pytamy więcej o ten język
  if (zainstalowany(kod) && !bladPakietu && ustawienie === 'pl') return null;
  return { kod, ...PAKIETY[kod] };
}

// do ustawień: wybrany język, dostępne pakiety (zainstalowane albo do pobrania)
function stan() {
  return {
    ustawienie,
    aktywny: L.kod,
    system: jezykSystemu(),
    blad: bladPakietu,
    jezyki: [{ kod: 'pl', nazwa: 'Polski', wbudowany: true }].concat(Object.entries(PAKIETY).map(([kod, p]) => ({
      kod, nazwa: p.nazwa, id: p.id, zainstalowany: zainstalowany(kod)
    })))
  };
}

module.exports = {
  ustalNaStarcie,
  ustalDlaInstalatora,
  argumenty,
  propozycja,
  stan,
  jezykSystemu,
  PAKIETY,
  get kod() { return L.kod; },
  get locale() { return L.locale; },
  get aktywny() { return L.aktywny; },
  t: (...a) => L.t(...a),
  tekst: (s) => L.tekst(s),
  menu: (s) => L.menu(s)
};
