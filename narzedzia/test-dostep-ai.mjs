// Test limitów czasu w dostępie dla AI: node narzedzia/test-dostep-ai.mjs
// Prawdziwy most MCP (src/ai-most.js) rozmawia z prawdziwym src/dostep-ai.js przez potok (Windows) albo gniazdo.
// Karty są udawane: „konsola” nie odpowiada wcale, jak Konsola Google Play w zasłoniętym oknie 16.12.2026.
// Bez Electrona i bez okien: trwa kilka sekund.
import { createRequire } from 'module';
import { spawn } from 'child_process';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';

const require = createRequire(import.meta.url);
const tu = path.dirname(fileURLToPath(import.meta.url));
const ai = require('../src/dostep-ai.js');

let bledy = 0;
const sprawdz = (w, opis) => { console.log((w ? 'OK   ' : 'BŁĄD ') + opis); if (!w) bledy++; };
const spij = (ms) => new Promise(r => setTimeout(r, ms));
const nigdy = () => new Promise(() => {});

// ---------------------------------------------------------------- udawany LivePL

const dane = fs.mkdtempSync(path.join(os.tmpdir(), 'livepl-ai-test-'));
const ustawienia = { ai: 'pelny' };
const zdarzenia = []; // myszka i klawiatura: { karta, typ }
const pobrania = []; // save_image: { url, opcje }
const JPG = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);
const PNG = Buffer.concat([Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'), Buffer.from([0, 0, 0, 13])]);
const odpowiedzi = {
  'https://cdn.example/foto.jpg': { dane: JPG, typ: 'image/jpeg' },
  'https://cdn.example/bez-typu': { dane: PNG, typ: 'application/octet-stream' },
  'https://cdn.example/strona.html': { dane: Buffer.from('<html>'), typ: 'text/html' }
};
const obrazki = { ok: 'https://cdn.example/foto.jpg', png: 'https://cdn.example/bez-typu', html: 'https://cdn.example/strona.html', data: 'data:image/png;base64,' + PNG.toString('base64'), plik: 'file:///C:/Windows/win.ini' };

function strona(id, { kod = 'ok', zrzut = 'ok', wpisywanie = 'ok', opoznienie = 0 } = {}) {
  const wc = {
    isDestroyed: () => false,
    isLoading: () => false,
    getURL: () => `https://${id}.example/`,
    getTitle: () => id,
    getZoomFactor: () => 1,
    focus() {},
    executeJavaScriptInIsolatedWorld(swiat, [{ code }]) {
      if (kod === 'wisi') return nigdy();
      const wynik = code.includes('stronaTekst') ? { naglowek: '', tekst: `Tekst strony ${id}`, przyciete: false }
        : code.includes('stronaPunkt') ? { x: 10, y: 20, opis: '[ref_1] button "Wyślij"', haslo: false }
        : code.includes('stronaFokus') ? { opis: '[ref_2] textbox "Opis"' }
        : code.includes('stronaCzyHaslo') ? false
        : code.includes('stronaObrazek') ? (code.includes('"ref_9"') ? { blad: 'nieaktualny' } : code.includes('"ref_8"') ? { adres: '', opis: '', naEkranie: '10×10', strona: '' }
          : { adres: obrazki[id] || '', opis: 'Zdjęcie: Jan/Kowalski', naturalne: '960×960', naEkranie: '320×320', strona: `https://${id}.example/` })
        : {};
      return opoznienie ? spij(opoznienie).then(() => wynik) : Promise.resolve(wynik);
    },
    session: {
      fetch(url, opcje) {
        pobrania.push({ url, opcje });
        const o = odpowiedzi[url];
        if (!o) return Promise.resolve(new Response('brak', { status: 404 }));
        return Promise.resolve(new Response(o.dane, { status: 200, headers: o.typ ? { 'content-type': o.typ } : {} }));
      }
    },
    sendInputEvent(e) { zdarzenia.push({ karta: id, typ: e.type }); },
    insertText() { zdarzenia.push({ karta: id, typ: 'insertText' }); return wpisywanie === 'wisi' ? nigdy() : Promise.resolve(); },
    capturePage() {
      if (zrzut === 'wisi') return nigdy();
      return Promise.resolve({ isEmpty: () => false, getSize: () => ({ width: 100, height: 50 }), toJPEG: () => Buffer.from('jpg') });
    }
  };
  return { id, tytul: id, adres: `https://${id}.example/`, wc, widok: { getBounds: () => ({ width: 100, height: 50 }) } };
}

const karty = new Map([
  ['ok', strona('ok')],
  ['konsola', strona('konsola', { kod: 'wisi' })],
  ['zrzut', strona('zrzut', { zrzut: 'wisi' })],
  ['pisanie', strona('pisanie', { wpisywanie: 'wisi' })],
  ['pozno', strona('pozno', { opoznienie: 900 })],
  ['png', strona('png')], ['html', strona('html')], ['data', strona('data')], ['plik', strona('plik')]
]);
let aktywna = 'ok';

const L = {
  ustawienia: () => ustawienia,
  zapiszUstawienia() {},
  userData: () => dane,
  okno: () => ({ isDestroyed: () => false, isVisible: () => true, isMinimized: () => false }),
  karty: () => karty,
  dodatkowe: () => [...karty.keys()],
  aktywnaId: () => aktywna,
  programy: () => [],
  wszystkieProgramy: () => [],
  aktywuj(id) { aktywna = id; },
  przejdzDo(id) { aktywna = id; },
  nowaKarta() { throw new Error('nie w tym teście'); },
  zamknij() {},
  laduj() {},
  dodajWiadomosc() {},
  wyslijStan() {},
  folderPobranych: () => dane
};

// krótkie limity, żeby test trwał sekundy, a nie minuty
Object.assign(ai.LIMITY, { narzedzie: 5000, strona: 500, zrzut: 500 });
ai.uruchom(L);
for (let i = 0; i < 50 && !fs.existsSync(path.join(dane, 'dostep-ai.json')); i++) await spij(100);
sprawdz(fs.existsSync(path.join(dane, 'dostep-ai.json')), 'dostęp dla AI włączony (plik dostep-ai.json)');

// ---------------------------------------------------------------- prawdziwy most MCP

const most = spawn(process.execPath, [path.join(tu, '..', 'src', 'ai-most.js')], {
  env: { ...process.env, LIVEPL_DANE: dane },
  stdio: ['pipe', 'pipe', 'inherit']
});
let bufor = '';
let nr = 0;
const czekaja = new Map();
most.stdout.setEncoding('utf8');
most.stdout.on('data', (d) => {
  bufor += d;
  let i;
  while ((i = bufor.indexOf('\n')) >= 0) {
    const m = JSON.parse(bufor.slice(0, i));
    bufor = bufor.slice(i + 1);
    const c = czekaja.get(m.id);
    if (c) { czekaja.delete(m.id); c(m); }
  }
});
function rpc(method, params) {
  const id = ++nr;
  const start = Date.now();
  most.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
  return new Promise(ok => czekaja.set(id, m => ok({ ...(m.result || {}), ms: Date.now() - start, kiedy: Date.now() })));
}
const narzedzie = (name, args = {}) => rpc('tools/call', { name, arguments: args });
const tekst = (w) => (w.content || []).map(c => c.text || '').join('\n');
const zdarzeniaKarty = (id) => zdarzenia.filter(z => z.karta === id).map(z => z.typ);

await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } });

// ---------------------------------------------------------------- 1. zwykła strona

let w = await narzedzie('get_page_text', { tab_id: 'ok' });
sprawdz(!w.isError && tekst(w).includes('Tekst strony ok'), 'get_page_text na zwykłej stronie działa jak dotąd');

// ---------------------------------------------------------------- 2. strona nie odpowiada: limit, list_tabs od razu, kolejka idzie dalej

const czytanie = narzedzie('get_page_text', { tab_id: 'konsola' });
await spij(50);
const lista = await narzedzie('list_tabs');
sprawdz(!lista.isError && lista.ms < 400, `list_tabs odpowiada od razu, choć get_page_text czeka na stronę (${lista.ms} ms)`);
sprawdz(tekst(lista).includes('Still working on: get_page_text (tab konsola'), 'list_tabs mówi, na co LivePL czeka');
w = await czytanie;
sprawdz(w.isError && /did not respond within \d+ s/.test(tekst(w)), `zawieszona strona: get_page_text kończy się błędem po limicie (${w.ms} ms)`);
sprawdz(w.ms >= 450 && w.ms < 3000, 'błąd przychodzi po limicie strony, nie wcześniej i nie po 90 s');
sprawdz(lista.kiedy < w.kiedy, 'odpowiedź list_tabs przyszła przed odpowiedzią zawieszonego polecenia');

w = await narzedzie('get_page_text', { tab_id: 'ok' });
sprawdz(!w.isError && tekst(w).includes('Tekst strony ok'), 'kolejka idzie dalej: następne polecenie działa');

w = await narzedzie('get_page_text', { tab_id: 'konsola' });
sprawdz(w.isError && /still not responding/.test(tekst(w)) && w.ms < 400, `ta sama zawieszona strona: błąd od razu, bez czekania (${w.ms} ms)`);

w = await narzedzie('click', { tab_id: 'konsola', ref: 'ref_1' });
sprawdz(w.isError && zdarzeniaKarty('konsola').length === 0, 'kliknięcie w zawieszonej stronie: błąd i żadnego kliknięcia');

// ---------------------------------------------------------------- 3. zrzut ekranu i wpisywanie

aktywna = 'zrzut';
w = await narzedzie('screenshot', { tab_id: 'zrzut' });
sprawdz(w.isError && /screenshot did not arrive/.test(tekst(w)) && w.ms < 3000, `capturePage nie wraca: zrzut kończy się błędem po limicie (${w.ms} ms)`);

w = await narzedzie('type', { tab_id: 'pisanie', ref: 'ref_2', text: 'abc', submit: true });
sprawdz(w.isError && /did not respond/.test(tekst(w)) && w.ms < 3000, `insertText nie wraca: type kończy się błędem po limicie (${w.ms} ms)`);
sprawdz(!zdarzeniaKarty('pisanie').includes('keyDown'), 'po zawieszonym wpisywaniu nie ma Enter (submit)');

// ---------------------------------------------------------------- 4. limit całego polecenia: nic nie kliknie po czasie

Object.assign(ai.LIMITY, { narzedzie: 400, strona: 3000 });
w = await narzedzie('click', { tab_id: 'pozno', ref: 'ref_1' });
sprawdz(w.isError && /stopped "click" after/.test(tekst(w)) && w.ms < 2000, `limit całego polecenia: click kończy się błędem (${w.ms} ms)`);
await spij(1200); // strona „pozno” odpowiada po 900 ms
sprawdz(zdarzeniaKarty('pozno').length === 0, 'strona odpowiedziała po limicie, ale LivePL już nie kliknął');
w = await narzedzie('list_tabs');
sprawdz(!w.isError && !tekst(w).includes('Still working on'), 'po limicie nic nie wisi w toku');
w = await narzedzie('get_page_text', { tab_id: 'ok' });
sprawdz(!w.isError, 'kolejka działa dalej po limicie całego polecenia');

// zwykłe kliknięcie bez limitów dalej klika
Object.assign(ai.LIMITY, { narzedzie: 5000, strona: 3000 });
w = await narzedzie('click', { tab_id: 'pozno', ref: 'ref_1' });
sprawdz(!w.isError && zdarzeniaKarty('pozno').includes('mouseDown'), 'kliknięcie w wolnej, ale odpowiadającej stronie działa');

// ---------------------------------------------------------------- 5. save_image

const folderAI = path.join(dane, 'LivePL AI');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5', file_name: 'jan-kowalski.jpg', folder: 'Redakcja' });
const zapisany = path.join(folderAI, 'Redakcja', 'jan-kowalski.jpg');
sprawdz(!w.isError && fs.existsSync(zapisany) && fs.readFileSync(zapisany).equals(JPG), 'save_image zapisuje obrazek w Pobrane\\LivePL AI\\Redakcja');
sprawdz(tekst(w).includes(zapisany) && tekst(w).includes('960×960'), 'save_image podaje ścieżkę i wymiary');
sprawdz(pobrania.at(-1).opcje.credentials === 'include', 'obrazek pobierany sesją karty z ciasteczkami (credentials: include)');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5', file_name: 'jan-kowalski', folder: 'Redakcja' });
sprawdz(!w.isError && fs.existsSync(path.join(folderAI, 'Redakcja', 'jan-kowalski (2).jpg')) && fs.readFileSync(zapisany).equals(JPG), 'ta sama nazwa: nowy plik z numerem, stary nietknięty');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5', file_name: '..\\..\\zly', folder: '..' });
sprawdz(w.isError && /folder name/.test(tekst(w)), 'folder „..” odrzucony');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5', file_name: '..\\..\\Windows\\zly' });
sprawdz(!w.isError && fs.existsSync(path.join(folderAI, 'Windows zly.jpg')), 'ścieżka w nazwie pliku nie wychodzi poza folder LivePL AI');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5' });
sprawdz(!w.isError && fs.existsSync(path.join(folderAI, 'Zdjęcie Jan Kowalski.jpg')), 'bez file_name: nazwa z opisu obrazka');
w = await narzedzie('save_image', { tab_id: 'png', ref: 'ref_5', file_name: 'logo' });
sprawdz(!w.isError && fs.existsSync(path.join(folderAI, 'logo.png')), 'typ rozpoznany po bajtach, gdy serwer podał octet-stream');
w = await narzedzie('save_image', { tab_id: 'data', ref: 'ref_5', file_name: 'z-data' });
sprawdz(!w.isError && fs.readFileSync(path.join(folderAI, 'z-data.png')).equals(PNG), 'obrazek data: zapisany bez pobierania');
const ilePobran = pobrania.length;
w = await narzedzie('save_image', { tab_id: 'html', ref: 'ref_5', file_name: 'nie-obrazek' });
sprawdz(w.isError && /not an image/.test(tekst(w)) && !fs.existsSync(path.join(folderAI, 'nie-obrazek.html')), 'strona HTML zamiast obrazka: błąd, nic nie zapisane');
w = await narzedzie('save_image', { tab_id: 'plik', ref: 'ref_5', file_name: 'win' });
sprawdz(w.isError && /only http, https and data/.test(tekst(w)) && pobrania.length === ilePobran + 1, 'adres file:// odrzucony bez pobierania');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_9' });
sprawdz(w.isError && /no longer on the page/.test(tekst(w)), 'nieaktualny ref: czytelny błąd');
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_8' });
sprawdz(w.isError && /There is no image/.test(tekst(w)), 'element bez obrazka: czytelny błąd');
ustawienia.ai = 'czytanie';
w = await narzedzie('save_image', { tab_id: 'ok', ref: 'ref_5', file_name: 'czytanie' });
sprawdz(w.isError && !fs.existsSync(path.join(folderAI, 'czytanie.jpg')), 'poziom „Tylko czytanie”: save_image niedozwolone');
ustawienia.ai = 'pelny';

// ---------------------------------------------------------------- koniec

most.stdin.end();
most.kill();
ai.ustawPoziom('wylaczony');
try { fs.rmSync(dane, { recursive: true, force: true }); } catch { /* Windows: potok jeszcze zamykany */ }
console.log(bledy ? `\n${bledy} błędów` : '\nWszystko OK');
process.exit(bledy ? 1 : 0);
