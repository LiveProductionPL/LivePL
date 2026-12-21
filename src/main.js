'use strict';

// Przeglądarka LivePL – główny proces.
// Okno ma pasek boczny z programami LivePL i górny pasek z adresem; każda strona
// to osobny WebContentsView ułożony pod spodem.

const {
  app, BrowserWindow, WebContentsView, ipcMain, Menu, Tray, nativeImage,
  nativeTheme, session, shell, dialog, clipboard, desktopCapturer, webContents, protocol, net
} = require('electron');
const path = require('path');
const { execFile, execFileSync } = require('child_process');
const aktualizacje = require('./aktualizacje');
const wtyczki = require('./wtyczki');
const dodatki = require('./dodatki');
const katalogDodatkow = require('./katalog-dodatkow'); // nasze wtyczki do zainstalowania jednym kliknięciem
// Rozszerzenia Chrome to osobny, nieobowiązkowy dodatek (dodatki/rozszerzenia-chrome): null, gdy nie jest zainstalowany
const rozszerzenia = () => dodatki.modul('rozszerzenia-chrome');
const ADRES_DODATKOW = 'https://app.livepl.eu/#dodatki';
const naszeCA = require('./nasze-ca');
const certOsobisty = require('./certyfikat-osobisty');
const yubikey = require('./yubikey');
const zaufanie = require('./zaufanie');
const hasla = require('./hasla');
const wycieki = require('./wycieki'); // bezpieczeństwo haseł: wycieki, słabe i powtórzone
const weryfikacja = require('./weryfikacja'); // Windows Hello / Touch ID przed skopiowaniem hasła
const certWin = require('./certyfikaty-windows');
const urzadzenie = require('./urzadzenie');
const dostepAI = require('./dostep-ai');
const wyjatki = require('./wyjatki-certyfikatow');
const bezpiecznyDns = require('./bezpieczny-dns');
const tlumacz = require('./tlumacz');
const samonaprawa = require('./samonaprawa'); // szare okno po awarii procesu grafiki
const pamiec = require('./pamiec'); // programy zjadające pamięć i ich zamykanie (okienko braku pamięci)
const fs = require('fs');

const ID_APLIKACJI = 'pl.livepl.przegladarka';
// macOS: Dock zamiast zasobnika, menu Maca, przyciski okna po lewej; część funkcji jest tylko w Windows
const MAC = process.platform === 'darwin';
const WIN = process.platform === 'win32';
// Linux: zasobnik i przyciski okna jak w Windows; autostart, ikony i aktualizacje po swojemu (linux.js, nakladka-linux.js)
const LINUX = process.platform === 'linux';
const linux = require('./linux');

// livepl-dodatek://: własne strony wtyczek w ich osobnych sesjach (np. ukryte okno rozpoznawania mowy w Dyktowaniu).
// Schemat trzeba zgłosić przed startem aplikacji; obsługę (protocol.handle) daje każda wtyczka w swojej sesji.
protocol.registerSchemesAsPrivileged([
  { scheme: 'livepl-dodatek', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true, stream: true } }
]);
// przyciski okna Maca (zamknij, minimalizuj, pełny ekran) w lewym górnym rogu, nad logo w pasku bocznym
const PRZYCISKI_MACA = { x: 10, y: 14 };
// Układ „Reżyserka”: kanały po lewej, strona jak monitor w ramce, pasek wiadomości na dole.
const PASEK_BOCZNY = 72;
const PASEK_GORNY = 38;
// przyciski okna (minimalizuj, maksymalizuj, zamknij) niższe niż górny pasek, żeby nie dotykały ramki strony
const WYSOKOSC_PRZYCISKOW_OKNA = 28;
const MARGINES_PRAWY = 12;
const PASEK_DOLNY = 48;
const ZAOKRAGLENIE = 10;
const KATALOG = path.join(__dirname, '..');
const UI = path.join(KATALOG, 'ui');
// czerwona wstęga na jasne tła, biała wstęga z czerwonymi falami na ciemne
// (Linux nie czyta plików .ico: tam PNG, a oknu ikona programu jak w menu programów)
const IKONA_JASNA = LINUX ? path.join(KATALOG, 'assets', 'linux', 'zasobnik-jasna.png') : path.join(KATALOG, 'assets', 'wstega-jasna.ico');
const IKONA_CIEMNA = LINUX ? path.join(KATALOG, 'assets', 'linux', 'zasobnik-ciemna.png') : path.join(KATALOG, 'assets', 'wstega-ciemna.ico');
const IKONA_OKNA_LINUX = path.join(KATALOG, 'assets', 'linux', 'livepl-256.png');
let IKONA = IKONA_JASNA;
const PARTYCJA = 'persist:livepl';
const KOLORY = {
  jasny: { tlo: '#e9ecef', symbole: '#1d2733', strona: '#ffffff' },
  ciemny: { tlo: '#0d0f12', symbole: '#d6dbe1', strona: '#16191e' }
};
const POWIEKSZENIA = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3];
const STARTUJ_W_TLE = process.argv.includes('--w-tle');

if (WIN) app.setAppUserModelId(ID_APLIKACJI);
app.setName('LivePL');

if (!app.hasSingleInstanceLock() && !app.requestSingleInstanceLock()) {
  app.quit();
  return;
}

// ---------------------------------------------------------------- ustawienia

const ustawienia = {
  okno: null,
  chowajDoZasobnika: true,
  autoAktualizacje: true,
  dymekZasobnika: false,
  ostatnia: null,
  motyw: 'auto', // auto (od zachodu do wschodu słońca noc, w dzień jak Windows), dzien, noc
  ai: 'wylaczony', // dostęp dla AI (Claude i inne przez MCP): wylaczony, czytanie, pelny
  wtyczki: {} // włączone i wyłączone wtyczki LivePL: { id: true/false }, bez wpisu = jak domyślnie
};
const plikUstawien = () => path.join(app.getPath('userData'), 'ustawienia.json');
let zapisUstawien = null;

function wczytajUstawienia() {
  try {
    Object.assign(ustawienia, JSON.parse(fs.readFileSync(plikUstawien(), 'utf8')));
  } catch { /* pierwszy start */ }
}

function zapiszUstawieniaTeraz() {
  clearTimeout(zapisUstawien);
  try {
    fs.writeFileSync(plikUstawien(), JSON.stringify(ustawienia, null, 2));
  } catch { /* bez znaczenia */ }
}

function zapiszUstawienia() {
  clearTimeout(zapisUstawien);
  zapisUstawien = setTimeout(zapiszUstawieniaTeraz, 500);
}

// tryb dzień i noc: przełącznik przy zegarze; obejmuje pasek, panele i strony (prefers-color-scheme).
// „Automatycznie”: od zachodu do wschodu słońca w Lesznie noc, w dzień jak Windows
// (ciemny Windows daje więc ciemny LivePL także w dzień). Przełącza się samo, bez ponownego uruchamiania.
const slonce = require('./slonce');
const TRYBY_MOTYWU = { auto: 'system', dzien: 'light', noc: 'dark' };
const LESZNO = { szerokosc: 51.8406, dlugosc: 16.5751 };
// LIVEPL_CZAS_MOTYWU (do testów): udawany czas tylko dla trybu dzień i noc, np. 15:57 albo 2026-11-19T15:57
const przesuniecieCzasuMotywu = slonce.przesuniecie(process.env.LIVEPL_CZAS_MOTYWU);
let nocMotywu = null; // noc trwająca albo najbliższa: { od: zachód, do: wschód }
let zegarMotywu = null;

function zastosujMotyw() {
  if (!TRYBY_MOTYWU[ustawienia.motyw]) ustawienia.motyw = 'auto';
  clearTimeout(zegarMotywu);
  const teraz = new Date(Date.now() + przesuniecieCzasuMotywu);
  nocMotywu = slonce.noc(teraz, LESZNO.szerokosc, LESZNO.dlugosc);
  let zrodlo = TRYBY_MOTYWU[ustawienia.motyw];
  if (ustawienia.motyw === 'auto') {
    const trwaNoc = teraz >= nocMotywu.od;
    if (trwaNoc) zrodlo = 'dark';
    // następne sprawdzenie o najbliższym wschodzie albo zachodzie, a najpóźniej za 10 minut
    // (po uśpieniu komputera albo przestawieniu zegara)
    const doZmiany = (trwaNoc ? nocMotywu.do : nocMotywu.od) - teraz;
    zegarMotywu = setTimeout(odswiezMotyw, Math.min(doZmiany + 1000, 10 * 60 * 1000));
  }
  if (nativeTheme.themeSource !== zrodlo) nativeTheme.themeSource = zrodlo;
}

function odswiezMotyw() {
  zastosujMotyw();
  wyslijStan(); // godziny w podpowiedzi przycisku
}

// godziny zachodu i wschodu do podpowiedzi przycisku przy zegarze, np. { od: '15:58', do: '7:21' }
function nocMotywuTekst() {
  if (!nocMotywu) return null;
  const g = (chwila) => {
    const d = new Date(chwila.getTime() + 30 * 1000); // do pełnej minuty, jak na tvml.pl
    return d.getHours() + ':' + String(d.getMinutes()).padStart(2, '0');
  };
  return { od: g(nocMotywu.od), do: g(nocMotywu.do) };
}

// ---------------------------------------------------------------- programy

let programy = [];
let programyPodstawowe = [];
let programyUkryte = []; // nie na pasku, tylko kafelki na nowej karcie (np. Klient, Serwer)
let yubikeyObecny = false;
let zaufaneHosty = []; // tylko nasze programy z programy.json, nie strony dopisane przez użytkownika

function wczytajProgramy() {
  const plik = path.join(KATALOG, 'programy.json');
  try {
    const lista = JSON.parse(fs.readFileSync(plik, 'utf8'));
    return lista
      .filter(p => p && p.id && p.adres)
      .map(p => ({ ...p, host: new URL(p.adres).hostname }));
  } catch (e) {
    dialog.showErrorBox('LivePL', 'Nie udało się wczytać listy programów (programy.json).\n\n' + e.message);
    return [];
  }
}

// ---------------------------------------------------------------- własne strony na pasku
// Każdy może przypiąć dowolną stronę (bieżącą kartę albo wpisany adres). Lista jest w ustawieniach.

const ID_STRONY = /^w-[a-f0-9]{8}$/;

function bezpiecznaIkonka(u) {
  if (typeof u !== 'string') return null;
  if (/^https?:\/\//i.test(u) && u.length < 600) return u;
  if (/^data:image\/(png|x-icon|vnd\.microsoft\.icon|gif|webp|jpeg|svg\+xml);base64,/i.test(u) && u.length < 100000) return u;
  return null;
}

function skrotNazwy(nazwa, host) {
  const zNazwy = String(nazwa || '').trim().split(/\s+/)[0] || '';
  const zHosta = String(host || '').replace(/^www\./, '').split('.')[0] || '';
  const s = zNazwy || zHosta || 'Strona';
  return (s.charAt(0).toUpperCase() + s.slice(1)).slice(0, 10);
}

// krótki podpis pod ikoną na pasku, ustawiany z menu ikony (prawy klik); pusty = bez podpisu
const MAKS_PODPISU = 14;
function podpisIkony(id) {
  const m = ustawienia.podpisyIkon;
  const t = m && typeof m === 'object' && !Array.isArray(m) ? m[id] : '';
  return typeof t === 'string' ? t.slice(0, MAKS_PODPISU) : '';
}

function ustawPodpisIkony(id, tekst) {
  if (typeof id !== 'string' || !programy.some(p => p.id === id)) return;
  const m = ustawienia.podpisyIkon && typeof ustawienia.podpisyIkon === 'object' && !Array.isArray(ustawienia.podpisyIkon)
    ? { ...ustawienia.podpisyIkon } : {};
  const t = String(tekst || '').replace(/\s+/g, ' ').trim().slice(0, MAKS_PODPISU);
  if (t) m[id] = t; else delete m[id];
  ustawienia.podpisyIkon = m;
  zapiszUstawienia();
  wyslijStan();
}

function listaWlasnych() {
  return (Array.isArray(ustawienia.wlasneStrony) ? ustawienia.wlasneStrony : [])
    .filter(s => s && ID_STRONY.test(String(s.id)) && /^https?:\/\//i.test(String(s.adres)));
}

// Urząd (cert.livepl.eu) jest na pasku tylko z włożonym YubiKey albo gdy jego karta jest otwarta
function widoczny(p) {
  return !p.tylkoZYubiKey || yubikeyObecny || karty.has(p.id);
}

// Programy LivePL (Poczta, Live Production, TVML, Urząd), które ktoś schował z paska: w menu ikony
// (prawy klik) albo w Ustawieniach → Ikony na pasku (Karol, 25.11: „jak ktoś ich nie chce, ma mieć opcję
// wyłączenia”). Schowany program nie jest wtedy programem: nie ładuje się w tle, a jego adres otwiera się
// jak zwykła strona w karcie. Włączenie z powrotem stawia go na dawnym miejscu.
function schowaneProgramy() {
  const l = ustawienia.schowaneProgramy;
  return Array.isArray(l) ? l.filter(id => typeof id === 'string') : [];
}

// obrazek programu ze strony (np. logo TVML), w nocy wersja nocna; ścieżka względem folderu ui
function obrazekProgramu(p) {
  if (!p.obrazek) return '';
  return '../' + ((nativeTheme.shouldUseDarkColors && p.obrazekNoc) || p.obrazek);
}

function zbudujProgramy() {
  const schowane = new Set(schowaneProgramy());
  const podstawowe = programyPodstawowe.filter(p => !schowane.has(p.id));
  // strona dopisana przez użytkownika, która jest już naszym programem, nie dubluje się na pasku
  const juzSa = new Set(podstawowe.map(p => bezKoncowegoUkosnika(p.adres)));
  const wlasne = listaWlasnych().filter(s => !juzSa.has(bezKoncowegoUkosnika(s.adres))).map(s => ({
    id: s.id,
    nazwa: String(s.nazwa || hostZ(s.adres)),
    skrot: String(s.skrot || skrotNazwy(s.nazwa, hostZ(s.adres))),
    adres: s.adres,
    ikona: 'strona',
    ikonka: bezpiecznaIkonka(s.ikonka),
    ikonkaZ: typeof s.ikonkaZ === 'string' ? s.ikonkaZ : '',
    wlasny: true,
    wTle: czyKomunikator(s),
    host: hostZ(s.adres)
  }));
  programy = ulozWedlugKolejnosci([...podstawowe, ...wlasne]);
  // otwarte karty przypiętych stron wskazują na aktualne wpisy
  for (const p of wlasne) {
    const k = karty.get(p.id);
    if (k) k.program = p;
  }
}

// kolejność ikon na pasku ustawiona przeciąganiem (ustawienia.kolejnoscProgramow);
// programy spoza zapisanej listy (np. nowe albo świeżo przypięte) idą na koniec w zwykłej kolejności
function ulozWedlugKolejnosci(lista) {
  const zapisana = Array.isArray(ustawienia.kolejnoscProgramow) ? ustawienia.kolejnoscProgramow : [];
  const miejsce = new Map(zapisana.map((id, i) => [id, i]));
  return lista
    .map((p, i) => ({ p, klucz: miejsce.has(p.id) ? miejsce.get(p.id) : zapisana.length + i }))
    .sort((a, b) => a.klucz - b.klucz)
    .map(x => x.p);
}

// pasek przysyła nową kolejność widocznych ikon; ukryte (np. Urząd bez YubiKey) zostają na swoich miejscach
function ustawKolejnoscProgramow(ids) {
  const widoczne = programy.filter(widoczny).map(p => p.id);
  if (!Array.isArray(ids) || ids.length !== widoczne.length || new Set(ids).size !== ids.length ||
      !ids.every(id => typeof id === 'string' && widoczne.includes(id))) {
    wyslijStan();
    return;
  }
  let j = 0;
  const nowa = programy.map(p => (widoczny(p) ? ids[j++] : p.id));
  // schowane z paska zostają w zapisanej kolejności, żeby po włączeniu wróciły na swoje miejsce
  const schowane = new Set(schowaneProgramy());
  const stara = Array.isArray(ustawienia.kolejnoscProgramow) ? ustawienia.kolejnoscProgramow : [];
  stara.forEach((id, i) => { if (schowane.has(id) && !nowa.includes(id)) nowa.splice(Math.min(i, nowa.length), 0, id); });
  ustawienia.kolejnoscProgramow = nowa;
  zapiszUstawienia();
  zbudujProgramy();
  wyslijStan();
}

// karta przeciągnięta w inne miejsce listy kart
function przesunKarte(id, gdzie) {
  const i = dodatkowe.indexOf(id);
  const n = Math.max(0, Math.min(dodatkowe.length - 1, Math.round(Number(gdzie) || 0)));
  if (i >= 0 && i !== n) {
    dodatkowe.splice(i, 1);
    dodatkowe.splice(n, 0, id);
  }
  wyslijStan();
}

function zapiszWlasne(lista) {
  ustawienia.wlasneStrony = lista;
  zapiszUstawienia();
  zbudujProgramy();
}

const nowyIdStrony = () => 'w-' + require('crypto').randomBytes(4).toString('hex');

// bieżąca karta staje się przypiętą stroną (bez przeładowania)
function przypnijKarte(id) {
  const k = karty.get(id);
  if (!k || k.program || k.nowa || !/^https?:/i.test(k.adres || '')) return;
  const host = hostZ(k.adres);
  const nazwa = skroc(String(k.tytul || '').trim() || host.replace(/^www\./, ''), 40);
  const wpis = { id: nowyIdStrony(), nazwa, skrot: skrotNazwy('', host), adres: k.adres, ikonka: bezpiecznaIkonka(k.ikonka) };
  zapiszWlasne([...listaWlasnych(), wpis]);
  karty.delete(id);
  dodatkowe = dodatkowe.filter(x => x !== id);
  k.id = wpis.id;
  k.program = programy.find(p => p.id === wpis.id);
  karty.set(wpis.id, k);
  if (aktywnaId === id) aktywnaId = wpis.id;
  if (pelnyEkran === id) pelnyEkran = wpis.id;
  dodajWiadomosc(`Dodano do paska: ${nazwa}`);
  wyslijStan();
}

// dopisanie strony z adresu (ekran „Moje strony na pasku”); zwraca opis błędu albo null
function dodajStrone(dane) {
  let adres = String((dane && dane.adres) || '').trim();
  if (!adres) return 'Wpisz adres strony';
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(adres)) adres = 'https://' + adres;
  let u;
  try { u = new URL(adres); } catch { return 'To nie jest poprawny adres strony'; }
  if (!/^https?:$/.test(u.protocol) || !u.hostname.includes('.')) return 'Adres ma wyglądać np. tak: https://example.com';
  if (listaWlasnych().some(s => bezKoncowegoUkosnika(s.adres) === bezKoncowegoUkosnika(u.href))) return 'Ta strona już jest na pasku';
  const nazwa = skroc(String((dane && dane.nazwa) || '').trim() || u.hostname.replace(/^www\./, ''), 40);
  zapiszWlasne([...listaWlasnych(), { id: nowyIdStrony(), nazwa, skrot: skrotNazwy((dane && dane.nazwa) || '', u.hostname), adres: u.href, ikonka: null }]);
  dodajWiadomosc(`Dodano do paska: ${nazwa}`);
  wyslijStan();
  return null;
}

function zmienNazweStrony(id, nazwa) {
  const n = skroc(String(nazwa || '').trim(), 40);
  if (!n) return;
  zapiszWlasne(listaWlasnych().map(s => (s.id === id ? { ...s, nazwa: n, skrot: skrotNazwy(n, hostZ(s.adres)) } : s)));
  wyslijStan();
}

// odpięta strona, jeśli jest otwarta, zostaje zwykłą kartą
function odepnijStrone(id) {
  const lista = listaWlasnych();
  if (!lista.some(s => s.id === id)) return;
  zapiszWlasne(lista.filter(s => s.id !== id));
  if (ustawienia.podpisyIkon && typeof ustawienia.podpisyIkon === 'object') delete ustawienia.podpisyIkon[id];
  const k = karty.get(id);
  if (k) {
    const noweId = 'k' + (licznikKart++);
    karty.delete(id);
    k.id = noweId;
    k.program = null;
    karty.set(noweId, k);
    dodatkowe.push(noweId);
    if (aktywnaId === id) aktywnaId = noweId;
    if (pelnyEkran === id) pelnyEkran = noweId;
  }
  if (ustawienia.ostatnia === id) ustawienia.ostatnia = null;
  dodajWiadomosc('Odpięto stronę z paska');
  wyslijStan();
}

// program LivePL znika z paska: jego karta się zamyka (Poczta przestaje działać w tle)
function schowajProgram(id) {
  const p = programyPodstawowe.find(x => x.id === id);
  const schowane = schowaneProgramy();
  if (!p || schowane.includes(id)) return;
  // bez zapisanej kolejności zapisujemy obecną, żeby program po włączeniu wrócił na swoje miejsce
  if (!Array.isArray(ustawienia.kolejnoscProgramow) || !ustawienia.kolejnoscProgramow.length) {
    ustawienia.kolejnoscProgramow = programy.map(x => x.id);
  }
  ustawienia.schowaneProgramy = [...schowane, id];
  if (ustawienia.ostatnia === id) ustawienia.ostatnia = null;
  zapiszUstawienia();
  zbudujProgramy();
  zamknijKarteProgramu(id);
  usunWiadomosci(w => w.kartaId === id);
  dodajWiadomosc(`Schowano z paska: ${p.nazwa}. Wróci po zaznaczeniu w menu ⋮ → Ustawienia → Ikony na pasku`, {}, 20 * 1000);
  wyslijStan();
}

function pokazProgram(id) {
  const schowane = schowaneProgramy();
  if (!schowane.includes(id)) return;
  ustawienia.schowaneProgramy = schowane.filter(x => x !== id);
  zapiszUstawienia();
  zbudujProgramy();
  const p = programy.find(x => x.id === id);
  // Poczta znowu ładuje się w tle, żeby działały powiadomienia i licznik nieprzeczytanych
  if (p && p.przyStarcie) kartaProgramu(p);
  wyslijStan();
}

function zamknijKarteProgramu(id) {
  const k = karty.get(id);
  if (!k) return;
  clearTimeout(k.spadekLicznika);
  karty.delete(id);
  if (pelnyEkran === id) pelnyEkran = null;
  try { win.contentView.removeChildView(k.widok); } catch { /* okno już zamknięte */ }
  try { k.wc.close(); } catch { /* już zamknięta */ }
  if (aktywnaId === id) {
    aktywnaId = null;
    const nastepna = dodatkowe[0] || (programy.find(widoczny) || {}).id;
    if (nastepna) przejdzDo(nastepna);
    else nowaKarta(null);
  }
}

// Ikonka przypiętej strony na następny start. Zapisujemy sam obrazek (data:), pobrany w sesji stron LivePL
// (ciasteczka, wyjątki certyfikatów, urząd LivePL), a nie tylko jego adres: pasek nie musi go potem pobierać sam,
// więc ikonka jest od razu po uruchomieniu także przy stronach z logowaniem i urządzeniach w sieci z własnym
// certyfikatem (zgłoszenie Karola 28.11: po ponownym uruchomieniu same globusy). ikonkaZ: adres, z którego jest obrazek.
const NAJWIEKSZA_IKONKA = 72 * 1024;

function typIkonki(b, naglowek) {
  if (b.length > 8 && b[0] === 0x89 && b.toString('latin1', 1, 4) === 'PNG') return 'image/png';
  if (b.length > 6 && b[0] === 0 && b[1] === 0 && (b[2] === 1 || b[2] === 2) && b[3] === 0) return 'image/x-icon';
  if (b.toString('latin1', 0, 4) === 'GIF8') return 'image/gif';
  if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
  if (b.toString('latin1', 0, 4) === 'RIFF' && b.toString('latin1', 8, 12) === 'WEBP') return 'image/webp';
  const poczatek = b.toString('utf8', 0, Math.min(b.length, 1024)).toLowerCase();
  if (poczatek.includes('<svg') && (/svg/.test(String(naglowek || '')) || /^\s*(<\?xml|<svg|<!--)/.test(poczatek))) return 'image/svg+xml';
  return null;
}

async function pobierzIkonke(url) {
  if (/^data:/i.test(url)) return bezpiecznaIkonka(url);
  if (!/^https?:\/\//i.test(url)) return null;
  const przerwij = new AbortController();
  const czas = setTimeout(() => przerwij.abort(), 15000);
  try {
    const odp = await session.fromPartition(PARTYCJA).fetch(url, { signal: przerwij.signal, credentials: 'include' });
    if (!odp.ok) return null;
    let bufor = Buffer.from(await odp.arrayBuffer());
    if (!bufor.length || bufor.length > NAJWIEKSZA_IKONKA) return null;
    let typ = typIkonki(bufor, odp.headers.get('content-type'));
    if (!typ) return null;
    // duży obrazek PNG/JPEG zmniejszamy do 64 px, żeby ustawienia zostały małe
    if (bufor.length > 16 * 1024 && (typ === 'image/png' || typ === 'image/jpeg')) {
      const obraz = nativeImage.createFromBuffer(bufor);
      if (!obraz.isEmpty()) {
        const mniejszy = obraz.resize({ width: 64, quality: 'best' }).toPNG();
        if (mniejszy.length && mniejszy.length < bufor.length) { bufor = mniejszy; typ = 'image/png'; }
      }
    }
    return bezpiecznaIkonka(`data:${typ};base64,${bufor.toString('base64')}`);
  } catch {
    return null;
  } finally {
    clearTimeout(czas);
  }
}

function zapiszIkonke(id, url, obrazek) {
  const lista = listaWlasnych();
  const s = lista.find(x => x.id === id);
  if (!s) return;
  const nowa = obrazek || url;
  if (s.ikonka === nowa && s.ikonkaZ === url) return;
  s.ikonka = nowa;
  s.ikonkaZ = url;
  ustawienia.wlasneStrony = lista;
  zapiszUstawienia();
  const p = programy.find(x => x.id === id);
  if (p) { p.ikonka = bezpiecznaIkonka(nowa); p.ikonkaZ = url; }
  wyslijStan();
}

function zapamietajIkonke(k) {
  if (!k.program || !k.program.wlasny) return;
  const url = bezpiecznaIkonka(k.ikonka);
  if (!url) return;
  const id = k.program.id;
  const s = listaWlasnych().find(x => x.id === id);
  if (!s || (s.ikonkaZ === url && /^data:/i.test(s.ikonka || ''))) return;
  pobierzIkonke(url)
    .then((obrazek) => obrazek || ikonkaZeStrony(k, url))
    .then((obrazek) => zapiszIkonke(id, url, obrazek));
}

// Gdy sesja nie pobierze ikonki (np. urządzenie w sieci z certyfikatem przyjętym przez „Wejdź mimo to”),
// a ikonka jest z tej samej strony: pobieramy ją z wnętrza otwartej strony (w osobnym świecie JavaScriptu).
async function ikonkaZeStrony(k, url) {
  try {
    const wc = k.wc;
    if (!wc || wc.isDestroyed() || new URL(url).origin !== new URL(wc.getURL()).origin) return null;
    const kod = `fetch(${JSON.stringify(url)}).then((r) => (r.ok ? r.arrayBuffer() : null)).then((b) => {
      if (!b || b.byteLength > ${NAJWIEKSZA_IKONKA}) return null;
      let s = ''; const u = new Uint8Array(b);
      for (let i = 0; i < u.length; i++) s += String.fromCharCode(u[i]);
      return btoa(s);
    }).catch(() => null)`;
    const b64 = await wc.executeJavaScriptInIsolatedWorld(1999, [{ code: kod }]);
    if (typeof b64 !== 'string' || !b64) return null;
    const typ = typIkonki(Buffer.from(b64, 'base64'), '');
    return typ ? bezpiecznaIkonka(`data:${typ};base64,${b64}`) : null;
  } catch {
    return null;
  }
}

// Przy starcie: strony zapisane z samym adresem ikonki (sprzed 0.1.28) albo bez ikonki dostają obrazek w tle.
// Strona bez ikonki: /favicon.ico z jej adresu. Nieudana próba co najwyżej raz na dobę (ikonkaProba).
async function uzupelnijIkonki() {
  for (const s of listaWlasnych()) {
    if (/^data:/i.test(s.ikonka || '')) continue;
    if (s.ikonkaProba && Date.now() - s.ikonkaProba < 24 * 3600 * 1000) continue;
    let url = bezpiecznaIkonka(s.ikonka);
    if (!url) { try { url = new URL('/favicon.ico', s.adres).href; } catch { continue; } }
    const obrazek = await pobierzIkonke(url);
    if (obrazek) zapiszIkonke(s.id, url, obrazek);
    else {
      s.ikonkaProba = Date.now();
      zapiszUstawienia();
    }
  }
}

// przypięta strona: zapisany obrazek, chyba że otwarta strona ma ikonkę z innego adresu (wtedy ten adres)
function ikonkaWlasnej(p, k) {
  const teraz = bezpiecznaIkonka(k && k.ikonka);
  if (p.ikonka && /^data:/i.test(p.ikonka) && (!teraz || teraz === p.ikonkaZ)) return p.ikonka;
  return teraz || p.ikonka || '';
}

function hostZ(url) {
  try { return new URL(url).hostname; } catch { return ''; }
}

function pasujeHost(host, wzor) {
  return !!host && (host === wzor || host.endsWith('.' + wzor));
}

function nasza(url) {
  const h = hostZ(url);
  return zaufaneHosty.some(z => pasujeHost(h, z));
}

function bezKoncowegoUkosnika(url) {
  return String(url || '').replace(/#.*$/, '').replace(/\/+$/, '');
}

function programStartowy(url) {
  const u = bezKoncowegoUkosnika(url);
  return programy.find(p => bezKoncowegoUkosnika(p.adres) === u) || null;
}

// Kreska między zapisanymi stronami (programami) a otwartymi kartami da się przesunąć myszą (Karol, 25.11).
// Zapamiętujemy wysokość listy programów w pikselach; null = układ automatyczny, WSZYSTKIE = cała lista.
const WSZYSTKIE_PROGRAMY = 9999;
function poprawnaWysokoscProgramow(h) {
  return Number.isInteger(h) && h >= 40 && h <= WSZYSTKIE_PROGRAMY ? h : null;
}

// Liczba nowych wiadomości z tytułu strony. Komunikatory i poczty zapisują ją różnie (Karol, 6.12: „pokazują
// się nowe wiadomości na FB, nasza poczta, ale już inne programy nie”):
// „(3) Facebook”, „[3] Discord”, „(99+) WhatsApp”; „3 nieprzeczytane”, „(2 unread) Yahoo”, „5 nowych wiadomości”;
// „Odebrane (3) – Gmail”, „Poczta Interia (3)”, „Inbox (1,234) – Zoho Mail” (liczba w nawiasie przy słowach
// od poczty i wiadomości; same lata w nawiasie, np. „(2024)”, się nie liczą).
const SLOWA_WIADOMOSCI = /poczt|mail|odebrane|skrzynk|inbox|wiadomo|messag|czat|chat|messenger|komunikat|rozmow/i;
function licznikZTytulu(tytul) {
  const t = String(tytul || '');
  const liczba = (s) => Number(String(s).replace(/[\s,.  ]/g, ''));
  let m = t.match(/^\s*[(\[](\d{1,5})\+?[)\]]/);
  if (m) return liczba(m[1]);
  m = t.match(/(\d{1,5})\+?\s*(?:nieprzeczytan|nowe wiadomo|nowych wiadomo|nowa wiadomo|nowe powiadomie|unread|new messages?)/i);
  if (m) return liczba(m[1]);
  if (SLOWA_WIADOMOSCI.test(t)) {
    m = t.match(/[(\[](\d{1,3}(?:[ ,.  ]\d{3})*)\+?[)\]]/);
    if (m) return liczba(m[1]);
  }
  return 0;
}

// Strony z wiadomościami: znane komunikatory i poczty (też pod adresem poczta.*, mail.*, webmail.*, chat.*).
// Przypięta na pasku taka strona działa w tle jak nasza Poczta: ładuje się po starcie i nie usypia, żeby
// licznik i powiadomienia przychodziły bez otwierania jej. Każda inna przypięta strona, która raz pokaże licznik,
// dostaje to samo (s.wiadomosci = true); wyłącza się to prawym klikiem na ikonie (s.wiadomosci = false).
const KOMUNIKATORY = /(^|\.)(facebook\.com|messenger\.com|whatsapp\.com|instagram\.com|linkedin\.com|x\.com|twitter\.com|discord\.com|slack\.com|telegram\.org|teams\.microsoft\.com|teams\.live\.com|teams\.cloud\.microsoft|outlook\.live\.com|outlook\.office\.com|outlook\.office365\.com|outlook\.cloud\.microsoft|mail\.google\.com|chat\.google\.com|mail\.proton\.me|mail\.yahoo\.com|mail\.zoho\.com|mail\.zoho\.eu|poczta\.onet\.pl|poczta\.wp\.pl|poczta\.interia\.pl|poczta\.o2\.pl|poczta\.gazeta\.pl|web\.skype\.com|signal\.org|viber\.com|web\.threema\.ch)$/i;
function czyKomunikatorAdres(adres) {
  const h = hostZ(adres);
  if (!h) return false;
  return KOMUNIKATORY.test(h) || /^(poczta|mail|webmail|chat|czat)\./i.test(h);
}
function czyKomunikator(s) {
  if (!s) return false;
  if (s.wiadomosci === true || s.wiadomosci === false) return s.wiadomosci;
  return czyKomunikatorAdres(s.adres);
}

// ---------------------------------------------------------------- okno i karty

let win = null;
let tray = null;
let wychodzimy = false;
const karty = new Map();
let dodatkowe = [];
let aktywnaId = null;
let licznikKart = 1;
let pelnyEkran = null;
const zamkniete = [];

function kolory() {
  return nativeTheme.shouldUseDarkColors ? KOLORY.ciemny : KOLORY.jasny;
}

function wyslij(kanal, dane) {
  if (win && !win.isDestroyed()) win.webContents.send(kanal, dane);
}

function laduj(k, url) {
  // karta odłożona albo uśpiona dostała nowy adres (np. od AI): przy otwarciu nie wraca do starego
  k.odlozona = null;
  k.uspiona = false;
  k.wc.loadURL(url).catch(() => { /* błąd obsługuje did-fail-load */ });
}

function utworzWidok(program) {
  const widok = new WebContentsView({
    webPreferences: {
      partition: PARTYCJA,
      contextIsolation: true,
      sandbox: true,
      spellcheck: true,
      plugins: true,
      backgroundThrottling: !(program && program.wTle),
      // preload także w ramkach osadzonych (iframe), tylko dla blokady listy kamer i mikrofonów: bez Node,
      // w piaskownicy; preload-strona.js i preload-tlumacz.js w ramkach kończą się od razu
      nodeIntegrationInSubFrames: true,
      preload: path.join(__dirname, 'preload-strona.js')
    }
  });
  widok.setBackgroundColor(TLO_WWW);
  try { widok.setBorderRadius(ZAOKRAGLENIE); } catch { /* starszy Electron */ }
  return widok;
}

// Tło pod stroną jak w Chrome. Strony WWW leżą na białym: strona bez własnego tła zakłada białe (np. pasek boczny
// App Store Connect na ciemnym tle był nieczytelny, Karol 24.11), a strona z ciemnym trybem (color-scheme: dark)
// i tak maluje swoje ciemne tło. Nasze strony (nowa karta, błąd) mają kolor motywu, żeby nocą nie błyskały bielą.
const TLO_WWW = '#ffffff';
function tloStrony(url) {
  return /^file:/i.test(url || '') ? kolory().strona : TLO_WWW;
}

function nowyObiektKarty(id, program, widok) {
  return {
    id, program, widok,
    wc: widok.webContents,
    tytul: program ? program.nazwa : 'Nowa karta',
    adres: '',
    ikonka: null,
    laduje: false,
    licznik: 0,
    blad: null,
    nowa: !program,
    szukanie: false,
    ostatnio: Date.now() // ostatnie użycie (do usypiania nieużywanych kart)
  };
}

function dodajWidok(k) {
  win.contentView.addChildView(k.widok);
  k.widok.setVisible(false);
  podepnij(k);
  ulozWidoki();
}

function kartaProgramu(p) {
  let k = karty.get(p.id);
  if (!k) {
    k = nowyObiektKarty(p.id, p, utworzWidok(p));
    karty.set(p.id, k);
    dodajWidok(k);
    laduj(k, p.adres);
  }
  return k;
}

function nowaKarta(url, { aktywuj: czyAktywowac = true, po = null, odloz = false, tytul = '', ikonka = null } = {}) {
  const id = 'k' + (licznikKart++);
  const k = nowyObiektKarty(id, null, utworzWidok(null));
  karty.set(id, k);
  const i = po ? dodatkowe.indexOf(po) : -1;
  if (i >= 0) {
    // kolejne karty otwierane z tej samej karty ustawiają się za nią po kolei
    let j = i + 1;
    while (j < dodatkowe.length && karty.get(dodatkowe[j]) && karty.get(dodatkowe[j]).otwartaZ === po) j++;
    dodatkowe.splice(j, 0, id);
  } else {
    dodatkowe.push(id);
  }
  k.otwartaZ = po;
  dodajWidok(k);
  if (url) {
    k.nowa = false;
    k.adres = url;
    if (odloz) {
      k.odlozona = url;
      if (tytul) k.tytul = tytul;
      if (ikonka) k.ikonka = ikonka; // ikonka z poprzedniego razu, zanim strona się wczyta
    } else {
      laduj(k, url);
    }
  } else {
    otworzStroneNowejKarty(k);
  }
  if (czyAktywowac) aktywuj(id); else wyslijStan();
  return k;
}

// klik w logo LivePL (Karol, 6.12: „jak kliknę na logo, też powinna pokazać się strona startowa”):
// otwarta, pusta strona startowa zostaje użyta ponownie, żeby nie mnożyć kart
function stronaStartowa() {
  const pusta = [...karty.values()].find(x => x.nowa && !x.program);
  if (pusta) aktywuj(pusta.id); else nowaKarta(null);
}

function otworzStroneNowejKarty(k) {
  // oba obrazki: strona sama wybiera dzienny albo nocny, także po przełączeniu trybu przy otwartej karcie
  const opis = p => ({
    nazwa: p.nazwa, opis: p.opis || '', ikona: p.ikona, adres: p.adres, wlasny: !!p.wlasny, szeroki: !!p.szeroki,
    obrazek: p.obrazek ? '../' + p.obrazek : '', obrazekNoc: p.obrazekNoc ? '../' + p.obrazekNoc : ''
  });
  // schowane z paska programy LivePL dalej są pod ręką jako kafelki (otwierają się jak zwykłe strony)
  const schowane = new Set(schowaneProgramy());
  const wiecej = [...programyPodstawowe.filter(p => schowane.has(p.id) && !p.tylkoZYubiKey), ...programyUkryte];
  const dane = { naPasku: programy.filter(widoczny).map(opis), wiecej: wiecej.map(opis) };
  k.widok.setBackgroundColor(kolory().strona);
  k.wc.loadFile(path.join(UI, 'nowa.html'), { query: { programy: JSON.stringify(dane) } }).catch(() => {});
}

function aktywuj(id) {
  const k = karty.get(id);
  if (!k) return;
  let opuszczona = null;
  if (aktywnaId && aktywnaId !== id) {
    const poprzednia = karty.get(aktywnaId);
    if (poprzednia) {
      opuszczona = poprzednia;
      poprzednia.ostatnio = Date.now();
      poprzednia.widok.setVisible(false);
      if (poprzednia.szukanie) {
        poprzednia.wc.stopFindInPage('keepSelection');
        poprzednia.szukanie = false;
        wyslij('szukaj-zamknij');
      }
    }
  }
  aktywnaId = id;
  // opuszczona karta dalej ma nieprzeczytane (liczba na ikonie): wraca na pasek jako czekające, bez migania.
  // Dotyczy też kart, które były otwarte, kiedy strona się wczytała (zwykłe karty z dołu paska; Karol, 7.12:
  // „dolne ikony też powinny być wliczane”)
  if (opuszczona && (opuszczona.licznik || 0) > 0 && !opuszczona.nowa && !opuszczona.blad) {
    licznikNaPasku(opuszczona, opuszczona.licznik, true);
  }
  k.ostatnio = Date.now();
  k.miga = false;
  k.widok.setVisible(true);
  if (k.odlozona) {
    const u = k.odlozona;
    k.odlozona = null;
    k.uspiona = false; // uśpiona karta budzi się przy otwarciu
    laduj(k, u);
  }
  ulozWidoki();
  if (k.program) {
    ustawienia.ostatnia = id;
    zapiszUstawienia();
  }
  // karta otwarta: jej zapis „nieprzeczytane” na pasku już nic nie mówi
  usunWiadomosci(w => w.licznik && w.kartaId === id);
  if (k.nowa) {
    win.webContents.focus();
    wyslij('fokus-adres', adresAktywnej());
  } else if (win.isFocused()) {
    k.wc.focus();
  }
  wyslijStan();
  // ostrzeżenie strażnika z tej karty, gdy była w tle
  if (czekajaceOstrzezenie && czekajaceOstrzezenie.kartaId === id) setTimeout(pokazCzekajaceOstrzezenie, 120);
}

function adresAktywnej() {
  const k = karty.get(aktywnaId);
  if (!k || k.nowa) return '';
  return k.blad ? k.blad.url : k.adres;
}

function przejdzDo(id) {
  if (karty.has(id)) return aktywuj(id);
  const p = programy.find(x => x.id === id);
  if (p) {
    kartaProgramu(p);
    aktywuj(p.id);
  }
}

function kliknietoProgram(id) {
  const p = programy.find(x => x.id === id);
  const k = karty.get(id);
  // ponowne kliknięcie aktywnego programu wraca na jego stronę, jeśli ktoś z niej wyszedł
  if (p && k && aktywnaId === id && (k.blad || !pasujeHost(hostZ(k.adres), p.host))) {
    k.blad = null;
    laduj(k, p.adres);
  }
  przejdzDo(id);
}

function kolejnosc() {
  return [...programy.filter(widoczny).map(p => p.id), ...dodatkowe];
}

function przelacz(krok) {
  const lista = kolejnosc();
  if (!lista.length) return;
  const i = Math.max(0, lista.indexOf(aktywnaId));
  przejdzDo(lista[(i + krok + lista.length) % lista.length]);
}

// ---------------------------------------------------------------- usypianie nieużywanych kart
// Jak „Oszczędzanie pamięci” w Chrome (Karol, 23.11: 24 procesy LivePL i 3,4 GB pamięci). Karta albo program,
// których nikt nie oglądał od USYPIANIE_PO, oddają proces i pamięć: zostają na pasku z tytułem i ikoną, a po
// kliknięciu ładują się od nowa, tak jak karty przywrócone po starcie. Nie usypiamy: aktywnej karty, karty, która
// gra dźwięk, nagrywa albo udostępnia ekran, ma otwarte narzędzia albo pełny ekran, programów działających w tle
// (Poczta: powiadomienia i licznik nieprzeczytanych) ani strony, która nie pozwala się zamknąć (beforeunload,
// np. niezapisany artykuł w panelu redakcji); taką zostawiamy na kolejne pół godziny.
// LIVEPL_USYPIANIE_S (do testów): czas w sekundach zamiast pół godziny
const USYPIANIE_PO = (Number(process.env.LIVEPL_USYPIANIE_S) || 30 * 60) * 1000;

function mozeSpac(k, teraz) {
  if (k.id === aktywnaId || k.odlozona || k.usypianie || k.nowa || k.blad || k.laduje) return false;
  if (k.program && k.program.wTle) return false;
  if (k.znany > 0 || (!k.program && czyKomunikatorAdres(k.adres))) return false;
  if (pelnyEkran === k.id) return false;
  if (teraz - (k.ostatnio || teraz) < USYPIANIE_PO) return false;
  if (!/^https?:/i.test(k.adres || '')) return false;
  const wc = k.wc;
  if (!wc || wc.isDestroyed()) return false;
  try {
    if (wc.isCurrentlyAudible() || wc.isDevToolsOpened() || wc.isBeingCaptured()) return false;
  } catch {
    return false;
  }
  return true;
}

function uspij(k) {
  const wc = k.wc, stary = k.widok;
  k.usypianie = true;
  const zamien = () => {
    k.usypianie = false;
    if (!win || win.isDestroyed() || karty.get(k.id) !== k || k.widok !== stary) return;
    try { win.contentView.removeChildView(stary); } catch { /* już odpięty */ }
    // nowy, pusty widok: adres czeka w odlozona, proces strony powstanie dopiero przy otwarciu karty
    const widok = utworzWidok(k.program);
    k.widok = widok;
    k.wc = widok.webContents;
    k.odlozona = k.adres;
    k.laduje = false;
    k.uspiona = true;
    dodajWidok(k);
    wyslijStan();
  };
  const odmowa = () => {
    // strona chce zostać (beforeunload): nic nie tracimy, spróbujemy później
    wc.removeListener('destroyed', zamien);
    k.usypianie = false;
    k.ostatnio = Date.now();
  };
  wc.once('destroyed', zamien);
  wc.once('will-prevent-unload', odmowa);
  try {
    wc.close({ waitForBeforeUnload: true });
  } catch {
    odmowa();
  }
}

function usypiajNieuzywane() {
  const teraz = Date.now();
  for (const k of [...karty.values()]) {
    if (mozeSpac(k, teraz)) uspij(k);
  }
}

// ---------------------------------------------------------------- rozszerzenia Chrome (dodatek dodatki/rozszerzenia-chrome)

// Plik .crx / .zip albo folder z manifest.json; przed dodaniem okienko z tym, do czego rozszerzenie chce dostępu.
async function dodajRozszerzenie(zFolderu) {
  const rozszerzeniaD = rozszerzenia();
  if (!rozszerzeniaD) return;
  const w = await dialog.showOpenDialog(win, zFolderu
    ? { title: 'Folder rozszerzenia Chrome (z plikiem manifest.json)', properties: ['openDirectory'] }
    : { title: 'Plik rozszerzenia Chrome', properties: ['openFile'], filters: [{ name: 'Rozszerzenia Chrome', extensions: ['crx', 'zip'] }] });
  if (w.canceled || !w.filePaths || !w.filePaths[0]) return;
  let p;
  try {
    p = rozszerzeniaD.przygotuj(w.filePaths[0]);
  } catch (e) {
    await dialog.showMessageBox(win, { type: 'error', title: 'Rozszerzenie', message: 'Nie da się dodać tego rozszerzenia', detail: e.message || String(e), noLink: true });
    return;
  }
  const dostep = p.uprawnienia.length ? p.uprawnienia.join(', ') : 'bez szczególnych uprawnień';
  const { response } = await dialog.showMessageBox(win, {
    type: 'question',
    title: 'Dodać rozszerzenie?',
    message: `Dodać „${p.nazwa}” ${p.wersja}?`,
    detail: (p.opis ? p.opis + '\n\n' : '') + 'Dostęp: ' + dostep + '.\n\nRozszerzenie widzi i może zmieniać strony, do których ma dostęp. ' +
      'Dodawaj tylko rozszerzenia z zaufanego źródła. Przycisków rozszerzeń na pasku LivePL jeszcze nie ma (będą w kolejnej wersji dodatku).',
    buttons: ['Dodaj', 'Anuluj'], defaultId: 1, cancelId: 1, noLink: true
  });
  if (response !== 0) { rozszerzeniaD.odrzuc(p); return; }
  try {
    const r = await rozszerzeniaD.zatwierdz(p);
    dodajWiadomosc(`Dodano rozszerzenie: ${r.nazwa}. Działa na stronach wczytanych od teraz.`);
  } catch (e) {
    await dialog.showMessageBox(win, { type: 'error', title: 'Rozszerzenie', message: 'Nie udało się dodać rozszerzenia', detail: e.message || String(e), noLink: true });
  }
  if (panelStan) wyslijDoPanelu();
}

async function usunRozszerzenie(katalog) {
  const rozszerzeniaD = rozszerzenia();
  const r = rozszerzeniaD && rozszerzeniaD.stan().find(x => x.katalog === katalog);
  if (!r) return;
  const { response } = await dialog.showMessageBox(win, {
    type: 'warning', title: 'Usunąć rozszerzenie?', message: `Usunąć „${r.nazwa}”?`,
    detail: 'Rozszerzenie zniknie z LivePL razem ze swoimi plikami.', buttons: ['Usuń', 'Anuluj'], defaultId: 1, cancelId: 1, noLink: true
  });
  if (response !== 0) return;
  rozszerzeniaD.usun(katalog);
  if (panelStan) wyslijDoPanelu();
}

// ---------------------------------------------------------------- dodatki LivePL (src/dodatki.js)

// Nieobowiązkowy plik .livepl-dodatek od Live Production: okienko z nazwą i wersją, instalacja tylko po zgodzie.
// bezPytania: ktoś już kliknął „Zainstaluj” w okienku LivePL (katalog wtyczek), drugie pytanie byłoby powtórką.
async function zainstalujDodatek(sciezka, { bezPytania = false } = {}) {
  let p;
  try {
    p = dodatki.przygotuj(sciezka);
  } catch (e) {
    await dialog.showMessageBox(win, { type: 'error', title: 'Wtyczka LivePL', message: 'Nie da się wgrać tej wtyczki', detail: e.message || String(e), noLink: true });
    return;
  }
  const { response } = bezPytania ? { response: 0 } : await dialog.showMessageBox(win, {
    type: 'question',
    title: 'Wtyczka LivePL',
    message: p.obecna ? `Zaktualizować wtyczkę „${p.nazwa}” z ${p.obecna} do ${p.wersja}?` : `Wgrać wtyczkę „${p.nazwa}” ${p.wersja}?`,
    detail: (p.opis ? p.opis + '\n\n' : '') + 'Wtyczka jest podpisana przez Live Production i jest nieobowiązkowa. ' +
      'Usuniesz ją w każdej chwili w menu ⋮ → Ustawienia → Wtyczki.',
    buttons: ['Wgraj', 'Anuluj'], defaultId: 0, cancelId: 1, noLink: true
  });
  if (response !== 0) return;
  try {
    const r = await dodatki.zainstaluj(p);
    dodajWiadomosc(r.poRestarcie
      ? `Wtyczka ${r.nazwa} ${p.wersja} zadziała po ponownym uruchomieniu LivePL.`
      : `Wgrano wtyczkę: ${r.nazwa}. Jest w menu ⋮ → Ustawienia → Wtyczki.`);
    wyslijStan(); // przycisk wtyczki na pasku
  } catch (e) {
    await dialog.showMessageBox(win, { type: 'error', title: 'Wtyczka LivePL', message: 'Nie udało się wgrać wtyczki', detail: e.message || String(e), noLink: true });
  }
  if (panelStan) wyslijDoPanelu();
}

// katalog wtyczek: „Zainstaluj” pobiera plik z naszego serwera i od razu go wgrywa (podpis sprawdza src/dodatki.js)
let instalowanyDodatek = null;
async function zainstalujZKatalogu(id) {
  if (instalowanyDodatek) return;
  instalowanyDodatek = id;
  if (panelStan) wyslijDoPanelu();
  try {
    const sciezka = await katalogDodatkow.pobierz(id);
    await zainstalujDodatek(sciezka, { bezPytania: true });
  } catch (e) {
    await dialog.showMessageBox(win, { type: 'error', title: 'Wtyczka LivePL', message: 'Nie udało się pobrać wtyczki', detail: e.message || String(e), noLink: true });
  } finally {
    instalowanyDodatek = null;
    if (panelStan) wyslijDoPanelu();
  }
}

// wtyczki z serwera (poprawki stron) i nasz katalog: sprawdzane przy każdym otwarciu okna wtyczek
function sprawdzWtyczki() {
  wtyczki.sprawdz();
  katalogDodatkow.odswiez().then(() => { if (panelStan) wyslijDoPanelu(); });
}

function oknoWtyczek() {
  if (!win || win.isDestroyed()) return;
  pokazPanel('wtyczki', { srodek: true }, { otworz: true }); // otworz: także zaraz po zamknięciu (np. po „Usuń”)
  sprawdzWtyczki();
}

function katalogDoPanelu() {
  const wgrane = new Map(dodatki.stan().map(d => [d.id, d]));
  return {
    ...katalogDodatkow.stan(),
    instaluje: instalowanyDodatek,
    dodatki: katalogDodatkow.lista().map(d => {
      const w = wgrane.get(d.id);
      return {
        id: d.id, nazwa: d.nazwa, opis: d.opis || '', wersja: d.wersja, ikona: d.ikona || '',
        wgrana: w && !w.blad ? w.wersja : null
      };
    })
  };
}

// ---------------------------------------------------------------- okienka i przyciski dodatków
// Dodatek (.livepl-dodatek) może mieć własne okienko w panelu LivePL, przycisk na górnym pasku obok pobranych,
// skrót klawiszowy i pozycje w menu pod prawym przyciskiem. Wygląd rysuje LivePL (ui/panel.js, ekran „dodatek”),
// dodatek podaje tylko opis: panel() → { tytul, opis, pozycje: [...] }, a kliknięcia dostaje w akcja(id, wartosc, { karta }).
// Pierwszy taki dodatek: Dostępność (WCAG 2.1, Karol 6.12: „wtyczka WCAG, żeby osoby z niepełnosprawnościami mogły obsługiwać”).

const TYPY_POZYCJI = ['przelacznik', 'wybor', 'krok', 'przycisk', 'opis', 'naglowek', 'kreska', 'podstrona'];
const tekstD = (t, n) => (t == null ? '' : String(t).slice(0, n));

function wywolajDodatek(id, fn, ...arg) {
  const m = dodatki.modul(id);
  if (!m || typeof m[fn] !== 'function') return undefined;
  try { return m[fn](...arg); } catch (e) { console.error(`dodatek ${id}.${fn}:`, e); return undefined; }
}

function wlasnoscDodatku(id, nazwa) {
  const m = dodatki.modul(id);
  if (!m || m[nazwa] == null) return null;
  try { return typeof m[nazwa] === 'function' ? m[nazwa]() : m[nazwa]; } catch { return null; }
}

// opis okienka dodatku sprawdzony i przycięty (dodatek jest podpisany, ale panel i tak przyjmuje tylko znane pola)
function panelDodatku(id) {
  const p = wywolajDodatek(id, 'panel');
  if (!p || typeof p !== 'object') return null;
  // podstrony: { id: { tytul, opis, pozycje } }, otwierane pozycją { typ: 'podstrona', id }
  const podstrony = {};
  for (const [k, s] of Object.entries(p.podstrony && typeof p.podstrony === 'object' ? p.podstrony : {}).slice(0, 8)) {
    if (/^[a-z0-9-]{1,30}$/i.test(k) && s && typeof s === 'object') {
      podstrony[k] = { tytul: tekstD(s.tytul, 60) || k, opis: tekstD(s.opis, 400), pozycje: pozycjePanelu(s.pozycje) };
    }
  }
  return { id, tytul: tekstD(p.tytul, 60) || id, opis: tekstD(p.opis, 400), pozycje: pozycjePanelu(p.pozycje), podstrony };
}

function pozycjePanelu(lista) {
  return (Array.isArray(lista) ? lista : []).slice(0, 60)
    .filter(x => x && TYPY_POZYCJI.includes(x.typ))
    .map(x => ({
      typ: x.typ,
      id: tekstD(x.id, 40),
      nazwa: tekstD(x.nazwa, 120),
      opis: tekstD(x.opis, 300),
      ikona: tekstD(x.ikona, 30),
      wl: !!x.wl,
      czerwona: !!x.czerwona,
      wylaczona: !!x.wylaczona,
      wartosc: typeof x.wartosc === 'number' || typeof x.wartosc === 'string' ? x.wartosc : null,
      napis: tekstD(x.napis, 20),
      opcje: Array.isArray(x.opcje) ? x.opcje.slice(0, 12).map(o => ({ w: tekstD(o && o.w, 40), nazwa: tekstD(o && o.nazwa, 80) })) : []
    }));
}

function paneleDodatkow() {
  const w = {};
  for (const d of dodatki.stan()) {
    const p = panelDodatku(d.id);
    if (p) w[d.id] = p;
  }
  return w;
}

// przyciski dodatków na górnym pasku (obok pobranych)
// przyciski wtyczek widoczne od razu, zanim ktoś je zainstaluje: klik proponuje instalację
// (Karol, 6.12: „mikrofon ma być w przeglądarce domyślnie widoczny ale nie zainstalowany”)
const ZAWSZE_NA_PASKU = ['dyktowanie'];

function przyciskiDodatkow() {
  const w = [];
  for (const d of dodatki.stan()) {
    const p = wlasnoscDodatku(d.id, 'przycisk');
    if (!p || typeof p !== 'object') continue;
    const s = wlasnoscDodatku(d.id, 'skrot');
    w.push({
      id: d.id, ikona: tekstD(p.ikona, 30) || 'ustawienia', tytul: tekstD(p.tytul, 120) || d.nazwa, aktywny: !!p.aktywny,
      // nagrywa: czerwony (np. mikrofon słucha), laduje: pulsuje; klik: przycisk od razu robi akcję zamiast okienka
      nagrywa: !!p.nagrywa, laduje: !!p.laduje, klik: typeof p.akcja === 'string' && !!p.akcja,
      skrot: s && typeof s.kod === 'string' ? opisSkrotu(s) : ''
    });
  }
  const wgrane = new Set(dodatki.stan().map(d => d.id));
  for (const id of ZAWSZE_NA_PASKU) {
    if (wgrane.has(id)) continue;
    const d = katalogDodatkow.lista().find(x => x.id === id);
    if (d) w.push({ id, ikona: d.ikona || 'puzel', tytul: `${d.nazwa}: kliknij, aby zainstalować`, aktywny: false, nagrywa: false, laduje: false, klik: false, skrot: '' });
  }
  return w;
}

const czyKodKlawisza = (k) => /^(Key[A-Z]|Digit[0-9]|F([1-9]|1[0-2])|Space)$/.test(k);
const opisSkrotu = (s) => [s.ctrl && 'Ctrl', s.shift && 'Shift', s.alt && 'Alt', s.kod === 'Space' ? 'Spacja' : s.kod.replace(/^(Key|Digit)/, '')].filter(Boolean).join('+');

// skrót klawiszowy dodatku otwiera jego okienko pod przyciskiem na pasku albo, gdy skrót ma „akcja”, od razu ją robi
// (np. Dyktowanie: Ctrl+Shift+Spacja włącza mikrofon i pisze tam, gdzie był kursor); zwraca true, gdy skrót był dodatku
function skrotDodatku(w, zrodlo) {
  const ctrl = !!(w.control || w.meta);
  for (const d of dodatki.stan()) {
    const s = wlasnoscDodatku(d.id, 'skrot');
    if (!s || !czyKodKlawisza(s.kod) || !(s.ctrl || s.alt)) continue; // sam klawisz bez Ctrl/Alt zabierałby litery stronom
    if (s.kod === w.code && !!s.ctrl === ctrl && !!s.shift === !!w.shift && !!s.alt === !!w.alt) {
      if (typeof s.akcja === 'string' && s.akcja) {
        akcjaDodatku({ dodatek: d.id, poz: s.akcja }, null, zrodlo || null);
        return true;
      }
      win.webContents.focus();
      wyslij('dodatek-otworz', d.id);
      return true;
    }
  }
  return false;
}

// karta: strona, której dotyczy akcja (z menu pod prawym przyciskiem); bez niej aktywna karta.
// cel: miejsce z kursorem, gdy akcję wywołał skrót (karta albo pasek LivePL z polem adresu)
async function akcjaDodatku(arg, karta, cel) {
  if (!arg || typeof arg !== 'object') return;
  const id = String(arg.dodatek || '');
  const k = karty.get(aktywnaId);
  try {
    const strona = karta || (k && !k.nowa ? k.wc : null);
    await wywolajDodatek(id, 'akcja', tekstD(arg.poz, 40), arg.wartosc, { karta: strona, cel: cel || karta || (k ? k.wc : null) });
  } catch (e) {
    // np. „Najpierw zaznacz myszką tekst na stronie.” jako wiadomość na pasku, z nazwą wtyczki
    const d = dodatki.stan().find(x => x.id === id);
    dodajWiadomosc(`${d ? d.nazwa : 'Wtyczka'}: ${e.message || String(e)}`);
  }
  wyslijStan();
}

// pozycje dodatków w menu pod prawym przyciskiem (np. „Przeczytaj na głos” przy zaznaczonym tekście)
function menuDodatkow(p, wc) {
  const t = [];
  const kontekst = { zaznaczenie: tekstD(p.selectionText, 20000), edycja: !!p.isEditable, link: tekstD(p.linkURL, 2000) };
  for (const d of dodatki.stan()) {
    const lista = wywolajDodatek(d.id, 'menu', kontekst);
    if (!Array.isArray(lista)) continue;
    for (const x of lista.slice(0, 4)) {
      if (!x || !x.nazwa) continue;
      t.push({ label: tekstD(x.nazwa, 60), click: () => akcjaDodatku({ dodatek: d.id, poz: x.id, wartosc: x.wartosc }, wc) });
    }
  }
  return t;
}

async function dodatekZPliku() {
  const w = await dialog.showOpenDialog(win, {
    title: 'Plik wtyczki LivePL', properties: ['openFile'],
    filters: [{ name: 'Wtyczki LivePL', extensions: [dodatki.ROZSZERZENIE.slice(1)] }]
  });
  if (w.canceled || !w.filePaths || !w.filePaths[0]) return;
  await zainstalujDodatek(w.filePaths[0]);
}

async function usunDodatek(id) {
  const d = dodatki.stan().find(x => x.id === id);
  if (!d) return;
  const { response } = await dialog.showMessageBox(win, {
    type: 'warning', title: 'Usunąć wtyczkę?', message: `Usunąć wtyczkę „${d.nazwa}”?`,
    detail: id === 'rozszerzenia-chrome'
      ? 'Rozszerzenia Chrome przestaną działać. Ich pliki zostają w danych LivePL i wrócą, jeśli wgrasz wtyczkę ponownie.'
      : 'Wtyczka zniknie z LivePL. Możesz ją wgrać ponownie z pliku.',
    buttons: ['Usuń', 'Anuluj'], defaultId: 1, cancelId: 1, noLink: true
  });
  if (response !== 0) return;
  dodatki.usun(id);
  dodajWiadomosc(`Usunięto wtyczkę: ${d.nazwa}.`);
  wyslijStan(); // znika też przycisk wtyczki z paska
}

function zamknij(id) {
  const k = karty.get(id);
  if (!k || k.program) return;
  const i = dodatkowe.indexOf(id);
  if (k.adres && !k.nowa) {
    zamkniete.push(k.adres);
    if (zamkniete.length > 25) zamkniete.shift();
  }
  dodatkowe.splice(i, 1);
  karty.delete(id);
  if (pelnyEkran === id) pelnyEkran = null;
  win.contentView.removeChildView(k.widok);
  try { k.wc.close(); } catch { /* już zamknięta */ }
  if (aktywnaId === id) {
    aktywnaId = null;
    const nastepna = (k.otwartaZ && karty.has(k.otwartaZ) && k.otwartaZ) ||
      dodatkowe[i] || dodatkowe[i - 1] || ustawienia.ostatnia || (programy[0] && programy[0].id);
    if (nastepna) przejdzDo(nastepna);
  }
  wyslijStan();
}

// ---------------------------------------------------------------- skala LivePL (pasek, menu, okienka)
// Wtyczka Dostępność powiększa też sam LivePL (Karol 6.12: „Większy sam LivePL”): pasek i okienka dostają powiększenie
// stron Chromium (setZoomFactor), a karty i okienka układamy według tej samej skali. Bez wtyczki zawsze 1.
let skalaUI = 1;
let skalaOdDodatku = false;
const sk = (v) => Math.round((Number(v) || 0) * skalaUI);
const szerPanelu = () => sk(SZER_PANELU);

function zastosujSkaleUI() {
  if (!win || win.isDestroyed()) return;
  win.webContents.setZoomFactor(skalaUI);
  if (panel) panel.webContents.setZoomFactor(skalaUI);
  if (!MAC) {
    const k = kolory();
    try { win.setTitleBarOverlay({ color: k.tlo, symbolColor: k.symbole, height: sk(WYSOKOSC_PRZYCISKOW_OKNA) }); } catch { /* bez paska okna */ }
  }
  ulozWidoki();
  ulozPanel();
}

function ustawSkaleUI(f, odDodatku = true) {
  if (odDodatku) skalaOdDodatku = true;
  const nowa = Math.max(1, Math.min(2, Math.round((Number(f) || 1) * 100) / 100));
  if (Math.abs(nowa - skalaUI) < 0.001) return;
  // otwarte okienko przesuwa się razem z przyciskiem, pod którym stoi
  // (pasek boczny i górny liczą się od lewej i od góry, przyciski po prawej od prawej krawędzi, dolny pasek od dołu)
  const k = panelStan && panelStan.kotwica;
  if (k && win && !win.isDestroyed()) {
    const [w, h] = win.getContentSize();
    const r = nowa / skalaUI;
    if (typeof k.prawo === 'number') k.prawo = Math.round(w - (w - k.prawo) * r);
    if (typeof k.lewo === 'number') k.lewo = Math.round(k.lewo * r);
    if (typeof k.gora === 'number') k.gora = Math.round(k.gora * r);
    if (typeof k.dol === 'number') k.dol = Math.round(h - (h - k.dol) * r);
  }
  skalaUI = nowa;
  ustawienia.skalaUI = nowa;
  zapiszUstawienia();
  zastosujSkaleUI();
}

// funkcje LivePL dla wtyczek (drugi argument start(sesja, livepl) w dodatku)
function pomocnikDodatkow() {
  return {
    skalaInterfejsu: (f) => ustawSkaleUI(f),
    // wtyczka zmieniła stan (np. mikrofon zaczął słuchać): przycisk na pasku i jej otwarte okienko od nowa
    odswiez: () => {
      wyslijStan();
      if (panelStan && panelStan.rodzaj === 'dodatek') wyslijDoPanelu();
    },
    wiadomosc: (t) => dodajWiadomosc(tekstD(t, 300)),
    // okienko wtyczki pod jej przyciskiem na pasku (np. Dyktowanie przed pierwszym pobraniem modelu)
    otworzOkienko: (id) => {
      if (!dodatki.modul(String(id)) || !win || win.isDestroyed()) return;
      win.webContents.focus();
      wyslij('dodatek-otworz', String(id));
    },
    aktywnaKarta: () => {
      const k = karty.get(aktywnaId);
      return k ? k.wc : null;
    }
  };
}

function ulozWidoki() {
  if (!win || win.isDestroyed() || win.isMinimized()) return;
  const [w, h] = win.getContentSize();
  if (!w || !h) return;
  const zwykle = {
    x: sk(PASEK_BOCZNY),
    y: sk(PASEK_GORNY),
    width: Math.max(0, w - sk(PASEK_BOCZNY) - sk(MARGINES_PRAWY)),
    height: Math.max(0, h - sk(PASEK_GORNY) - sk(PASEK_DOLNY))
  };
  for (const k of karty.values()) {
    const pelny = pelnyEkran === k.id;
    k.widok.setBounds(pelny ? { x: 0, y: 0, width: w, height: h } : zwykle);
    try { k.widok.setBorderRadius(pelny ? 0 : ZAOKRAGLENIE); } catch { /* bez zaokrągleń */ }
  }
}

// ---------------------------------------------------------------- ostatnio otwarte karty

// Po ponownym uruchomieniu wracają karty z poprzedniego razu (Karol, 23.11.2026): programy z ich adresem
// i dodatkowe karty w tej samej kolejności, z aktywną kartą jak przy zamknięciu. Dodatkowe karty ładują się
// dopiero po wejściu na nie, żeby start nie obciążał komputera. Zapis w ustawieniach (ustawienia.sesja).
const MAKS_KART_SESJI = 30;
// Ikonka karty też wraca (Karol, 9.12: „ikony giną jak robi się aktualizacje lub na nowo otwiera”):
// adres ikonki albo mały obrazek data:, żeby zapis sesji został lekki.
function ikonkaDoSesji(u) {
  const b = bezpiecznaIkonka(u);
  return b && !(/^data:/i.test(b) && b.length > 8192) ? b : null;
}
let sesjaGotowa = false; // do czasu przywrócenia nie nadpisujemy zapisu pustą listą
let ostatniaSesja = '';

function sesjaDoZapisu() {
  const lista = [];
  let aktywna = -1;
  for (const p of programy) {
    const k = karty.get(p.id);
    if (!k || p.tylkoZYubiKey) continue;
    const adres = (k.blad && k.blad.url) || k.adres || p.adres;
    if (!/^https?:\/\//i.test(adres || '')) continue;
    if (aktywnaId === k.id) aktywna = lista.length;
    lista.push({ program: p.id, adres });
  }
  for (const id of dodatkowe) {
    const k = karty.get(id);
    if (!k || k.nowa) continue;
    const adres = k.odlozona || (k.blad && k.blad.url) || k.adres;
    if (!/^https?:\/\//i.test(adres || '')) continue;
    if (aktywnaId === id) aktywna = lista.length;
    const wpis = { adres, tytul: String(k.tytul || '').slice(0, 200) };
    const ikonka = ikonkaDoSesji(k.ikonka);
    if (ikonka) wpis.ikonka = ikonka;
    lista.push(wpis);
  }
  return { karty: lista.slice(0, MAKS_KART_SESJI), aktywna };
}

function zapiszSesje() {
  if (!sesjaGotowa) return;
  const s = sesjaDoZapisu();
  const json = JSON.stringify(s);
  if (json === ostatniaSesja) return;
  ostatniaSesja = json;
  ustawienia.sesja = s;
  zapiszUstawienia();
}

// true, gdy aktywna karta wróciła (wtedy bez nowej karty na start)
function przywrocSesje() {
  const s = ustawienia.sesja;
  let doAktywacji = null;
  if (s && Array.isArray(s.karty)) {
    s.karty.slice(0, MAKS_KART_SESJI).forEach((z, i) => {
      if (!z || typeof z.adres !== 'string' || !/^https?:\/\//i.test(z.adres)) return;
      let id = null;
      if (z.program) {
        const p = programy.find(x => x.id === z.program);
        if (!p || p.tylkoZYubiKey) return;
        const k = kartaProgramu(p);
        // Poczta (ładowana przy starcie w tle) zaczyna od swojej strony; inne programy wracają tam, gdzie były
        if (z.adres !== p.adres && !p.przyStarcie) laduj(k, z.adres);
        id = p.id;
      } else {
        id = nowaKarta(z.adres, { aktywuj: false, odloz: true, tytul: typeof z.tytul === 'string' ? z.tytul : '', ikonka: ikonkaDoSesji(z.ikonka) }).id;
      }
      if (s.aktywna === i) doAktywacji = id;
    });
  }
  sesjaGotowa = true;
  // aktywna była nowa karta (albo nic nie zapisano): jak dotąd strona startowa, a przywrócone karty obok
  if (!doAktywacji) return false;
  aktywuj(doAktywacji);
  return true;
}

// ---------------------------------------------------------------- pasek wiadomości

const wiadomosci = [];
let licznikWiadomosci = 1;
const ostatniePowiadomienie = new Map();

function godzina() {
  const d = new Date();
  return String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
}

// jak długo komunikat zostaje na pasku: krótkie znikają same, pobrane po 2 minutach,
// poczta i aktualizacja zostają do kliknięcia (albo krzyżyka)
function czasWiadomosci(cel) {
  if (cel.akcja) return Infinity;
  // „nieprzeczytane” czeka na pasku, dopóki ich nie ubędzie do zera, karta się nie otworzy albo nie zamknie
  if (cel.licznik) return Infinity;
  if (cel.kartaId) return 30 * 60 * 1000;
  if (cel.plikId) return 2 * 60 * 1000;
  return 12 * 1000;
}

let sprzatanieWiadomosci = null;
function zaplanujSprzatanie() {
  clearTimeout(sprzatanieWiadomosci);
  const najblizsza = Math.min(...wiadomosci.map(w => w.znika));
  if (!Number.isFinite(najblizsza)) return;
  sprzatanieWiadomosci = setTimeout(() => {
    const teraz = Date.now();
    for (let i = wiadomosci.length - 1; i >= 0; i--) if (wiadomosci[i].znika <= teraz) wiadomosci.splice(i, 1);
    wyslijStan();
    zaplanujSprzatanie();
  }, Math.max(500, najblizsza - Date.now()));
}

function dodajWiadomosc(tekst, cel = {}, czas = null) {
  const w = { id: licznikWiadomosci++, czas: godzina(), kiedy: Date.now(), tekst: skroc(tekst, 140), ...cel };
  w.znika = Date.now() + (czas ?? czasWiadomosci(cel));
  wiadomosci.unshift(w);
  if (wiadomosci.length > 30) {
    const i = wiadomosci.map(czekaNaPasku).lastIndexOf(false);
    wiadomosci.splice(i >= 0 ? i : wiadomosci.length - 1, 1);
  }
  wyslijStan();
  zaplanujSprzatanie();
  return w.id;
}

function usunWiadomosc(id) {
  const i = wiadomosci.findIndex(x => x.id === id);
  if (i < 0) return;
  wiadomosci.splice(i, 1);
  wyslijStan();
  zaplanujSprzatanie();
}

// zapis „nieprzeczytane” czeka na pasku, dopóki karta istnieje, nie jest otwarta i ma nieprzeczytane
function czekaNaPasku(w) {
  if (!w.licznik) return false;
  const k = karty.get(w.kartaId);
  return !!k && w.kartaId !== aktywnaId && (k.licznik || 0) > 0;
}

// licznik na pasku bez migania: stan po wczytaniu strony (np. Poczta z 63 nieprzeczytanymi po starcie
// LivePL) albo mniej nieprzeczytanych. Zmienia tekst istniejącego zapisu (godzina zostaje), a z dodaj = true
// dodaje zapis, gdy go nie ma. Nowe nieprzeczytane idą jak dotąd przez policzNieprzeczytane (z miganiem).
function licznikNaPasku(k, n, dodaj = false) {
  const tekst = skroc(`${nazwaZrodla(k)}: nieprzeczytane ${n}`, 140);
  const w = wiadomosci.find(x => x.licznik && x.kartaId === k.id);
  if (!n) {
    if (w) usunWiadomosci(x => x.licznik && x.kartaId === k.id);
    return;
  }
  if (w) {
    if (w.tekst !== tekst) { w.tekst = tekst; wyslijStan(); }
    return;
  }
  // kiedy: 0, bo to nie jest nowa wiadomość, tylko to, co już czekało
  if (dodaj && k.id !== aktywnaId) dodajWiadomosc(tekst, { kartaId: k.id, licznik: true, kiedy: 0 });
}

// pasek dostaje 8 najnowszych wiadomości i wszystkie czekające „nieprzeczytane” (zmienia się między nimi)
function wiadomosciNaPasek() {
  const lista = wiadomosci.filter(w => !w.licznik || czekaNaPasku(w));
  return [...lista.slice(0, 8), ...lista.slice(8).filter(w => w.licznik)];
}

function usunWiadomosci(pasuje) {
  let zmiana = false;
  for (let i = wiadomosci.length - 1; i >= 0; i--) {
    if (pasuje(wiadomosci[i])) { wiadomosci.splice(i, 1); zmiana = true; }
  }
  if (zmiana) { wyslijStan(); zaplanujSprzatanie(); }
}

// Licznik nieprzeczytanych z tytułu strony (np. „(3) Facebook”); zapis na pasku i miganie tylko wtedy,
// gdy naprawdę coś przyszło (Karol, 25.11: „Facebook świeci nawet jak nie ma nowej wiadomości”).
// k.znany to liczba, o której użytkownik już wie:
// - przez 30 s po wczytaniu strony liczba z tytułu jest stanem wyjściowym, nie nowością (Facebook dopisuje
//   „(3)” kilka sekund po wczytaniu, więc stare powiadomienia wyglądały jak nowe);
// - niższa liczba obniża k.znany, gdy trzyma się 20 s, a tytuł bez liczby dopiero po 2 minutach
//   (przeczytane gdzie indziej), bo strony chwilowo zmieniają tytuł (np. „Anna napisała…”, wznawianie
//   połączenia po wybudzeniu komputera). Do tego czasu ikona pokazuje znaną liczbę.
// Strona „nie wczytała się” nie zmienia licznika. Na pasku jest najwyżej jeden taki komunikat na kartę.
const SPADEK_LICZNIKA_MS = 20 * 1000;
const ZERO_LICZNIKA_MS = (Number(process.env.LIVEPL_ZERO_LICZNIKA_S) || 120) * 1000;
const START_LICZNIKA_MS = (Number(process.env.LIVEPL_START_LICZNIKA_S) || 30) * 1000;

// nazwa źródła na pasku wiadomości: program, krótki tytuł strony (np. „Facebook”) albo jej adres
function nazwaZrodla(k) {
  if (k.program) return k.program.nazwa;
  const t = String(k.tytul || '').replace(/^\s*\(\d+\)\s*/, '').trim();
  if (t && t.length <= 24 && !t.includes('@')) return t;
  return hostZ(k.adres).replace(/^www\./, '') || 'Strona';
}

// ikona karty albo programu miga na pasku, aż ktoś ją otworzy; oglądana karta nie miga
function migaj(k) {
  if (aktywnaId === k.id && win && win.isVisible() && win.isFocused()) return;
  k.miga = true;
  wyslijStan();
}

function policzNieprzeczytane(k, tytul) {
  if (k.blad) return;
  const nowy = Math.max(licznikZTytulu(tytul), k.odznaka || 0);
  if (nowy > 0) zapamietajKomunikator(k);
  k.surowy = nowy;
  if (k.znany == null || Date.now() - (k.wczytanaO || 0) < START_LICZNIKA_MS) {
    clearTimeout(k.spadekLicznika);
    k.spadekLicznika = null;
    k.znany = nowy;
    k.licznik = nowy;
    licznikNaPasku(k, nowy, true);
    return;
  }
  if (nowy < k.znany) {
    k.licznik = nowy || k.znany;
    if (!k.spadekLicznika) {
      k.spadekLicznika = setTimeout(() => {
        k.spadekLicznika = null;
        if (k.blad || k.surowy >= k.znany) return;
        k.znany = k.surowy;
        k.licznik = k.surowy;
        // przeczytane gdzie indziej (np. na telefonie): koniec migania i zapisu „nieprzeczytane”
        if (!k.surowy) {
          k.miga = false;
          usunWiadomosci(w => w.licznik && w.kartaId === k.id);
        } else {
          licznikNaPasku(k, k.surowy);
        }
        wyslijStan();
      }, nowy ? SPADEK_LICZNIKA_MS : ZERO_LICZNIKA_MS);
    }
    return;
  }
  clearTimeout(k.spadekLicznika);
  k.spadekLicznika = null;
  k.licznik = nowy;
  if (nowy === k.znany) return;
  k.znany = nowy;
  // strona dała własne powiadomienie: drugi zapis na pasku byłby powtórzeniem
  if (Date.now() - (ostatniePowiadomienie.get(k.id) || 0) < 8000) return;
  usunWiadomosci(w => w.licznik && w.kartaId === k.id);
  dodajWiadomosc(`${nazwaZrodla(k)}: nieprzeczytane ${nowy}`, { kartaId: k.id, licznik: true });
  migaj(k);
}

// przypięta strona pokazała licznik wiadomości: od teraz działa w tle (chyba że ktoś to wyłączył)
function zapamietajKomunikator(k) {
  const p = k.program;
  if (!p || !p.wlasny || p.wTle) return;
  const s = listaWlasnych().find(x => x.id === p.id);
  if (!s || s.wiadomosci === false) return;
  s.wiadomosci = true;
  zapiszUstawienia();
  zbudujProgramy();
  try { k.wc.setBackgroundThrottling(false); } catch { /* karta zamknięta */ }
}

// prawy klik na przypiętej stronie → „Sprawdzaj nowe wiadomości w tle”
function przelaczWiadomosci(id) {
  const s = listaWlasnych().find(x => x.id === id);
  if (!s) return;
  s.wiadomosci = !czyKomunikator(s);
  zapiszUstawienia();
  zbudujProgramy();
  const p = programy.find(x => x.id === id);
  const k = karty.get(id);
  if (k) { try { k.wc.setBackgroundThrottling(!s.wiadomosci); } catch { /* karta zamknięta */ } }
  if (s.wiadomosci && p && !k) kartaProgramu(p);
  dodajWiadomosc(s.wiadomosci
    ? `${p ? p.nazwa : 'Strona'}: nowe wiadomości sprawdzane w tle`
    : `${p ? p.nazwa : 'Strona'}: bez sprawdzania w tle (strona może zasnąć po pół godzinie)`, {}, 8000);
  wyslijStan();
}

function wczytajKomunikatory() {
  const doWczytania = programy.filter(p => p.wlasny && p.wTle && !karty.has(p.id)).map(p => p.id);
  doWczytania.forEach((id, i) => setTimeout(() => {
    const p = programy.find(x => x.id === id);
    if (p && p.wTle && !karty.has(id)) { kartaProgramu(p); wyslijStan(); }
  }, i * 2500));
}

function kliknietoWiadomosc(id) {
  const w = wiadomosci.find(x => x.id === id);
  if (!w) return;
  if (w.akcja === 'aktualizacja') {
    pokazOkno();
    pokazPanel('aktualizacja', { srodek: true });
  } else if (w.akcja === 'zaufanie' || w.akcja === 'urzadzenie' || w.akcja === 'ai') {
    pokazOkno();
    pokazPanel(w.akcja, { srodek: true });
  } else if (w.plikId) {
    const p = pobrane.find(x => x.id === w.plikId);
    if (p) shell.openPath(p.sciezka);
  } else if (w.kartaId && (karty.has(w.kartaId) || programy.some(p => p.id === w.kartaId))) {
    przejdzDo(w.kartaId);
  }
  usunWiadomosc(id);
}

function kartaDla(wc) {
  for (const k of karty.values()) if (k.wc === wc) return k;
  return null;
}

// ---------------------------------------------------------------- stan dla paska

let stanZaplanowany = null;

function wyslijStan() {
  if (stanZaplanowany) return;
  stanZaplanowany = setTimeout(() => {
    stanZaplanowany = null;
    zapiszSesje();
    wyslij('stan', stan());
    odswiezZasobnik();
    if (panelStan) wyslijDoPanelu();
  }, 16);
}

function sslKarty(k) {
  if (!k || k.nowa) return null;
  const adres = k.blad ? k.blad.url : k.adres;
  if (!adres) return null;
  if (k.blad) {
    const kod = Number(k.blad.kod);
    return kod <= -200 && kod > -300 ? { stan: 'zly', host: hostZ(adres) } : null;
  }
  if (/^http:/i.test(adres)) return { stan: 'brak', host: hostZ(adres) };
  if (!/^https:/i.test(adres)) return null;
  const info = naszeCA.infoHosta(hostZ(adres));
  // strona otwarta mimo błędu certyfikatu (wyjątek dodany przez użytkownika)
  const w = info && !info.ok ? wyjatki.dlaAdresu(adres) : null;
  return {
    stan: !info || info.ok ? 'ok' : 'zly', host: hostZ(adres), ...(info || {}),
    wyjatek: w ? { klucz: w.klucz, trwaly: w.trwaly, odcisk: w.odcisk, dodano: w.dodano || null } : null
  };
}

function stan() {
  const a = karty.get(aktywnaId);
  const programyStan = programy.filter(widoczny).map(p => {
    const k = karty.get(p.id);
    return {
      id: p.id,
      nazwa: p.nazwa,
      skrot: p.skrot || p.nazwa,
      podpis: podpisIkony(p.id),
      ikona: p.ikona || 'strona',
      ikonka: p.wlasny ? ikonkaWlasnej(p, k) : obrazekProgramu(p),
      szeroki: !!p.szeroki,
      wlasny: !!p.wlasny,
      licznik: k ? k.licznik : 0,
      miga: !!(k && k.miga),
      laduje: !!(k && k.laduje),
      blad: !!(k && k.blad),
      otwarty: !!k,
      uspiony: !!(k && k.uspiona)
    };
  });
  let aktywna = null;
  if (a && !a.wc.isDestroyed()) {
    const adres = a.nowa ? '' : (a.blad ? a.blad.url : a.adres);
    aktywna = {
      id: a.id,
      program: !!a.program,
      adres,
      tytul: a.tytul,
      wstecz: a.wc.navigationHistory.canGoBack(),
      dalej: a.wc.navigationHistory.canGoForward(),
      laduje: a.laduje,
      zoom: Math.round(a.wc.getZoomFactor() * 100),
      bezpieczna: adres.startsWith('https:') && !a.blad,
      ssl: sslKarty(a),
      blad: !!a.blad,
      przypinalna: !a.program && !a.nowa && !a.blad && /^https?:/i.test(a.adres || ''),
      tlumacz: tlumacz.stanDlaPaska(a)
    };
  }
  const trwa = pobrane.filter(p => p.stan === 'trwa');
  return {
    programy: programyStan,
    karty: dodatkowe.map(id => {
      const k = karty.get(id);
      return {
        id, tytul: k.tytul || k.adres || 'Nowa karta', ikonka: k.ikonka, laduje: k.laduje, adres: k.adres, odAI: !!k.odAI, uspiona: !!k.uspiona,
        licznik: k.licznik || 0, miga: !!k.miga
      };
    }),
    ai: dostepAI.stan(),
    aktywna,
    nieprzeczytane: sumaNieprzeczytanych(),
    pobieranie: {
      trwa: trwa.length,
      procent: trwa.length ? Math.round(trwa.reduce((s, p) => s + (p.procent || 0), 0) / trwa.length) : null,
      ile: pobrane.length
    },
    zamkniete: zamkniete.length,
    aktualizacjaGotowa: ['gotowa', 'dostepna'].includes(aktualizacje.stan().stan),
    motyw: ustawienia.motyw,
    motywNoc: nocMotywuTekst(),
    dodatkiPasek: przyciskiDodatkow(),
    wysokoscProgramow: poprawnaWysokoscProgramow(ustawienia.wysokoscProgramow),
    wiadomosci: wiadomosciNaPasek().map(w => ({
      id: w.id,
      czas: w.czas,
      tekst: w.tekst,
      zrodlo: w.kartaId || null,
      nowa: Date.now() - w.kiedy < 15 * 60 * 1000,
      czeka: czekaNaPasku(w)
    }))
  };
}

// ---------------------------------------------------------------- zdarzenia stron

function podepnij(k) {
  const wc = k.wc;
  bluetoothKarty(k);

  wc.on('page-title-updated', (e, tytul) => {
    k.tytul = tytul;
    // liczba nieprzeczytanych z tytułu, np. „(3) Facebook”: programy i zwykłe karty (Karol, 25.11)
    if (!k.nowa) policzNieprzeczytane(k, tytul);
    wyslijStan();
  });
  wc.on('did-finish-load', () => {
    k.wczytanaO = Date.now(); // liczba z tytułu w pierwszych 30 s to stan wyjściowy (policzNieprzeczytane)
    if (!k.program && !k.nowa && /^https?:/i.test(k.adres || '') && !ustawienia.podpowiedzPrzypinania) {
      ustawienia.podpowiedzPrzypinania = true;
      zapiszUstawienia();
      dodajWiadomosc('Ta strona może być zawsze pod ręką: kliknij „Dodaj” u góry, obok adresu', {}, 30 * 1000);
    }
  });
  // odznaka należy do strony: po przejściu na inną stronę liczy się od zera
  wc.on('did-navigate', () => { k.odznaka = 0; });
  wc.on('page-favicon-updated', (e, ikony) => {
    k.ikonka = (ikony && ikony[0]) || null;
    zapamietajIkonke(k);
    wyslijStan();
  });
  wc.on('did-start-loading', () => { k.laduje = true; wyslijStan(); });
  wtyczki.podepnij(wc); // włączone wtyczki LivePL na pasujących stronach (po dom-ready)
  // tło pod stroną według tego, dokąd karta idzie: WWW białe, nasze strony w kolorze motywu (tloStrony)
  wc.on('did-start-navigation', (e, url, wMiejscu, glowna) => {
    // Electron 25+: szczegóły w samym zdarzeniu; stare argumenty zostają na zapas
    const adres = (e && e.url) || url;
    const glownaRamka = e && typeof e.isMainFrame === 'boolean' ? e.isMainFrame : glowna;
    const tenSamDokument = e && typeof e.isSameDocument === 'boolean' ? e.isSameDocument : wMiejscu;
    if (!glownaRamka || tenSamDokument) return;
    try { k.widok.setBackgroundColor(tloStrony(adres)); } catch { /* widok zamknięty */ }
  });
  wc.on('did-stop-loading', () => { k.laduje = false; wyslijStan(); });

  const poNawigacji = (url) => {
    if (/^https?:|^blob:|^data:/i.test(url)) {
      k.adres = url;
      k.nowa = false;
      k.blad = null;
    }
    wyslijStan();
  };
  wc.on('did-navigate', (e, url) => {
    k.wczytanaO = Date.now(); // nowa strona: jej liczba nieprzeczytanych to najpierw stan wyjściowy
    // zgody „Tylko teraz” działają do wyjścia z tej strony
    if (k.hostZgod !== hostZ(url)) { k.zgodyTeraz = null; k.hostZgod = hostZ(url); }
    tlumacz.poNawigacji(k); // nowa strona: tłumacz zaczyna od rozpoznania języka
    poNawigacji(url);
  });
  wc.on('did-navigate-in-page', (e, url, glowna) => { if (glowna) poNawigacji(url); });

  wc.on('did-fail-load', (e, kod, opis, url, glowna) => {
    if (!glowna || kod === -3) return; // -3: przerwane (np. przejście w trakcie ładowania)
    pokazBlad(k, String(kod), opis, url);
  });
  wc.on('render-process-gone', (e, szczegoly) => {
    if (szczegoly.reason === 'clean-exit') return;
    pokazBlad(k, 'awaria', szczegoly.reason, k.adres);
  });
  wc.on('unresponsive', () => { k.zawieszona = true; wyslijStan(); });
  wc.on('responsive', () => { k.zawieszona = false; wyslijStan(); });

  wc.on('will-navigate', (e) => {
    const url = e.url;
    if (/^mailto:/i.test(url)) {
      e.preventDefault();
      napiszMail(url);
      return;
    }
    // z pustej nowej karty: adres programu przełącza na jego zakładkę
    if (k.nowa) {
      const p = programStartowy(url);
      if (p) {
        e.preventDefault();
        przejdzDo(p.id);
        zamknij(k.id);
      }
    }
  });

  wc.setWindowOpenHandler(({ url, disposition }) => {
    if (/^mailto:/i.test(url)) {
      napiszMail(url);
      return { action: 'deny' };
    }
    // okienka pisane przez stronę (np. wydruk wiadomości) i pliki blob muszą znać okno, które je otworzyło
    if (!url || url === 'about:blank' || /^blob:/i.test(url) || disposition === 'new-window') {
      return {
        action: 'allow',
        overrideBrowserWindowOptions: {
          icon: LINUX ? IKONA_OKNA_LINUX : IKONA,
          autoHideMenuBar: true,
          backgroundColor: TLO_WWW, // okienko strony (wydruk, logowanie): jak karta WWW
          webPreferences: { partition: PARTYCJA, sandbox: true, contextIsolation: true, plugins: true }
        }
      };
    }
    if (!/^(https?|file|data):/i.test(url)) return { action: 'deny' };
    nowaKarta(url, { aktywuj: disposition !== 'background-tab', po: k.program ? null : k.id });
    return { action: 'deny' };
  });

  wc.on('did-create-window', (okienko) => {
    okienko.setMenuBarVisibility(false);
    const owc = okienko.webContents;
    owc.on('context-menu', (e, p) => menuKontekstowe(owc, p, null, okienko));
    owc.on('before-input-event', (e, wejscie) => {
      if (wejscie.type === 'keyDown' && wejscie.key === 'Escape' && !wejscie.control) okienko.close();
    });
    owc.setWindowOpenHandler(({ url }) => {
      if (/^https?:/i.test(url)) nowaKarta(url);
      return { action: 'deny' };
    });
  });

  wc.on('context-menu', (e, p) => menuKontekstowe(wc, p, k, win));
  wc.on('before-input-event', (e, wejscie) => skrot(e, wejscie, wc));

  wc.on('found-in-page', (e, wynik) => {
    if (k.id === aktywnaId) wyslij('szukaj-wynik', { biezacy: wynik.activeMatchOrdinal, wszystkie: wynik.matches });
  });

  wc.on('zoom-changed', (e, kierunek) => zmienPowiekszenie(k, kierunek === 'in' ? 1 : -1));

  wc.on('enter-html-full-screen', () => {
    pelnyEkran = k.id;
    win.setFullScreen(true);
    ulozWidoki();
  });
  wc.on('leave-html-full-screen', () => {
    pelnyEkran = null;
    win.setFullScreen(false);
    ulozWidoki();
  });
}

function pokazBlad(k, kod, opis, url) {
  // kolejna nieudana próba tego samego adresu: strona błędu wydłuża przerwę przed następną
  k.proby = k.blad && k.blad.url === url ? (k.proby || 0) + 1 : 0;
  k.blad = { kod, url };
  k.adres = url || k.adres;
  k.laduje = false;
  const query = { kod, opis: opis || '', adres: url || '', nazwa: k.program ? k.program.nazwa : '', proba: String(k.proby) };
  // błąd certyfikatu: co LivePL widział (odcisk, dla kogo jest) i czy wolno wejść mimo to
  const c = Number(kod) <= -200 && Number(kod) > -300 ? wyjatki.dlaStronyBledu(k.wc, url) : null;
  if (c) {
    query.certyfikat = JSON.stringify({
      mozna: !c.powod, powod: c.powod, port: c.port, odcisk: c.odcisk, dla: c.dla, nazwy: c.nazwy,
      wystawca: c.wystawca, waznyOd: c.waznyOd, waznyDo: c.waznyDo, samopodpisany: c.samopodpisany, zmieniony: c.zmieniony
    });
  }
  k.wc.loadFile(path.join(UI, 'blad.html'), { query }).catch(() => {});
  wyslijStan();
}

// „Wiem, co robię – wejdź mimo to” na stronie błędu certyfikatu (tylko plik ui/blad.html w karcie).
// Odcisk i adres bierzemy z tego, co LivePL sam widział przy błędzie, nie od strony.
ipcMain.handle('blad:wejdz', async (e, trwale) => {
  const k = kartaDla(e.sender);
  let plik = '';
  try { plik = new URL(e.senderFrame ? e.senderFrame.url : '').pathname; } catch { /* zostaje pusty */ }
  if (!k || !k.blad || !/\/ui\/blad\.html$/i.test(plik)) return { blad: 'To działa tylko na stronie błędu LivePL.' };
  // AI może klikać w stronach, ale tej decyzji nie podejmie za człowieka
  if (dostepAI.stan().dziala) return { blad: 'Tę decyzję podejmuje człowiek, nie AI. Gdy lampka „AI” zgaśnie, kliknij jeszcze raz.' };
  try {
    const url = await wyjatki.wejdz(k.wc, k.blad.url, !!trwale);
    const a = hostZ(url) + (new URL(url).port ? ':' + new URL(url).port : '');
    dodajWiadomosc(trwale
      ? `Zapamiętano certyfikat ${a}. Wyjątek usuniesz w Ustawieniach → Wyjątki certyfikatów`
      : `Wchodzisz na ${a} mimo błędu certyfikatu (do zamknięcia LivePL)`, {}, 20 * 1000);
    laduj(k, url);
    return { ok: true };
  } catch (err) {
    return { blad: err.message };
  }
});

function napiszMail(mailto) {
  const p = programy.find(x => x.id === 'poczta');
  const poczta = p || programyPodstawowe.find(x => x.id === 'poczta');
  if (!poczta) return;
  // ten sam adres, który Afterlogic rejestruje jako obsługę linków mailto
  const adres = bezKoncowegoUkosnika(poczta.adres) + '/#mail-compose/to/' + encodeURIComponent(mailto);
  // Poczta schowana z paska: wiadomość pisze się w zwykłej karcie
  if (!p) { nowaKarta(adres); return; }
  const k = kartaProgramu(p);
  laduj(k, adres);
  aktywuj(k.id);
}

// ---------------------------------------------------------------- powiększenie, druk, szukanie

function zmienPowiekszenie(k, kierunek) {
  if (!k) return;
  const teraz = k.wc.getZoomFactor();
  let nowe = 1;
  if (kierunek > 0) nowe = POWIEKSZENIA.find(z => z > teraz + 0.001) || POWIEKSZENIA[POWIEKSZENIA.length - 1];
  if (kierunek < 0) nowe = [...POWIEKSZENIA].reverse().find(z => z < teraz - 0.001) || POWIEKSZENIA[0];
  k.wc.setZoomFactor(nowe);
  wyslijStan();
}

function drukuj(wc) {
  if (!wc) return;
  wc.print({ printBackground: true }, () => {});
}

function szukaj(tekst, { wstecz = false, nowe = false } = {}) {
  const k = karty.get(aktywnaId);
  if (!k) return;
  if (!tekst) {
    k.wc.stopFindInPage('clearSelection');
    wyslij('szukaj-wynik', { biezacy: 0, wszystkie: 0 });
    return;
  }
  k.szukanie = true;
  k.wc.findInPage(tekst, { forward: !wstecz, findNext: nowe });
}

function zakonczSzukanie() {
  const k = karty.get(aktywnaId);
  if (k && k.szukanie) {
    k.wc.stopFindInPage('keepSelection');
    k.szukanie = false;
    k.wc.focus();
  }
}

// ---------------------------------------------------------------- skróty klawiszowe

function skrot(e, w, zrodlo) {
  if (w.type !== 'keyDown') return;
  const ctrl = w.control || w.meta;
  const k = karty.get(aktywnaId);
  const kod = w.code;
  let ok = true;

  if (ctrl && !w.shift && kod === 'KeyT') nowaKarta(null);
  else if (ctrl && w.shift && kod === 'KeyT') otworzZamknieta();
  else if (ctrl && (kod === 'KeyW' || kod === 'F4')) { if (k && !k.program) zamknij(k.id); }
  else if ((ctrl && w.shift && kod === 'KeyR') || (ctrl && kod === 'F5') || (w.shift && kod === 'F5')) odswiez(k, true);
  else if ((ctrl && kod === 'KeyR') || (!ctrl && kod === 'F5')) odswiez(k, false);
  else if ((ctrl && (kod === 'KeyL' || kod === 'KeyK')) || (w.alt && kod === 'KeyD') || kod === 'F6') { win.webContents.focus(); wyslij('fokus-adres', adresAktywnej()); }
  else if (ctrl && kod === 'KeyF') { win.webContents.focus(); wyslij('szukaj-otworz'); }
  else if (kod === 'F3') { win.webContents.focus(); wyslij('szukaj-otworz', { dalej: true, wstecz: w.shift }); }
  else if ((w.alt && kod === 'ArrowLeft') || kod === 'BrowserBack') { if (k) k.wc.navigationHistory.goBack(); }
  else if ((w.alt && kod === 'ArrowRight') || kod === 'BrowserForward') { if (k) k.wc.navigationHistory.goForward(); }
  else if (ctrl && (kod === 'Tab' || kod === 'PageDown' || kod === 'PageUp')) przelacz((w.shift && kod === 'Tab') || kod === 'PageUp' ? -1 : 1);
  else if (ctrl && !w.shift && /^Digit[1-9]$/.test(kod)) {
    const lista = kolejnosc();
    const n = Number(kod.slice(5));
    const id = n === 9 ? lista[lista.length - 1] : lista[n - 1];
    if (id) przejdzDo(id);
  }
  else if (ctrl && (kod === 'Equal' || kod === 'NumpadAdd')) zmienPowiekszenie(k, 1);
  else if (ctrl && (kod === 'Minus' || kod === 'NumpadSubtract')) zmienPowiekszenie(k, -1);
  else if (ctrl && (kod === 'Digit0' || kod === 'Numpad0')) zmienPowiekszenie(k, 0);
  else if (ctrl && kod === 'KeyP') { if (k) drukuj(k.wc); }
  else if (ctrl && kod === 'KeyJ') otworzFolderPobranych();
  else if ((ctrl && w.shift && kod === 'KeyI') || kod === 'F12') { if (k) k.wc.openDevTools({ mode: 'detach' }); }
  else if (kod === 'F11') win.setFullScreen(!win.isFullScreen());
  else if (skrotDodatku(w, zrodlo)) { /* okienko albo akcja dodatku */ }
  else ok = false;

  if (ok) e.preventDefault();
}

function odswiez(k, bezPamieci) {
  if (!k) return;
  if (k.blad && k.blad.url) {
    laduj(k, k.blad.url);
  } else if (k.nowa) {
    otworzStroneNowejKarty(k);
  } else if (bezPamieci) {
    k.wc.reloadIgnoringCache();
  } else {
    k.wc.reload();
  }
}

function otworzZamknieta() {
  const url = zamkniete.pop();
  if (url) nowaKarta(url);
}

// ---------------------------------------------------------------- menu pod prawym przyciskiem

function skroc(t, n) {
  t = String(t).replace(/\s+/g, ' ').trim();
  return t.length > n ? t.slice(0, n - 1) + '…' : t;
}

function menuKontekstowe(wc, p, k, okno) {
  const t = [];
  const sep = () => { if (t.length && t[t.length - 1].type !== 'separator') t.push({ type: 'separator' }); };
  const po = k && !k.program ? k.id : null;

  if (p.misspelledWord) {
    for (const s of (p.dictionarySuggestions || []).slice(0, 5)) {
      t.push({ label: s, click: () => wc.replaceMisspelling(s) });
    }
    if (!(p.dictionarySuggestions || []).length) t.push({ label: 'Brak podpowiedzi', enabled: false });
    t.push({ label: 'Dodaj do słownika', click: () => wc.session.addWordToSpellCheckerDictionary(p.misspelledWord) });
    sep();
  }

  if (p.linkURL && !/^javascript:/i.test(p.linkURL)) {
    const mail = /^mailto:/i.test(p.linkURL);
    if (mail) {
      t.push({ label: 'Napisz wiadomość', click: () => napiszMail(p.linkURL) });
      t.push({ label: 'Kopiuj adres e-mail', click: () => kopiujDoSchowka(decodeURIComponent(p.linkURL.replace(/^mailto:/i, '').split('?')[0])) });
    } else {
      t.push({ label: 'Otwórz link w nowej karcie', click: () => nowaKarta(p.linkURL, { po }) });
      t.push({ label: 'Kopiuj adres linku', click: () => kopiujDoSchowka(p.linkURL) });
      t.push({ label: 'Pobierz plik z linku', click: () => wc.downloadURL(p.linkURL) });
    }
    sep();
  }

  if (p.mediaType === 'image' && p.srcURL) {
    t.push({ label: 'Kopiuj obraz', click: () => wc.copyImageAt(p.x, p.y) });
    t.push({ label: 'Zapisz obraz', click: () => wc.downloadURL(p.srcURL) });
    if (/^https?:/i.test(p.srcURL)) t.push({ label: 'Otwórz obraz w nowej karcie', click: () => nowaKarta(p.srcURL, { po }) });
    sep();
  }

  if (p.isEditable) {
    const f = p.editFlags || {};
    t.push({ label: 'Cofnij', enabled: f.canUndo, click: () => wc.undo() });
    t.push({ label: 'Ponów', enabled: f.canRedo, click: () => wc.redo() });
    sep();
    t.push({ label: 'Wytnij', enabled: f.canCut, click: () => wc.cut() });
    t.push({ label: 'Kopiuj', enabled: f.canCopy, click: () => wc.copy() });
    t.push({ label: 'Wklej', enabled: f.canPaste, click: () => wc.paste() });
    t.push({ label: 'Wklej bez formatowania', enabled: f.canPaste, click: () => wc.pasteAndMatchStyle() });
    t.push({ label: 'Zaznacz wszystko', enabled: f.canSelectAll, click: () => wc.selectAll() });
  } else if (p.selectionText && p.selectionText.trim()) {
    const tekst = p.selectionText.trim();
    t.push({ label: 'Kopiuj', click: () => wc.copy() });
    t.push({
      label: `Szukaj w Google: „${skroc(tekst, 28)}”`,
      click: () => nowaKarta('https://www.google.com/search?q=' + encodeURIComponent(tekst), { po })
    });
    // tłumaczenie zaznaczenia w okienku obok, bez zmiany strony
    if (k) t.push({ label: 'Przetłumacz zaznaczenie', click: () => tlumacz.przetlumaczZaznaczenie(k, tekst, kotwicaWStronie(k, p)) });
  } else if (!p.linkURL && p.mediaType === 'none') {
    const h = wc.navigationHistory;
    t.push({ label: 'Wstecz', enabled: h.canGoBack(), click: () => h.goBack() });
    t.push({ label: 'Dalej', enabled: h.canGoForward(), click: () => h.goForward() });
    t.push({ label: 'Odśwież', click: () => (k ? odswiez(k, false) : wc.reload()) });
    sep();
    t.push({ label: 'Drukuj…', click: () => drukuj(wc) });
    if (k && tlumacz.stronaWWW(k)) {
      const s = k.tl && k.tl.stan;
      t.push(s === 'gotowe' || s === 'trwa'
        ? { label: 'Pokaż oryginał', click: () => tlumacz.pokazOryginal(k) }
        : { label: 'Przetłumacz stronę na polski', click: () => tlumacz.przetlumaczStrone(k) });
    }
  }

  const zDodatkow = menuDodatkow(p, wc);
  if (zDodatkow.length) { sep(); t.push(...zDodatkow); }
  sep();
  t.push({ label: 'Zbadaj element', click: () => wc.inspectElement(p.x, p.y) });

  Menu.buildFromTemplate(t).popup({ window: okno || win });
}

// miejsce kliknięcia w stronie przeliczone na współrzędne okna (dla okienek LivePL obok kursora)
function kotwicaWStronie(k, p) {
  const b = k.widok.getBounds();
  return { lewo: Math.round(b.x + Number(p.x || 0)), gora: Math.round(b.y + Number(p.y || 0) + 12) };
}

// ---------------------------------------------------------------- pobieranie plików

const pobrane = [];
let licznikPobran = 1;

// pobrane pliki trafiają prosto do folderu Pobrane, jak w każdej przeglądarce
function folderPobranych() {
  return app.getPath('downloads');
}

function otworzFolderPobranych() {
  const f = folderPobranych();
  fs.mkdirSync(f, { recursive: true });
  shell.openPath(f);
}

function bezpiecznaNazwa(n) {
  const czysta = String(n || '').replace(/[<>:"/\\|?*\u0000-\u001f]/g, '_').replace(/^\.+/, '').trim();
  return (czysta || 'plik').slice(0, 180);
}

function wolnaNazwa(folder, nazwa) {
  const ext = path.extname(nazwa);
  const rdzen = path.basename(nazwa, ext);
  let sciezka = path.join(folder, nazwa);
  for (let i = 1; fs.existsSync(sciezka); i++) sciezka = path.join(folder, `${rdzen} (${i})${ext}`);
  return sciezka;
}

function obslugaPobierania(ses) {
  ses.on('will-download', (e, item) => {
    const folder = folderPobranych();
    fs.mkdirSync(folder, { recursive: true });
    const sciezka = wolnaNazwa(folder, bezpiecznaNazwa(item.getFilename()));
    item.setSavePath(sciezka);
    const wpis = { id: licznikPobran++, nazwa: path.basename(sciezka), sciezka, stan: 'trwa', procent: 0, item };
    pobrane.unshift(wpis);
    if (pobrane.length > 30) pobrane.pop();
    let ostatnio = 0;
    item.on('updated', (ev, st) => {
      const cale = item.getTotalBytes();
      wpis.procent = cale ? Math.round((item.getReceivedBytes() / cale) * 100) : 0;
      wpis.stan = st === 'interrupted' ? 'przerwane' : 'trwa';
      const teraz = Date.now();
      if (teraz - ostatnio > 300) { ostatnio = teraz; wyslijStan(); }
    });
    item.once('done', (ev, st) => {
      wpis.stan = st === 'completed' ? 'gotowe' : st === 'cancelled' ? 'anulowane' : 'blad';
      wpis.procent = 100;
      wpis.item = null;
      wyslijStan();
      if (wpis.stan === 'gotowe') {
        wyslij('pobrano', { id: wpis.id, nazwa: wpis.nazwa });
        dodajWiadomosc(`Pobrano: ${wpis.nazwa}`, { plikId: wpis.id });
        // pobrany dodatek LivePL (np. ze strony app.livepl.eu): od razu okienko „Zainstalować?”; bez zgody nic się nie dzieje
        if (dodatki.czyPlikDodatku(wpis.nazwa)) zainstalujDodatek(wpis.sciezka);
      }
      if (wpis.stan === 'blad') wyslij('pobrano', { id: wpis.id, nazwa: wpis.nazwa, blad: true });
    });
    wyslijStan();
  });
}

// ---------------------------------------------------------------- uprawnienia
// Strona prosi o kamerę, mikrofon, powiadomienia, położenie, schowek albo MIDI: LivePL pyta w okienku przy stronie
// (Karol, 27.11: „niech przeglądarka da komunikat, że strona chce połączenia do kamery, mikrofonu”,
// „można dodać jednorazowo lub na stałe”):
// - „Zezwól zawsze”: zapisane w ustawieniach (ustawienia.uprawnieniaStron), lista w Ustawieniach → Uprawnienia stron;
// - „Tylko teraz”: do wyjścia z tej strony (karta przechodzi na inną stronę albo się zamyka);
// - „Nie zezwalaj”: do zamknięcia LivePL, a przy powiadomieniach na stałe (żeby strona nie pytała co chwilę).
// Kamera i mikrofon to osobne zgody. Nasze programy mają zgodę od razu (DLA_NASZYCH).

const decyzje = new Map(); // host|klucz → true/false do zamknięcia LivePL
const ZAWSZE = ['clipboard-sanitized-write', 'fullscreen', 'pointerLock', 'speaker-selection', 'background-sync', 'storage-access', 'top-level-storage-access'];
const DLA_NASZYCH = ['notifications', 'media', 'clipboard-read', 'display-capture', 'fileSystem', 'idle-detection', 'keyboardLock', 'window-management', 'openExternal', 'midi', 'midiSysex'];
const KLUCZE_ZGOD = ['kamera', 'mikrofon', 'powiadomienia', 'polozenie', 'schowek', 'midi'];

// klucze zgód dla prośby strony; null: LivePL nie pyta i odmawia
function kluczeZgody(uprawnienie, szczegoly) {
  if (uprawnienie === 'media') {
    const t = [...new Set(((szczegoly && szczegoly.mediaTypes) || []).filter(x => x === 'audio' || x === 'video'))];
    return (t.length ? t : ['video', 'audio']).map(x => (x === 'video' ? 'kamera' : 'mikrofon'));
  }
  const k = { notifications: 'powiadomienia', geolocation: 'polozenie', 'clipboard-read': 'schowek', midi: 'midi', midiSysex: 'midi' }[uprawnienie];
  return k ? [k] : null;
}

// zapisane zgody { host: { kamera: true, powiadomienia: false, … } }; z 0.1.23–0.1.25 przenosi powiadomieniaStron
function zapisaneZgody() {
  let z = ustawienia.uprawnieniaStron;
  if (!z || typeof z !== 'object' || Array.isArray(z)) z = {};
  const stare = ustawienia.powiadomieniaStron;
  if (stare && typeof stare === 'object' && !Array.isArray(stare)) {
    for (const [host, v] of Object.entries(stare)) {
      if (typeof v !== 'boolean') continue;
      z[host] = { ...(z[host] || {}) };
      if (typeof z[host].powiadomienia !== 'boolean') z[host].powiadomienia = v;
    }
    delete ustawienia.powiadomieniaStron;
    ustawienia.uprawnieniaStron = z;
    zapiszUstawienia();
  }
  return z;
}

// true / false / undefined (nie pytano): zapisane, potem do zamknięcia LivePL, potem „tylko teraz” w tej karcie
function zgoda(host, klucz, k) {
  const s = zapisaneZgody()[host];
  if (s && typeof s[klucz] === 'boolean') return s[klucz];
  const d = decyzje.get(host + '|' + klucz);
  if (typeof d === 'boolean') return d;
  if (k && k.zgodyTeraz && k.zgodyTeraz.has(host + '|' + klucz)) return true;
  return undefined;
}

// wartosc: true / false, albo null = zapomnij (strona zapyta ponownie)
function zapiszZgode(host, klucz, wartosc) {
  if (!host || typeof host !== 'string' || !KLUCZE_ZGOD.includes(klucz)) return;
  const z = { ...zapisaneZgody() };
  const h = { ...(z[host] || {}) };
  if (typeof wartosc === 'boolean') h[klucz] = wartosc; else delete h[klucz];
  if (Object.keys(h).length) z[host] = h; else delete z[host];
  ustawienia.uprawnieniaStron = z;
  if (wartosc === null) decyzje.delete(host + '|' + klucz);
  zapiszUstawienia();
}

// Pytanie o zgodę w okienku LivePL przy stronie (jak przy zapisie hasła), po kolei, tylko dla oglądanej karty.
const kolejkaZgod = [];
let biezacaZgoda = null;

function zapytajOZgode(z) {
  return new Promise((rozstrzygnij) => {
    z.rozstrzygnij = rozstrzygnij;
    kolejkaZgod.push(z);
    nastepnaZgoda();
  });
}

function nastepnaZgoda() {
  if (biezacaZgoda) return;
  const z = kolejkaZgod.shift();
  if (!z) return;
  const k = z.wc && !z.wc.isDestroyed() ? kartaDla(z.wc) : null;
  // karta w tle albo schowane okno: bez pytania i bez zapamiętania (strona może zapytać, gdy ją otworzysz)
  if (!k || aktywnaId !== k.id || !win || win.isDestroyed() || !win.isVisible()) {
    z.rozstrzygnij(null);
    nastepnaZgoda();
    return;
  }
  biezacaZgoda = z;
  const b = k.widok.getBounds();
  const { rozstrzygnij, wc, odbierz, ...dane } = z;
  pokazPanel(z.typ ? 'sprzet' : 'zgoda', { lewo: b.x + 12, gora: b.y + 12 }, { zgoda: dane });
}

// odpowiedź: 'zawsze' | 'teraz' | 'nie' | null (okienko zamknięte bez wyboru) albo dla urządzeń { urzadzenie, na }
function rozstrzygnijZgode(odpowiedz) {
  const z = biezacaZgoda;
  if (!z) return;
  biezacaZgoda = null;
  z.rozstrzygnij(odpowiedz);
  setTimeout(nastepnaZgoda, 0);
}

// ---------------------------------------------------------------- urządzenia stron (USB, HID, port COM, Bluetooth)
// Strona prosi o urządzenie (navigator.usb / hid / serial / bluetooth.requestDevice): LivePL pokazuje listę
// podłączonych urządzeń, a strona dostaje tylko wybrane (Karol, 27.11: „tak samo jak inne urządzenia”).
// „Połącz zawsze”: zapamiętane w ustawienia.urzadzeniaStron (Ustawienia → Uprawnienia stron);
// „Tylko teraz”: do zamknięcia LivePL. Bez wyboru strona nie dostaje żadnego urządzenia.
const TYPY_URZADZEN = { usb: 'USB', hid: 'HID', serial: 'port COM', bluetooth: 'Bluetooth' };
const urzadzeniaTeraz = new Map(); // host → [opis urządzenia]

const hex4 = (n) => (typeof n === 'number' ? n.toString(16).padStart(4, '0') : String(n || ''));

// opis urządzenia do listy i do zapamiętania (deviceId zmienia się po podłączeniu, więc pamiętamy producenta i model)
function opisUrzadzenia(typ, d) {
  if (typ === 'serial') {
    return { id: d.portId, nazwa: d.displayName || d.portName || 'Port COM', opis: [d.portName, d.vendorId && d.productId ? `${d.vendorId}:${d.productId}` : ''].filter(Boolean).join(' · '),
      klucz: { typ, vendorId: d.vendorId || '', productId: d.productId || '', serialNumber: d.serialNumber || '', portName: d.vendorId ? '' : (d.portName || '') } };
  }
  if (typ === 'bluetooth') return { id: d.deviceId, nazwa: d.deviceName || 'Urządzenie bez nazwy', opis: '', klucz: null };
  const nazwa = typ === 'usb' ? (d.productName || 'Urządzenie USB') : (d.name || 'Urządzenie HID');
  return { id: d.deviceId, nazwa, opis: [typ === 'usb' ? d.manufacturerName : '', `${hex4(d.vendorId)}:${hex4(d.productId)}`].filter(Boolean).join(' · '),
    klucz: { typ, vendorId: hex4(d.vendorId), productId: hex4(d.productId), serialNumber: d.serialNumber || '', portName: '' } };
}

const toSamo = (a, b) => a && b && a.typ === b.typ && a.vendorId === b.vendorId && a.productId === b.productId &&
  (a.serialNumber || '') === (b.serialNumber || '') && (a.portName || '') === (b.portName || '');

function zapisaneUrzadzenia() {
  const z = ustawienia.urzadzeniaStron;
  return z && typeof z === 'object' && !Array.isArray(z) ? z : {};
}

function zapamietajUrzadzenie(host, u, naStale) {
  if (!u.klucz) return;
  if (naStale) {
    const z = { ...zapisaneUrzadzenia() };
    const lista = (z[host] || []).filter(x => !toSamo(x, u.klucz));
    z[host] = [...lista, { ...u.klucz, nazwa: u.nazwa }];
    ustawienia.urzadzeniaStron = z;
    zapiszUstawienia();
  } else {
    urzadzeniaTeraz.set(host, [...(urzadzeniaTeraz.get(host) || []).filter(x => !toSamo(x, u.klucz)), u.klucz]);
  }
}

function zapomnijUrzadzenie(host, nr) {
  const z = { ...zapisaneUrzadzenia() };
  if (!Array.isArray(z[host]) || !z[host][nr]) return;
  const u = z[host][nr];
  z[host] = z[host].filter((x, i) => i !== nr);
  if (!z[host].length) delete z[host];
  ustawienia.urzadzeniaStron = z;
  urzadzeniaTeraz.set(host, (urzadzeniaTeraz.get(host) || []).filter(x => !toSamo(x, u)));
  zapiszUstawienia();
}

// wybór urządzenia: lista na żywo (podłączanie, wyszukiwanie Bluetooth), odpowiedź przez callback Chromium
function wybierzUrzadzenie(typ, wc, lista, odpowiedz) {
  if (!wc || wc.isDestroyed()) { odpowiedz(null); return; }
  const host = hostZ(wc.getURL());
  const z = { wc, host, typ, nazwaTypu: TYPY_URZADZEN[typ], urzadzenia: lista.map(d => opisUrzadzenia(typ, d)) };
  zapytajOZgode(z).then(odp => {
    const u = odp && z.urzadzenia.find(x => x.id === odp.id);
    if (!u) { odpowiedz(null); return; }
    zapamietajUrzadzenie(host, u, odp.na === 'zawsze');
    dodajWiadomosc(`${host}: połączono z ${u.nazwa}` + (odp.na === 'zawsze' ? ' (zapamiętane)' : ''));
    odpowiedz(u.id);
  });
}

// nowa lista urządzeń w otwartym wyborze (dla tej samej karty i rodzaju)
function odswiezUrzadzenia(typ, wc, lista) {
  const z = biezacaZgoda || kolejkaZgod.find(x => x.typ === typ && x.wc === wc);
  if (!z || z.typ !== typ || z.wc !== wc) return;
  z.urzadzenia = lista.map(d => opisUrzadzenia(typ, d));
  if (z === biezacaZgoda && panelStan && panelStan.rodzaj === 'sprzet') {
    panelStan.zgoda = { ...panelStan.zgoda, urzadzenia: z.urzadzenia };
    wyslijDoPanelu();
  }
}

function urzadzeniaStron(ses) {
  const kartaZRamki = (frame) => { try { return frame ? webContents.fromFrame(frame) : null; } catch { return null; } };
  ses.on('select-usb-device', (e, d, cb) => {
    e.preventDefault();
    const wc = kartaZRamki(d.frame);
    wybierzUrzadzenie('usb', wc, d.deviceList, (id) => (id ? cb(id) : cb()));
  });
  ses.on('select-hid-device', (e, d, cb) => {
    e.preventDefault();
    const wc = kartaZRamki(d.frame);
    wybierzUrzadzenie('hid', wc, d.deviceList, (id) => cb(id || null));
  });
  ses.on('select-serial-port', (e, lista, wc, cb) => {
    e.preventDefault();
    wybierzUrzadzenie('serial', wc, lista, (id) => cb(id || ''));
  });
  // podłączenie albo odłączenie w czasie wyboru: lista się odświeża
  const zmiana = (typ, wc) => {
    const z = biezacaZgoda;
    if (!z || z.typ !== typ || (wc && z.wc !== wc)) return;
    const lista = { usb: listyUrzadzen.usb, hid: listyUrzadzen.hid, serial: listyUrzadzen.serial }[typ];
    if (lista) odswiezUrzadzenia(typ, z.wc, [...lista.values()]);
  };
  const listyUrzadzen = { usb: new Map(), hid: new Map(), serial: new Map() };
  ses.on('select-usb-device', (e, d) => { listyUrzadzen.usb = new Map(d.deviceList.map(x => [x.deviceId, x])); });
  ses.on('select-hid-device', (e, d) => { listyUrzadzen.hid = new Map(d.deviceList.map(x => [x.deviceId, x])); });
  ses.on('select-serial-port', (e, l) => { listyUrzadzen.serial = new Map(l.map(x => [x.portId, x])); });
  ses.on('usb-device-added', (e, d, wc) => { listyUrzadzen.usb.set(d.deviceId, d); zmiana('usb', wc); });
  ses.on('usb-device-removed', (e, d, wc) => { listyUrzadzen.usb.delete(d.deviceId); zmiana('usb', wc); });
  ses.on('hid-device-added', (e, d) => { listyUrzadzen.hid.set(d.device.deviceId, d.device); zmiana('hid', kartaZRamki(d.frame)); });
  ses.on('hid-device-removed', (e, d) => { listyUrzadzen.hid.delete(d.device.deviceId); zmiana('hid', kartaZRamki(d.frame)); });
  ses.on('serial-port-added', (e, p, wc) => { listyUrzadzen.serial.set(p.portId, p); zmiana('serial', wc); });
  ses.on('serial-port-removed', (e, p, wc) => { listyUrzadzen.serial.delete(p.portId); zmiana('serial', wc); });

  // urządzenie wybrane wcześniej („zawsze” albo „tylko teraz”): strona dostaje je bez pytania (getDevices)
  ses.setDevicePermissionHandler((d) => {
    const host = hostZ(d.origin);
    const typ = d.deviceType;
    const u = opisUrzadzenia(typ, d.device || {});
    if (!u.klucz) return false;
    const pasuje = (x) => toSamo(x, u.klucz);
    return (zapisaneUrzadzenia()[host] || []).some(pasuje) || (urzadzeniaTeraz.get(host) || []).some(pasuje);
  });
}

// Bluetooth: Chromium podaje kolejne znalezione urządzenia; wybór pokazuje się od razu i dopisuje nowe
function bluetoothKarty(k) {
  let czeka = null;
  k.wc.on('select-bluetooth-device', (e, lista, cb) => {
    e.preventDefault();
    if (czeka) {
      odswiezUrzadzenia('bluetooth', k.wc, lista);
      czeka.cb = cb;
      return;
    }
    czeka = { cb };
    wybierzUrzadzenie('bluetooth', k.wc, lista, (id) => { const c = czeka; czeka = null; c.cb(id || ''); });
  });
}

function uprawnienia(ses) {
  ses.setPermissionRequestHandler((wc, uprawnienie, cb, szczegoly) => {
    const url = (szczegoly && szczegoly.requestingUrl) || (wc && wc.getURL()) || '';
    if (uprawnienie === 'clipboard-sanitized-write') schowekOdStrony(wc); // strażnik schowka
    if (ZAWSZE.includes(uprawnienie)) return cb(true);
    if (nasza(url)) return cb(DLA_NASZYCH.includes(uprawnienie));
    const klucze = kluczeZgody(uprawnienie, szczegoly);
    if (!klucze) return cb(false);
    const host = hostZ(url);
    const k = wc && !wc.isDestroyed() ? kartaDla(wc) : null;
    const stan = klucze.map(x => zgoda(host, x, k));
    if (stan.some(x => x === false)) return cb(false);
    if (stan.every(x => x === true)) return cb(true);
    zapytajOZgode({ wc, host, klucze }).then(odp => {
      if (odp === 'zawsze') {
        for (const x of klucze) zapiszZgode(host, x, true);
      } else if (odp === 'teraz' && k && karty.has(k.id)) {
        k.zgodyTeraz = k.zgodyTeraz || new Set();
        for (const x of klucze) k.zgodyTeraz.add(host + '|' + x);
      } else if (odp === 'nie') {
        for (const x of klucze) {
          if (x === 'powiadomienia') zapiszZgode(host, x, false);
          else decyzje.set(host + '|' + x, false);
        }
      }
      cb(odp === 'zawsze' || odp === 'teraz');
    });
  });

  ses.setPermissionCheckHandler((wc, uprawnienie, origin, szczegoly) => {
    if (uprawnienie === 'clipboard-sanitized-write') schowekOdStrony(wc); // strażnik schowka
    if (ZAWSZE.includes(uprawnienie)) return true;
    if (['hid', 'serial', 'usb'].includes(uprawnienie)) return true;
    if (nasza(origin)) return true;
    const host = hostZ(origin);
    const k = wc && !wc.isDestroyed() ? kartaDla(wc) : null;
    if (uprawnienie === 'media') {
      const typ = szczegoly && szczegoly.mediaType;
      const klucze = typ === 'video' ? ['kamera'] : typ === 'audio' ? ['mikrofon'] : ['kamera', 'mikrofon'];
      return klucze.some(x => zgoda(host, x, k) === true);
    }
    const klucze = kluczeZgody(uprawnienie, szczegoly);
    if (klucze) return zgoda(host, klucze[0], k) === true;
    const klucz = host + '|' + uprawnienie;
    if (decyzje.has(klucz)) return decyzje.get(klucz);
    return uprawnienie !== 'display-capture';
  });

  ses.setDisplayMediaRequestHandler(wybierzEkran);
}

// udostępnianie ekranu (np. tablica w Sevetoo) – własne okienko wyboru
let wyborOtwarty = false;

async function wybierzEkran(zadanie, callback) {
  if (wyborOtwarty) return callback(null);
  let zrodla;
  try {
    zrodla = await desktopCapturer.getSources({ types: ['screen', 'window'], thumbnailSize: { width: 320, height: 200 } });
  } catch {
    return callback(null);
  }
  wyborOtwarty = true;
  const okno = new BrowserWindow({
    parent: win,
    modal: true,
    width: 780,
    height: 580,
    resizable: false,
    minimizable: false,
    maximizable: false,
    title: 'Udostępnij ekran',
    icon: LINUX ? IKONA_OKNA_LINUX : IKONA,
    autoHideMenuBar: true,
    backgroundColor: kolory().tlo,
    show: false,
    webPreferences: { preload: path.join(__dirname, 'preload-wybor.js'), contextIsolation: true, sandbox: true }
  });
  let zakonczone = false;
  const zakoncz = (wynik) => {
    if (zakonczone) return;
    zakonczone = true;
    wyborOtwarty = false;
    ipcMain.removeHandler('wybor:lista');
    ipcMain.removeAllListeners('wybor:wynik');
    try { callback(wynik); } catch { /* strona mogła się zamknąć */ }
    if (!okno.isDestroyed()) okno.close();
  };
  ipcMain.handle('wybor:lista', () => ({
    host: hostZ(zadanie.securityOrigin || (zadanie.frame && zadanie.frame.url) || ''),
    dzwiek: !!zadanie.audioRequested,
    zrodla: zrodla.map(z => ({
      id: z.id,
      nazwa: z.name,
      ekran: z.id.startsWith('screen:'),
      miniatura: z.thumbnail.toDataURL()
    }))
  }));
  ipcMain.on('wybor:wynik', (e, w) => {
    const z = w && zrodla.find(x => x.id === w.id);
    if (!z) return zakoncz(null);
    const strumienie = { video: z };
    if (w.dzwiek) strumienie.audio = 'loopback';
    zakoncz(strumienie);
  });
  okno.on('closed', () => zakoncz(null));
  okno.once('ready-to-show', () => okno.show());
  okno.loadFile(path.join(UI, 'wybor.html'));
}

// ---------------------------------------------------------------- panel LivePL (menu ⋮, pobrane, menu karty)
// Własny panel w kolorach programu zamiast menu Windows. To osobny widok nad stroną,
// bo pasek LivePL nie może rysować na wierzchu strony.

const SZER_PANELU = 300;
let panel = null;
let panelStan = null;
let panelNr = 0;
let panelZamkniety = 0;
let panelOstatni = null;

function utworzPanel() {
  panel = new WebContentsView({
    webPreferences: { preload: path.join(__dirname, 'preload-panel.js'), contextIsolation: true, sandbox: true }
  });
  panel.setBackgroundColor('#00000000');
  panel.setVisible(false);
  // test: LIVEPL_PANEL_TEST=1 zostawia panel otwarty, gdy okno nie jest na wierzchu
  panel.webContents.on('blur', () => {
    if (process.env.LIVEPL_PANEL_TEST) return;
    if (panelStan && Date.now() - panelStan.otwartyO < 250) return;
    schowajPanel(false);
  });
  panel.webContents.on('before-input-event', (e, w) => {
    if (w.type === 'keyDown' && w.key === 'Escape') {
      e.preventDefault();
      schowajPanel(true);
    }
  });
  panel.webContents.on('did-finish-load', () => {
    if (skalaUI !== 1) panel.webContents.setZoomFactor(skalaUI);
    wyslijDoPanelu();
  });
  panel.webContents.loadFile(path.join(UI, 'panel.html'));
}

function danePanelu() {
  const k = karty.get(aktywnaId);
  const adres = k && !k.nowa ? (k.blad ? k.blad.url : k.adres) : '';
  const kp = panelStan.kartaId ? karty.get(panelStan.kartaId) : null;
  let nazwa = '';
  if (k) nazwa = k.program ? k.program.nazwa : (k.nowa ? 'Nowa karta' : (k.tytul || 'Strona'));
  return {
    nr: panelStan.nr,
    rodzaj: panelStan.rodzaj,
    nazwa,
    host: hostZ(adres),
    adres,
    zewnetrzny: /^https?:/i.test(adres),
    zamkniete: zamkniete.length,
    zoom: k ? Math.round(k.wc.getZoomFactor() * 100) : 100,
    chowaj: ustawienia.chowajDoZasobnika,
    autostart: czyAutostart(),
    wersja: app.getVersion(),
    silnik: process.versions.chrome,
    certOsobisty: certOsobisty.ostatniaLista(),
    zaufanie: zaufanie.ostatniStan(),
    moznaPrzypiac: !!(k && !k.program && !k.nowa && /^https?:/i.test(k.adres || '')),
    wlasneStrony: programy.filter(p => p.wlasny).map(p => ({
      id: p.id, nazwa: p.nazwa, adres: p.adres,
      ikonka: ikonkaWlasnej(p, karty.get(p.id))
    })),
    uprawnieniaStron: [...new Set([...Object.keys(zapisaneZgody()), ...Object.keys(zapisaneUrzadzenia())])]
      .map(host => {
        const z = zapisaneZgody()[host] || {};
        return {
          host,
          zgody: KLUCZE_ZGOD.filter(x => typeof z[x] === 'boolean').map(x => ({ klucz: x, zgoda: z[x] })),
          urzadzenia: (zapisaneUrzadzenia()[host] || []).map(u => ({ typ: u.typ, nazwa: String(u.nazwa || TYPY_URZADZEN[u.typ] || '') }))
        };
      })
      .filter(s => s.zgody.length || s.urzadzenia.length)
      .sort((a, b) => a.host.localeCompare(b.host)),
    programyLivePL: (() => {
      const schowane = new Set(schowaneProgramy());
      return programyPodstawowe.map(p => ({
        id: p.id, nazwa: p.nazwa, opis: p.opis || '', naPasku: !schowane.has(p.id), tylkoZYubiKey: !!p.tylkoZYubiKey
      }));
    })(),
    bladStrony: panelStan.bladStrony || null,
    certyfikatyWindows: panelStan.rodzaj === 'menu' ? certWin.ostatnieListy() : null,
    urzadzenie: urzadzenie.ostatniStan(),
    urzadzenieTrwa: trwaRejestracja,
    zaufanieTrwa: trwaZaufanie,
    haslo: panelStan.haslo || null,
    zgoda: panelStan.zgoda || null,
    ostrzezenie: panelStan.ostrzezenie || null,
    haslaWybor: panelStan.haslaWybor || null,
    hasla: panelStan.rodzaj === 'menu' || panelStan.rodzaj === 'hasla'
      ? {
        wlaczone: ustawienia.hasla !== false, dostepne: hasla.dostepne(),
        wycieki: ustawienia.haslaWycieki !== false, hello: ustawienia.haslaHello !== false, helloDostepne,
        ...(() => { try { return hasla.lista(); } catch { return { wpisy: [], nigdy: [] }; } })()
      }
      : null,
    haslaAnaliza: ['menu', 'hasla', 'hasla-sprawdzanie'].includes(panelStan.rodzaj) ? analizaHasel() : null,
    zmiana: panelStan.zmiana || null,
    wyciek: panelStan.wyciek || null,
    generator: panelStan.generator || null,
    programMenu: (() => {
      const p = panelStan.programId ? programy.find(x => x.id === panelStan.programId) : null;
      return p ? {
        id: p.id, nazwa: p.nazwa, adres: p.adres, wlasny: !!p.wlasny, podpis: podpisIkony(p.id), wiadomosci: !!p.wTle,
        wbudowany: programyPodstawowe.some(x => x.id === p.id)
      } : null;
    })(),
    podpis: panelStan.podpis || null,
    ssl: sslKarty(k),
    aktualizacja: { ...aktualizacje.stan(), kopia: aktualizacje.kopia(), auto: ustawienia.autoAktualizacje !== false },
    wtyczki: wtyczki.stan(),
    rozszerzenia: rozszerzenia() ? rozszerzenia().stan() : null, // null: dodatek nie jest zainstalowany
    dodatki: dodatki.stan(),
    katalog: katalogDoPanelu(),
    panelDodatku: panelStan.dodatekId || null,
    paneleDodatkow: paneleDodatkow(),
    folderPobranych: folderPobranych(),
    folderDanych: app.getPath('userData'),
    pobrane: pobrane.slice(0, 12).map(p => ({ id: p.id, nazwa: p.nazwa, stan: p.stan, procent: p.procent || 0 })),
    ai: dostepAI.danePanelu(),
    wyjatkiCertyfikatow: wyjatki.lista(),
    dns: { tryb: bezpiecznyDns.tryb(ustawienia), dostawcy: bezpiecznyDns.dostawcy() },
    tlumacz: ['menu', 'tlumacz', 'tlumaczenie'].includes(panelStan.rodzaj) ? tlumacz.danePanelu(k) : null,
    tlumaczenie: panelStan.tlumaczenie || null,
    karta: kp ? { id: kp.id, adres: kp.blad ? kp.blad.url : kp.adres, nowa: !!kp.nowa, inne: dodatkowe.length > 1, przypinalna: !kp.nowa && /^https?:/i.test(kp.adres || '') } : null
  };
}

function wyslijDoPanelu() {
  if (panel && panelStan && !panel.webContents.isLoading()) panel.webContents.send('panel:dane', danePanelu());
}

function pokazPanel(rodzaj, kotwica, dodatki = {}) {
  // inny panel w miejsce pytania o zgodę: strona dostaje „nie teraz” i może zapytać ponownie
  const pytanie = rodzaj === 'zgoda' || rodzaj === 'sprzet';
  if (biezacaZgoda && !pytanie) rozstrzygnijZgode(null);
  // drugie kliknięcie w ten sam przycisk zamyka panel
  if (!pytanie && panelOstatni === rodzaj && Date.now() - panelZamkniety < 350 && !dodatki.kartaId && !dodatki.otworz) return;
  if (!panel) utworzPanel();
  if (rodzaj === 'aktualizacja') aktualizacjaCzeka = false;
  panelStan = { rodzaj, kotwica, wys: 0, nr: ++panelNr, otwartyO: Date.now(), ...dodatki };
  win.contentView.addChildView(panel);
  ulozPanel();
  panel.setVisible(true);
  wyslijDoPanelu();
  panel.webContents.focus();
}

// okno wtyczek na środku: około 1/3 szerokości okna LivePL, nie węższe niż 560 px (Karol, 6.12:
// „okno 1/3 wielkości ekranu i tak były ikony i przycisk instaluj z jakimś opisem co to daje”)
const oknoSzerokie = (rodzaj) => rodzaj === 'wtyczki' || rodzaj === 'hasla-sprawdzanie';

function ulozPanel() {
  if (!panel || !panelStan || !win || win.isDestroyed()) return;
  const [w, h] = win.getContentSize();
  const szerokie = oknoSzerokie(panelStan.rodzaj);
  const wys = Math.max(48, Math.min(sk(panelStan.wys || 320), szerokie ? Math.round(h * 0.86) : h - 16));
  const SZER = szerokie ? Math.round(Math.min(w - 16, Math.max(sk(560), w / 3))) : szerPanelu();
  const k = panelStan.kotwica;
  let x;
  let y;
  if (k.prawo !== undefined) {
    // nad przyciskiem (dol) albo pod nim (gora), wyrównany do jego prawej krawędzi
    x = k.prawo - SZER;
    y = k.dol !== undefined ? k.dol - wys - 6 : k.gora;
  } else if (k.srodek) {
    x = (w - SZER) / 2;
    y = (h - wys) / 2;
  } else if (k.dol !== undefined) {
    x = k.lewo;
    y = k.dol - wys - 6;
  } else {
    x = k.lewo;
    y = k.gora;
  }
  x = Math.max(8, Math.min(x, w - SZER - 8));
  y = Math.max(8, Math.min(y, h - wys - 8));
  panel.setBounds({ x: Math.round(x), y: Math.round(y), width: SZER, height: Math.round(wys) });
}

function schowajPanel(oddajFokus) {
  if (!panel || !panelStan) return;
  if ((panelStan.rodzaj === 'zgoda' || panelStan.rodzaj === 'sprzet') && biezacaZgoda) rozstrzygnijZgode(null);
  if (oczekujacyPodpis) {
    const p = oczekujacyPodpis;
    oczekujacyPodpis = null;
    p.odrzuc(new Error('anulowano'));
  }
  panelOstatni = panelStan.rodzaj;
  panelZamkniety = Date.now();
  panelStan = null;
  panel.setVisible(false);
  if (oddajFokus) {
    const k = karty.get(aktywnaId);
    if (k && !k.nowa) k.wc.focus();
  }
  pokazCzekajacaAktualizacje();
}

ipcMain.on('panel:wysokosc', (e, h) => {
  if (!panel || e.sender !== panel.webContents || !panelStan) return;
  panelStan.wys = Math.ceil(Number(h) || 0);
  ulozPanel();
});

ipcMain.on('panel:akcja', (e, nazwa, arg) => {
  if (!panel || e.sender !== panel.webContents) return;
  akcjaPanelu(String(nazwa), arg);
});

// licencje w osobnym okienku: zamyka się przyciskiem, krzyżykiem albo Esc
let oknoLicencji = null;

function otworzOknoLicencji() {
  if (oknoLicencji && !oknoLicencji.isDestroyed()) {
    oknoLicencji.focus();
    return;
  }
  oknoLicencji = new BrowserWindow({
    parent: win,
    width: 680,
    height: 460,
    minWidth: 460,
    minHeight: 320,
    title: 'Licencje i podziękowania',
    icon: LINUX ? IKONA_OKNA_LINUX : IKONA,
    autoHideMenuBar: true,
    minimizable: false,
    backgroundColor: kolory().strona,
    show: false,
    webPreferences: { contextIsolation: true, sandbox: true }
  });
  oknoLicencji.setMenuBarVisibility(false);
  oknoLicencji.webContents.on('before-input-event', (e, w) => {
    if (w.type === 'keyDown' && w.key === 'Escape') oknoLicencji.close();
  });
  oknoLicencji.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  oknoLicencji.once('ready-to-show', () => oknoLicencji.show());
  oknoLicencji.on('closed', () => { oknoLicencji = null; });
  oknoLicencji.loadFile(path.join(UI, 'licencje.html'), { query: { silnik: path.dirname(process.execPath) } });
}

const ZOSTAW_OTWARTY = ['cert-osobisty-odswiez', 'zaufanie-odswiez', 'strona-dodaj', 'strona-nazwa', 'strona-usun',
  'haslo-usun', 'haslo-nigdy-usun', 'hasla-wlacz', 'hasla-odswiez', 'cert-win-odswiez', 'cert-win-kopiuj',
  'urzadzenie-zarejestruj', 'urzadzenie-sprawdz', 'zoom-', 'zoom+', 'zoom0', 'tlo', 'autostart', 'pobrany-anuluj', 'aktualizacje-sprawdz', 'aktualizacje-pobierz', 'auto-aktualizacje',
  'ai-poziom', 'ai-claude', 'ai-kopiuj-code', 'ai-kopiuj-mcp', 'wyjatek-usun', 'dns', 'program-wiadomosci', 'wtyczki-sprawdz', 'dodatek-zainstaluj', 'dodatek-akcja',
  'hasla-wycieki', 'hasla-hello', 'hasla-sprawdz', 'hasla-pomin', 'hasla-przywroc', 'hasla-zmiana-wpisz', 'hasla-zmiana-losuj'];

function akcjaPanelu(nazwa, arg) {
  if (nazwa.startsWith('ostrzezenie-')) { akcjaOstrzezenia(nazwa); return; }
  if (nazwa === 'zgoda-zawsze' || nazwa === 'zgoda-teraz' || nazwa === 'zgoda-nie') {
    rozstrzygnijZgode(nazwa.slice(6));
    schowajPanel(true);
    return;
  }
  if (nazwa === 'urzadzenie-zawsze' || nazwa === 'urzadzenie-teraz' || nazwa === 'urzadzenie-anuluj') {
    const id = arg && typeof arg.id === 'string' ? arg.id : '';
    rozstrzygnijZgode(nazwa === 'urzadzenie-anuluj' || !id ? null : { na: nazwa.slice(11), id });
    schowajPanel(true);
    return;
  }
  if (nazwa === 'podpis-tak' || nazwa === 'podpis-nie') {
    const p = oczekujacyPodpis;
    oczekujacyPodpis = null;
    if (p) {
      if (nazwa === 'podpis-tak') p.potwierdz();
      else p.odrzuc(new Error('anulowano'));
    }
    schowajPanel(false);
    return;
  }
  const k = karty.get(aktywnaId);
  const kp = typeof arg === 'string' ? karty.get(arg) : null;
  // tłumacz stron: okienko tłumacza, ustawienia i tłumaczenie zaznaczenia
  if (nazwa === 'tlumacz-kopiuj') {
    const w = panelStan && panelStan.tlumaczenie && panelStan.tlumaczenie.wynik;
    schowajPanel(true);
    if (w) { kopiujDoSchowka(w); dodajWiadomosc('Skopiowano tłumaczenie'); }
    return;
  }
  if (nazwa.startsWith('tlumacz-')) {
    if (tlumacz.akcja(nazwa, arg, k)) setTimeout(wyslijDoPanelu, 50);
    else schowajPanel(true);
    return;
  }
  // okienko systemowe (wybór pliku, „Usunąć wtyczkę?”) zamyka panel: po nim wracamy do okna wtyczek
  const zOknaWtyczek = !!panelStan && panelStan.rodzaj === 'wtyczki';
  if (!ZOSTAW_OTWARTY.includes(nazwa)) schowajPanel(!['szukaj', 'nowa'].includes(nazwa));
  switch (nazwa) {
    case 'nowa': nowaKarta(null); break;
    case 'przywroc': otworzZamknieta(); break;
    case 'drukuj': if (k) drukuj(k.wc); break;
    case 'szukaj': win.webContents.focus(); wyslij('szukaj-otworz'); break;
    case 'zoom-': zmienPowiekszenie(k, -1); break;
    case 'zoom+': zmienPowiekszenie(k, 1); break;
    case 'zoom0': zmienPowiekszenie(k, 0); break;
    case 'zewnetrzna': {
      const a = adresAktywnej();
      if (/^https?:/i.test(a)) shell.openExternal(a);
      break;
    }
    case 'kopiuj': {
      const a = adresAktywnej();
      if (a) { kopiujDoSchowka(a); dodajWiadomosc('Skopiowano adres strony'); }
      break;
    }
    case 'narzedzia': if (k) k.wc.openDevTools({ mode: 'detach' }); break;
    case 'zakoncz': zakoncz(); break;
    // dostęp dla AI (ustawienia → Dostęp dla AI, lampka „AI” na pasku)
    case 'ai-poziom': dostepAI.ustawPoziom(arg); break;
    case 'ai-zatrzymaj': dostepAI.ustawPoziom('wylaczony'); break;
    case 'ai-claude': {
      let w;
      try { w = dostepAI.podlaczClaudeDesktop(); } catch (e) { w = { ok: false, tekst: 'Nie udało się zapisać ustawień Claude: ' + e.message }; }
      dodajWiadomosc((w.ok ? 'Podłączono LivePL do Claude. ' : '') + w.tekst, {}, 30 * 1000);
      break;
    }
    case 'ai-kopiuj-code': kopiujDoSchowka(dostepAI.polecenieClaudeCode()); dodajWiadomosc('Skopiowano polecenie dla Claude Code: wklej je w terminalu'); break;
    case 'ai-kopiuj-mcp': kopiujDoSchowka(dostepAI.tekstKonfiguracji()); dodajWiadomosc('Skopiowano ustawienia MCP: wklej je w ustawieniach swojego AI'); break;
    case 'licencje': otworzOknoLicencji(); break;
    // ustawienia → Wyjątki certyfikatów (też okienko kłódki na stronie otwartej mimo błędu)
    case 'wyjatek-usun':
      if (typeof arg === 'string' && wyjatki.usun(arg)) {
        dodajWiadomosc(`Usunięto wyjątek certyfikatu dla ${arg}`);
        // otwarte strony z tego adresu wczytują się od nowa i znowu pokazują ostrzeżenie
        for (const x of karty.values()) {
          const a = wyjatki.adresZ(x.blad ? x.blad.url : x.adres);
          if (a && a.klucz === arg) odswiez(x, false);
        }
      }
      break;
    case 'dns': {
      if (!['wylaczony', ...bezpiecznyDns.dostawcy().map(d => d.id)].includes(arg)) break;
      ustawienia.dns = arg;
      zapiszUstawienia();
      bezpiecznyDns.zastosuj(ustawienia, session.fromPartition(PARTYCJA));
      dodajWiadomosc(arg === 'wylaczony' ? 'Bezpieczny DNS wyłączony: adresy stron podaje DNS z Windows' : `Bezpieczny DNS włączony: ${bezpiecznyDns.nazwa(arg)}`);
      break;
    }
    case 'cert-osobisty-odswiez':
      certOsobisty.lista().catch(() => {}).then(() => wyslijDoPanelu());
      break;
    case 'zaufanie-odswiez':
      zaufanie.stan().catch(() => {}).then(() => wyslijDoPanelu());
      break;
    case 'zaufanie-komputer':
    case 'zaufanie-uzytkownik':
      zainstalujZaufanie(nazwa === 'zaufanie-komputer');
      break;
    case 'zaufanie-pozniej':
      ustawienia.zaufaniePozniej = Date.now();
      zapiszUstawienia();
      break;
    case 'haslo-zapisz': case 'haslo-nigdy': case 'haslo-nie': case 'haslo-wypelnij': case 'haslo-kopiuj':
    case 'haslo-usun': case 'haslo-nigdy-usun': case 'hasla-wlacz': case 'hasla-odswiez':
    case 'hasla-wycieki': case 'hasla-hello': case 'hasla-sprawdz-okno': case 'hasla-sprawdz': case 'hasla-pomin':
    case 'hasla-przywroc': case 'hasla-zmien': case 'hasla-hibp': case 'hasla-generator-uzyj': case 'hasla-zmiana-wpisz':
    case 'hasla-zmiana-losuj': case 'hasla-zmiana-anuluj': case 'hasla-zmiana-dalej': case 'hasla-zmiana-koniec':
    case 'haslo-wyciek-zmien':
      akcjaHasla(nazwa, arg);
      break;
    case 'urzadzenie-zarejestruj': zarejestrujUrzadzenie({ zaufanie: !!(arg && arg.zaufanie) }); break;
    case 'urzadzenie-sprawdz':
      sprawdzUrzadzenie(true);
      zaufanie.stan().catch(() => {}).then(() => { if (panelStan) wyslijDoPanelu(); });
      break;
    case 'urzadzenie-pozniej':
      ustawienia.urzadzeniePozniej = Date.now();
      zapiszUstawienia();
      break;
    case 'cert-win-odswiez':
      certWin.lista().catch((e) => dodajWiadomosc('Nie udało się odczytać certyfikatów: ' + e.message)).then(() => { if (panelStan) wyslijDoPanelu(); });
      break;
    case 'cert-win-pokaz':
      try { shell.openPath(certWin.zapiszDoPliku(arg.odcisk, arg.magazyn)); } catch (e) { dodajWiadomosc(e.message); }
      break;
    case 'cert-win-eksport': {
      const nazwaPliku = String(arg.nazwa || 'certyfikat').replace(/[^\p{L}\p{N} ._-]+/gu, '-').slice(0, 60) + '.cer';
      dialog.showSaveDialog(win, { title: 'Zapisz certyfikat', defaultPath: path.join(folderPobranych(), nazwaPliku), filters: [{ name: 'Certyfikat', extensions: ['cer'] }] })
        .then((w) => {
          if (w.canceled || !w.filePath) return;
          certWin.zapiszDoPliku(arg.odcisk, arg.magazyn, w.filePath);
          dodajWiadomosc(`Zapisano certyfikat: ${path.basename(w.filePath)}`);
        })
        .catch((e) => dodajWiadomosc('Nie zapisano certyfikatu: ' + e.message));
      break;
    }
    case 'cert-win-kopiuj':
      if (typeof arg === 'string') { kopiujDoSchowka(arg); dodajWiadomosc('Skopiowano odcisk certyfikatu'); }
      break;
    case 'cert-win-menedzer':
      shell.openPath(path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'certmgr.msc'));
      break;
    case 'przypnij': przypnijKarte(aktywnaId); break;
    case 'karta-przypnij': if (kp) przypnijKarte(kp.id); break;
    case 'program-odepnij':
    case 'strona-usun':
      if (typeof arg === 'string') odepnijStrone(arg);
      if (panelStan) wyslijDoPanelu();
      break;
    // schowanie z menu ikony zamyka menu (ikony już nie ma); w Ustawieniach panel zostaje otwarty
    case 'program-schowaj':
      if (typeof arg === 'string') schowajProgram(arg);
      if (panelStan && panelStan.rodzaj === 'program') schowajPanel(true);
      else if (panelStan) wyslijDoPanelu();
      break;
    case 'uprawnienie-zapomnij':
      if (arg && typeof arg.host === 'string' && typeof arg.klucz === 'string') zapiszZgode(arg.host, arg.klucz, null);
      if (panelStan) wyslijDoPanelu();
      break;
    case 'urzadzenie-zapomnij':
      if (arg && typeof arg.host === 'string' && Number.isInteger(arg.nr)) zapomnijUrzadzenie(arg.host, arg.nr);
      if (panelStan) wyslijDoPanelu();
      break;
    case 'uprawnienie-zmien':
      if (arg && typeof arg.host === 'string' && typeof arg.klucz === 'string') {
        const z = zapisaneZgody()[arg.host];
        if (z && typeof z[arg.klucz] === 'boolean') zapiszZgode(arg.host, arg.klucz, !z[arg.klucz]);
      }
      if (panelStan) wyslijDoPanelu();
      break;
    case 'program-pokaz':
      if (typeof arg === 'string') pokazProgram(arg);
      if (panelStan) wyslijDoPanelu();
      break;
    case 'strona-dodaj':
      if (panelStan) {
        panelStan.bladStrony = dodajStrone(arg);
        wyslijDoPanelu();
      }
      break;
    case 'strona-nazwa':
      if (arg && typeof arg.id === 'string') zmienNazweStrony(arg.id, arg.nazwa);
      break;
    case 'program-podpis':
      if (arg && typeof arg.id === 'string') ustawPodpisIkony(arg.id, arg.podpis);
      break;
    case 'program-wiadomosci':
      if (typeof arg === 'string') przelaczWiadomosci(arg);
      break;
    case 'program-zewnetrzna': {
      const p = programy.find(x => x.id === arg);
      if (p) shell.openExternal(p.adres);
      break;
    }
    case 'program-kopiuj': {
      const p = programy.find(x => x.id === arg);
      if (p) { kopiujDoSchowka(p.adres); dodajWiadomosc('Skopiowano adres strony'); }
      break;
    }
    case 'aktualizacje-sprawdz': aktualizacje.sprawdz(); break;
    case 'aktualizacje-pobierz':
      if (MAC) {
        const a = aktualizacje.stan();
        if (a.adresMac && win && !win.isDestroyed()) {
          win.webContents.downloadURL(a.adresMac);
          dodajWiadomosc(`Pobieram LivePL ${a.wersja}. Otwórz plik z Pobranych i przeciągnij LivePL do Programów`, {}, 60 * 1000);
        } else aktualizacje.sprawdz();
      } else aktualizacje.pobierz();
      break;
    case 'aktualizacje-pozniej': break; // okienko się zamyka; zapytamy przy następnym uruchomieniu
    case 'aktualizacje-uruchom': uruchomPonownie(); break;
    case 'aktualizacje-przywroc': if (aktualizacje.zaplanujPowrot()) uruchomPonownie(); break;
    case 'auto-aktualizacje': ustawienia.autoAktualizacje = ustawienia.autoAktualizacje === false; zapiszUstawienia(); break;
    case 'wtyczka': {
      // włączenie działa od razu na otwartej stronie, wyłączenie po jej odświeżeniu (panel to mówi)
      const w = wtyczki.stan().wtyczki.find(x => x.id === String(arg || ''));
      if (!w) break;
      ustawienia.wtyczki = { ...(ustawienia.wtyczki || {}), [w.id]: !w.wlaczona };
      zapiszUstawienia();
      const ka = karty.get(aktywnaId);
      if (!w.wlaczona && ka && !ka.nowa) wtyczki.zastosuj(ka.wc, w.id);
      wyslijDoPanelu();
      break;
    }
    case 'wtyczki-sprawdz': sprawdzWtyczki(); break;
    case 'wtyczki-okno': oknoWtyczek(); break;
    case 'dodatek-zainstaluj': zainstalujZKatalogu(String(arg || '')); break;
    case 'dodatek-akcja': akcjaDodatku(arg).then(() => { if (panelStan) wyslijDoPanelu(); }); break;
    case 'rozszerzenie-dodaj': dodajRozszerzenie(arg === 'folder'); break;
    case 'rozszerzenie-przelacz': if (rozszerzenia()) rozszerzenia().przelacz(String(arg || '')).then(() => { if (panelStan) wyslijDoPanelu(); }); break;
    case 'dodatek-z-pliku': dodatekZPliku().then(() => { if (zOknaWtyczek) oknoWtyczek(); }); break;
    case 'dodatek-usun': usunDodatek(String(arg || '')).then(() => { if (zOknaWtyczek) oknoWtyczek(); }); break;
    case 'dodatki-strona': nowaKarta(ADRES_DODATKOW); break;
    case 'rozszerzenie-usun': usunRozszerzenie(String(arg || '')); break;
    case 'folder-pobranych': otworzFolderPobranych(); break;
    case 'pobrany-otworz': {
      const p = pobrane.find(x => x.id === arg);
      if (p) shell.openPath(p.sciezka);
      break;
    }
    case 'pobrany-folder': {
      const p = pobrane.find(x => x.id === arg);
      if (p) shell.showItemInFolder(p.sciezka);
      break;
    }
    case 'pobrany-anuluj': {
      const p = pobrane.find(x => x.id === arg);
      if (p && p.item) p.item.cancel();
      break;
    }
    case 'tlo': ustawienia.chowajDoZasobnika = !ustawienia.chowajDoZasobnika; zapiszUstawienia(); break;
    case 'autostart': ustawAutostart(!czyAutostart()); break;
    case 'programy': shell.openPath(path.join(KATALOG, 'programy.json')); break;
    case 'restart': uruchomPonownie(); break;
    case 'pamiec':
      session.fromPartition(PARTYCJA).clearCache().then(() => dodajWiadomosc('Wyczyszczono pamięć podręczną, logowania zostały'));
      break;
    case 'wyloguj':
      session.fromPartition(PARTYCJA).clearStorageData().then(() => {
        for (const x of karty.values()) odswiez(x, true);
        dodajWiadomosc('Wylogowano ze wszystkich stron');
      });
      break;
    case 'karta-odswiez': if (kp) odswiez(kp, false); break;
    case 'karta-zewnetrzna': {
      const a = kp ? (kp.blad ? kp.blad.url : kp.adres) : '';
      if (/^https?:/i.test(a)) shell.openExternal(a);
      break;
    }
    case 'karta-kopiuj': {
      const a = kp ? (kp.blad ? kp.blad.url : kp.adres) : '';
      if (a) { kopiujDoSchowka(a); dodajWiadomosc('Skopiowano adres strony'); }
      break;
    }
    case 'karta-zamknij': if (kp) zamknij(kp.id); break;
    case 'karta-zamknij-inne': if (kp) dodatkowe.filter(x => x !== kp.id).forEach(zamknij); break;
  }
  if (ZOSTAW_OTWARTY.includes(nazwa)) setTimeout(wyslijDoPanelu, 50);
}

// ---------------------------------------------------------------- autostart i zasobnik

function argumentyAutostartu() {
  return app.isPackaged ? ['--w-tle'] : [path.resolve(KATALOG), '--w-tle'];
}

function czyAutostart() {
  try {
    if (LINUX) return linux.czyAutostart();
    if (MAC) return app.getLoginItemSettings().openAtLogin;
    return app.getLoginItemSettings({ path: process.execPath, args: argumentyAutostartu() }).openAtLogin;
  } catch {
    return false;
  }
}

function ustawAutostart(wl) {
  if (LINUX) return linux.ustawAutostart(wl, ['--w-tle']);
  if (MAC) app.setLoginItemSettings({ openAtLogin: wl });
  else app.setLoginItemSettings({ openAtLogin: wl, path: process.execPath, args: argumentyAutostartu() });
}

function pokazOkno() {
  if (!win || win.isDestroyed()) return;
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
  const k = karty.get(aktywnaId);
  if (k && !k.nowa) k.wc.focus();
}

// okienko na środku, gdy LivePL jest na ekranie i nic innego nie jest otwarte. Gdy akurat jest inne
// okienko (na nowym komputerze zaraz po starcie: certyfikat urzędu albo rejestracja) albo okno jest
// schowane: wiadomość na pasku, a okienko aktualizacji pokaże się samo, gdy tamto się zamknie.
let aktualizacjaCzeka = false;
let czekajacaAktualizacja = null;
function zaproponujAktualizacje(s) {
  if (panelStan && panelStan.rodzaj === 'aktualizacja') return wyslijDoPanelu();
  if (panelStan || !win || win.isDestroyed() || !win.isVisible() || win.isMinimized()) {
    usunWiadomosci(w => w.akcja === 'aktualizacja');
    dodajWiadomosc(s.stan === 'gotowa'
      ? `Nowa wersja LivePL ${s.wersja} jest pobrana. Kliknij, żeby uruchomić ponownie`
      : `Jest nowa wersja LivePL ${s.wersja}. Kliknij, żeby ją pobrać`, { akcja: 'aktualizacja' });
    aktualizacjaCzeka = true;
    return;
  }
  pokazPanel('aktualizacja', { srodek: true });
}

// odłożone okienko aktualizacji: chwilę po zamknięciu innego okienka albo po powrocie do okna, żeby
// następne okienko tamtej sprawy (np. rejestracja po certyfikacie) mogło pokazać się pierwsze
function pokazCzekajacaAktualizacje() {
  if (!aktualizacjaCzeka) return;
  clearTimeout(czekajacaAktualizacja);
  czekajacaAktualizacja = setTimeout(() => {
    if (!aktualizacjaCzeka || panelStan || !win || win.isDestroyed() || !win.isVisible() || win.isMinimized() || !win.isFocused()) return;
    aktualizacjaCzeka = false;
    if (!['dostepna', 'gotowa'].includes(aktualizacje.stan().stan)) return;
    usunWiadomosci(w => w.akcja === 'aktualizacja');
    pokazPanel('aktualizacja', { srodek: true });
  }, 1500);
}

// Ponowne uruchomienie na prośbę użytkownika (po aktualizacji, „Uruchom LivePL ponownie”): okno ma się pokazać.
// app.relaunch() bez opcji przenosi argumenty obecnego procesu, więc LivePL uruchomiony z autostartu (--w-tle)
// po „Uruchom ponownie” startował schowany przy zegarze (zgłoszenie Karola 24.11, 0.1.20).
// Podmiana plików w start.js zostawia argumenty: start z logowania Windows dalej zostaje w tle.
function uruchomPonownie() {
  // AppImage: pliki programu znikają razem z procesem, więc uruchamiamy sam plik AppImage
  app.relaunch({ ...(process.env.APPIMAGE ? { execPath: process.env.APPIMAGE } : {}), args: process.argv.slice(1).filter(a => a !== '--w-tle') });
  wychodzimy = true;
  app.quit();
}

function zakoncz() {
  wychodzimy = true;
  app.quit();
}

// ---------------------------------------------------------------- samonaprawa szarego okna
// Proces grafiki (GPU) padł i nie wstał: okno jest szare, choć LivePL działa (komputer Karola 15.12, brak pamięci).
// Decyzje są w samonaprawa.js. Sam restart tylko raz na 30 minut i tylko wtedy, gdy pamięci jest dość.
let naprawaZaplanowana = null;
let naprawaCzekaNaOkno = false;
let pytanieONaprawie = false;
let ostatniePytanieONaprawie = 0;
let ostatniRestartPaska = 0;

// Chromium nie zawsze zauważa, że proces grafiki zniknął: w teście 16.12 zabity proces został na liście
// getAppMetrics z martwym numerem, bez zdarzenia child-process-gone i bez ponownego uruchomienia (jak u Karola).
// Dlatego sprawdzamy też, czy ten proces naprawdę żyje.
function jestProcesGrafiki() {
  // test: LIVEPL_TEST_BEZ_GRAFIKI=1 udaje, że proces grafiki nie wrócił (C:\claude\robocze\samonaprawa-test)
  if (process.env.LIVEPL_TEST_BEZ_GRAFIKI) return false;
  let gpu;
  try { gpu = app.getAppMetrics().filter(m => m.type === 'GPU'); } catch { return true; }
  return gpu.some((m) => {
    try { process.kill(m.pid, 0); return true; } catch (e) { return e.code === 'EPERM'; }
  });
}

// co 30 s: dwa razy z rzędu bez żywego procesu grafiki przy widocznym oknie = szare okno.
// Tylko gdy wcześniej był żywy (system bez osobnego procesu grafiki nie dostanie fałszywego alarmu).
let strazGrafiki = null;
let bezGrafiki = 0;
let grafikaBylaZywa = false;
function pilnujGrafiki() {
  clearInterval(strazGrafiki);
  setTimeout(() => { if (process.env.LIVEPL_TEST_BEZ_GRAFIKI || jestProcesGrafiki()) grafikaBylaZywa = true; }, 3000);
  strazGrafiki = setInterval(() => {
    if (wychodzimy || !win || win.isDestroyed() || !win.isVisible() || win.isMinimized()) return;
    if (jestProcesGrafiki()) { bezGrafiki = 0; grafikaBylaZywa = true; return; }
    if (!grafikaBylaZywa || ++bezGrafiki < 2) return;
    bezGrafiki = 0;
    naprawObraz(brakPamieciKomputera());
  }, 30000);
}

function brakPamieciKomputera() {
  try { return samonaprawa.brakPamieci(process.getSystemMemoryInfo()); } catch { return null; }
}

function zaplanujSprawdzenieGrafiki() {
  clearTimeout(naprawaZaplanowana);
  naprawaZaplanowana = setTimeout(sprawdzGrafike, samonaprawa.CZEKAJ_NA_GRAFIKE);
}

function sprawdzGrafike() {
  naprawaZaplanowana = null;
  if (wychodzimy || jestProcesGrafiki()) return;
  // schowane okno nic nie rysuje, więc Chromium mógł jeszcze nie wznowić grafiki: sprawdzimy po pokazaniu
  if (!win || win.isDestroyed() || !win.isVisible() || win.isMinimized()) { naprawaCzekaNaOkno = true; return; }
  naprawObraz(brakPamieciKomputera());
}

function poPokazaniuOkna() {
  if (!naprawaCzekaNaOkno) return;
  naprawaCzekaNaOkno = false;
  zaplanujSprawdzenieGrafiki();
}

async function naprawObraz(brak) {
  if (wychodzimy) return;
  const co = samonaprawa.decyzja({ brakPamieci: brak, ostatniaNaprawa: ustawienia.samonaprawa });
  if (co === 'restart') {
    ustawienia.samonaprawa = Date.now();
    ustawienia.samonaprawaKomunikat = true; // po starcie zapis na pasku, że to był restart z naprawy
    zapiszUstawieniaTeraz();
    uruchomPonownie();
    return;
  }
  if (pytanieONaprawie || Date.now() - ostatniePytanieONaprawie < samonaprawa.PRZERWA_MIEDZY_PYTANIAMI) return;
  pytanieONaprawie = true;
  ostatniePytanieONaprawie = Date.now();
  if (co === 'pamiec') {
    try { await oknoBrakuPamieci(); } catch { /* zostaje szare okno jak dotąd */ } finally { pytanieONaprawie = false; }
    return;
  }
  const t = samonaprawa.komunikat(co);
  try {
    // okienko systemu bez rodzica: rysuje je system, więc widać je także przy szarym oknie
    const { response } = await dialog.showMessageBox({
      type: 'warning', title: 'LivePL', message: t.message, detail: t.detail,
      buttons: ['Uruchom LivePL ponownie', 'Później'], defaultId: 0, cancelId: 1, noLink: true
    });
    if (response === 0) {
      ustawienia.samonaprawa = Date.now();
      zapiszUstawieniaTeraz();
      uruchomPonownie();
    }
  } catch { /* okienko się nie pokazało: zostaje szare okno jak dotąd */ } finally {
    pytanieONaprawie = false;
  }
}

// Brak pamięci: lista programów, które zajmują jej najwięcej, z przyciskami „Zamknij …”, a po każdym
// zamknięciu lista od nowa (Karol 16.12: „Tak, z zamykaniem”). Okienko systemu (TaskDialog) rysuje Windows,
// więc działa także przy szarym oknie. Enter = „Uruchom LivePL ponownie”, nigdy zamknięcie cudzego programu.
async function oknoBrakuPamieci() {
  for (let runda = 0; runda < 8 && !wychodzimy; runda++) {
    const brak = brakPamieciKomputera();
    let lista = [];
    if (brak !== false) {
      try { lista = await pamiec.programyZjadajacePamiec(); } catch { lista = []; }
    }
    const t = samonaprawa.komunikat(brak === false ? 'pamiec-ok' : 'pamiec', lista.length > 0);
    const przyciski = [...lista.map(p => `Zamknij ${p.nazwa} (${pamiec.rozmiar(p.bajty)})`), 'Uruchom LivePL ponownie', 'Później'];
    const restart = lista.length, pozniej = lista.length + 1;
    // bez rodzica, jak w naprawObraz: tak sprawdzone przy martwym procesie grafiki (16.12).
    // Z listą: duże przyciski jeden pod drugim (5 przycisków w rzędzie byłoby za szerokie).
    const { response } = await dialog.showMessageBox({
      type: 'warning', title: 'LivePL', message: t.message, detail: t.detail,
      buttons: przyciski, defaultId: restart, cancelId: pozniej, noLink: lista.length === 0
    });
    if (response === pozniej || response < 0 || response > pozniej) return;
    if (response === restart) {
      ustawienia.samonaprawa = Date.now();
      zapiszUstawieniaTeraz();
      uruchomPonownie();
      return;
    }
    const p = lista[response];
    if (await pamiec.zamknij(p)) continue;
    const odp = await dialog.showMessageBox({
      type: 'warning', title: 'LivePL', message: `${p.nazwa} nadal działa`,
      detail: 'Program mógł schować się przy zegarze albo czeka na odpowiedź, na przykład czy zapisać zmiany. '
        + 'Zamknąć go na siłę? Niezapisana praca w tym programie przepadnie.',
      buttons: ['Zamknij na siłę', 'Zostaw'], defaultId: 1, cancelId: 1, noLink: true
    });
    if (odp.response === 0 && await pamiec.zamknijNaSile(p)) {
      await dialog.showMessageBox({
        type: 'info', title: 'LivePL', message: `Nie udało się zamknąć programu ${p.nazwa}`,
        detail: 'Zamknij go sam, na przykład w Menedżerze zadań (Ctrl+Shift+Esc).', buttons: ['OK'], noLink: true
      });
    }
  }
}

// pasek (powłoka) padł: bez niego okno jest puste, więc wczytujemy go od nowa; karty działają dalej
function poAwariiPaska(e, szczegoly) {
  if (wychodzimy || szczegoly.reason === 'clean-exit' || !win || win.isDestroyed()) return;
  if (Date.now() - ostatniRestartPaska < 60000) { naprawObraz(brakPamieciKomputera()); return; }
  ostatniRestartPaska = Date.now();
  if (skalaUI !== 1) win.webContents.once('did-finish-load', zastosujSkaleUI);
  win.webContents.reload();
  if (brakPamieciKomputera() === true) naprawObraz(true);
}

let ostatniTooltip = '';
let ostatniaLiczbaLinux = -1;
let ostatnieMenuZasobnika = null; // null: pierwsze menu powstaje zawsze, także bez programów na liście
let menuZasobnika = null;

// nieprzeczytane razem (pasek zadań, zasobnik, Dock): programy z paska i zwykłe karty pod nimi
// (Karol, 7.12: „dolne ikony też powinny być wliczane … a nie tylko górne dodane”)
function sumaNieprzeczytanych() {
  const licz = (id) => (karty.get(id) || {}).licznik || 0;
  return programy.reduce((s, p) => s + licz(p.id), 0) + dodatkowe.reduce((s, id) => s + licz(id), 0);
}

function odswiezZasobnik() {
  if (MAC) return odswiezDock();
  if (!tray) return;
  const suma = sumaNieprzeczytanych();
  // Linux: liczba na ikonie w doku (Ubuntu, KDE; działa przez wpis livepl.desktop)
  if (LINUX && suma !== ostatniaLiczbaLinux) {
    ostatniaLiczbaLinux = suma;
    try { app.setBadgeCount(suma); } catch { /* dok bez liczników */ }
  }
  const tooltip = suma ? `LivePL – nieprzeczytane: ${suma}` : 'LivePL';
  if (tooltip !== ostatniTooltip) {
    tray.setToolTip(tooltip);
    ostatniTooltip = tooltip;
  }
  const klucz = programy.filter(widoczny).map(p => p.id + ':' + ((karty.get(p.id) || {}).licznik || 0)).join('|');
  if (klucz === ostatnieMenuZasobnika) return;
  ostatnieMenuZasobnika = klucz;
  menuZasobnika = Menu.buildFromTemplate([
    { label: 'Otwórz LivePL', click: pokazOkno },
    { type: 'separator' },
    ...programy.filter(widoczny).map(p => {
      const ile = (karty.get(p.id) || {}).licznik || 0;
      return { label: ile ? `${p.nazwa} (${ile})` : p.nazwa, click: () => { pokazOkno(); przejdzDo(p.id); } };
    }),
    { type: 'separator' },
    // Karol 16.12: „nie ma tam opcji zakończ, uruchom ponownie”. Gdy padł proces grafiki, zamiast tego menu
    // pokazuje się okienko systemu (menuIkonyBezGrafiki w utworzZasobnik).
    { label: 'O programie LivePL', click: () => { pokazOkno(); pokazPanel('o-programie', { srodek: true }); } },
    { label: 'Uruchom LivePL ponownie', click: uruchomPonownie },
    { label: 'Zakończ LivePL', click: zakoncz }
  ]);
  if (!WIN) tray.setContextMenu(menuZasobnika);
}

// macOS: liczba nieprzeczytanych na ikonie w Docku, a w menu ikony (prawy przycisk) programy LivePL.
// „Zakończ” i „Pokaż wszystkie okna” macOS dodaje do tego menu sam.
let ostatniDock = '';
function odswiezDock() {
  if (!app.dock) return;
  const suma = sumaNieprzeczytanych();
  const klucz = suma + '#' + aktywnaId + '#' + programy.filter(widoczny).map(p => p.id + ':' + ((karty.get(p.id) || {}).licznik || 0)).join('|');
  if (klucz === ostatniDock) return;
  ostatniDock = klucz;
  app.dock.setBadge(suma ? (suma > 99 ? '99+' : String(suma)) : '');
  Menu.setApplicationMenu(menuMaca());
  app.dock.setMenu(Menu.buildFromTemplate(programy.filter(widoczny).map(p => {
    const ile = (karty.get(p.id) || {}).licznik || 0;
    return { label: ile ? `${p.nazwa} (${ile})` : p.nazwa, click: () => { pokazOkno(); przejdzDo(p.id); } };
  })));
}

// Pasek zadań i zasobnik mają w Windows własny tryb („tryb systemu”),
// niezależny od trybu aplikacji, więc czytamy go z rejestru.
const KLUCZ_MOTYWU = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize';

function czyPasekCiemny(wyjscie) {
  const m = String(wyjscie || '').match(/SystemUsesLightTheme\s+REG_DWORD\s+0x([0-9a-f]+)/i);
  return m ? parseInt(m[1], 16) === 0 : nativeTheme.shouldUseDarkColors;
}

function ustawIkony(ciemny) {
  if (!WIN) return;
  IKONA = ciemny ? IKONA_CIEMNA : IKONA_JASNA;
  const obraz = nativeImage.createFromPath(IKONA);
  if (win && !win.isDestroyed()) win.setIcon(obraz);
  if (tray) tray.setImage(obraz);
  odswiezSkrot();
}

// Skrót LivePL na pulpicie dostaje ikonę według trybu. Zmieniamy tylko nasz
// skrót (prowadzący do tego programu) i tylko wtedy, gdy ikona jest inna.
function odswiezSkrot() {
  if (!WIN) return;
  try {
    const lnk = path.join(app.getPath('desktop'), 'LivePL.lnk');
    if (!fs.existsSync(lnk)) return;
    const skrot = shell.readShortcutLink(lnk);
    const ten = (p) => path.resolve(String(p || '')).toLowerCase();
    if (ten(skrot.target) !== ten(process.execPath)) return;
    if (ten(skrot.icon) === ten(IKONA)) return;
    shell.writeShortcutLink(lnk, 'update', { icon: IKONA, iconIndex: 0 });
  } catch { /* skrót przeniesiony albo bez dostępu */ }
}

// Linux: pasek GNOME (Ubuntu) jest zawsze ciemny; w innych pulpitach idziemy za trybem systemu
function pasekLinuxaCiemny() {
  return /GNOME|ubuntu|Unity|Pantheon/i.test(process.env.XDG_CURRENT_DESKTOP || '') || nativeTheme.shouldUseDarkColors;
}

function ikonyWedlugTrybuOdRazu() {
  if (LINUX) {
    IKONA = pasekLinuxaCiemny() ? IKONA_CIEMNA : IKONA_JASNA;
    return;
  }
  if (!WIN) return;
  try {
    const wynik = execFileSync('reg', ['query', KLUCZ_MOTYWU, '/v', 'SystemUsesLightTheme'], { windowsHide: true, encoding: 'utf8' });
    IKONA = czyPasekCiemny(wynik) ? IKONA_CIEMNA : IKONA_JASNA;
  } catch {
    IKONA = nativeTheme.shouldUseDarkColors ? IKONA_CIEMNA : IKONA_JASNA;
  }
}

function ikonyWedlugTrybu() {
  if (LINUX) {
    const nowa = pasekLinuxaCiemny() ? IKONA_CIEMNA : IKONA_JASNA;
    if (nowa !== IKONA) {
      IKONA = nowa;
      if (tray) tray.setImage(nativeImage.createFromPath(IKONA));
    }
    return;
  }
  if (!WIN) return;
  execFile('reg', ['query', KLUCZ_MOTYWU, '/v', 'SystemUsesLightTheme'], { windowsHide: true }, (blad, wynik) => {
    ustawIkony(blad ? nativeTheme.shouldUseDarkColors : czyPasekCiemny(wynik));
  });
}

function utworzZasobnik() {
  if (MAC) return odswiezDock();
  tray = new Tray(nativeImage.createFromPath(IKONA));
  tray.setToolTip('LivePL');
  // Karol 16.12: „na ikonie ukrytej menu kontekstowe też powinno być”. Na Windows menu ikony rysuje Chromium,
  // więc przy martwym procesie grafiki się nie pokazuje. Dlatego menu otwieramy sami (right-click), a bez
  // grafiki zamiast niego pokazujemy okienko systemu (rysuje je Windows) z tymi samymi najważniejszymi pozycjami.
  // Linux: menu musi być ustawione na stałe (setContextMenu), zdarzenia right-click tam nie ma.
  tray.on('click', () => { if (grafikaPadla()) menuIkonyBezGrafiki(); else pokazOkno(); });
  tray.on('right-click', () => {
    if (grafikaPadla()) menuIkonyBezGrafiki();
    else if (menuZasobnika) tray.popUpContextMenu(menuZasobnika);
  });
  odswiezZasobnik();
}

// proces grafiki działał, a teraz go nie ma (zob. „samonaprawa szarego okna”)
function grafikaPadla() {
  return WIN && grafikaBylaZywa && !jestProcesGrafiki();
}

let menuBezGrafikiOtwarte = false;
async function menuIkonyBezGrafiki() {
  if (menuBezGrafikiOtwarte) return;
  menuBezGrafikiOtwarte = true;
  try {
    const { response } = await dialog.showMessageBox({
      type: 'warning', title: 'LivePL', message: 'LivePL przestał wyświetlać obraz',
      detail: 'Dlatego zwykłe menu tej ikony się nie pokazało. Uruchom LivePL ponownie, żeby znowu działał. Karty wrócą.',
      buttons: ['Uruchom LivePL ponownie', 'Zakończ LivePL', 'Anuluj'], defaultId: 0, cancelId: 2
    });
    if (response === 0) {
      ustawienia.samonaprawa = Date.now();
      zapiszUstawieniaTeraz();
      uruchomPonownie();
    } else if (response === 1) {
      zakoncz();
    }
  } catch { /* okienko się nie pokazało */ } finally {
    menuBezGrafikiOtwarte = false;
  }
}

// ---------------------------------------------------------------- okno główne

function naKtorymsEkranie(b) {
  const { screen } = require('electron');
  return screen.getAllDisplays().some(d => {
    const a = d.workArea;
    return b.x < a.x + a.width - 80 && b.x + b.width > a.x + 80 && b.y >= a.y - 20 && b.y < a.y + a.height - 80;
  });
}

function zapamietajOkno() {
  if (!win || win.isDestroyed() || win.isFullScreen()) return;
  ustawienia.okno = { ...win.getNormalBounds(), zmaksymalizowane: win.isMaximized() };
  zapiszUstawienia();
}

function utworzOkno() {
  const kol = kolory();
  const o = ustawienia.okno && naKtorymsEkranie(ustawienia.okno) ? ustawienia.okno : null;
  win = new BrowserWindow({
    width: o ? o.width : 1440,
    height: o ? o.height : 920,
    x: o ? o.x : undefined,
    y: o ? o.y : undefined,
    minWidth: 760,
    minHeight: 480,
    show: false,
    title: 'LivePL',
    icon: LINUX ? IKONA_OKNA_LINUX : IKONA,
    backgroundColor: kol.tlo,
    titleBarStyle: 'hidden',
    ...(MAC
      ? { trafficLightPosition: PRZYCISKI_MACA }
      : { titleBarOverlay: { color: kol.tlo, symbolColor: kol.symbole, height: WYSOKOSC_PRZYCISKOW_OKNA } }),
    webPreferences: {
      preload: path.join(__dirname, 'preload-powloka.js'),
      contextIsolation: true,
      sandbox: true,
      spellcheck: false
    }
  });
  if (o && o.zmaksymalizowane) win.maximize();

  win.loadFile(path.join(UI, 'powloka.html'));
  skalaUI = Math.max(1, Math.min(2, Number(ustawienia.skalaUI) || 1));
  if (skalaUI !== 1) win.webContents.once('did-finish-load', zastosujSkaleUI);
  win.once('ready-to-show', () => {
    if (!STARTUJ_W_TLE) win.show();
  });
  win.on('show', poPokazaniuOkna);
  win.on('restore', poPokazaniuOkna);
  win.webContents.on('render-process-gone', poAwariiPaska);

  for (const z of ['resize', 'maximize', 'unmaximize', 'enter-full-screen', 'leave-full-screen', 'restore']) {
    win.on(z, ulozWidoki);
  }
  win.on('resize', () => schowajPanel(false));
  win.on('blur', () => {
    if (!process.env.LIVEPL_PANEL_TEST) schowajPanel(false);
    // strażnik schowka: wyjście z LivePL (np. do okna Uruchom), a schowek zmienił się w LivePL i nikt go nie sprawdził
    const k = karty.get(aktywnaId);
    if (k && !k.nowa) {
      skrotSchowka().then((s) => { if (s !== null && s !== schowekPrzyWejsciu) sprawdzSchowek(k.wc, { przyWyjsciu: true }); });
    }
  });
  win.on('leave-full-screen', () => {
    const k = pelnyEkran && karty.get(pelnyEkran);
    pelnyEkran = null;
    ulozWidoki();
    if (k) k.wc.executeJavaScript('document.fullscreenElement && document.exitFullscreen()', true).catch(() => {});
  });
  win.on('resized', zapamietajOkno);
  win.on('moved', zapamietajOkno);
  win.on('maximize', zapamietajOkno);
  win.on('unmaximize', zapamietajOkno);

  win.on('focus', () => {
    const k = karty.get(aktywnaId);
    if (k && k.miga) { k.miga = false; wyslijStan(); }
    if (k && !k.nowa && !win.webContents.isFocused()) k.wc.focus();
    skrotSchowka().then((s) => { schowekPrzyWejsciu = s; });
    pokazCzekajaceOstrzezenie();
    pokazCzekajacaAktualizacje();
  });

  win.on('close', (e) => {
    zapamietajOkno();
    if (!wychodzimy && MAC) {
      // jak w programach Maca: czerwony przycisk chowa okno, LivePL działa dalej (ikona w Docku je przywraca)
      e.preventDefault();
      if (win.isFullScreen()) {
        win.once('leave-full-screen', () => win.hide());
        win.setFullScreen(false);
      } else win.hide();
      return;
    }
    if (!wychodzimy && ustawienia.chowajDoZasobnika) {
      e.preventDefault();
      win.hide();
      if (!ustawienia.dymekZasobnika && tray && LINUX) {
        // Linux nie ma dymków przy ikonie: zwykłe powiadomienie systemu
        const { Notification } = require('electron');
        if (Notification.isSupported()) {
          new Notification({ title: 'LivePL działa dalej', body: 'Poczta sprawdza nowe wiadomości w tle. Okno otworzysz ikoną LivePL na górnym pasku albo w menu programów.', icon: IKONA_OKNA_LINUX }).show();
        }
        ustawienia.dymekZasobnika = true;
        zapiszUstawienia();
      } else if (!ustawienia.dymekZasobnika && tray) {
        tray.displayBalloon({
          iconType: 'info',
          title: 'LivePL działa dalej',
          content: 'Poczta sprawdza nowe wiadomości w tle. Program zamkniesz prawym przyciskiem na ikonie przy zegarze.'
        });
        ustawienia.dymekZasobnika = true;
        zapiszUstawienia();
      }
    }
  });

  win.webContents.on('before-input-event', (e, w) => skrot(e, w, win.webContents));
  win.webContents.on('context-menu', (e, p) => {
    if (p.isEditable) menuKontekstowe(win.webContents, p, null, win);
  });

  nativeTheme.on('updated', () => {
    const k = kolory();
    if (!win || win.isDestroyed()) return;
    if (!MAC) win.setTitleBarOverlay({ color: k.tlo, symbolColor: k.symbole, height: sk(WYSOKOSC_PRZYCISKOW_OKNA) });
    win.setBackgroundColor(k.tlo);
    ikonyWedlugTrybu();
    wyslijStan(); // obrazki programów w wersji dziennej albo nocnej
  });
}

// ---------------------------------------------------------------- komunikacja z paskiem

ipcMain.on('powloka', (e, akcja, ...a) => {
  if (!win || e.sender !== win.webContents) return;
  const k = karty.get(aktywnaId);
  switch (akcja) {
    case 'gotowa': wyslijStan(); break;
    case 'program': kliknietoProgram(a[0]); break;
    case 'karta': przejdzDo(a[0]); break;
    case 'zamknij': zamknij(a[0]); break;
    case 'nowa': nowaKarta(null); break;
    case 'start': stronaStartowa(); break;
    case 'wstecz': if (k) k.wc.navigationHistory.goBack(); break;
    case 'dalej': if (k) k.wc.navigationHistory.goForward(); break;
    case 'odswiez': odswiez(k, false); break;
    case 'zatrzymaj': if (k) k.wc.stop(); break;
    case 'idz': idzDo(a[0], a[1]); break;
    case 'szukaj': szukaj(a[0], a[1]); break;
    case 'szukaj-koniec': zakonczSzukanie(); break;
    case 'powiekszenie': zmienPowiekszenie(k, a[0]); break;
    // współrzędne przycisków przychodzą w pikselach paska; przy powiększonym LivePL (skalaUI) przeliczamy je na okno
    case 'menu': pokazPanel('menu', { prawo: sk(a[0]), gora: sk(a[1]) + 6 }); break;
    case 'menu-karty': pokazPanel('karta', { lewo: sk(a[1]), gora: sk(a[2]) }, { kartaId: a[0] }); break;
    case 'menu-programu': pokazPanel('program', { lewo: sk(a[1]), gora: sk(a[2]) }, { programId: a[0] }); break;
    case 'przesun-karte': przesunKarte(a[0], a[1]); break;
    case 'kolejnosc-programow': ustawKolejnoscProgramow(a[0]); break;
    case 'wysokosc-programow':
      ustawienia.wysokoscProgramow = poprawnaWysokoscProgramow(a[0]);
      zapiszUstawienia();
      wyslijStan();
      break;
    case 'pobrane': pokazPanel('pobrane', { prawo: sk(a[0]), gora: sk(a[1]) + 6 }); break;
    case 'dodatek-panel': {
      const id = String(a[0] || '');
      const kotwica = { prawo: sk(a[1]), gora: sk(a[2]) + 6 };
      if (dodatki.modul(id)) pokazPanel('dodatek', kotwica, { dodatekId: id });
      // przycisk wtyczki jeszcze niezainstalowanej (ZAWSZE_NA_PASKU): pytanie, czy ją zainstalować
      else if (katalogDodatkow.lista().some(d => d.id === id)) pokazPanel('zaproszenie', kotwica, { dodatekId: id });
      break;
    }
    case 'dodatek-klik': { // przycisk wtyczki z akcją (np. mikrofon Dyktowania): od razu akcja, bez okienka
      const p = wlasnoscDodatku(String(a[0] || ''), 'przycisk');
      if (p && typeof p.akcja === 'string') akcjaDodatku({ dodatek: String(a[0]), poz: p.akcja });
      break;
    }
    case 'ssl': pokazPanel('ssl', { lewo: sk(a[0]), dol: sk(a[1]) }); break;
    case 'ai': pokazPanel('ai', { prawo: sk(a[0]), dol: sk(a[1]) }); break;
    case 'ai-zatrzymaj': dostepAI.ustawPoziom('wylaczony'); break;
    // przycisk tłumacza przy adresie: kliknięcie tłumaczy albo pokazuje oryginał, strzałka otwiera opcje
    case 'tlumacz': tlumacz.przelacz(k); break;
    case 'tlumacz-opcje': pokazPanel('tlumacz', { prawo: sk(a[0]), gora: sk(a[1]) + 6 }); break;
    case 'pobrane-otworz': {
      const p = pobrane.find(x => x.id === a[0]);
      if (p) shell.openPath(p.sciezka);
      break;
    }
    case 'pobrane-folder': {
      const p = pobrane.find(x => x.id === a[0]);
      if (p) shell.showItemInFolder(p.sciezka);
      break;
    }
    case 'nakladka': ustawNakladke(a[0], a[1]); break;
    case 'wiadomosc': kliknietoWiadomosc(a[0]); break;
    case 'wiadomosc-usun': usunWiadomosc(a[0]); break;
    case 'oddaj-fokus': if (k && !k.nowa) k.wc.focus(); break;
    case 'przypnij': przypnijKarte(aktywnaId); break;
    case 'motyw':
      if (!TRYBY_MOTYWU[a[0]] || a[0] === ustawienia.motyw) break;
      ustawienia.motyw = a[0];
      zastosujMotyw();
      zapiszUstawienia();
      wyslijStan();
      break;
  }
});

// ---------------------------------------------------------------- logowanie do panelu urzędu (cert.livepl.eu)

let oczekujacyPodpis = null;

// tylko główna ramka strony cert.livepl.eu (przez HTTPS) może prosić o podpis
function hostPaneluCA(e) {
  try {
    if (e.senderFrame !== e.sender.mainFrame) return null;
    const url = new URL(e.senderFrame.url);
    if (url.protocol === 'https:' && url.hostname === 'cert.livepl.eu') return url.host;
    const test = process.env.LIVEPL_CA_PANEL_HOST;
    if (test && url.host === test && /^https?:$/.test(url.protocol)) return url.host;
  } catch { /* zły adres */ }
  return null;
}

// ---------------------------------------------------------------- hasła
// Strona zgłasza próbę logowania i fokus w polu logowania; hasła i wybór konta są tylko w LivePL.

function zrodloKarty(e) {
  if (!e.senderFrame || e.senderFrame !== e.sender.mainFrame) return null;
  return hasla.zrodlo(e.senderFrame.url);
}

ipcMain.on('hasla:proba', (e, d) => {
  const k = kartaDla(e.sender);
  const origin = zrodloKarty(e);
  if (!k || !origin || ustawienia.hasla === false || !hasla.dostepne()) return;
  const login = String((d && d.login) || '').slice(0, 200);
  const haslo = String((d && d.haslo) || '');
  if (!haslo || haslo.length > 500) return;
  // zmiana hasła z okna „Sprawdzanie haseł”: strona dostała nowe hasło, pytamy o aktualizację zapisanego
  const z = k.zmianaHasla;
  if (z && haslo === z.nowe) {
    const w = hasla.wpis(z.id);
    if (!w) return;
    k.oczekujaceHaslo = { origin: w.origin, login: w.login, haslo, rodzaj: 'aktualizacja', zmiana: true, czas: Date.now() };
    pokazPytanieOHaslo(k, haslo, new URL(w.origin).host, w.login, 'aktualizacja');
    return;
  }
  // silne hasło z LivePL przy zakładaniu konta: zapisujemy od razu, bez pytania
  if (k.wygenerowane && k.wygenerowane.haslo === haslo && k.wygenerowane.origin === origin) {
    k.wygenerowane = null;
    try {
      hasla.dodaj(origin, login, haslo);
      dodajWiadomosc(`Zapamiętano nowe hasło dla ${new URL(origin).host}`);
    } catch (err) {
      dodajWiadomosc('Nie udało się zapisać hasła: ' + err.message);
    }
    return;
  }
  if (ustawienia.haslaWycieki !== false) sprawdzPrzyLogowaniu(k, origin, login, haslo).catch(() => {});
  const rodzaj = hasla.ocen(origin, login, haslo);
  if (!rodzaj) return;
  k.oczekujaceHaslo = { origin, login, haslo, rodzaj, czas: Date.now() };
  pokazPytanieOHaslo(k, haslo, new URL(origin).host, login, rodzaj);
});

function pokazPytanieOHaslo(k, haslo, host, login, rodzaj) {
  setTimeout(() => {
    if (!karty.has(k.id) || !k.oczekujaceHaslo || k.oczekujaceHaslo.haslo !== haslo) return;
    if (aktywnaId !== k.id || !win || win.isDestroyed() || !win.isVisible()) return;
    const b = k.widok.getBounds();
    pokazPanel('haslo', { lewo: b.x + b.width - szerPanelu() - 12, gora: b.y + 12 },
      { haslo: { kartaId: k.id, host, login, rodzaj } });
  }, 1200);
}

ipcMain.handle('hasla:konta', (e) => {
  const kz = kartaDla(e.sender);
  if (kz && kz.zmianaHasla && zrodloKarty(e)) return 1; // przy zmianie hasła okienko zmiany po kliknięciu w pole
  const origin = zrodloKarty(e);
  if (!origin || ustawienia.hasla === false) return 0;
  return hasla.konta(origin).length;
});

ipcMain.on('hasla:pole', (e, r) => {
  const k = kartaDla(e.sender);
  const origin = zrodloKarty(e);
  if (!k || !origin || aktywnaId !== k.id || ustawienia.hasla === false) return;
  if (k.zmianaHasla) { pokazZmiane(k, kotwicaPola(k, r)); return; }
  const konta = hasla.konta(origin);
  if (!konta.length) return;
  const b = k.widok.getBounds();
  const z = k.wc.getZoomFactor();
  pokazPanel('hasla-wybor', { lewo: Math.round(b.x + Number(r.x || 0) * z), gora: Math.round(b.y + Number(r.y || 0) * z + 4) },
    { haslaWybor: { kartaId: k.id, host: new URL(origin).host, konta } });
});

function akcjaHasla(nazwa, arg) {
  switch (nazwa) {
    case 'haslo-zapisz':
    case 'haslo-nigdy':
    case 'haslo-nie': {
      const k = karty.get(arg);
      const p = k && k.oczekujaceHaslo;
      if (!p) return;
      k.oczekujaceHaslo = null;
      try {
        if (nazwa === 'haslo-zapisz' && p.zmiana) {
          hasla.dodaj(p.origin, p.login, p.haslo);
          k.zmianaHasla = null;
          dodajWiadomosc(`Zmieniono hasło dla ${new URL(p.origin).host}`);
          setTimeout(() => poZmianieHasla(k, new URL(p.origin).host), 300);
        } else if (nazwa === 'haslo-zapisz') {
          hasla.dodaj(p.origin, p.login, p.haslo);
          dodajWiadomosc(`Zapamiętano hasło dla ${new URL(p.origin).host}`);
        } else if (nazwa === 'haslo-nigdy') {
          hasla.nigdy(p.origin);
          dodajWiadomosc(`LivePL nie będzie proponować haseł na ${new URL(p.origin).host}`);
        }
      } catch (err) {
        dodajWiadomosc('Nie udało się zapisać hasła: ' + err.message);
      }
      setTimeout(() => pokazWyciekGdyMozna(k), 300);
      return;
    }
    case 'haslo-wypelnij': {
      const k = arg && karty.get(arg.kartaId);
      const w = arg && hasla.wpis(arg.id);
      if (!k || !w || hasla.zrodlo(k.wc.getURL()) !== w.origin) return;
      k.wc.send('hasla:wypelnij', { login: w.login, haslo: w.haslo });
      hasla.uzyto(w.id);
      k.wc.focus();
      return;
    }
    case 'haslo-kopiuj': {
      const w = hasla.wpis(arg);
      if (!w) return;
      (async () => {
        // „Chroń hasła przez Windows Hello”: PIN albo odcisk palca przed skopiowaniem (Mac: Touch ID)
        if (ustawienia.haslaHello !== false && await weryfikacja.dostepna()) {
          const ok = await weryfikacja.potwierdz(`LivePL: kopiowanie hasła do ${new URL(w.origin).host}`);
          if (!ok) { dodajWiadomosc(`Nie skopiowano hasła: brak potwierdzenia ${NAZWA_HELLO}`); return; }
        }
        kopiujDoSchowka(w.haslo);
        dodajWiadomosc('Skopiowano hasło. Schowek wyczyści się za 30 sekund');
        setTimeout(async () => { if ((await czytajSchowek()) === w.haslo) clipboard.clear(); }, 30000);
      })();
      return;
    }
    case 'haslo-usun': hasla.usun(arg); break;
    case 'haslo-nigdy-usun': hasla.usunNigdy(arg); break;
    case 'hasla-wlacz': ustawienia.hasla = ustawienia.hasla === false; zapiszUstawienia(); break;
    case 'hasla-wycieki':
      ustawienia.haslaWycieki = ustawienia.haslaWycieki === false;
      zapiszUstawienia();
      if (ustawienia.haslaWycieki) sprawdzHasla().catch(() => {});
      break;
    case 'hasla-hello': ustawienia.haslaHello = ustawienia.haslaHello === false; zapiszUstawienia(); break;
    default: akcjaBezpieczenstwaHasel(nazwa, arg); return;
  }
  if (panelStan) wyslijDoPanelu();
}

// ---------------------------------------------------------------- bezpieczeństwo haseł
// Projekt: Figma, plik z grafikami LivePL, strona „Bezpieczeństwo haseł” (8.12.2026, zaakceptowany przez Karola).
// Wycieki z Have I Been Pwned (src/wycieki.js): do bazy idzie tylko 5 znaków skrótu hasła. Okno „Sprawdzanie haseł”,
// zmiana hasła strona po stronie, silne hasło przy zakładaniu konta, ostrzeżenie po zalogowaniu hasłem z wycieku.

const NAZWA_HELLO = process.platform === 'darwin' ? 'Touch ID' : 'Windows Hello';
const DOBA_HASEL = 24 * 60 * 60 * 1000;
const pobierzZSieci = (url, opcje) => net.fetch(url, { ...opcje, signal: AbortSignal.timeout(15000) });
const plikWyciekowStron = () => path.join(app.getPath('userData'), 'wycieki-stron.json');

let sprawdzanieHasel = null; // { zrobione, wszystkie } w trakcie sprawdzania
let bladSprawdzaniaHasel = '';
let wyciekiStron = null; // lista wycieków stron (kopia z dysku, odświeżana raz na dobę)
let zmianaHasel = null; // { kolejka: [id], i } — „Zmień po kolei” i zmiana z okna sprawdzania
let helloDostepne = null; // null: jeszcze nie wiadomo (sprawdzanie trwa kilka sekund)
const ostrzezoneWycieki = new Set(); // skróty haseł, przy których już ostrzegliśmy (do końca uruchomienia)

function wczytajWyciekiStron() {
  if (wyciekiStron) return wyciekiStron;
  try { wyciekiStron = JSON.parse(fs.readFileSync(plikWyciekowStron(), 'utf8')).wycieki || []; } catch { wyciekiStron = []; }
  return wyciekiStron;
}

// dane do okna sprawdzania i ustawień haseł: bez haseł i skrótów
function analizaHasel() {
  let a = { wycieki: [], strony: [], powtorzone: [], slabe: [], pominiete: 0, doZmiany: 0, problemy: {} };
  let liczba = 0;
  try {
    const wpisy = hasla.wszystkie();
    liczba = wpisy.length;
    a = wycieki.analiza(wpisy, wczytajWyciekiStron(), { pokazPominiete: true });
  } catch { /* brak szyfrowania: pusta lista */ }
  return {
    ...a,
    liczbaHasel: liczba,
    sprawdzono: (() => { try { return hasla.sprawdzono(); } catch { return 0; } })(),
    trwa: sprawdzanieHasel ? { ...sprawdzanieHasel } : null,
    blad: bladSprawdzaniaHasel
  };
}

let odswiezenieHasel = null;
function odswiezHaslaWPanelu() {
  if (odswiezenieHasel) return;
  odswiezenieHasel = setTimeout(() => {
    odswiezenieHasel = null;
    if (panelStan && ['menu', 'hasla', 'hasla-sprawdzanie'].includes(panelStan.rodzaj)) wyslijDoPanelu();
  }, 150);
}

// wszystkie zapisane hasła w bazie wycieków (po 4 naraz) i lista wycieków stron;
// to samo hasło sprawdzone w ostatniej dobie pomijamy, chyba że „Sprawdź ponownie”
async function sprawdzHasla({ wymus = false } = {}) {
  if (sprawdzanieHasel || !hasla.dostepne()) return;
  let wpisy;
  try { wpisy = [...hasla.wszystkie()]; } catch { return; }
  sprawdzanieHasel = { zrobione: 0, wszystkie: wpisy.length };
  bladSprawdzaniaHasel = '';
  odswiezHaslaWPanelu();
  try {
    wyciekiStron = await wycieki.listaWyciekow(pobierzZSieci, plikWyciekowStron(), { wymus });
  } catch (e) {
    bladSprawdzaniaHasel = e.message;
  }
  const kolejka = [...wpisy];
  const pracownik = async () => {
    for (let w = kolejka.shift(); w; w = kolejka.shift()) {
      const skrot = wycieki.sha1(w.haslo);
      const swiezy = w.wyciek && w.wyciek.skrot === skrot && Date.now() - (w.wyciek.sprawdzono || 0) < DOBA_HASEL;
      if (wymus || !swiezy) {
        try { hasla.ustawWyciek(w.id, skrot, await wycieki.ileRazy(w.haslo, pobierzZSieci, skrot)); } catch (e) { bladSprawdzaniaHasel = e.message; }
      }
      sprawdzanieHasel.zrobione++;
      odswiezHaslaWPanelu();
    }
  };
  await Promise.all([pracownik(), pracownik(), pracownik(), pracownik()]);
  sprawdzanieHasel = null;
  try { hasla.zapiszTeraz(bladSprawdzaniaHasel ? 0 : Date.now()); } catch { /* bez znaczenia */ }
  odswiezHaslaWPanelu();
}

// sprawdzanie w tle: chwilę po starcie i raz na dobę (gdy włączone „Ostrzegaj o hasłach z wycieków”)
function sprawdzHaslaWTle() {
  try {
    if (ustawienia.haslaWycieki === false || !hasla.dostepne() || !hasla.wszystkie().length) return;
    if (Date.now() - hasla.sprawdzono() < DOBA_HASEL) return;
  } catch { return; }
  sprawdzHasla().catch(() => {});
}

// po zalogowaniu: czy to hasło jest w wyciekach (raz na hasło do końca uruchomienia, „Pomiń” wyłącza)
async function sprawdzPrzyLogowaniu(k, origin, login, haslo) {
  const skrot = wycieki.sha1(haslo);
  if (ostrzezoneWycieki.has(skrot)) return;
  let w = null;
  try { w = hasla.wszystkie().find(x => x.origin === origin && x.login === login && x.haslo === haslo) || null; } catch { /* brak */ }
  if (w && (w.pomin || []).includes('wyciek:' + skrot)) return;
  let liczba = w && w.wyciek && w.wyciek.skrot === skrot && Date.now() - (w.wyciek.sprawdzono || 0) < DOBA_HASEL ? w.wyciek.liczba : null;
  if (liczba === null) {
    try { liczba = await wycieki.ileRazy(haslo, pobierzZSieci, skrot); } catch { return; }
    if (w) { hasla.ustawWyciek(w.id, skrot, liczba); try { hasla.zapiszTeraz(); } catch { /* trudno */ } }
  }
  if (!liczba || ostrzezoneWycieki.has(skrot)) return;
  ostrzezoneWycieki.add(skrot);
  k.wyciekCzeka = { origin, login, host: new URL(origin).host, liczba };
  pokazWyciekGdyMozna(k);
}

// ostrzeżenie czeka, aż LivePL skończy pytać o zapis hasła i karta będzie na wierzchu (najwyżej minutę)
function pokazWyciekGdyMozna(k, proba = 0) {
  const d = k && k.wyciekCzeka;
  if (!d || !karty.has(k.id)) return;
  const pytanie = panelStan && panelStan.rodzaj === 'haslo';
  const zaChwilePytanie = k.oczekujaceHaslo && Date.now() - (k.oczekujaceHaslo.czas || 0) < 2500;
  const niewidoczna = aktywnaId !== k.id || !win || win.isDestroyed() || !win.isVisible();
  if (pytanie || zaChwilePytanie || niewidoczna) {
    if (proba < 40) setTimeout(() => pokazWyciekGdyMozna(k, proba + 1), 1500);
    return;
  }
  k.wyciekCzeka = null;
  const b = k.widok.getBounds();
  pokazPanel('haslo-wyciek', { lewo: b.x + b.width - szerPanelu() - 12, gora: b.y + 12 }, { wyciek: { ...d, kartaId: k.id } });
}

// adres zmiany hasła: /.well-known/change-password (standard W3C), jeśli strona go obsługuje;
// strona, która na każdy adres odpowiada 200, tego nie obsługuje, więc wtedy otwieramy stronę główną
async function adresZmianyHasla(origin) {
  try {
    const [z, nie] = await Promise.all([
      pobierzZSieci(origin + '/.well-known/change-password', { cache: 'no-store' }),
      pobierzZSieci(origin + '/.well-known/resource-that-should-not-exist-whose-status-code-should-not-be-200', { cache: 'no-store' })
    ]);
    if (z.ok && !nie.ok) return { adres: origin + '/.well-known/change-password', wprost: true };
  } catch { /* bez sieci albo strona nie odpowiada */ }
  return { adres: origin + '/', wprost: false };
}

// ta sama witryna (np. www.sklep.pl i konto.sklep.pl): tylko wtedy wpisujemy obecne hasło
function domenaBazowa(host) {
  const c = String(host || '').toLowerCase().replace(/:\d+$/, '').split('.');
  if (c.length <= 2) return c.join('.');
  const krotka = c[c.length - 2].length <= 3 && c[c.length - 1].length === 2; // com.pl, co.uk, org.pl
  return c.slice(krotka ? -3 : -2).join('.');
}

async function zacznijZmianeHasel(ids) {
  const lista = (Array.isArray(ids) ? ids : [ids]).filter(id => typeof id === 'string' && hasla.wpis(id));
  if (!lista.length) return;
  zmianaHasel = { kolejka: lista, i: 0 };
  await otworzZmianeHasla();
}

async function otworzZmianeHasla() {
  const z = zmianaHasel;
  if (!z) return;
  const w = hasla.wpis(z.kolejka[z.i]);
  if (!w) { zmianaHasel = null; return; }
  const { adres, wprost } = await adresZmianyHasla(w.origin);
  const k = nowaKarta(adres);
  k.zmianaHasla = { id: w.id, nowe: wycieki.noweHaslo(), nr: z.i + 1, z: z.kolejka.length, wprost, uwaga: '' };
  k.wc.once('did-finish-load', () => setTimeout(() => pokazZmiane(k), 700));
}

function kotwicaPola(k, r) {
  const b = k.widok.getBounds();
  const z = k.wc.getZoomFactor();
  return { lewo: Math.round(b.x + Number((r && r.x) || 0) * z), gora: Math.round(b.y + Number((r && r.y) || 0) * z + 4) };
}

function pokazZmiane(k, kotwica) {
  const z = k && k.zmianaHasla;
  const w = z && hasla.wpis(z.id);
  if (!w || !karty.has(k.id) || aktywnaId !== k.id || !win || win.isDestroyed() || !win.isVisible()) return;
  const b = k.widok.getBounds();
  pokazPanel('hasla-zmiana', kotwica || { lewo: b.x + b.width - szerPanelu() - 12, gora: b.y + 12 }, {
    zmiana: { kartaId: k.id, host: new URL(w.origin).host, login: w.login, nowe: z.nowe, nr: z.nr, z: z.z, wprost: z.wprost, uwaga: z.uwaga }
  });
}

// po zapisaniu zmienionego hasła: następne z kolejki albo koniec
function poZmianieHasla(k, host) {
  const z = zmianaHasel;
  if (!z || z.i + 1 >= z.kolejka.length) { zmianaHasel = null; return; }
  z.i++;
  const nastepny = hasla.wpis(z.kolejka[z.i]);
  if (!nastepny || !win || win.isDestroyed() || !win.isVisible()) return;
  const b = k.widok.getBounds();
  pokazPanel('hasla-zmiana', { lewo: b.x + b.width - szerPanelu() - 12, gora: b.y + 12 }, {
    zmiana: { gotowe: true, host, nastepny: new URL(nastepny.origin).host, nr: z.i + 1, z: z.kolejka.length }
  });
}

ipcMain.on('hasla:zmien-wynik', (e, r) => {
  const k = kartaDla(e.sender);
  if (!k || !k.zmianaHasla || !zrodloKarty(e)) return;
  const nowe = Number(r && r.nowe) || 0;
  const logowanie = !!(r && r.logowanie);
  if (nowe > 0) {
    k.zmianaHasla.uwaga = '';
    if (panelStan && panelStan.rodzaj === 'hasla-zmiana') schowajPanel(true);
    dodajWiadomosc('Wpisano hasła. Kliknij „Zapisz” albo „Zmień hasło” na stronie');
    return;
  }
  k.zmianaHasla.uwaga = logowanie
    ? 'Wpisano login i obecne hasło. Zaloguj się, przejdź do zmiany hasła w ustawieniach konta i kliknij w pole nowego hasła.'
    : 'Na tej stronie nie ma pól hasła. Zaloguj się i przejdź do zmiany hasła w ustawieniach konta, potem kliknij w pole hasła.';
  if (logowanie && panelStan && panelStan.rodzaj === 'hasla-zmiana') schowajPanel(true);
  else pokazZmiane(k);
});

// silne hasło przy zakładaniu konta (pole nowego hasła) albo okienko trwającej zmiany hasła
ipcMain.on('hasla:nowe-pole', (e, r) => {
  const k = kartaDla(e.sender);
  const origin = zrodloKarty(e);
  if (!k || !origin || aktywnaId !== k.id) return;
  if (k.zmianaHasla) { pokazZmiane(k, kotwicaPola(k, r)); return; }
  if (ustawienia.hasla === false || !hasla.dostepne() || hasla.czyNigdy(origin)) return;
  k.propozycjaHasla = { origin, haslo: wycieki.noweHaslo() };
  pokazPanel('hasla-generator', kotwicaPola(k, r), { generator: { kartaId: k.id, host: new URL(origin).host } });
});

function akcjaBezpieczenstwaHasel(nazwa, arg) {
  switch (nazwa) {
    case 'hasla-sprawdz-okno':
      // najpierw sprawdzanie (ustawia stan od razu), potem okno: od początku pisze „Sprawdzam…”
      try { if (Date.now() - hasla.sprawdzono() > 60 * 60 * 1000) sprawdzHasla().catch(() => {}); } catch { /* brak szyfrowania */ }
      pokazPanel('hasla-sprawdzanie', { srodek: true }, { otworz: true });
      return;
    case 'hasla-sprawdz': sprawdzHasla({ wymus: true }).catch(() => {}); break;
    case 'hasla-pomin':
    case 'hasla-przywroc': {
      const ids = arg && (Array.isArray(arg.ids) ? arg.ids : [arg.id]);
      for (const id of ids || []) hasla.pomin(id, arg.klucz, nazwa === 'hasla-pomin');
      break;
    }
    case 'hasla-zmien': zacznijZmianeHasel(arg).catch(() => {}); return;
    case 'hasla-hibp': nowaKarta('https://haveibeenpwned.com/'); return;
    case 'hasla-generator-uzyj': {
      const k = karty.get(arg);
      const p = k && k.propozycjaHasla;
      if (!p || hasla.zrodlo(k.wc.getURL()) !== p.origin) return;
      k.wygenerowane = p;
      k.propozycjaHasla = null;
      k.wc.send('hasla:wpisz-nowe', p.haslo);
      k.wc.focus();
      return;
    }
    case 'hasla-zmiana-wpisz': {
      const k = karty.get(arg);
      const z = k && k.zmianaHasla;
      const w = z && hasla.wpis(z.id);
      const tu = k && hasla.zrodlo(k.wc.getURL());
      if (!w || !tu) return;
      // obecne hasło tylko na tej samej witrynie co zapisane (strona zmiany mogła przekierować gdzie indziej)
      const tenSam = domenaBazowa(new URL(tu).host) === domenaBazowa(new URL(w.origin).host);
      k.wc.send('hasla:zmien', { nowe: z.nowe, stare: tenSam ? w.haslo : '', login: tenSam ? w.login : '' });
      return;
    }
    case 'hasla-zmiana-losuj': {
      const k = karty.get(arg);
      if (k && k.zmianaHasla) { k.zmianaHasla.nowe = wycieki.noweHaslo(); pokazZmiane(k, panelStan && panelStan.kotwica); }
      return;
    }
    case 'hasla-zmiana-anuluj': {
      const k = karty.get(arg);
      if (k) k.zmianaHasla = null;
      zmianaHasel = null;
      return;
    }
    case 'hasla-zmiana-dalej': otworzZmianeHasla().catch(() => {}); return;
    case 'hasla-zmiana-koniec': zmianaHasel = null; return;
    case 'hasla-odswiez':
      if (helloDostepne === null) weryfikacja.dostepna().then((v) => { helloDostepne = v; if (panelStan) wyslijDoPanelu(); });
      break;
    case 'haslo-wyciek-zmien': {
      const origin = arg && hasla.zrodlo(String(arg.origin || ''));
      if (!origin) return;
      let w = null;
      try { w = hasla.wszystkie().find(x => x.origin === origin && x.login === String(arg.login || '')) || null; } catch { /* brak */ }
      if (w) { zacznijZmianeHasel([w.id]).catch(() => {}); return; }
      // hasło niezapisane w LivePL: otwieramy zmianę hasła, a silne hasło zaproponujemy w polu nowego hasła
      adresZmianyHasla(origin).then(({ adres }) => {
        nowaKarta(adres);
        dodajWiadomosc('Zmień hasło na stronie. W polu nowego hasła LivePL zaproponuje silne hasło', {}, 30 * 1000);
      });
      return;
    }
    default: break;
  }
  if (panelStan) wyslijDoPanelu();
}

app.whenReady().then(() => {
  setTimeout(sprawdzHaslaWTle, 3 * 60 * 1000);
  setInterval(sprawdzHaslaWTle, 60 * 60 * 1000);
  // Windows Hello: sprawdzenie trwa kilka sekund (PowerShell), więc robimy je zawczasu, a nie przy kopiowaniu
  setTimeout(() => {
    weryfikacja.dostepna().then((v) => { helloDostepne = v; if (panelStan) wyslijDoPanelu(); });
  }, 20 * 1000);
});

// ---------------------------------------------------------------- rejestracja przeglądarki (urządzenie)

let trwaRejestracja = false;
// opcje.zaufanie: najpierw certyfikat urzędu w Windows (Windows sam pyta o zgodę), potem rejestracja;
// odmowa w oknie Windows nie przerywa rejestracji
function zarejestrujUrzadzenie(opcje = {}) {
  if (trwaRejestracja) return;
  trwaRejestracja = true;
  if (panelStan) wyslijDoPanelu();
  const przedtem = opcje && opcje.zaufanie
    ? zaufanie.stan().then((s) => (s && !s.zaufany ? zainstalujZaufanie(false) : null)).catch(() => {})
    : Promise.resolve();
  przedtem
    .then(() => urzadzenie.zarejestruj())
    .then((s) => {
      dodajWiadomosc(s.stan === 'gotowe'
        ? (s.odzyskano && Date.now() - s.odzyskano < 60 * 1000
          ? 'Przywrócono wcześniejszą rejestrację tej przeglądarki w urzędzie LivePL'
          : 'Przeglądarka jest zarejestrowana w urzędzie LivePL')
        : `Wysłano wniosek o rejestrację. Kod tej przeglądarki: ${s.kod}`, {}, 60 * 1000);
      if (s.stan === 'gotowe') urzadzenie.raport(true).catch(() => {}).finally(() => { if (panelStan) wyslijDoPanelu(); });
    })
    .catch((e) => {
      urzadzenie.zapiszBlad(e);
      dodajWiadomosc('Nie udało się wysłać wniosku o rejestrację: ' + e.message);
    })
    .finally(() => {
      trwaRejestracja = false;
      if (panelStan) wyslijDoPanelu();
    });
}

function sprawdzUrzadzenie(recznie = false) {
  const stanUrzadzenia = urzadzenie.ostatniStan().stan;
  if (stanUrzadzenia === 'gotowe') {
    // zarejestrowana: raport bezpieczeństwa (co kilka godzin) i przy okazji stan certyfikatu
    urzadzenie.raport(recznie)
      .then((uniewazniony) => {
        if (uniewazniony) dodajWiadomosc('Urząd LivePL unieważnił rejestrację tej przeglądarki', { akcja: 'urzadzenie' });
      })
      .catch(() => { /* bez połączenia: spróbujemy przy następnym sprawdzeniu */ })
      .finally(() => { if (panelStan) wyslijDoPanelu(); });
    return;
  }
  if (stanUrzadzenia !== 'wyslany') return;
  urzadzenie.sprawdz()
    .then((gotowe) => {
      if (gotowe) {
        dodajWiadomosc('Przeglądarka jest zarejestrowana w urzędzie LivePL', {}, 60 * 1000);
        urzadzenie.raport(true).catch(() => {}).finally(() => { if (panelStan) wyslijDoPanelu(); });
      } else if (recznie) dodajWiadomosc('Wniosek wciąż czeka na zatwierdzenie w urzędzie');
    })
    .catch((e) => {
      urzadzenie.zapiszBlad(e);
      if (recznie) dodajWiadomosc('Nie udało się sprawdzić wniosku: ' + e.message);
    })
    .finally(() => { if (panelStan) wyslijDoPanelu(); });
}

// nasze strony mogą poprosić o certyfikat: dostają certyfikat urządzenia LivePL (inne strony bez zmian)
app.on('select-client-certificate', (e, wc, url, lista, wybierz) => {
  if (!/(^|\.)(livepl\.eu|liveproduction\.pl|egzamin\.info\.pl)$/i.test(hostZ(url))) return;
  const c = (lista || []).find(x => x.issuerName === 'LivePL CA 1' && /^LivePL /.test(x.subjectName || ''));
  if (!c) return;
  e.preventDefault();
  wybierz(c);
});

// instalacja certyfikatu urzędu LivePL w Windows (zgoda użytkownika albo administratora)
let trwaZaufanie = false;
function zainstalujZaufanie(komputer) {
  if (trwaZaufanie) return Promise.resolve();
  trwaZaufanie = true;
  if (panelStan) wyslijDoPanelu();
  const podpowiedz = dodajWiadomosc(komputer
    ? 'Windows zapyta o zgodę administratora na instalację certyfikatu urzędu LivePL'
    : 'Windows zapyta, czy zainstalować certyfikat urzędu LivePL. Sprawdź odcisk (zaczyna się od E2:7C:75) i kliknij Tak', {}, 3 * 60 * 1000);
  return (komputer ? zaufanie.zainstalujDlaKomputera() : zaufanie.zainstalujDlaMnie())
    .then((s) => dodajWiadomosc(s && s.zaufany
      ? 'Zainstalowano certyfikat urzędu LivePL. Windows rozpoznaje teraz nasze certyfikaty'
      : 'Windows nie potwierdził instalacji certyfikatu urzędu LivePL'))
    .catch((e) => dodajWiadomosc(e.message === 'anulowano'
      ? 'Instalację certyfikatu urzędu LivePL anulowano'
      : 'Nie udało się zainstalować certyfikatu urzędu: ' + e.message))
    .finally(() => {
      trwaZaufanie = false;
      usunWiadomosc(podpowiedz);
      if (panelStan) wyslijDoPanelu();
    });
}

// logowanie tylko certyfikatem osobistym z YubiKey: LivePL nie ma własnego klucza do panelu
ipcMain.handle('ca-admin:stan', async (e) => {
  if (!hostPaneluCA(e)) throw new Error('niedozwolone');
  const lista = await certOsobisty.lista();
  return { certyfikaty: lista.map(certOsobisty.krotko) };
});

let trwaPodpis = false;
ipcMain.handle('ca-admin:podpisz', async (e, wyzwanie, odcisk) => {
  const host = hostPaneluCA(e);
  if (!host) throw new Error('niedozwolone');
  if (oczekujacyPodpis || trwaPodpis) throw new Error('trwa inne logowanie');
  const c = (await certOsobisty.lista()).find(x => x.odcisk === String(odcisk));
  if (!c) throw new Error('YubiKey: nie widzę certyfikatu osobistego. Włóż klucz.');
  await new Promise((potwierdz, odrzuc) => {
    oczekujacyPodpis = { potwierdz, odrzuc };
    pokazOkno();
    pokazPanel('podpis', { srodek: true }, { podpis: { host, nazwa: c.nazwa, email: c.email, waznyDo: c.waznyDo } });
  });
  trwaPodpis = true;
  const podpowiedz = dodajWiadomosc('Wpisz PIN do YubiKey w okienku Windows, potem dotknij klucza', {}, 2 * 60 * 1000);
  try {
    const uchwyt = win && !win.isDestroyed() ? win.getNativeWindowHandle() : null;
    const okno = uchwyt ? (uchwyt.length >= 8 ? uchwyt.readBigUInt64LE(0) : BigInt(uchwyt.readUInt32LE(0))).toString() : '';
    return await certOsobisty.podpisz(c, host, wyzwanie, okno);
  } finally {
    trwaPodpis = false;
    usunWiadomosc(podpowiedz);
  }
});

// strona pyta (preload-strona.js), czy ma zgodę na kamerę i mikrofon: bez niej nie wylicza urządzeń
ipcMain.handle('strona:media-zgoda', (e) => {
  let url = (e.senderFrame && e.senderFrame.url) || e.sender.getURL();
  // ramka about:blank albo srcdoc należy do strony, która ją utworzyła
  if (!/^(https?|file):/i.test(url) && e.senderFrame && /^https?:/i.test(e.senderFrame.origin || '')) url = e.senderFrame.origin;
  const host = hostZ(url);
  const k = kartaDla(e.sender);
  return nasza(url) || zgoda(host, 'kamera', k) === true || zgoda(host, 'mikrofon', k) === true;
});

// ---------------------------------------------------------------- strażnik schowka i fałszywych weryfikacji
// Karol, 7.12.2026 („Tak, zrób” na pomysł Connect LP po ataku ClickFix): fałszywa strona „czy nie jesteś
// robotem” sama włożyła do schowka polecenie PowerShella i kazała wkleić je do okna Uruchom (Win+R).
// LivePL sprawdza tekst, który strona włoży do schowka (rozpoznawanie: src/straznik.js):
// - polecenie, którego nie widać na stronie (skopiowane po cichu), albo dowolne polecenie ze strony, która
//   każe nacisnąć Win+R i wkleić: LivePL czyści schowek i ostrzega;
// - widoczne polecenie, które pobiera i uruchamia program (np. instalacja z dokumentacji): ostrzeżenie
//   z przyciskiem „Wyczyść schowek”, schowek zostaje;
// - zwykłe widoczne polecenie (zaznaczone i skopiowane przez użytkownika): nic.
// Sygnały: zdarzenia copy/cut i navigator.clipboard (preload-strona.js), zgoda clipboard-sanitized-write,
// a na końcu wyjście z okna LivePL (np. Win+R), gdy schowek zmienił się w LivePL i nikt go jeszcze nie sprawdził.
const straznik = require('./straznik');
const skrotTekstu = (t) => require('crypto').createHash('sha256').update(String(t)).digest('hex');
let wlasnySchowek = '';        // skrót tekstu, który do schowka włożyło samo LivePL (adres linku, hasło …)
let sprawdzony = null;         // { skrot, kartaId, czas }: ostatnio sprawdzony tekst (jeden zapis daje kilka sygnałów)
let schowekPrzyWejsciu = null; // skrót schowka w chwili wejścia do okna LivePL
let czekajaceOstrzezenie = null; // { kartaId, dane }: karta w tle albo okno bez fokusu

function kopiujDoSchowka(tekst) {
  const t = String(tekst ?? '');
  wlasnySchowek = skrotTekstu(t);
  clipboard.writeText(t);
}

// w Electronie 45 clipboard.readText() zwraca obietnicę (await działa też ze zwykłym tekstem)
async function czytajSchowek() {
  try { return String((await clipboard.readText()) ?? ''); } catch { return null; }
}

async function skrotSchowka() {
  const t = await czytajSchowek();
  return t === null ? null : skrotTekstu(t);
}

function schowekOdStrony(wc) {
  const k = wc && !wc.isDestroyed() ? kartaDla(wc) : null;
  if (!k) return;
  k.zapisDoSchowka = Date.now();
  // navigator.clipboard kończy zapis chwilę po wywołaniu: dwa sprawdzenia
  setTimeout(() => sprawdzSchowek(wc), 80);
  setTimeout(() => sprawdzSchowek(wc), 700);
}

// Czy tekst ze schowka widać na stronie (zaznaczony fragment, blok kodu, pole, w którym ktoś pisze).
// Liczone w osobnym, odizolowanym świecie: strona nie podmieni tam innerText ani getComputedStyle.
const SWIAT_STRAZNIKA = 1077;
async function czyWidocznyNaStronie(wc, tekst) {
  const kod = `(() => {
    const n = (s) => String(s || '').replace(/\\s+/g, ' ').trim();
    const t = n(${JSON.stringify(String(tekst).slice(0, 4000))}).slice(0, 300);
    if (!t) return false;
    if (document.body && n(document.body.innerText).includes(t)) return true;
    const a = document.activeElement;
    if (a && (a.tagName === 'TEXTAREA' || a.tagName === 'INPUT') && n(a.value).includes(t)) {
      const r = a.getBoundingClientRect();
      const s = getComputedStyle(a);
      return r.width >= 40 && r.height >= 14 && r.bottom > 0 && r.right > 0 && r.top < innerHeight && r.left < innerWidth &&
        s.visibility !== 'hidden' && Number(s.opacity) > 0.2;
    }
    return false;
  })()`;
  try {
    const w = await Promise.race([
      wc.executeJavaScriptInIsolatedWorld(SWIAT_STRAZNIKA, [{ code: kod }]),
      new Promise((r) => setTimeout(() => r(false), 500))
    ]);
    return w === true;
  } catch { return false; }
}

async function sprawdzSchowek(wc, { przyWyjsciu = false } = {}) {
  if (!wc || wc.isDestroyed()) return;
  const k = kartaDla(wc);
  if (!k || k.nowa) return;
  const url = wc.getURL();
  if (!/^https?:/i.test(url) || nasza(url)) return;
  const tekst = await czytajSchowek();
  if (!tekst) return;
  const skrot = skrotTekstu(tekst);
  if (skrot === wlasnySchowek) return;
  // ten sam tekst z tej samej karty przed chwilą (kilka sygnałów jednego zapisu); przy wyjściu z okna: już oceniony
  if (sprawdzony && sprawdzony.skrot === skrot && (przyWyjsciu || (sprawdzony.kartaId === k.id && Date.now() - sprawdzony.czas < 5000))) return;
  sprawdzony = { skrot, kartaId: k.id, czas: Date.now() };
  const ocena = straznik.ocenPolecenie(tekst);
  if (!ocena) return;
  const host = hostZ(url);
  const widoczny = k.podejrzana === host ? false : await czyWidocznyNaStronie(wc, tekst);
  if (ocena.poziom === 'polecenie' && widoczny) return;
  const blokuj = !widoczny;
  if (blokuj) {
    if ((await skrotSchowka()) === skrot) { try { await clipboard.clear(); } catch { /* schowek zajęty */ } }
    sprawdzony = null; // strona może włożyć to samo jeszcze raz: znów wyczyścimy
  }
  ostrzez(k, { rodzaj: blokuj ? 'schowek-zablokowany' : 'schowek-uwaga', host, polecenie: tekst.slice(0, 400), opis: straznik.opisPowodu(ocena.powod) }, przyWyjsciu);
}

const NA_PASEK_OSTRZEZENIE = {
  'schowek-zablokowany': (o) => `Uwaga: ${o.host} po cichu skopiowała polecenie systemowe. LivePL wyczyściło schowek`,
  'schowek-uwaga': (o) => `${o.host}: skopiowane polecenie ${o.opis}`,
  weryfikacja: (o) => `Uwaga: ${o.host} każe wkleić polecenie do Win+R. To oszustwo`,
  hosting: (o) => `${o.host}: weryfikacja na darmowym hostingu, uważaj`
};

// Ostrzeżenie w okienku przy stronie (jak pytanie o kamerę) i na pasku wiadomości. Weryfikacje: raz na kartę
// i stronę. Schowek: okienko najwyżej co 15 s (strona może wkładać polecenie w kółko, czyścimy po cichu).
function ostrzez(k, dane, przyWyjsciu = false) {
  const teraz = Date.now();
  const klucz = dane.rodzaj + '|' + dane.host;
  k.ostrzezenia = k.ostrzezenia || new Map();
  const bylo = k.ostrzezenia.get(klucz);
  if (bylo && (!dane.rodzaj.startsWith('schowek') || teraz - bylo < 15000)) return;
  k.ostrzezenia.set(klucz, teraz);
  dodajWiadomosc(NA_PASEK_OSTRZEZENIE[dane.rodzaj](dane), { kartaId: k.id });
  if (przyWyjsciu && dane.rodzaj === 'schowek-zablokowany') {
    // użytkownik jest już w oknie Uruchom albo w PowerShellu: powiadomienie systemu
    try {
      const { Notification } = require('electron');
      if (Notification.isSupported()) {
        new Notification({
          title: 'LivePL wyczyściło schowek',
          body: `Strona ${dane.host} włożyła do schowka polecenie systemowe. Niczego nie wklejaj do Win+R ani PowerShella.`
        }).show();
      }
    } catch { /* bez powiadomienia */ }
  }
  czekajaceOstrzezenie = { kartaId: k.id, dane };
  pokazCzekajaceOstrzezenie();
}

function pokazCzekajaceOstrzezenie() {
  const c = czekajaceOstrzezenie;
  if (!c || !win || win.isDestroyed() || !win.isVisible() || win.isMinimized() || !win.isFocused()) return;
  if (c.kartaId !== aktywnaId) return; // pokaże się przy otwarciu tej karty
  czekajaceOstrzezenie = null;
  const k = karty.get(c.kartaId);
  if (!k) return;
  const b = k.widok.getBounds();
  pokazPanel('ostrzezenie', { lewo: b.x + 12, gora: b.y + 12 }, { ostrzezenie: { ...c.dane, kartaId: k.id, zwykla: !k.program } });
}

function akcjaOstrzezenia(nazwa) {
  const o = panelStan && panelStan.ostrzezenie;
  schowajPanel(true);
  if (nazwa === 'ostrzezenie-wyczysc') {
    try { clipboard.clear(); } catch { /* schowek zajęty */ }
    dodajWiadomosc('Wyczyszczono schowek');
  } else if (nazwa === 'ostrzezenie-zamknij' && o && karty.has(o.kartaId)) {
    zamknij(o.kartaId);
  }
}

ipcMain.on('strona:schowek', (e) => schowekOdStrony(e.sender));

// strona pokazuje instrukcję „Win+R, Ctrl+V, Enter” przy weryfikacji ('winr') albo „nie jestem robotem”
// ('hosting': ostrzegamy tylko na darmowych hostingach, src/straznik.js)
ipcMain.on('strona:weryfikacja', (e, rodzaj) => {
  const k = kartaDla(e.sender);
  if (!k || k.nowa) return;
  const url = e.sender.getURL();
  if (!/^https?:/i.test(url) || nasza(url)) return;
  const host = hostZ(url);
  if (rodzaj === 'winr') {
    k.podejrzana = host;
    ostrzez(k, { rodzaj: 'weryfikacja', host });
    // strona mogła już włożyć polecenie do schowka: sprawdzamy jeszcze raz, teraz jako podejrzaną
    if (Date.now() - (k.zapisDoSchowka || 0) < 60000) { sprawdzony = null; schowekOdStrony(e.sender); }
  } else if (rodzaj === 'hosting') {
    const hosting = straznik.darmowyHosting(host);
    if (hosting) ostrzez(k, { rodzaj: 'hosting', host, hosting });
  }
});

// powiadomienie strony (np. nowa wiadomość w poczcie, na Facebooku) trafia też na pasek wiadomości, a ikona
// karty miga. Nasze strony zawsze, inne tylko ze zgodą na powiadomienia (bez niej strona nie może ich pokazać).
ipcMain.on('strona:powiadomienie', (e, tytul, tresc) => {
  const k = kartaDla(e.sender);
  if (!k) return;
  const url = k.wc.getURL();
  if (!nasza(url) && zgoda(hostZ(url), 'powiadomienia', k) !== true) return;
  const opis = [tytul, tresc].map(x => String(x || '').trim()).filter(Boolean).join(', ');
  if (!opis) return;
  // ta sama treść z tej samej karty w ciągu 10 s to powtórzenie (np. dwa okna tej samej rozmowy)
  const teraz = Date.now();
  if (k.ostatniaTresc === opis && teraz - (ostatniePowiadomienie.get(k.id) || 0) < 10 * 1000) return;
  k.ostatniaTresc = opis;
  ostatniePowiadomienie.set(k.id, teraz);
  dodajWiadomosc(`${nazwaZrodla(k)}: ${opis}`, { kartaId: k.id });
  migaj(k);
});

// odznaka strony (navigator.setAppBadge, np. Outlook, Teams, Google Chat): liczba nowych wiadomości obok tytułu
ipcMain.on('strona:odznaka', (e, n) => {
  const k = kartaDla(e.sender);
  if (!k || !Number.isInteger(n) || n < 0 || n > 99999) return;
  k.odznaka = n;
  if (!k.nowa) policzNieprzeczytane(k, k.tytul);
  wyslijStan();
});

// strona startowa (nowa karta): „Dodaj stronę na pasek” bez otwierania menu
ipcMain.handle('nowa:dodaj', (e, adres, nazwa) => {
  const k = kartaDla(e.sender);
  let plik = '';
  try { plik = new URL(e.senderFrame ? e.senderFrame.url : '').pathname; } catch { /* zostaje pusty */ }
  if (!k || !k.nowa || !/\/ui\/nowa\.html$/i.test(plik)) return 'Dodawanie działa tylko na stronie nowej karty';
  return dodajStrone({ adres: String(adres || '').slice(0, 500), nazwa: String(nazwa || '').slice(0, 40) });
});

ipcMain.on('strona:pokaz', (e) => {
  const k = kartaDla(e.sender);
  if (!k) return;
  pokazOkno();
  aktywuj(k.id);
});

function naAdres(tekst) {
  const t = String(tekst || '').trim();
  if (!t) return null;
  if (/^(https?|file):\/\//i.test(t) || /^(about|mailto):/i.test(t)) return t;
  if (/^localhost(:\d+)?(\/|$)/i.test(t) || /^\d{1,3}(\.\d{1,3}){3}(:\d+)?(\/|$)/.test(t)) return 'http://' + t;
  if (!/\s/.test(t) && /^[^/]+\.[a-z]{2,}(:\d+)?(\/.*)?$/i.test(t)) return 'https://' + t;
  return 'https://www.google.com/search?q=' + encodeURIComponent(t);
}

function idzDo(tekst, wNowej) {
  const url = naAdres(tekst);
  if (!url) return;
  if (/^mailto:/i.test(url)) return napiszMail(url);
  const p = programStartowy(url);
  const k = karty.get(aktywnaId);
  if (p && (!k || k.nowa || k.program)) {
    if (k && k.nowa) zamknij(k.id);
    const kp = kartaProgramu(p);
    if (kp.blad) laduj(kp, p.adres);
    return przejdzDo(p.id);
  }
  // w zakładce programu wpisany obcy adres otwiera się obok, żeby program został na miejscu
  if (wNowej || !k || (k.program && !pasujeHost(hostZ(url), k.program.host))) {
    nowaKarta(url);
    return;
  }
  k.nowa = false;
  k.blad = null;
  laduj(k, url);
  k.wc.focus();
}

function ustawNakladke(dataUrl, opis) {
  if (!WIN || !win || win.isDestroyed()) return;
  if (!dataUrl) return win.setOverlayIcon(null, '');
  win.setOverlayIcon(nativeImage.createFromDataURL(dataUrl), opis || '');
}

// ---------------------------------------------------------------- menu Maca

// Na Macu menu na górze ekranu musi być: bez „Edycji” nie działają ⌘C, ⌘V i ⌘A w polach stron.
// Całe menu LivePL jest tutaj, jak w Safari i Chrome: górny pasek Maca i pasek okna to jeden program.
function menuMaca() {
  // Skróty, które już obsługuje skrot() (⌘T, ⌘W, ⌘R, ⌘L, ⌘F, ⌘P, ⌘J, ⌘1…, ⌘+/−/0, ⇧⌘I), menu tylko pokazuje
  // (registerAccelerator: false), żeby nie działały podwójnie. Pozostałe (⌘[, ⌘], ⌘G, ⇧⌘[, ⇧⌘], ⌘,) działają przez menu.
  const pokaz = (accelerator) => ({ accelerator, registerAccelerator: false });
  const akt = () => karty.get(aktywnaId);
  const doOkna = (fn) => () => { pokazOkno(); fn(); };
  const panelNaSrodku = (rodzaj) => doOkna(() => pokazPanel(rodzaj, { srodek: true }));
  const lista = kolejnosc();
  const programyMenu = programy.filter(widoczny).map((p) => {
    const ile = (karty.get(p.id) || {}).licznik || 0;
    const nr = lista.indexOf(p.id);
    return {
      label: ile ? `${p.nazwa} (${ile})` : p.nazwa,
      type: 'checkbox',
      checked: aktywnaId === p.id,
      ...(nr >= 0 && nr < 8 ? pokaz('Command+' + (nr + 1)) : {}),
      click: doOkna(() => przejdzDo(p.id))
    };
  });
  return Menu.buildFromTemplate([
    {
      label: 'LivePL',
      submenu: [
        { label: 'O programie LivePL', click: panelNaSrodku('o-programie') },
        { label: 'Sprawdź aktualizacje', click: panelNaSrodku('aktualizacja') },
        { type: 'separator' },
        { label: 'Ustawienia…', accelerator: 'Command+,', click: panelNaSrodku('ustawienia') },
        { label: 'Wtyczki…', click: doOkna(oknoWtyczek) },
        { type: 'separator' },
        { role: 'services', label: 'Usługi' },
        { type: 'separator' },
        { role: 'hide', label: 'Ukryj LivePL' },
        { role: 'hideOthers', label: 'Ukryj pozostałe' },
        { role: 'unhide', label: 'Pokaż wszystkie' },
        { type: 'separator' },
        { label: 'Zakończ LivePL', accelerator: 'Command+Q', click: zakoncz }
      ]
    },
    {
      label: 'Plik',
      submenu: [
        { label: 'Nowa karta', ...pokaz('Command+T'), click: doOkna(() => nowaKarta(null)) },
        { label: 'Przywróć zamkniętą kartę', ...pokaz('Command+Shift+T'), click: doOkna(otworzZamknieta) },
        { label: 'Otwórz adres…', ...pokaz('Command+L'), click: doOkna(() => { win.webContents.focus(); wyslij('fokus-adres', adresAktywnej()); }) },
        { type: 'separator' },
        { label: 'Zamknij kartę', ...pokaz('Command+W'), click: () => { const k = akt(); if (k && !k.program) zamknij(k.id); } },
        { type: 'separator' },
        { label: 'Drukuj…', ...pokaz('Command+P'), click: () => { const k = akt(); if (k) drukuj(k.wc); } }
      ]
    },
    {
      label: 'Edycja',
      submenu: [
        { role: 'undo', label: 'Cofnij' },
        { role: 'redo', label: 'Przywróć' },
        { type: 'separator' },
        { role: 'cut', label: 'Wytnij' },
        { role: 'copy', label: 'Kopiuj' },
        { role: 'paste', label: 'Wklej' },
        { role: 'pasteAndMatchStyle', label: 'Wklej i dopasuj styl' },
        { role: 'delete', label: 'Usuń' },
        { role: 'selectAll', label: 'Zaznacz wszystko' },
        { type: 'separator' },
        { label: 'Znajdź na stronie…', ...pokaz('Command+F'), click: doOkna(() => { win.webContents.focus(); wyslij('szukaj-otworz'); }) },
        { label: 'Znajdź następne', accelerator: 'Command+G', click: doOkna(() => { win.webContents.focus(); wyslij('szukaj-otworz', { dalej: true, wstecz: false }); }) },
        { label: 'Znajdź poprzednie', accelerator: 'Command+Shift+G', click: doOkna(() => { win.webContents.focus(); wyslij('szukaj-otworz', { dalej: true, wstecz: true }); }) }
      ]
    },
    {
      label: 'Widok',
      submenu: [
        { label: 'Odśwież stronę', ...pokaz('Command+R'), click: () => odswiez(akt(), false) },
        { label: 'Odśwież bez pamięci podręcznej', ...pokaz('Command+Shift+R'), click: () => odswiez(akt(), true) },
        { type: 'separator' },
        { label: 'Powiększ', ...pokaz('Command+Plus'), click: () => zmienPowiekszenie(akt(), 1) },
        { label: 'Pomniejsz', ...pokaz('Command+-'), click: () => zmienPowiekszenie(akt(), -1) },
        { label: 'Rzeczywisty rozmiar', ...pokaz('Command+0'), click: () => zmienPowiekszenie(akt(), 0) },
        { type: 'separator' },
        { role: 'togglefullscreen', label: 'Pełny ekran' },
        { type: 'separator' },
        { label: 'Narzędzia programisty', ...pokaz('Command+Shift+I'), click: () => { const k = akt(); if (k) k.wc.openDevTools({ mode: 'detach' }); } }
      ]
    },
    {
      label: 'Historia',
      submenu: [
        { label: 'Wstecz', accelerator: 'Command+[', click: () => { const k = akt(); if (k) k.wc.navigationHistory.goBack(); } },
        { label: 'Dalej', accelerator: 'Command+]', click: () => { const k = akt(); if (k) k.wc.navigationHistory.goForward(); } },
        { type: 'separator' },
        { label: 'Pokaż folder Pobrane', ...pokaz('Command+J'), click: otworzFolderPobranych }
      ]
    },
    {
      label: 'Programy',
      submenu: [
        ...programyMenu,
        { type: 'separator' },
        { label: 'Następna karta', accelerator: 'Command+Shift+]', click: () => przelacz(1) },
        { label: 'Poprzednia karta', accelerator: 'Command+Shift+[', click: () => przelacz(-1) }
      ]
    },
    {
      label: 'Okno',
      role: 'windowMenu',
      submenu: [
        { role: 'minimize', label: 'Minimalizuj' },
        { role: 'zoom', label: 'Powiększ okno' },
        { type: 'separator' },
        { label: 'LivePL', click: pokazOkno },
        { role: 'front', label: 'Wszystko na wierzch' }
      ]
    },
    {
      label: 'Pomoc',
      role: 'help',
      submenu: [
        { label: 'LivePL w internecie', click: doOkna(() => nowaKarta('https://app.livepl.eu/')) }
      ]
    }
  ]);
}

// ---------------------------------------------------------------- start

app.on('second-instance', pokazOkno);
app.on('activate', pokazOkno);
app.on('before-quit', () => {
  wychodzimy = true;
  zapiszUstawieniaTeraz();
});

app.on('web-contents-created', (e, wc) => {
  wc.on('will-attach-webview', ev => ev.preventDefault());
});

app.whenReady().then(() => {
  wczytajUstawienia();
  zapisaneZgody(); // zgody na powiadomienia z 0.1.23–0.1.25 przechodzą do Uprawnień stron
  zastosujMotyw();
  // po uśpieniu komputera od razu sprawdzamy, czy nie minął wschód albo zachód słońca
  require('electron').powerMonitor.on('resume', odswiezMotyw);
  const wszystkieProgramy = wczytajProgramy();
  programyPodstawowe = wszystkieProgramy.filter(p => !p.ukryty);
  programyUkryte = wszystkieProgramy.filter(p => p.ukryty);
  zaufaneHosty = [...new Set(wszystkieProgramy.map(p => p.host))];
  zbudujProgramy();

  // Linux z pliku AppImage: wpis w menu programów i typ pliku wtyczki (pakiet .deb ma je z instalacji)
  linux.integrujAppImage();

  // YubiKey włożony: na pasku pojawia się Urząd (cert.livepl.eu); wyjęty: znika (chyba że karta jest otwarta)
  yubikey.obserwuj((jest) => {
    yubikeyObecny = jest;
    wyslijStan();
  });
  app.on('will-quit', () => yubikey.zatrzymaj());

  // bez dopisku „Electron”, żeby strony traktowały nas jak zwykłego Chrome
  app.userAgentFallback = app.userAgentFallback.replace(/\s*Electron\/\S+/, '');

  const ses = session.fromPartition(PARTYCJA);
  try { ses.setSpellCheckerLanguages(['pl', 'en-US']); } catch { /* słowniki dociągną się później */ }
  // tłumacz stron: osobny skrypt w odizolowanym świecie każdej strony (obok preload-strona.js)
  ses.registerPreloadScript({ type: 'frame', id: 'livepl-tlumacz', filePath: path.join(__dirname, 'preload-tlumacz.js') });
  uprawnienia(ses);
  urzadzeniaStron(ses);
  // zainstalowane dodatki LivePL (np. Rozszerzenia Chrome): tylko te, które ktoś sam dograł, z poprawnym podpisem
  dodatki.start({ sesja: ses, livepl: pomocnikDodatkow() }).then(() => {
    if (!skalaOdDodatku && skalaUI !== 1) ustawSkaleUI(1, false); // wtyczki już nie ma: LivePL w zwykłym rozmiarze
    wyslijStan();
  });
  obslugaPobierania(ses);
  naszeCA.wlacz(ses);
  // błąd certyfikatu: domyślnie blokada; wejście mimo to tylko po świadomej decyzji na stronie błędu
  wyjatki.uruchom({ ustawienia: () => ustawienia, zapiszUstawienia, sesja: () => ses });
  app.on('certificate-error', wyjatki.bladCertyfikatu);
  bezpiecznyDns.zastosuj(ustawienia);

  Menu.setApplicationMenu(MAC ? menuMaca() : null);
  ikonyWedlugTrybuOdRazu();
  utworzOkno();
  // proces grafiki padł: jeśli sam nie wróci, okno byłoby szare (zob. sekcja „samonaprawa szarego okna”)
  app.on('child-process-gone', (e, d) => {
    if (d.type === 'GPU' && d.reason !== 'clean-exit') zaplanujSprawdzenieGrafiki();
  });
  pilnujGrafiki();
  if (ustawienia.samonaprawaKomunikat) {
    delete ustawienia.samonaprawaKomunikat;
    zapiszUstawienia();
    dodajWiadomosc('LivePL uruchomił się ponownie, bo przestał wyświetlać obraz. Karty wróciły.');
  }
  utworzZasobnik();
  odswiezSkrot();
  utworzPanel();
  // ikonki przypiętych stron jako obrazki (zob. zapamietajIkonke), w tle po starcie
  setTimeout(() => { uzupelnijIkonki().catch(() => {}); }, 10000);

  // aktualizacje: kilka sekund po włączeniu, potem co 4 godziny (jeśli włączone). Nowa wersja:
  // okienko „Jest nowa wersja. Pobrać?”; po pobraniu „Uruchomić ponownie?”. Bez zgody nic się nie pobiera.
  const zaproponowano = new Set();
  // wtyczki LivePL: zapisana lista od razu, nowa z serwera chwilę po starcie i co 4 godziny (jak aktualizacje)
  wtyczki.start({
    czyWlaczona: (id) => (ustawienia.wtyczki || {})[id],
    sluchacz: () => { if (panelStan) wyslijDoPanelu(); }
  });
  setTimeout(() => wtyczki.sprawdz(), 8000);
  setInterval(() => wtyczki.sprawdz(), 4 * 60 * 60 * 1000);
  aktualizacje.start((s) => {
    if ((s.stan === 'dostepna' || s.stan === 'gotowa') && !zaproponowano.has(s.stan + s.wersja)) {
      zaproponowano.add(s.stan + s.wersja);
      zaproponujAktualizacje(s);
    }
    wyslijStan();
    if (panelStan) wyslijDoPanelu();
  });
  const sprawdzAuto = () => { if (ustawienia.autoAktualizacje !== false) aktualizacje.sprawdz(); };
  setTimeout(sprawdzAuto, 6000);
  setInterval(sprawdzAuto, 4 * 60 * 60 * 1000);
  // co minutę: karty nieużywane od pół godziny oddają pamięć (usypiajNieuzywane)
  setInterval(usypiajNieuzywane, 60 * 1000);

  // po starcie najwyżej jedno okienko (po „Nie teraz” każde wraca dopiero po dobie):
  // 1. „Zarejestruj tę przeglądarkę” — jednym przyciskiem; przy okazji instaluje certyfikat urzędu,
  //    jeśli Windows go jeszcze nie ma. Rejestracja nie czeka już na ten certyfikat.
  //    Komputer zarejestrowany wcześniej (certyfikat z numerem w Windows) wraca do swojej rejestracji sam.
  // 2. gdy przeglądarka jest zarejestrowana, a Windows nie ufa urzędowi: „Zainstaluj certyfikat urzędu”
  const DOBA = 24 * 60 * 60 * 1000;
  const okienkoPoStarcie = (rodzaj, tekst) => {
    if (panelStan || !win || win.isDestroyed() || !win.isVisible()) {
      dodajWiadomosc(tekst, { akcja: rodzaj });
      return;
    }
    pokazPanel(rodzaj, { srodek: true });
  };
  if (WIN) setTimeout(async () => {
    try {
      const s = await zaufanie.stan().catch(() => null);
      if (urzadzenie.ostatniStan().stan === 'brak') {
        if (await urzadzenie.odzyskaj().catch(() => false)) {
          dodajWiadomosc('Przywrócono wcześniejszą rejestrację tej przeglądarki w urzędzie LivePL', {}, 60 * 1000);
          urzadzenie.raport(true).catch(() => {});
          return;
        }
        if (Date.now() - (ustawienia.urzadzeniePozniej || 0) >= DOBA) {
          okienkoPoStarcie('urzadzenie', 'Zarejestruj tę przeglądarkę w urzędzie LivePL. Kliknij, żeby zacząć');
        }
        return;
      }
      if (s && !s.zaufany && Date.now() - (ustawienia.zaufaniePozniej || 0) >= DOBA) {
        okienkoPoStarcie('zaufanie', 'Windows nie zna jeszcze urzędu LivePL. Kliknij, żeby zainstalować jego certyfikat');
      }
    } catch { /* bez okienek przy tym starcie */ }
  }, 2500);

  // wniosek wysłany: sprawdzamy, czy urząd go zatwierdził (po starcie i co 15 minut)
  setTimeout(() => sprawdzUrzadzenie(false), 8000);
  setInterval(() => sprawdzUrzadzenie(false), 15 * 60 * 1000);

  // po włączeniu strona startowa (nowa karta); Poczta ładuje się w tle, żeby działały powiadomienia
  for (const p of programy) if (p.przyStarcie) kartaProgramu(p);
  if (!przywrocSesje()) nowaKarta(null);
  // przypięte komunikatory i poczty (Messenger, WhatsApp, Gmail…): w tle, po kolei, żeby liczyły nowe wiadomości
  setTimeout(wczytajKomunikatory, 4000);

  // dostęp dla AI (domyślnie wyłączony): moduł dostaje tylko to, czego potrzebuje do kart
  dostepAI.uruchom({
    ustawienia: () => ustawienia,
    zapiszUstawienia,
    userData: () => app.getPath('userData'),
    okno: () => win,
    karty: () => karty,
    dodatkowe: () => dodatkowe,
    aktywnaId: () => aktywnaId,
    programy: () => programy,
    wszystkieProgramy: () => [...programy, ...programyUkryte],
    aktywuj, przejdzDo, nowaKarta, zamknij, laduj, dodajWiadomosc, wyslijStan, folderPobranych
  });

  // tłumacz stron: w komputerze (Mozilla) domyślnie, DeepL tylko po włączeniu w ustawieniach
  tlumacz.uruchom({
    ustawienia: () => ustawienia,
    zapiszUstawienia,
    wszystkieProgramy: () => [...programy, ...programyUkryte],
    nasza,
    kartaDla,
    dodajWiadomosc,
    usunWiadomosc,
    wyslijStan,
    wyslijDoPanelu,
    pokazPanel,
    pokazPanelTlumacza: () => pokazPanel('tlumacz', { srodek: true }),
    panelTlumacza: () => !!(panelStan && panelStan.rodzaj === 'tlumacz')
  }, ipcMain);
});
