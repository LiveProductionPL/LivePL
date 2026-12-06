'use strict';

// Dodatek LivePL „Dostępność” (osobny, nieobowiązkowy plik; budowa: npm run dodatek -- dostepnosc).
// Karol 6.12.2026: „wtyczka naszą dla WCAG 2.1, tak aby osoby z niepełnosprawnościami mogły ją obsługiwać”.
// Ułatwienia działają na wszystkich stronach w kartach LivePL (sesja stron), a nie zmieniają samych stron na serwerach:
//   powiększenie stron (WCAG 1.4.4), wysoki kontrast / odwrócone kolory / szarość (1.4.3, 1.4.6, 1.4.11),
//   podkreślone linki (1.4.1), czytelna czcionka i odstępy w tekście (1.4.12), wyraźne zaznaczenie przy klawiaturze
//   (2.4.7), zatrzymanie animacji (2.2.2, 2.3.3), duży kursor, linijka do czytania i czytanie na głos (głosy systemu).
// Powiększenie obejmuje też pasek, menu i okienka LivePL (livepl.skalaInterfejsu), a wygląd także strony w ramkach.
// Okienko z ustawieniami rysuje LivePL (panel(), akcja()); przycisk na pasku obok pobranych, skrót Ctrl+Shift+D,
// „Przeczytaj na głos” w menu pod prawym przyciskiem. Ustawienia: dane LivePL/dodatki-dane/dostepnosc.json.
// Dodatek nie może mieć require do własnych plików, tylko do modułów wbudowanych.

const { app, webContents, webFrameMain } = require('electron');
const fs = require('fs');
const path = require('path');

const SWIAT = 1600; // osobny świat skryptów na stronach (strona go nie widzi); wtyczki LivePL mają 1500
const POWIEKSZENIA = [100, 110, 125, 150, 175, 200];
const TEMPA = [50, 75, 100, 125, 150, 175, 200];
const KOLORY = ['zwykle', 'kontrast', 'ciemne', 'szarosc'];
const PRZELACZNIKI = ['interfejs', 'linki', 'czcionka', 'odstepy', 'linijka', 'fokus', 'kursor', 'animacje', 'czytajZaznaczenie'];
const DOMYSLNE = {
  powiekszenie: 100, interfejs: true, kolory: 'zwykle', linki: false, czcionka: false, odstepy: false, linijka: false,
  fokus: false, kursor: false, animacje: false, czytajZaznaczenie: false, tempo: 100
};
// nazwy włączonych ułatwień w opisie podstrony „Tekst i obsługa”
const NAZWY = {
  linki: 'linki', czcionka: 'czcionka', odstepy: 'odstępy', linijka: 'linijka',
  fokus: 'zaznaczenie', kursor: 'kursor', animacje: 'bez animacji'
};

let sesja = null;
let livepl = {}; // funkcje LivePL dla wtyczek (src/dodatki.js)
let u = { ...DOMYSLNE };
const podpiete = new Map(); // webContents → { dom, nawigacja }
const kluczeCss = new WeakMap(); // webContents → klucz wstawionego CSS
const kolejki = new WeakMap(); // webContents → ostatnia zmiana CSS (po kolei, żeby nie zostały dwa arkusze)
let naNowe = null;

const plik = () => path.join(app.getPath('userData'), 'dodatki-dane', 'dostepnosc.json');

function wczytaj() {
  let z = {};
  try { z = JSON.parse(fs.readFileSync(plik(), 'utf8')) || {}; } catch { /* pierwsze uruchomienie */ }
  u = { ...DOMYSLNE };
  if (POWIEKSZENIA.includes(z.powiekszenie)) u.powiekszenie = z.powiekszenie;
  if (TEMPA.includes(z.tempo)) u.tempo = z.tempo;
  if (KOLORY.includes(z.kolory)) u.kolory = z.kolory;
  for (const k of PRZELACZNIKI) u[k] = typeof z[k] === 'boolean' ? z[k] : DOMYSLNE[k];
}

function zapisz() {
  try {
    fs.mkdirSync(path.dirname(plik()), { recursive: true });
    fs.writeFileSync(plik(), JSON.stringify(u, null, 2));
  } catch (e) {
    console.error('Dostępność: nie da się zapisać ustawień', e);
  }
}

const domyslnie = () => Object.keys(DOMYSLNE).every(k => u[k] === DOMYSLNE[k]);

// ---------------------------------------------------------------- wygląd stron (CSS użytkownika, wygrywa z CSS strony)

const svg = (s) => `url("data:image/svg+xml,${encodeURIComponent(s)}")`;
const STRZALKA = '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><path d="M5 2.8v16.6l4.3-4.1 2.9 6.4 3-1.4-2.9-6.3h5.9z" fill="#000" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/></svg>';
const LINK = '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><path d="M5 2.8v16.6l4.3-4.1 2.9 6.4 3-1.4-2.9-6.3h5.9z" fill="#0b57d0" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/></svg>';
const KRESKA = '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24"><path d="M8.5 3.5h7M12 3.5v17M8.5 20.5h7" stroke="#fff" stroke-width="3.8" stroke-linecap="round" fill="none"/><path d="M8.5 3.5h7M12 3.5v17M8.5 20.5h7" stroke="#000" stroke-width="1.8" stroke-linecap="round" fill="none"/></svg>';

// czcionki z ikonami (Font Awesome, Material) i kod zostają bez zmian, inaczej zamiast ikon byłyby litery
const BEZ_IKON = ':not(i):not([class*="icon"]):not([class*="Icon"]):not([class*="fa-"]):not([class*="material-"])' +
  ':not([class*="glyph"]):not([aria-hidden="true"]):not(code):not(pre):not(kbd):not(samp):not(code *):not(pre *)';
const BEZ_OBRAZOW = ':not(img):not(video):not(canvas):not(svg):not(svg *):not(picture):not(iframe):not(embed):not(object)';

function css() {
  const r = [];
  if (u.kolory === 'kontrast') {
    r.push(`html, body, body *${BEZ_OBRAZOW} {
  background-color: #000 !important; color: #fff200 !important; border-color: #fff200 !important;
  text-shadow: none !important; box-shadow: none !important; }
body *${BEZ_OBRAZOW} { background-image: none !important; }
a[href], a[href] *${BEZ_OBRAZOW} { color: #6ff2ff !important; }
input, textarea, select, button { border: 1px solid #fff200 !important; }
::placeholder { color: #c9c26a !important; opacity: 1 !important; }
::selection { background: #fff200 !important; color: #000 !important; }`);
  } else if (u.kolory === 'ciemne') {
    r.push(`html { filter: invert(1) hue-rotate(180deg) !important; background: #fff !important; }
img:not(picture *), picture, video, canvas, iframe, embed, object { filter: invert(1) hue-rotate(180deg) !important; }`);
  } else if (u.kolory === 'szarosc') {
    r.push('html { filter: grayscale(1) !important; }');
  }
  if (u.linki) {
    r.push('a[href] { text-decoration: underline !important; text-decoration-thickness: 2px !important; text-underline-offset: 3px !important; }');
  }
  if (u.czcionka) {
    r.push(`body, body *${BEZ_IKON} { font-family: Verdana, "Segoe UI", Tahoma, "DejaVu Sans", Arial, sans-serif !important; }`);
  }
  if (u.odstepy) {
    // wartości z WCAG 1.4.12 (Text Spacing)
    r.push(`body *${BEZ_IKON} { line-height: 1.5 !important; letter-spacing: 0.12em !important; word-spacing: 0.16em !important; }
p { margin-bottom: 2em !important; }`);
  }
  if (u.fokus) {
    r.push(`:focus-visible { outline: 3px solid #ffbf00 !important; outline-offset: 2px !important; box-shadow: 0 0 0 6px rgba(0, 0, 0, 0.85) !important; }`);
  }
  if (u.animacje) {
    r.push(`*, *::before, *::after {
  animation-duration: 0.001ms !important; animation-delay: 0s !important; animation-iteration-count: 1 !important;
  transition-duration: 0.001ms !important; transition-delay: 0s !important; scroll-behavior: auto !important; }`);
  }
  if (u.kursor) {
    r.push(`html, body, body * { cursor: ${svg(STRZALKA)} 10 6, auto !important; }
a[href], a[href] *, button, button *, [role="button"], [role="link"], label, select, summary,
input[type="checkbox"], input[type="radio"], input[type="submit"], input[type="button"] { cursor: ${svg(LINK)} 10 6, pointer !important; }
input:not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="button"]):not([type="range"]),
textarea, [contenteditable=""], [contenteditable="true"] { cursor: ${svg(KRESKA)} 24 24, text !important; }`);
  }
  return r.join('\n');
}

// ---------------------------------------------------------------- skrypt na stronie (linijka, czytanie na głos)

const SKRYPT = `(() => {
  if (window.__lpDost) return;
  const st = { u: {}, linijka: null, ruch: null, ostatnie: '' };
  try { speechSynthesis.getVoices(); } catch (e) {}
  function glos() {
    const glosy = speechSynthesis.getVoices();
    const jezyk = String(document.documentElement.lang || 'pl').slice(0, 2).toLowerCase();
    return glosy.find(v => v.lang.toLowerCase().startsWith(jezyk)) || glosy.find(v => /^pl/i.test(v.lang)) || null;
  }
  function czytaj(tekst) {
    speechSynthesis.cancel();
    tekst = String(tekst || '').replace(/\\s+/g, ' ').trim();
    if (!tekst) return 0;
    // kawałki do ok. 220 znaków na końcach zdań: bardzo długą wypowiedź Chromium potrafi uciąć
    const kawalki = [];
    let biez = '';
    for (const z of tekst.match(/[^.!?…]+[.!?…]*\\s*/g) || [tekst]) {
      if (biez && (biez + z).length > 220) { kawalki.push(biez); biez = ''; }
      if (z.length > 220) { for (let i = 0; i < z.length; i += 220) kawalki.push(z.slice(i, i + 220)); }
      else biez += z;
    }
    if (biez) kawalki.push(biez);
    const v = glos();
    for (const k of kawalki.slice(0, 500)) {
      const w = new SpeechSynthesisUtterance(k);
      if (v) { w.voice = v; w.lang = v.lang; } else w.lang = 'pl-PL';
      w.rate = (st.u.tempo || 100) / 100;
      speechSynthesis.speak(w);
    }
    return kawalki.length;
  }
  function tekstStrony() {
    const m = document.querySelector('main, [role="main"], article') || document.body;
    return m ? m.innerText : '';
  }
  function linijka(wl) {
    if (!wl) {
      if (st.linijka) { st.linijka.remove(); st.linijka = null; document.removeEventListener('mousemove', st.ruch, true); }
      return;
    }
    if (st.linijka) return;
    const d = document.createElement('div');
    d.setAttribute('aria-hidden', 'true');
    d.style.cssText = 'position:fixed;left:0;right:0;top:-100px;height:34px;margin:-17px 0 0;padding:0;pointer-events:none;' +
      'z-index:2147483647;background:rgba(255,214,0,0.2);border:0;border-top:3px solid #e0a000;border-bottom:3px solid #e0a000;box-sizing:border-box;';
    st.ruch = (e) => { d.style.top = e.clientY + 'px'; };
    document.addEventListener('mousemove', st.ruch, true);
    document.documentElement.appendChild(d); // poza <body>: style strony i kontrastu jej nie zmieniają
    st.linijka = d;
  }
  function poZaznaczeniu() {
    if (!st.u.czytajZaznaczenie) return;
    setTimeout(() => {
      const t = String(getSelection() || '').trim();
      if (t && t !== st.ostatnie) { st.ostatnie = t; czytaj(t); }
      if (!t) st.ostatnie = '';
    }, 30);
  }
  document.addEventListener('mouseup', poZaznaczeniu, true);
  document.addEventListener('keyup', (e) => { if (e.shiftKey || e.key === 'Shift') poZaznaczeniu(); }, true);
  window.__lpDost = {
    ustaw(u) {
      st.u = u || {};
      linijka(!!st.u.linijka);
      // filmy w tle (bez dźwięku, same się odtwarzają) zatrzymane razem z animacjami
      if (st.u.animacje) for (const v of document.querySelectorAll('video')) if (v.autoplay && v.muted && !v.paused) v.pause();
    },
    czytaj,
    czytajZaznaczenie: () => czytaj(String(getSelection() || '')),
    czytajStrone: () => czytaj(tekstStrony()),
    zatrzymaj: () => { speechSynthesis.cancel(); return 0; },
    glosy: () => speechSynthesis.getVoices().map(v => v.name + ' (' + v.lang + ')')
  };
})();`;

function wywolaj(wc, wywolanie, gest = false) {
  if (!wc || wc.isDestroyed()) return Promise.resolve(null);
  return wc.executeJavaScriptInIsolatedWorld(SWIAT, [{ code: `${SKRYPT}\nwindow.__lpDost.${wywolanie}` }], gest).catch(() => null);
}

// ---------------------------------------------------------------- strony w kartach

function ustawCss(wc) {
  const tresc = css();
  const poprzednia = kolejki.get(wc) || Promise.resolve();
  const teraz = poprzednia.then(async () => {
    if (wc.isDestroyed()) return;
    const stary = kluczeCss.get(wc);
    if (stary) {
      kluczeCss.delete(wc);
      await wc.removeInsertedCSS(stary).catch(() => {});
    }
    if (tresc && !wc.isDestroyed()) kluczeCss.set(wc, await wc.insertCSS(tresc, { cssOrigin: 'user' }));
  }).catch(() => {});
  kolejki.set(wc, teraz);
  return teraz;
}

// strony w ramkach (iframe, np. okienko czatu albo płatności): arkusz w samej ramce, bo insertCSS działa tylko na głównej stronie
function ramkaCss(ramka) {
  const kod = `(() => { const k = Symbol.for('livepl-dostepnosc'); let s = document[k];
    if (!s) { s = new CSSStyleSheet(); Object.defineProperty(document, k, { value: s }); document.adoptedStyleSheets = [...document.adoptedStyleSheets, s]; }
    s.replaceSync(${JSON.stringify(css())}); })()`;
  try { ramka.executeJavaScript(kod).catch(() => {}); } catch { /* ramka już zamknięta */ }
}

function ramki(wc) {
  try {
    for (const r of wc.mainFrame.framesInSubtree) if (r !== wc.mainFrame) ramkaCss(r);
  } catch { /* strona w trakcie ładowania */ }
}

function zastosuj(wc) {
  if (!wc || wc.isDestroyed() || /^devtools:/i.test(wc.getURL())) return;
  ustawCss(wc);
  ramki(wc);
  wywolaj(wc, `ustaw(${JSON.stringify(u)})`);
}

// pasek, menu i okienka LivePL w tej samej skali co strony (można wyłączyć: u.interfejs)
function skalaLivePL() {
  if (typeof livepl.skalaInterfejsu === 'function') livepl.skalaInterfejsu(u.interfejs ? u.powiekszenie / 100 : 1);
}

function powieksz(wc) {
  if (!wc || wc.isDestroyed() || u.powiekszenie === 100) return;
  // tylko strona w zwykłym rozmiarze: własne powiększenie (Ctrl +) zostaje
  if (Math.abs(wc.getZoomFactor() - 1) < 0.001) wc.setZoomFactor(u.powiekszenie / 100);
}

function zmienPowiekszenie(stare) {
  for (const wc of podpiete.keys()) {
    if (!wc.isDestroyed() && Math.abs(wc.getZoomFactor() - stare / 100) < 0.001) wc.setZoomFactor(u.powiekszenie / 100);
  }
}

function podepnij(wc) {
  if (!wc || wc.isDestroyed() || podpiete.has(wc) || wc.session !== sesja) return;
  const h = {
    dom: () => zastosuj(wc),
    nawigacja: () => powieksz(wc),
    ramka: (e, glowna, proces, id) => {
      if (glowna) return;
      const r = webFrameMain.fromId(proces, id);
      if (r) ramkaCss(r);
    }
  };
  podpiete.set(wc, h);
  wc.on('dom-ready', h.dom);
  wc.on('did-navigate', h.nawigacja);
  wc.on('did-frame-finish-load', h.ramka);
  wc.once('destroyed', () => podpiete.delete(wc));
  if (wc.getURL() && !wc.isLoading()) { zastosuj(wc); powieksz(wc); }
}

const wszedzie = (fn) => { for (const wc of podpiete.keys()) if (!wc.isDestroyed()) fn(wc); };

// ---------------------------------------------------------------- dla LivePL

function start(s, pomocnik) {
  sesja = s;
  livepl = pomocnik || {};
  wczytaj();
  skalaLivePL();
  naNowe = (e, wc) => podepnij(wc);
  app.on('web-contents-created', naNowe);
  for (const wc of webContents.getAllWebContents()) podepnij(wc);
}

function zatrzymaj() {
  if (naNowe) app.removeListener('web-contents-created', naNowe);
  naNowe = null;
  const stare = u.powiekszenie;
  u = { ...DOMYSLNE };
  zmienPowiekszenie(stare);
  skalaLivePL();
  for (const [wc, h] of podpiete) {
    if (wc.isDestroyed()) continue;
    wc.removeListener('dom-ready', h.dom);
    wc.removeListener('did-navigate', h.nawigacja);
    wc.removeListener('did-frame-finish-load', h.ramka);
    ustawCss(wc);
    ramki(wc);
    wywolaj(wc, 'zatrzymaj()');
    wywolaj(wc, `ustaw(${JSON.stringify(u)})`);
  }
  podpiete.clear();
}

const krok = (lista, teraz, kierunek, domyslna) => {
  if (!kierunek) return domyslna;
  const i = lista.indexOf(teraz);
  return lista[Math.max(0, Math.min(lista.length - 1, (i < 0 ? lista.indexOf(domyslna) : i) + (kierunek > 0 ? 1 : -1)))];
};

async function czytajNaKarcie(karta, wywolanie, bezTekstu) {
  if (!karta || karta.isDestroyed()) throw new Error('Otwórz stronę, którą mam przeczytać.');
  const ile = await wywolaj(karta, wywolanie, true);
  if (!ile) throw new Error(bezTekstu);
}

async function akcja(id, wartosc, kontekst = {}) {
  const karta = kontekst.karta || null;
  switch (id) {
    case 'powiekszenie': {
      const stare = u.powiekszenie;
      u.powiekszenie = krok(POWIEKSZENIA, stare, Number(wartosc), 100);
      zapisz();
      zmienPowiekszenie(stare);
      skalaLivePL();
      return;
    }
    case 'tempo':
      u.tempo = krok(TEMPA, u.tempo, Number(wartosc), 100);
      break;
    case 'kolory':
      if (!KOLORY.includes(wartosc)) return;
      u.kolory = wartosc;
      break;
    case 'czytaj-zaznaczenie': return czytajNaKarcie(karta, 'czytajZaznaczenie()', 'Najpierw zaznacz myszką tekst na stronie.');
    case 'czytaj-strone': return czytajNaKarcie(karta, 'czytajStrone()', 'Na tej stronie nie ma tekstu do przeczytania.');
    case 'czytaj-tekst': return czytajNaKarcie(karta, `czytaj(${JSON.stringify(String(wartosc || '').slice(0, 20000))})`, 'Nie ma tekstu do przeczytania.');
    case 'zatrzymaj': wszedzie(wc => wywolaj(wc, 'zatrzymaj()')); return;
    case 'reset': {
      const stare = u.powiekszenie;
      u = { ...DOMYSLNE };
      zmienPowiekszenie(stare);
      skalaLivePL();
      break;
    }
    case 'interfejs':
      u.interfejs = !!wartosc;
      zapisz();
      skalaLivePL();
      return;
    default:
      if (!PRZELACZNIKI.includes(id)) return;
      u[id] = !!wartosc;
  }
  zapisz();
  wszedzie(zastosuj);
}

// główne okienko krótkie (Karol 6.12: „Krótsze okienko”): powiększenie i kolory na wierzchu,
// tekst i obsługa oraz czytanie na głos na podstronach
function panel() {
  const wlaczone = Object.keys(NAZWY).filter(k => u[k]).map(k => NAZWY[k]);
  return {
    tytul: 'Dostępność',
    opis: 'Ułatwienia czytania i obsługi stron (WCAG 2.1) we wszystkich kartach LivePL.',
    pozycje: [
      { typ: 'krok', id: 'powiekszenie', nazwa: 'Powiększenie', ikona: 'litery', wartosc: u.powiekszenie, napis: u.powiekszenie + '%' },
      { typ: 'przelacznik', id: 'interfejs', nazwa: 'Powiększaj też pasek i menu LivePL', wl: u.interfejs },
      {
        typ: 'wybor', id: 'kolory', nazwa: 'Kolory', wartosc: u.kolory, opcje: [
          { w: 'zwykle', nazwa: 'Zwykłe' },
          { w: 'kontrast', nazwa: 'Wysoki kontrast (żółte na czarnym)' },
          { w: 'ciemne', nazwa: 'Odwrócone (ciemne tło)' },
          { w: 'szarosc', nazwa: 'Bez kolorów (odcienie szarości)' }
        ]
      },
      { typ: 'kreska' },
      { typ: 'podstrona', id: 'tekst', nazwa: 'Tekst i obsługa', ikona: 'ustawienia', opis: wlaczone.length ? 'włączone: ' + wlaczone.join(', ') : 'linki, czcionka, kursor, linijka…' },
      { typ: 'podstrona', id: 'czytanie', nazwa: 'Czytanie na głos', ikona: 'glosnik', opis: u.czytajZaznaczenie ? 'czyta od razu po zaznaczeniu' : 'zaznaczony tekst albo cała strona' },
      { typ: 'kreska' },
      { typ: 'przycisk', id: 'reset', nazwa: 'Przywróć zwykły wygląd', ikona: 'przywroc', wylaczona: domyslnie() },
      { typ: 'opis', nazwa: 'Skrót: Ctrl+Shift+D' }
    ],
    podstrony: {
      tekst: {
        tytul: 'Tekst i obsługa',
        pozycje: [
          { typ: 'przelacznik', id: 'linki', nazwa: 'Podkreśl linki', wl: u.linki },
          { typ: 'przelacznik', id: 'czcionka', nazwa: 'Czytelna czcionka', wl: u.czcionka },
          { typ: 'przelacznik', id: 'odstepy', nazwa: 'Większe odstępy w tekście', wl: u.odstepy },
          { typ: 'przelacznik', id: 'linijka', nazwa: 'Linijka do czytania', opis: 'żółty pasek idzie za myszką', wl: u.linijka },
          { typ: 'przelacznik', id: 'fokus', nazwa: 'Wyraźne zaznaczenie przy klawiaturze', wl: u.fokus },
          { typ: 'przelacznik', id: 'kursor', nazwa: 'Duży kursor myszy', wl: u.kursor },
          { typ: 'przelacznik', id: 'animacje', nazwa: 'Zatrzymaj animacje i ruch', wl: u.animacje }
        ]
      },
      czytanie: {
        tytul: 'Czytanie na głos',
        pozycje: [
          { typ: 'przycisk', id: 'czytaj-zaznaczenie', nazwa: 'Przeczytaj zaznaczony tekst', ikona: 'glosnik' },
          { typ: 'przycisk', id: 'czytaj-strone', nazwa: 'Przeczytaj całą stronę', ikona: 'glosnik' },
          { typ: 'przycisk', id: 'zatrzymaj', nazwa: 'Zatrzymaj czytanie', ikona: 'stop' },
          { typ: 'przelacznik', id: 'czytajZaznaczenie', nazwa: 'Czytaj od razu po zaznaczeniu', wl: u.czytajZaznaczenie },
          { typ: 'krok', id: 'tempo', nazwa: 'Tempo', ikona: 'glosnik', wartosc: u.tempo, napis: u.tempo + '%' },
          { typ: 'opis', nazwa: 'Na zaznaczonym tekście prawy przycisk myszy → „Przeczytaj na głos”.' }
        ]
      }
    }
  };
}

// przycisk obok pobranych; świeci, gdy jakieś ułatwienie jest włączone
const przycisk = () => ({ ikona: 'dostepnosc', tytul: 'Dostępność', aktywny: !domyslnie() });
const skrot = { ctrl: true, shift: true, kod: 'KeyD' };

function menu(k) {
  if (k.zaznaczenie && k.zaznaczenie.trim()) return [{ nazwa: 'Przeczytaj na głos', id: 'czytaj-tekst', wartosc: k.zaznaczenie }];
  if (!k.edycja && !k.link) return [{ nazwa: 'Przeczytaj stronę na głos', id: 'czytaj-strone' }, { nazwa: 'Zatrzymaj czytanie', id: 'zatrzymaj' }];
  return [];
}

const stan = () => ({ ...u });

module.exports = { start, zatrzymaj, panel, akcja, przycisk, skrot, menu, stan };
