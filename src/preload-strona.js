'use strict';
// Wczytywany w każdej stronie. Powiadomienie strony trafia na pasek wiadomości
// LivePL, a kliknięcie w nie pokazuje okno i przełącza na kartę, z której przyszło.
const { contextBridge, ipcRenderer, webFrame } = require('electron');

// Ramka osadzona w stronie (iframe) dostaje tylko blokadę listy kamer i mikrofonów (blokadaMediow niżej).
// Karol, 10.12: ESET zgłosił „dostęp do kamery” przez LivePL na Facebooku. Messenger działa w ramce
// www.fbsbx.com, a blokada działała dotąd tylko w głównej ramce. Ramki nie dostają window.__livepl ani reszty
// tego pliku, tylko jedną funkcję: czy ta ramka ma zgodę na kamerę albo mikrofon.
if (window !== window.top) {
  contextBridge.exposeInMainWorld('__liveplMedia', () => ipcRenderer.invoke('strona:media-zgoda'));
  webFrame.executeJavaScript(blokadaMediow('window.__liveplMedia')).catch(() => {});
  return;
}

contextBridge.exposeInMainWorld('__livepl', {
  pokaz: () => ipcRenderer.send('strona:pokaz'),
  powiadomienie: (tytul, tresc) => ipcRenderer.send('strona:powiadomienie', String(tytul || '').slice(0, 200), String(tresc || '').slice(0, 300)),
  mediaZgoda: () => ipcRenderer.invoke('strona:media-zgoda'),
  odznaka: (n) => ipcRenderer.send('strona:odznaka', Number.isInteger(n) ? n : 0),
  schowek: () => ipcRenderer.send('strona:schowek')
});

// strony LivePL w karcie (nowa karta, strona błędu): słownik pakietu języka dla ui/jezyk.js (zob. src/jezyk.js)
// tylko gdy LivePL nie jest po polsku (flaga od src/jezyk.js): po polsku strona nie czeka przy starcie na żadną odpowiedź
if (location.protocol === 'file:' && process.argv.some((a) => a.startsWith('--livepl-jezyk='))) {
  try {
    const j = ipcRenderer.sendSync('livepl:jezyk');
    if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
  } catch { /* zostaje po polsku */ }
}

// strona nowej karty LivePL (plik ui/nowa.html): dodawanie strony na pasek
if (location.protocol === 'file:' && /\/ui\/nowa\.html$/i.test(location.pathname)) {
  contextBridge.exposeInMainWorld('liveplNowa', {
    dodaj: (adres, nazwa) => ipcRenderer.invoke('nowa:dodaj', String(adres || ''), String(nazwa || ''))
  });
}

// strona błędu LivePL (plik ui/blad.html): „Wiem, co robię – wejdź mimo to” przy błędzie certyfikatu
if (location.protocol === 'file:' && /\/ui\/blad\.html$/i.test(location.pathname)) {
  contextBridge.exposeInMainWorld('liveplBlad', {
    wejdz: (trwale) => ipcRenderer.invoke('blad:wejdz', !!trwale)
  });
}

// logowanie do panelu urzędu: tylko na cert.livepl.eu (i adres testowy), resztę sprawdza LivePL
if ((location.protocol === 'https:' && location.hostname === 'cert.livepl.eu') || location.hostname === '127.0.0.1') {
  contextBridge.exposeInMainWorld('liveplCA', {
    stan: () => ipcRenderer.invoke('ca-admin:stan'),
    podpisz: (wyzwanie, odcisk) => ipcRenderer.invoke('ca-admin:podpisz', String(wyzwanie), String(odcisk || ''))
  });
}

// ---------------------------------------------------------------- hasła
// Działa w odizolowanym świecie LivePL: strona nie widzi tych funkcji ani kanałów do LivePL.
// Wykrywa logowanie (pole hasła + login), proponuje zapis i wypełnia formularz dopiero wtedy,
// gdy użytkownik wybierze konto w okienku LivePL.
(function hasla() {
  if (!/^https:$/.test(location.protocol) && !['localhost', '127.0.0.1'].includes(location.hostname)) return;

  const widoczne = (el) => {
    if (!el || el.disabled || el.readOnly) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden';
  };
  const polaHasla = () => [...document.querySelectorAll('input[type="password"]')].filter(widoczne);
  const TYPY_LOGINU = 'input[type="email"], input[type="text"], input[type="tel"], input:not([type])';

  function poleLoginu(haslo) {
    const zakres = haslo.form || document;
    const kandydaci = [...zakres.querySelectorAll(TYPY_LOGINU)].filter(widoczne);
    const opisany = kandydaci.find(el => /username|email/i.test(el.autocomplete || '') || /login|user|mail|e-mail|nazwa/i.test((el.name || '') + ' ' + (el.id || '')));
    if (opisany) return opisany;
    // ostatnie pole tekstowe przed polem hasła
    let wynik = null;
    for (const el of kandydaci) {
      if (el.compareDocumentPosition(haslo) & Node.DOCUMENT_POSITION_FOLLOWING) wynik = el;
    }
    return wynik;
  }

  // rodzaj pola hasła: logowanie, obecne (przy zmianie hasła) albo nowe (rejestracja, zmiana hasła, powtórzenie)
  const OBECNE = /current|old|old[-_ ]?pass|stare|obecne|aktualne|bieżące|biezace/i;
  const NOWE = /new|nowe|confirm|repeat|retype|again|powt|potwierd|register|rejestr|sign[-_ ]?up|create|password2|haslo2/i;
  function rodzajPola(el) {
    const ac = String(el.autocomplete || '').toLowerCase();
    if (ac.includes('new-password')) return 'nowe';
    if (ac.includes('current-password')) return 'obecne';
    const etykieta = el.labels && el.labels[0] ? el.labels[0].textContent : '';
    const opis = [el.name, el.id, el.placeholder, el.getAttribute('aria-label'), etykieta].join(' ');
    if (OBECNE.test(opis)) return 'obecne';
    if (NOWE.test(opis)) return 'nowe';
    const wFormie = polaHasla().filter(p => (p.form || null) === (el.form || null));
    if (wFormie.length >= 3) return wFormie.indexOf(el) === 0 ? 'obecne' : 'nowe';
    if (wFormie.length === 2) return 'nowe';
    return 'logowanie';
  }

  let ostatnio = '';
  function zglos() {
    // przy zmianie hasła i rejestracji liczy się nowe hasło, a nie obecne
    const zWartoscia = polaHasla().filter(p => p.value);
    const haslo = zWartoscia.find(p => rodzajPola(p) === 'nowe') || zWartoscia[0];
    if (!haslo) return;
    const login = poleLoginu(haslo);
    const dane = { login: login ? login.value.trim() : '', haslo: haslo.value };
    const klucz = dane.login + '\u0000' + dane.haslo;
    if (klucz === ostatnio) return;
    ostatnio = klucz;
    setTimeout(() => { if (ostatnio === klucz) ostatnio = ''; }, 4000);
    ipcRenderer.send('hasla:proba', dane);
  }

  document.addEventListener('submit', zglos, true);
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && e.target instanceof HTMLInputElement && (e.target.type === 'password' || polaHasla().length)) zglos();
  }, true);
  document.addEventListener('click', (e) => {
    const b = e.target instanceof Element ? e.target.closest('button, input[type="submit"], [role="button"]') : null;
    if (b && polaHasla().some(p => p.value)) zglos();
  }, true);

  // wybór konta: po kliknięciu w pole loginu albo hasła, jeśli LivePL ma zapisane konta dla tej strony
  // (strona dostaje od LivePL tylko liczbę kont, bez loginów i haseł)
  let konta = null;
  const pokazano = new WeakSet();
  async function poFokusie(e) {
    const el = e.target;
    if (!(el instanceof HTMLInputElement) || pokazano.has(el)) return;
    const czyHaslo = el.type === 'password';
    // pole nowego hasła: LivePL proponuje silne hasło (albo pokazuje trwającą zmianę hasła)
    if (czyHaslo && rodzajPola(el) === 'nowe') {
      pokazano.add(el);
      const r = el.getBoundingClientRect();
      ipcRenderer.send('hasla:nowe-pole', { x: r.left, y: r.bottom });
      return;
    }
    const haslo = czyHaslo ? el : polaHasla()[0];
    if (!haslo || (!czyHaslo && poleLoginu(haslo) !== el)) return;
    if (konta === null) {
      try { konta = Number(await ipcRenderer.invoke('hasla:konta')) || 0; } catch { konta = 0; }
    }
    if (!konta || document.activeElement !== el) return;
    pokazano.add(el);
    const r = el.getBoundingClientRect();
    ipcRenderer.send('hasla:pole', { x: r.left, y: r.bottom, szer: r.width });
  }
  document.addEventListener('focusin', poFokusie, true);

  const ustaw = (pole, wartosc) => {
    if (!pole) return;
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(pole, wartosc);
    pole.dispatchEvent(new Event('input', { bubbles: true }));
    pole.dispatchEvent(new Event('change', { bubbles: true }));
  };
  ipcRenderer.on('hasla:wypelnij', (e, dane) => {
    const haslo = polaHasla()[0];
    if (!haslo || !dane) return;
    konta = null; // po zapisie nowego konta lista mogła się zmienić
    ustaw(poleLoginu(haslo), dane.login || '');
    ustaw(haslo, dane.haslo || '');
    haslo.focus();
  });

  // silne hasło z LivePL: do wszystkich pól nowego hasła w formularzu (nowe i powtórzone)
  ipcRenderer.on('hasla:wpisz-nowe', (e, nowe) => {
    if (typeof nowe !== 'string' || !nowe) return;
    const aktywne = document.activeElement;
    const forma = aktywne && aktywne.form ? aktywne.form : null;
    const pola = polaHasla().filter(p => rodzajPola(p) === 'nowe' && (!forma || p.form === forma));
    for (const p of pola) ustaw(p, nowe);
    if (pola[0]) pola[0].focus();
  });

  // zmiana hasła: obecne hasło do pola obecnego, nowe do pól nowego; LivePL dostaje tylko liczbę wypełnionych pól
  ipcRenderer.on('hasla:zmien', (e, dane) => {
    if (!dane || typeof dane.nowe !== 'string') return;
    let obecne = 0;
    let nowe = 0;
    const pola = polaHasla();
    for (const p of pola) {
      const r = rodzajPola(p);
      if (r === 'nowe') { ustaw(p, dane.nowe); nowe++; } else if (dane.stare) { ustaw(p, dane.stare); obecne++; }
    }
    // sama strona logowania (przed zmianą hasła): wpisujemy też login, jak przy zwykłym wypełnianiu
    const logowanie = !nowe && obecne > 0;
    if (logowanie && dane.login) ustaw(poleLoginu(pola[0]), dane.login);
    ipcRenderer.send('hasla:zmien-wynik', { obecne, nowe, logowanie });
  });
})();

webFrame.executeJavaScript(`(() => {
  const N = window.Notification;
  if (!N || N.__livepl) return;
  class Powiadomienie extends N {
    constructor(tytul, opcje) {
      super(tytul, opcje);
      try { window.__livepl.powiadomienie(tytul, opcje && opcje.body); } catch (e) {}
      this.addEventListener('click', () => { try { window.__livepl.pokaz(); } catch (e) {} });
    }
  }
  Object.defineProperty(Powiadomienie, 'permission', { get: () => N.permission });
  Powiadomienie.requestPermission = (...a) => N.requestPermission(...a);
  Powiadomienie.__livepl = true;
  window.Notification = Powiadomienie;
})();`).catch(() => {});

// Odznaka aplikacji (Badging API): komunikatory i poczty podają nią liczbę nowych wiadomości; LivePL pokazuje ją
// przy ikonie strony na pasku, tak jak liczbę z tytułu. Bez liczby (sama kropka) liczy się jako 1.
webFrame.executeJavaScript(`(() => {
  const nav = navigator;
  if (nav.__liveplOdznaka) return;
  Object.defineProperty(nav, '__liveplOdznaka', { value: true });
  const wyslij = (n) => { try { window.__livepl.odznaka(n); } catch (e) {} };
  nav.setAppBadge = function (n) {
    const x = n === undefined ? 1 : Number(n);
    wyslij(Number.isFinite(x) && x > 0 ? Math.min(Math.floor(x), 99999) : 0);
    return Promise.resolve();
  };
  nav.clearAppBadge = function () { wyslij(0); return Promise.resolve(); };
})();`).catch(() => {});

// Kamera i mikrofon: strona bez zgody nie wylicza urządzeń. Skrypty zabezpieczające banków i czaty (Messenger)
// wołają enumerateDevices() i nasłuchują 'devicechange' już przy wejściu na stronę, a wtedy LivePL sięga po
// sterowniki kamery i mikrofonu i Norton pyta, czy LivePL.exe może ich używać (klient Karola, 27.11).
// Bez zgody strona dostaje listę zastępczą (po jednym urządzeniu każdego rodzaju, bez nazw, jak Safari
// i Firefox), więc dalej widzi, że może poprosić o kamerę. Prośba (getUserMedia) idzie jak dotąd przez okienko
// LivePL; po zgodzie lista i 'devicechange' działają normalnie. Działa w głównej ramce strony i w ramkach
// osadzonych (początek pliku). zrodloZgody: nazwa funkcji w świecie strony, która pyta LivePL o zgodę.
function blokadaMediow(zrodloZgody) {
  return `(() => {
  const md = navigator.mediaDevices;
  if (!md || md.__livepl) return;
  Object.defineProperty(md, '__livepl', { value: true });
  const lista = md.enumerateDevices.bind(md);
  const dodaj = md.addEventListener.bind(md);
  const usun = md.removeEventListener.bind(md);
  const gum = md.getUserMedia ? md.getUserMedia.bind(md) : null;
  let zgoda = false;
  const maZgode = async () => {
    if (!zgoda) { try { zgoda = (await ${zrodloZgody}()) === true; } catch (e) { zgoda = false; } }
    return zgoda;
  };
  const zastepcza = () => ['audioinput', 'videoinput', 'audiooutput'].map((kind) => {
    const d = { deviceId: '', kind, label: '', groupId: '' };
    return Object.assign({ toJSON: () => d }, d);
  });
  const czekajace = [];
  const wypusc = () => { for (const a of czekajace.splice(0)) dodaj(...a); };
  md.enumerateDevices = async function () { return (await maZgode()) ? lista() : zastepcza(); };
  md.addEventListener = function (typ, fn, opcje) {
    if (typ !== 'devicechange') return dodaj(typ, fn, opcje);
    maZgode().then((z) => { if (z) dodaj(typ, fn, opcje); else czekajace.push([typ, fn, opcje]); });
  };
  md.removeEventListener = function (typ, fn, opcje) {
    if (typ === 'devicechange') {
      const i = czekajace.findIndex((a) => a[1] === fn);
      if (i >= 0) czekajace.splice(i, 1);
    }
    return usun(typ, fn, opcje);
  };
  let naZmiane = null;
  const posrednik = (e) => { if (typeof naZmiane === 'function') naZmiane.call(md, e); };
  Object.defineProperty(md, 'ondevicechange', {
    configurable: true,
    get: () => naZmiane,
    set: (fn) => { const bylo = naZmiane; naZmiane = fn; if (!bylo && fn) md.addEventListener('devicechange', posrednik); }
  });
  if (gum) {
    md.getUserMedia = async function (...a) {
      const s = await gum(...a);
      zgoda = true;
      wypusc();
      return s;
    };
  }
})();`;
}
webFrame.executeJavaScript(blokadaMediow('window.__livepl.mediaZgoda')).catch(() => {});

// ---------------------------------------------------------------- strażnik (src/main.js, src/straznik.js)
// Strona coś kopiuje do schowka: LivePL sprawdza, czy to nie polecenie systemowe (fałszywe „nie jesteś robotem”
// każe potem wkleić je do Win+R). Zdarzenia copy/cut widać też tutaj, w odizolowanym świecie LivePL.
window.addEventListener('copy', () => ipcRenderer.send('strona:schowek'), true);
window.addEventListener('cut', () => ipcRenderer.send('strona:schowek'), true);
webFrame.executeJavaScript(`(() => {
  const C = window.Clipboard && Clipboard.prototype;
  if (!C || C.__livepl) return;
  Object.defineProperty(C, '__livepl', { value: true });
  for (const m of ['writeText', 'write']) {
    const f = C[m];
    if (typeof f !== 'function') continue;
    C[m] = function (...a) {
      const p = f.apply(this, a);
      const sygnal = () => { try { window.__livepl.schowek(); } catch (e) {} };
      Promise.resolve(p).then(sygnal, sygnal);
      return p;
    };
  }
})();`).catch(() => {});

// Fałszywa weryfikacja: strona każe nacisnąć Win+R (na Macu otworzyć Terminal), wkleić i nacisnąć Enter, a obok
// jest mowa o robocie, captcha albo weryfikacji. Trzy rzeczy blisko siebie (do 600 znaków), żeby zwykła pomoc
// („naciśnij Win+R i wpisz %appdata%”) nie dawała ostrzeżenia. Sprawdzane po wczytaniu i po kliknięciach
// (okienko z instrukcją zwykle wyskakuje po kliknięciu „Nie jestem robotem”).
(function weryfikacje() {
  if (!/^https?:$/.test(location.protocol)) return;
  const WINR = /(\bwin(dows)?\s*(key|klawisz|button|logo)?\s*["'“”„⊞]*\s*[+＋]\s*["'“”„]*\s*r\b|⊞\s*(win)?\s*[+＋]?\s*["'“”„]*r\b|klawisz(e|a|em)?\s+(z\s+logo\s+)?windows\s*(i|oraz|\+|＋)\s*["'“”„]*r\b|windows\s+(key|button)\s*(and|\+|＋)\s*["'“”„]*r\b)/gi;
  const TERMINAL = /((cmd|command|⌘)\s*[+＋]\s*(space|spacja)|otw[óo]rz\s+terminal|open\s+(the\s+)?terminal|launch\s+terminal)/gi;
  const WKLEJ = /((ctrl|control|strg|cmd|command|⌘)\s*[+＋]\s*["'“”„]*v\b|wklej|\bpaste\b|einf[üu]gen|coller|incolla|pegar|вставьте)/i;
  const WERYF = /(robot|captcha|verif|weryfik|human|człowiek|czlowiek|cloudflare|ray\s*id|ddos|\bbot\b)/i;
  const ROBOT = /(nie\s+jeste[mśs]\s+robotem|i'?\s*a?m\s+not\s+a\s+robot|i\s+am\s+not\s+a\s+robot|verify\s+(that\s+)?you\s+are\s+(a\s+)?human|confirm\s+(that\s+)?you\s+are\s+(a\s+)?human|potwierd[źz],?\s+(że|ze)\s+jeste[śs]\s+cz[łl]owiekiem|human\s+verification|captcha\s+verification|weryfikacja\s+(cz[łl]owieka|captcha|bezpiecze[ńn]stwa))/i;
  const blisko = (t, wzor) => {
    wzor.lastIndex = 0;
    let m;
    while ((m = wzor.exec(t))) {
      const okno = t.slice(Math.max(0, m.index - 600), m.index + 600);
      if (WKLEJ.test(okno) && WERYF.test(okno)) return true;
      if (wzor.lastIndex === m.index) wzor.lastIndex++;
    }
    return false;
  };
  let wyslano = '';
  let ostatnio = 0;
  function sprawdz() {
    if (wyslano === 'winr' || !document.body) return;
    const teraz = Date.now();
    if (teraz - ostatnio < 600) return;
    ostatnio = teraz;
    let t = '';
    try { t = String(document.body.innerText || '').slice(0, 400000); } catch { return; }
    if (blisko(t, WINR) || blisko(t, TERMINAL)) {
      wyslano = 'winr';
      ipcRenderer.send('strona:weryfikacja', 'winr');
    } else if (!wyslano && ROBOT.test(t)) {
      wyslano = 'hosting';
      ipcRenderer.send('strona:weryfikacja', 'hosting');
    }
  }
  const pozniej = (ms) => setTimeout(sprawdz, ms);
  window.addEventListener('DOMContentLoaded', () => { pozniej(800); pozniej(4000); }, { once: true });
  window.addEventListener('load', () => pozniej(1600), { once: true });
  document.addEventListener('click', () => { pozniej(900); pozniej(3000); }, true);
})();
