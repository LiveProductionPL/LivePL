// Test zawieszonej strony w prawdziwym LivePL (Electron): node narzedzia/test-dostep-ai-electron.mjs
// Tylko na GitHubie (workflow testy.yml), nie na komputerze Karola: uruchamia cały LivePL z osobnym folderem danych.
// Strona „zawieszona” po 3 s zajmuje procesor na 80 s, więc kod w stronie (executeJavaScriptInIsolatedWorld)
// nie wraca, jak 16.12.2026 przy Konsoli Google Play. Sprawdza, że get_page_text kończy się błędem po limicie
// (20 s), list_tabs odpowiada od razu, a inne karty dalej działają.
import { createRequire } from 'module';
import { spawn } from 'child_process';
import http from 'http';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';

const require = createRequire(import.meta.url);
const repo = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const electron = require('electron'); // w zwykłym Node: ścieżka do programu Electron
const wyniki = process.env.LIVEPL_TEST_WYNIKI || path.join(repo, 'wydanie', 'test-ai');
fs.mkdirSync(wyniki, { recursive: true });
const dziennik = fs.createWriteStream(path.join(wyniki, 'livepl.txt'));

let bledy = 0;
const sprawdz = (w, opis) => { console.log((w ? 'OK   ' : 'BŁĄD ') + opis); if (!w) bledy++; };
const spij = (ms) => new Promise(r => setTimeout(r, ms));

// ---------------------------------------------------------------- strony testowe

const STRONY = {
  '/wolna.html': '<!doctype html><title>Wolna</title><main><p>Ta strona odpowiada od razu.</p></main>',
  '/zawieszona.html': '<!doctype html><title>Zawieszona</title><main><p>Za chwilę zajmę procesor.</p></main>' +
    '<script>setTimeout(() => { const t = Date.now(); while (Date.now() - t < 80000) {} }, 3000);</script>'
};
const serwer = http.createServer((q, o) => {
  const s = STRONY[q.url];
  o.writeHead(s ? 200 : 404, { 'content-type': 'text/html; charset=utf-8' });
  o.end(s || 'brak');
});
await new Promise(r => serwer.listen(0, r));
const port = serwer.address().port;
// dwie różne domeny (127.0.0.1 i localhost), więc dwa osobne procesy stron
const WOLNA = `http://127.0.0.1:${port}/wolna.html`;
const ZAWIESZONA = `http://localhost:${port}/zawieszona.html`;

// ---------------------------------------------------------------- LivePL z osobnym folderem danych

const dane = fs.mkdtempSync(path.join(os.tmpdir(), 'livepl-ai-e2e-'));
const teraz = Date.now();
fs.writeFileSync(path.join(dane, 'ustawienia.json'), JSON.stringify({
  ai: 'pelny', autoAktualizacje: false, chowajDoZasobnika: false,
  urzadzeniePozniej: teraz, zaufaniePozniej: teraz
}));
const livepl = spawn(electron, ['.'], { cwd: repo, env: { ...process.env, LIVEPL_DANE: dane }, stdio: ['ignore', 'pipe', 'pipe'] });
livepl.stdout.pipe(dziennik);
livepl.stderr.pipe(dziennik);
let koniecLivePL = null;
livepl.on('exit', (kod) => { koniecLivePL = kod; });

const plik = path.join(dane, 'dostep-ai.json');
for (let i = 0; i < 120 && !fs.existsSync(plik) && koniecLivePL === null; i++) await spij(500);
sprawdz(fs.existsSync(plik), 'LivePL wystartował z dostępem dla AI');
let most = null;
if (!fs.existsSync(plik)) { zakoncz(); await new Promise(() => {}); }

// ---------------------------------------------------------------- most MCP jak w Claude (LivePL.exe ai-most.js)

most = spawn(electron, [path.join(repo, 'src', 'ai-most.js')], {
  env: { ...process.env, ELECTRON_RUN_AS_NODE: '1', LIVEPL_DANE: dane },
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
const tekst = (w) => (w.content || []).filter(c => c.type === 'text').map(c => c.text).join('\n');
const pokaz = (w) => console.log(`      ${w.ms} ms${w.isError ? ' (błąd)' : ''}: ${tekst(w).split('\n').slice(0, 3).join(' | ').slice(0, 300)}`);

await rpc('initialize', { protocolVersion: '2025-06-18', capabilities: {}, clientInfo: { name: 'test', version: '1' } });

let w = await narzedzie('open_tab', { url: WOLNA });
pokaz(w);
const wolna = (tekst(w).match(/Tab (\S+):/) || [])[1];
sprawdz(!w.isError && wolna, 'otwarta zwykła strona');

w = await narzedzie('open_tab', { url: ZAWIESZONA });
pokaz(w);
const zawieszona = (tekst(w).match(/Tab (\S+):/) || [])[1];
sprawdz(!w.isError && zawieszona, 'otwarta strona, która za chwilę zajmie procesor');
await spij(5000); // pętla w stronie już trwa

// ---------------------------------------------------------------- zawieszona strona

const czytanie = narzedzie('get_page_text', { tab_id: zawieszona });
await spij(1000);
const lista = await narzedzie('list_tabs');
pokaz(lista);
sprawdz(!lista.isError && lista.ms < 3000, `list_tabs odpowiada od razu, choć get_page_text czeka na stronę (${lista.ms} ms)`);
sprawdz(tekst(lista).includes(`Still working on: get_page_text (tab ${zawieszona}`), 'list_tabs mówi, na co LivePL czeka');
w = await czytanie;
pokaz(w);
sprawdz(w.isError && /did not respond within 20 s/.test(tekst(w)), 'get_page_text w zawieszonej stronie kończy się czytelnym błędem');
sprawdz(w.ms >= 19000 && w.ms < 30000, `błąd po limicie 20 s, nie po 90 s mostu (${w.ms} ms)`);

w = await narzedzie('get_page_text', { tab_id: wolna });
pokaz(w);
sprawdz(!w.isError && tekst(w).includes('Ta strona odpowiada od razu.'), 'kolejka idzie dalej: inna karta czyta się normalnie');

w = await narzedzie('find', { tab_id: zawieszona, query: 'procesor' });
pokaz(w);
sprawdz(w.isError && w.ms < 3000, `następne polecenie do zawieszonej strony: błąd od razu (${w.ms} ms)`);

w = await narzedzie('screenshot', { tab_id: zawieszona });
pokaz(w);
sprawdz(w.ms < 20000, `zrzut zawieszonej strony nie wisi (${w.ms} ms${w.isError ? ', błąd' : ', obraz'})`);
const obraz = (w.content || []).find(c => c.type === 'image');
if (obraz) fs.writeFileSync(path.join(wyniki, 'zrzut-zawieszonej.jpg'), Buffer.from(obraz.data, 'base64'));

w = await narzedzie('list_tabs');
pokaz(w);
sprawdz(!w.isError && tekst(w).includes('(page not responding)'), 'list_tabs oznacza zawieszoną kartę');

zakoncz();

function zakoncz() {
  if (most) { most.stdin.end(); most.kill(); }
  if (process.platform === 'win32') spawn('taskkill', ['/PID', String(livepl.pid), '/T', '/F']);
  else livepl.kill('SIGKILL');
  serwer.close();
  console.log(bledy ? `\n${bledy} błędów` : '\nWszystko OK');
  setTimeout(() => process.exit(bledy ? 1 : 0), 2000);
}
