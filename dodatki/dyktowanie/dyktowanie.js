'use strict';

// Dodatek LivePL „Dyktowanie” (osobny, nieobowiązkowy plik; budowa: npm run dodatek -- dyktowanie).
// Karol 6.12.2026: mikrofon obok pobranych plików i dyktowanie, które działa wszędzie (Windows, Mac, Linux).
// Mowę rozpoznaje model Whisper small (OpenAI) przez Transformers.js i ONNX Runtime (WebAssembly) na tym komputerze:
// głos nie wychodzi do internetu. Silnik i model (ok. 280 MB) LivePL pobiera raz z app.livepl.eu dopiero po kliknięciu
// „Pobierz model mowy” i sprawdza sumami SHA-256 zapisanymi w tym (podpisanym) pliku.
// Rozpoznawanie działa w ukrytym oknie z własną sesją w pamięci: bez internetu (wszystkie adresy http/ws zablokowane),
// tylko z mikrofonem. Pliki podaje mu LivePL pod adresem livepl-dodatek://dyktowanie/ (schemat z src/main.js).
// Tekst trafia tam, gdzie jest kursor: webContents.insertText w karcie (albo w pasku LivePL, gdy tam był kursor).
// Przycisk z mikrofonem obok pobranych: klik włącza i wyłącza, prawy przycisk otwiera okienko; skrót Ctrl+Shift+Spacja.
// Dane: LivePL/dodatki-dane/dyktowanie/ (silnik i model) i dyktowanie.json (język).
// Dodatek nie może mieć require do własnych plików, tylko do modułów wbudowanych.

const { app, BrowserWindow, session, net } = require('electron');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { pathToFileURL } = require('url');

const SCHEMAT = 'livepl-dodatek';
const HOST = 'dyktowanie';
const PARTYCJA = 'livepl-dyktowanie'; // bez „persist:”: sesja tylko w pamięci
const ADRES = process.env.LIVEPL_DYKTOWANIE_ADRES || 'https://app.livepl.eu/pobierz/LivePL-Dyktowanie-1-';
const SWIAT = 1601; // osobny świat skryptów na stronach (Dostępność ma 1600)
const CISZA_MS = 2 * 60 * 1000; // bez mowy przez 2 minuty: mikrofon się wyłącza
const ZAMKNIJ_MS = 10 * 60 * 1000; // ukryte okno z modelem (ok. 0,5 GB pamięci) znika po 10 minutach bez dyktowania

// [nazwa na serwerze (po ADRES), ścieżka w folderze danych, rozmiar, SHA-256]
const PLIKI = [
  ['transformers.min.js', 'silnik/transformers.min.js', 587917, '8b5a3171f8876bab2b1820a7d65eb87628e3d30bb5ea85b9dd398e76eb34decb'],
  ['ort-wasm-simd-threaded.asyncify.mjs', 'silnik/ort-wasm-simd-threaded.asyncify.mjs', 53057, '0966b6105cd936744498aa60df7a22cbd47af3374dbc64a9ab561c08a71e3611'],
  ['ort-wasm-simd-threaded.asyncify.wasm', 'silnik/ort-wasm-simd-threaded.asyncify.wasm', 26861777, '49871f5a4409519797e127440868a6d1923339d9185907f301a5b2a1d90af082'],
  ['config.json', 'model/whisper-small/config.json', 2227, '457854d452f17661e197d74aee12b8e74fb75ba30ebfaa7426d0d61ea1e08a18'],
  ['generation_config.json', 'model/whisper-small/generation_config.json', 3893, 'f538b28220c6a6d6f1af1458d4141cacb4ef4963df3de98a19490440c412ddf0'],
  ['preprocessor_config.json', 'model/whisper-small/preprocessor_config.json', 339, 'a6a76d28c93edb273669eb9e0b0636a2bddbb1272c3261e47b7ca6dfdbac1b8d'],
  ['tokenizer.json', 'model/whisper-small/tokenizer.json', 2480466, '27fc476bfe7f17299480be2273fc0608e4d5a99aba2ab5dec5374b4482d1a566'],
  ['tokenizer_config.json', 'model/whisper-small/tokenizer_config.json', 282683, '2a4c4281cf9f51ac6ccc406fdc711a087afe6530f671fa7b80953edc498275ce'],
  ['encoder_model_quantized.onnx', 'model/whisper-small/onnx/encoder_model_quantized.onnx', 92326160, 'a43a83f3c5361cd591cfa7c36f14b43cf7cb22f47a415cc14a8d557be800fa92'],
  ['decoder_model_merged_quantized.onnx', 'model/whisper-small/onnx/decoder_model_merged_quantized.onnx', 156750845, 'ec07c3cbb64172c39791e26ee870a65ac22b458c36722bfe2776b3dbf741e0c9'],
  ['LICENCJE.txt', 'LICENCJE.txt', 12783, 'c627db148d7c65565c75681f42b23eb354517bdbd86071cdd436499f30d4871a']
];
const RAZEM = PLIKI.reduce((s, p) => s + p[2], 0);
const MB = (b) => Math.round(b / 1e6);
const TYPY = { '.js': 'text/javascript', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.txt': 'text/plain; charset=utf-8' };

const JEZYKI = ['polish', 'english', 'ukrainian', 'auto'];

let livepl = {}; // funkcje LivePL dla wtyczek (src/dodatki.js)
let u = { jezyk: 'polish' };
let modelGotowy = false; // wszystkie pliki na dysku (każdy sprawdzony sumą przy pobieraniu)
let pobieranie = null; // { przerwij, pobrano }
let ostatniBlad = '';
let sesjaGotowa = false;
let okno = null;
let stronaGotowa = false;
let doWyslania = [];
let silnikGotowy = false;
let slucha = false;
let cel = null; // webContents, w którym był kursor, gdy zaczęło się dyktowanie
let wstawiono = 0;
let ostatniaMowa = 0;
let zegarCiszy = null;
let zegarZamkniecia = null;
let ostatniePostep = 0;

const folder = () => path.join(app.getPath('userData'), 'dodatki-dane', 'dyktowanie');
const plikUstawien = () => path.join(app.getPath('userData'), 'dodatki-dane', 'dyktowanie.json');
const odswiez = () => { if (typeof livepl.odswiez === 'function') livepl.odswiez(); };
const wiadomosc = (t) => { if (typeof livepl.wiadomosc === 'function') livepl.wiadomosc('Dyktowanie: ' + t); };

function wczytaj() {
  let z = {};
  try { z = JSON.parse(fs.readFileSync(plikUstawien(), 'utf8')) || {}; } catch { /* pierwsze uruchomienie */ }
  const jezykSystemu = String(app.getLocale() || '').slice(0, 2);
  u.jezyk = JEZYKI.includes(z.jezyk) ? z.jezyk : (jezykSystemu === 'uk' ? 'ukrainian' : jezykSystemu === 'en' ? 'english' : 'polish');
}

function zapisz() {
  try {
    fs.mkdirSync(path.dirname(plikUstawien()), { recursive: true });
    fs.writeFileSync(plikUstawien(), JSON.stringify(u, null, 2));
  } catch (e) {
    console.error('Dyktowanie: nie da się zapisać ustawień', e);
  }
}

function sprawdzPliki() {
  modelGotowy = PLIKI.every(([, sciezka, rozmiar]) => {
    try { return fs.statSync(path.join(folder(), sciezka)).size === rozmiar; } catch { return false; }
  });
  return modelGotowy;
}

// ---------------------------------------------------------------- pobieranie silnika i modelu (raz, ok. 280 MB)

function postep() {
  const teraz = Date.now();
  if (teraz - ostatniePostep < 500) return;
  ostatniePostep = teraz;
  odswiez();
}

async function pobierzPlik(nazwa, cel, rozmiar, sha, sygnal) {
  fs.mkdirSync(path.dirname(cel), { recursive: true });
  const tymczasowy = cel + '.pobierane';
  const odp = await net.fetch(ADRES + nazwa, { signal: sygnal, cache: 'no-store' });
  if (!odp.ok) throw new Error(`serwer odpowiedział ${odp.status} (${nazwa})`);
  const skrot = crypto.createHash('sha256');
  const wyjscie = fs.createWriteStream(tymczasowy);
  let ile = 0;
  try {
    const czytnik = odp.body.getReader();
    for (;;) {
      const { done, value } = await czytnik.read();
      if (done) break;
      ile += value.length;
      if (ile > rozmiar) throw new Error(`plik ${nazwa} jest większy, niż powinien`);
      skrot.update(value);
      if (!wyjscie.write(value)) await new Promise(r => wyjscie.once('drain', r));
      pobieranie.pobrano += value.length;
      postep();
    }
    await new Promise((ok, zle) => { wyjscie.once('error', zle); wyjscie.end(ok); });
  } catch (e) {
    wyjscie.destroy();
    pobieranie.pobrano -= ile;
    fs.rmSync(tymczasowy, { force: true });
    throw e;
  }
  if (ile !== rozmiar || skrot.digest('hex') !== sha) {
    fs.rmSync(tymczasowy, { force: true });
    throw new Error(`plik ${nazwa} przyszedł uszkodzony (zła suma kontrolna)`);
  }
  fs.renameSync(tymczasowy, cel);
}

async function pobierzModel() {
  if (pobieranie || modelGotowy) return;
  const przerwij = new AbortController();
  pobieranie = { przerwij, pobrano: 0 };
  ostatniBlad = '';
  odswiez();
  try {
    for (const [nazwa, sciezka, rozmiar, sha] of PLIKI) {
      const plik = path.join(folder(), sciezka);
      let jest = false;
      try { jest = fs.statSync(plik).size === rozmiar; } catch { /* brak pliku */ }
      if (jest) { pobieranie.pobrano += rozmiar; continue; }
      await pobierzPlik(nazwa, plik, rozmiar, sha, przerwij.signal);
    }
    sprawdzPliki();
    wiadomosc('model mowy pobrany. Kliknij w pole do pisania, potem mikrofon (albo Ctrl+Shift+Spacja) i mów.');
  } catch (e) {
    if (!przerwij.signal.aborted) {
      ostatniBlad = 'Nie udało się pobrać modelu: ' + (e.message || String(e)) + '. Spróbuj jeszcze raz.';
      wiadomosc('nie udało się pobrać modelu mowy. Szczegóły w okienku Dyktowania.');
    }
  } finally {
    pobieranie = null;
    odswiez();
  }
}

function usunModel() {
  wylacz();
  zamknijOkno();
  for (const f of ['silnik', 'model', 'LICENCJE.txt']) fs.rmSync(path.join(folder(), f), { recursive: true, force: true });
  sprawdzPliki();
}

// ---------------------------------------------------------------- ukryte okno z rozpoznawaniem mowy

// Strona okna: Transformers.js (Whisper) + mikrofon. Ten kod działa tylko w ukrytym oknie (wstawiany jako tekst
// do index.html), w procesie głównym LivePL nigdy się nie wykonuje.
function kodStrony() {
  const L = window.dyktowanieLivePL;
  const wyslij = (typ, dane) => { try { L.wyslij(typ, dane || null); } catch (e) { /* okno się zamyka */ } };
  const RAMKA = 480; // 30 ms przy 16 kHz
  let jezyk = 'polish';
  let asr = null;
  let ladowanie = null;
  let slucha = false;
  let mikrofon = null;
  let kontekst = null;
  let zrodlo = null;
  let wezel = null;
  let v = null;
  const kolejka = [];
  let pracuje = false;

  function zaladuj() {
    if (!ladowanie) {
      ladowanie = (async () => {
        wyslij('laduje');
        const t0 = performance.now();
        const { pipeline, env } = await import('./silnik/transformers.min.js');
        env.allowRemoteModels = false;
        env.allowLocalModels = true;
        env.localModelPath = '/model/';
        env.useBrowserCache = false;
        env.useWasmCache = false;
        const w = env.backends.onnx.wasm;
        w.wasmPaths = {
          mjs: new URL('/silnik/ort-wasm-simd-threaded.asyncify.mjs', location.href).href,
          wasm: new URL('/silnik/ort-wasm-simd-threaded.asyncify.wasm', location.href).href
        };
        const watki = self.crossOriginIsolated ? Math.max(1, Math.min(4, Math.floor((navigator.hardwareConcurrency || 2) / 2))) : 1;
        w.numThreads = watki;
        const m = await pipeline('automatic-speech-recognition', 'whisper-small', { dtype: 'q8', device: 'wasm' });
        // pierwsze rozpoznanie jest wolniejsze (przygotowanie silnika), więc od razu 1 s ciszy
        await m(new Float32Array(16000), { language: 'polish', task: 'transcribe', max_new_tokens: 4 });
        asr = m;
        wyslij('silnik', { watki, izolacja: !!self.crossOriginIsolated, ms: Math.round(performance.now() - t0) });
        return m;
      })();
      ladowanie.catch(() => { ladowanie = null; });
    }
    return ladowanie;
  }

  // Whisper potrafi „usłyszeć” w szumie napisy z filmów; takie zdania i opisy dźwięków w nawiasach odpadają
  function oczysc(t) {
    t = String(t || '').replace(/\[[^\]]*\]|\((?:muzyka|music|śmiech|laughter|cisza|silence|brawa|applause)[^)]*\)|♪/gi, ' ')
      .replace(/\s+/g, ' ').trim();
    if (/amara\.org|napisy (?:stworzone|wykonane|przygotowane|by)|subtitles by|thanks? (?:you )?for watching|dziękuję za (?:obejrzenie|uwagę\.?$)|продолжение следует|субтитры|редактор субтитров/i.test(t)) return '';
    if (/^[\s.,!?…\-–—]*$/.test(t)) return '';
    return t;
  }

  async function przetwarzaj() {
    if (pracuje) return;
    pracuje = true;
    try {
      while (kolejka.length) {
        const m = await zaladuj();
        const { a, przerwa } = kolejka.shift();
        const sek = a.length / 16000;
        const opcje = { task: 'transcribe', return_timestamps: false, max_new_tokens: Math.min(400, Math.ceil(24 + sek * 12)) };
        if (jezyk !== 'auto') opcje.language = jezyk;
        const t0 = performance.now();
        const w = await m(a, opcje);
        const tekst = oczysc(w && w.text);
        wyslij('tekst', { tekst, przerwa, sek: Math.round(sek * 10) / 10, ms: Math.round(performance.now() - t0) });
      }
    } catch (e) {
      kolejka.length = 0;
      wyslij('blad', { komunikat: 'Rozpoznawanie mowy nie działa (' + (e && e.message || e) + '). Usuń model w okienku Dyktowania i pobierz go jeszcze raz.', krytyczny: true });
      wylacz();
    } finally {
      pracuje = false;
      if (!slucha && !kolejka.length) wyslij('koniec');
    }
  }

  // wykrywanie mowy po głośności: ramki po 30 ms, poziom szumu z ostatnich 3 s ciszy;
  // mowa zaczyna się po 90 ms głosu, kończy po 0,7 s ciszy; najwyżej 25 s naraz (potem kolejny kawałek)
  function nowyVad() {
    // odMowy: ramki od ostatniego głosu (przerwa przed kolejnym kawałkiem; null przed pierwszym)
    return { mowa: false, glosne: 0, cisza: 0, przed: [], seg: [], mowaRamek: 0, poziomy: [], szum: 0.002, odMowy: null, przerwa: null };
  }

  function zamknijSegment(dalej) {
    const seg = v.seg;
    const mowaRamek = v.mowaRamek;
    const przerwa = v.przerwa;
    v.przerwa = 0; // dalszy ciąg długiej wypowiedzi (po 25 s) idzie bez przerwy
    v.seg = [];
    v.mowaRamek = 0;
    v.cisza = 0;
    if (!dalej) { v.mowa = false; v.glosne = 0; }
    if (mowaRamek < 10) return; // krócej niż 0,3 s głosu: stuknięcie, kaszel
    const a = new Float32Array(seg.length * RAMKA);
    seg.forEach((r, i) => a.set(r, i * RAMKA));
    kolejka.push({ a, przerwa });
    przetwarzaj();
  }

  function ramka(f) {
    if (!slucha || !v) return;
    let s = 0;
    for (let i = 0; i < f.length; i++) s += f[i] * f[i];
    const rms = Math.sqrt(s / f.length);
    const start = Math.max(v.szum * 4, 0.006);
    const koniec = Math.max(v.szum * 2.5, 0.004);
    if (!v.mowa) {
      if (v.odMowy !== null) v.odMowy++;
      v.poziomy.push(rms);
      if (v.poziomy.length > 100) v.poziomy.shift();
      if (v.poziomy.length >= 10) {
        const p = v.poziomy.slice().sort((a, b) => a - b);
        v.szum = Math.max(0.0005, p[Math.floor(p.length * 0.1)]);
      }
      v.przed.push(f);
      if (v.przed.length > 10) v.przed.shift(); // 0,3 s przed początkiem mowy
      if (rms > start) {
        if (++v.glosne >= 3) {
          v.mowa = true;
          v.seg = v.przed;
          v.przed = [];
          v.cisza = 0;
          v.mowaRamek = v.glosne;
          v.przerwa = v.odMowy === null ? null : (v.odMowy - v.glosne) * 30;
          wyslij('mowa');
        }
      } else v.glosne = 0;
      return;
    }
    v.seg.push(f);
    if (rms > koniec) { v.cisza = 0; v.mowaRamek++; v.odMowy = 0; } else { v.cisza++; if (v.odMowy !== null) v.odMowy++; }
    if (v.cisza >= 23) zamknijSegment(false);
    else if (v.seg.length >= 833) zamknijSegment(true);
  }

  const PROCESOR = `class Dyktowanie extends AudioWorkletProcessor {
    constructor() { super(); this.b = new Float32Array(${RAMKA}); this.n = 0; }
    process(we) {
      const k = we[0] && we[0][0];
      if (k) for (let i = 0; i < k.length; i++) {
        this.b[this.n++] = k[i];
        if (this.n === ${RAMKA}) { this.port.postMessage(this.b, [this.b.buffer]); this.b = new Float32Array(${RAMKA}); this.n = 0; }
      }
      return true;
    }
  }
  registerProcessor('dyktowanie', Dyktowanie);`;

  function opisBleduMikrofonu(e) {
    const n = e && e.name;
    if (n === 'NotAllowedError' || n === 'SecurityError') return 'System nie pozwala LivePL używać mikrofonu. Sprawdź ustawienia prywatności (Mikrofon) i spróbuj jeszcze raz.';
    if (n === 'NotFoundError' || n === 'OverconstrainedError') return 'Nie widzę mikrofonu. Podłącz go i spróbuj jeszcze raz.';
    if (n === 'NotReadableError' || n === 'AbortError') return 'Mikrofon jest zajęty przez inny program albo niedostępny.';
    return 'Nie da się włączyć mikrofonu (' + (e && e.message || e) + ').';
  }

  async function wlacz() {
    if (slucha) return;
    slucha = true;
    v = nowyVad();
    try {
      mikrofon = await navigator.mediaDevices.getUserMedia({
        audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true }
      });
      if (!slucha) { mikrofon.getTracks().forEach(t => t.stop()); mikrofon = null; return; }
      kontekst = new AudioContext({ sampleRate: 16000 });
      const adres = URL.createObjectURL(new Blob([PROCESOR], { type: 'text/javascript' }));
      await kontekst.audioWorklet.addModule(adres);
      URL.revokeObjectURL(adres);
      zrodlo = kontekst.createMediaStreamSource(mikrofon);
      wezel = new AudioWorkletNode(kontekst, 'dyktowanie', { numberOfInputs: 1, numberOfOutputs: 1, outputChannelCount: [1] });
      wezel.port.onmessage = (e) => ramka(e.data);
      // węzeł musi być podłączony do wyjścia, żeby przeglądarka go liczyła; głośność 0, okno i tak jest wyciszone
      const cicho = kontekst.createGain();
      cicho.gain.value = 0;
      zrodlo.connect(wezel);
      wezel.connect(cicho);
      cicho.connect(kontekst.destination);
      await kontekst.resume();
      wyslij('slucha', { czestotliwosc: kontekst.sampleRate });
    } catch (e) {
      const komunikat = e && e.name ? opisBleduMikrofonu(e) : 'Nie da się włączyć mikrofonu (' + (e && e.message || e) + ').';
      zwolnij();
      slucha = false;
      wyslij('blad', { komunikat, krytyczny: true });
      if (!pracuje && !kolejka.length) wyslij('koniec');
      return;
    }
    zaladuj().catch(() => { /* błąd wyjdzie przy pierwszym rozpoznawaniu */ });
  }

  function zwolnij() {
    try { if (zrodlo) zrodlo.disconnect(); } catch (e) { /* już odłączone */ }
    try { if (wezel) { wezel.port.onmessage = null; wezel.disconnect(); } } catch (e) { /* już odłączone */ }
    if (mikrofon) mikrofon.getTracks().forEach(t => t.stop());
    if (kontekst) kontekst.close().catch(() => {});
    mikrofon = kontekst = zrodlo = wezel = null;
  }

  function wylacz() {
    if (slucha) {
      slucha = false;
      if (v && v.mowa) zamknijSegment(false); // ostatnie słowa przed wyłączeniem też idą do rozpoznania
      v = null;
      zwolnij();
    }
    if (!pracuje && !kolejka.length) wyslij('koniec');
  }

  L.odbieraj((typ, d) => {
    if (d && JEZYKI_STRONY.includes(d.jezyk)) jezyk = d.jezyk;
    if (typ === 'start') wlacz();
    else if (typ === 'stop') wylacz();
  });
  wyslij('strona');
  zaladuj().catch((e) => {
    wyslij('blad', { komunikat: 'Nie udało się uruchomić rozpoznawania mowy (' + (e && e.message || e) + '). Usuń model w okienku Dyktowania i pobierz go jeszcze raz.', krytyczny: true });
    wylacz();
  });
}

const STRONA = '<!doctype html><html lang="pl"><head><meta charset="utf-8"><title>Dyktowanie LivePL</title></head><body>' +
  `<script type="module">const JEZYKI_STRONY = ${JSON.stringify(JEZYKI)};\n(${kodStrony.toString()})();</script></body></html>`;

const PRELOAD = `'use strict';
const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('dyktowanieLivePL', {
  wyslij: (typ, dane) => ipcRenderer.send('dyktowanie', String(typ), dane == null ? null : dane),
  odbieraj: (fn) => { ipcRenderer.on('dyktowanie', (e, typ, dane) => fn(typ, dane)); }
});
`;

const NAGLOWKI = {
  'Cross-Origin-Opener-Policy': 'same-origin',
  'Cross-Origin-Embedder-Policy': 'require-corp',
  'Cross-Origin-Resource-Policy': 'same-origin',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff'
};

async function obsluz(zadanie) {
  let adres, sciezka;
  try {
    adres = new URL(zadanie.url);
    sciezka = decodeURIComponent(adres.pathname).replace(/^\/+/, '');
  } catch {
    return new Response('', { status: 400 });
  }
  if (adres.host !== HOST) return new Response('', { status: 404 });
  if (sciezka === '' || sciezka === 'index.html') {
    return new Response(STRONA, { headers: { ...NAGLOWKI, 'Content-Type': 'text/html; charset=utf-8' } });
  }
  const p = PLIKI.find(x => x[1] === sciezka); // tylko znane pliki, żadnych innych ścieżek z dysku
  if (!p) return new Response('', { status: 404, headers: NAGLOWKI });
  try {
    const odp = await net.fetch(pathToFileURL(path.join(folder(), p[1])).toString());
    if (!odp.ok) return new Response('', { status: 404, headers: NAGLOWKI });
    return new Response(odp.body, {
      headers: { ...NAGLOWKI, 'Content-Type': TYPY[path.extname(p[1])] || 'application/octet-stream', 'Content-Length': String(p[2]) }
    });
  } catch {
    return new Response('', { status: 404, headers: NAGLOWKI });
  }
}

const naszeOkno = (wc) => !!(okno && !okno.isDestroyed() && wc && wc === okno.webContents);

function przygotujSesje() {
  const s = session.fromPartition(PARTYCJA);
  if (sesjaGotowa) return s;
  s.protocol.handle(SCHEMAT, obsluz);
  // tylko mikrofon (bez kamery) i tylko dla naszego okna
  s.setPermissionRequestHandler((wc, uprawnienie, odp, szczegoly) => {
    odp(naszeOkno(wc) && uprawnienie === 'media' && Array.isArray(szczegoly && szczegoly.mediaTypes) &&
      szczegoly.mediaTypes.length > 0 && szczegoly.mediaTypes.every(t => t === 'audio'));
  });
  s.setPermissionCheckHandler((wc, uprawnienie, pochodzenie, szczegoly) =>
    naszeOkno(wc) && uprawnienie === 'media' && !(szczegoly && szczegoly.mediaType === 'video'));
  // żadnego internetu z okna z mikrofonem
  s.webRequest.onBeforeRequest({ urls: ['http://*/*', 'https://*/*', 'ws://*/*', 'wss://*/*'] }, (d, odp) => odp({ cancel: true }));
  s.on('will-download', (e) => e.preventDefault());
  sesjaGotowa = true;
  return s;
}

function doOkna(typ, dane) {
  if (!okno || okno.isDestroyed()) return;
  if (!stronaGotowa) { doWyslania.push([typ, dane]); return; }
  okno.webContents.send('dyktowanie', typ, dane == null ? null : dane);
}

function utworzOkno() {
  if (okno && !okno.isDestroyed()) return;
  przygotujSesje();
  fs.mkdirSync(folder(), { recursive: true });
  const preload = path.join(folder(), 'preload.js');
  let jest = '';
  try { jest = fs.readFileSync(preload, 'utf8'); } catch { /* pierwszy raz */ }
  if (jest !== PRELOAD) fs.writeFileSync(preload, PRELOAD);
  stronaGotowa = false;
  silnikGotowy = false;
  doWyslania = [];
  okno = new BrowserWindow({
    show: false, skipTaskbar: true, width: 320, height: 240, title: 'Dyktowanie LivePL',
    webPreferences: {
      partition: PARTYCJA, preload, contextIsolation: true, sandbox: true, nodeIntegration: false,
      backgroundThrottling: false, autoplayPolicy: 'no-user-gesture-required', spellcheck: false,
      devTools: !app.isPackaged
    }
  });
  const wc = okno.webContents;
  wc.setAudioMuted(true);
  wc.setWindowOpenHandler(() => ({ action: 'deny' }));
  wc.on('will-navigate', (e) => e.preventDefault());
  wc.ipc.on('dyktowanie', (e, typ, dane) => zOkna(typ, dane || {}));
  wc.on('render-process-gone', (e, d) => {
    if (d && d.reason === 'clean-exit') return;
    const sluchal = slucha;
    zamknijOkno();
    if (sluchal) {
      ostatniBlad = 'Rozpoznawanie mowy przerwało pracę (' + (d && d.reason || 'błąd') + '). Spróbuj jeszcze raz.';
      wiadomosc('rozpoznawanie mowy przerwało pracę. Spróbuj jeszcze raz.');
    }
  });
  const to = okno;
  okno.on('closed', () => {
    if (okno && okno !== to) return; // już jest nowe okno
    okno = null;
    stronaGotowa = false;
    silnikGotowy = false;
    if (slucha) { slucha = false; clearInterval(zegarCiszy); }
    odswiez();
  });
  okno.loadURL(`${SCHEMAT}://${HOST}/index.html`).catch((e) => {
    ostatniBlad = 'Nie da się otworzyć rozpoznawania mowy (' + (e.message || e) + ').';
    zamknijOkno();
  });
}

function zamknijOkno() {
  clearTimeout(zegarZamkniecia);
  const o = okno;
  okno = null;
  stronaGotowa = false;
  silnikGotowy = false;
  if (o && !o.isDestroyed()) o.destroy();
}

function planujZamkniecie() {
  clearTimeout(zegarZamkniecia);
  zegarZamkniecia = setTimeout(() => { if (!slucha) zamknijOkno(); }, ZAMKNIJ_MS);
}

function zOkna(typ, d) {
  switch (typ) {
    case 'strona': {
      stronaGotowa = true;
      const kolejka = doWyslania;
      doWyslania = [];
      for (const [t, dane] of kolejka) doOkna(t, dane);
      break;
    }
    case 'silnik':
      silnikGotowy = true;
      console.log(`Dyktowanie: model gotowy w ${d.ms} ms, wątki ${d.watki}, izolacja ${d.izolacja}`);
      odswiez();
      break;
    case 'mowa':
      ostatniaMowa = Date.now();
      break;
    case 'tekst':
      ostatniaMowa = Date.now();
      if (!app.isPackaged) console.log(`Dyktowanie: ${d.sek} s mowy w ${d.ms} ms: ${JSON.stringify(d.tekst)}`);
      wstaw(String(d.tekst || '').slice(0, 5000), typeof d.przerwa === 'number' ? d.przerwa : null).catch(() => {});
      break;
    case 'koniec':
      if (!slucha) planujZamkniecie();
      odswiez();
      break;
    case 'blad':
      ostatniBlad = String(d.komunikat || 'Nieznany błąd.').slice(0, 280);
      if (d.krytyczny && slucha) { slucha = false; clearInterval(zegarCiszy); }
      wiadomosc(ostatniBlad);
      odswiez();
      break;
  }
}

// ---------------------------------------------------------------- wstawianie tekstu tam, gdzie jest kursor

// znak przed kursorem i czy w ogóle jest pole do pisania (e: true / false / null = nie wiadomo, np. pole w ramce)
const KOD_KURSOR = `(() => { try {
  const a = document.activeElement;
  if (!a || a === document.body || a === document.documentElement) return { e: false };
  if (/^(IFRAME|FRAME|OBJECT|EMBED)$/.test(a.tagName) || a.shadowRoot) return { e: null };
  if (a.isContentEditable) {
    const s = getSelection();
    if (!s || !s.rangeCount) return { e: true, z: null };
    const k = s.getRangeAt(0); const r = document.createRange();
    r.setStart(a, 0); r.setEnd(k.startContainer, k.startOffset);
    return { e: true, z: r.toString().slice(-1) };
  }
  if (a.tagName === 'TEXTAREA' || (a.tagName === 'INPUT' && /^(text|search|email|url|tel|password|)$/i.test(a.type))) {
    if (a.readOnly || a.disabled) return { e: false };
    let p = null; try { p = a.selectionStart; } catch (e) {}
    return { e: true, z: typeof p === 'number' ? a.value.slice(Math.max(0, p - 1), p) : null };
  }
  return { e: false };
} catch (e) { return { e: null }; } })()`;

async function kursor(wc) {
  try {
    const w = await Promise.race([
      wc.executeJavaScriptInIsolatedWorld(SWIAT, [{ code: KOD_KURSOR }]),
      new Promise(r => setTimeout(() => r(null), 400))
    ]);
    return w && typeof w === 'object' ? w : { e: null };
  } catch {
    return { e: null };
  }
}

// przerwa: ms ciszy przed tym kawałkiem (null: pierwszy kawałek)
async function wstaw(tekst, przerwa) {
  if (!tekst) return;
  let wc = cel && !cel.isDestroyed() ? cel : null;
  if (!wc && typeof livepl.aktywnaKarta === 'function') wc = livepl.aktywnaKarta();
  if (!wc || wc.isDestroyed()) return;
  const k = await kursor(wc);
  if (k.e === false) {
    wiadomosc(`kliknij w pole do pisania i mów dalej. Nie wstawiłem: „${tekst.slice(0, 200)}”`);
    return;
  }
  const przed = typeof k.z === 'string' ? k.z : null;
  let t = tekst;
  // odstęp po poprzednim słowie; w środku zdania (po krótkiej przerwie) pierwsza litera mała
  const odstep = przed === null ? wstawiono > 0 : (przed !== '' && !/[\s([{„"'«/-]/.test(przed));
  const wSrodku = przed && /[\p{Ll}\p{N},;]/u.test(przed) && (przerwa === null || przerwa < 1500);
  if (wSrodku && /^\p{Lu}\p{Ll}/u.test(t)) t = t.charAt(0).toLowerCase() + t.slice(1);
  if (odstep && !/^[.,!?;:…)]/.test(t)) t = ' ' + t;
  wc.focus();
  wc.insertText(t);
  wstawiono++;
}

// ---------------------------------------------------------------- włączanie i wyłączanie

async function wlacz(kontekst) {
  cel = (kontekst && (kontekst.cel || kontekst.karta)) || (typeof livepl.aktywnaKarta === 'function' ? livepl.aktywnaKarta() : null);
  if (process.platform === 'darwin') {
    const { systemPreferences } = require('electron');
    if (systemPreferences.getMediaAccessStatus('microphone') !== 'granted' && !(await systemPreferences.askForMediaAccess('microphone'))) {
      throw new Error('macOS nie pozwala LivePL używać mikrofonu. Włącz LivePL w Ustawieniach systemowych → Prywatność i ochrona → Mikrofon.');
    }
  }
  slucha = true;
  wstawiono = 0;
  ostatniBlad = '';
  ostatniaMowa = Date.now();
  clearTimeout(zegarZamkniecia);
  clearInterval(zegarCiszy);
  zegarCiszy = setInterval(() => {
    if (slucha && Date.now() - ostatniaMowa > CISZA_MS) {
      wylacz();
      wiadomosc('wyłączyłem mikrofon po 2 minutach ciszy.');
    }
  }, 5000);
  utworzOkno();
  doOkna('start', { jezyk: u.jezyk });
  odswiez();
}

function wylacz() {
  if (!slucha) return;
  slucha = false;
  clearInterval(zegarCiszy);
  doOkna('stop');
  planujZamkniecie();
  odswiez();
}

async function przelacz(kontekst) {
  if (slucha) return wylacz();
  if (!modelGotowy) {
    // najpierw model: okienko z przyciskiem „Pobierz”
    if (typeof livepl.otworzOkienko === 'function') livepl.otworzOkienko(HOST);
    return;
  }
  return wlacz(kontekst);
}

// ---------------------------------------------------------------- dla LivePL

function start(s, pomocnik) {
  livepl = pomocnik || {};
  wczytaj();
  sprawdzPliki();
  // przerwane pobieranie z poprzedniego uruchomienia
  for (const [, sciezka] of PLIKI) fs.rmSync(path.join(folder(), sciezka + '.pobierane'), { force: true });
}

// wtyczka usunięta (Ustawienia → Wtyczki): mikrofon wyłączony, okno zamknięte, a model znika z dysku
function zatrzymaj() {
  if (pobieranie) pobieranie.przerwij.abort();
  slucha = false;
  clearInterval(zegarCiszy);
  zamknijOkno();
  if (sesjaGotowa) {
    const s = session.fromPartition(PARTYCJA);
    try { s.protocol.unhandle(SCHEMAT); } catch { /* już bez obsługi */ }
    s.setPermissionRequestHandler(null);
    s.setPermissionCheckHandler(null);
    s.webRequest.onBeforeRequest(null);
    sesjaGotowa = false;
  }
  setTimeout(() => {
    try { fs.rmSync(folder(), { recursive: true, force: true }); } catch { /* plik w użyciu: zostanie */ }
    fs.rmSync(plikUstawien(), { force: true });
  }, 1000);
}

async function akcja(id, wartosc, kontekst = {}) {
  switch (id) {
    case 'przelacz': return przelacz(kontekst);
    case 'pobierz': pobierzModel(); return; // w tle; okienko pokazuje postęp
    case 'anuluj': if (pobieranie) pobieranie.przerwij.abort(); return;
    case 'jezyk':
      if (!JEZYKI.includes(wartosc)) return;
      u.jezyk = wartosc;
      zapisz();
      if (okno) doOkna('jezyk', { jezyk: u.jezyk });
      return;
    case 'usun-model': usunModel(); return;
  }
}

function panel() {
  const pozycje = [];
  if (pobieranie) {
    const pobrano = Math.min(pobieranie.pobrano, RAZEM);
    pozycje.push(
      { typ: 'przycisk', id: 'pobierz', nazwa: `Pobieram model mowy… ${Math.floor(pobrano / RAZEM * 100)}% (${MB(pobrano)} z ${MB(RAZEM)} MB)`, ikona: 'pobrane', wylaczona: true },
      { typ: 'przycisk', id: 'anuluj', nazwa: 'Przerwij pobieranie', ikona: 'zamknij' }
    );
  } else if (!modelGotowy) {
    pozycje.push(
      { typ: 'opis', opis: `Na początek trzeba pobrać model mowy: ${MB(RAZEM)} MB, tylko raz. Potem dyktowanie działa także bez internetu.` },
      { typ: 'przycisk', id: 'pobierz', nazwa: `Pobierz model mowy (${MB(RAZEM)} MB)`, ikona: 'pobrane' }
    );
  } else {
    pozycje.push(
      { typ: 'przycisk', id: 'przelacz', nazwa: slucha ? 'Skończ dyktowanie' : 'Zacznij dyktować', ikona: slucha ? 'stop' : 'mikrofon', czerwona: slucha },
      { typ: 'opis', opis: slucha && !silnikGotowy ? 'Uruchamiam rozpoznawanie mowy… Możesz już mówić.' : 'Kliknij w pole do pisania, potem mikrofon na pasku (albo Ctrl+Shift+Spacja) i mów. Kliknij mikrofon jeszcze raz, żeby skończyć.' }
    );
  }
  if (ostatniBlad) pozycje.push({ typ: 'opis', opis: ostatniBlad });
  pozycje.push(
    { typ: 'kreska' },
    {
      typ: 'wybor', id: 'jezyk', nazwa: 'Język mowy', wartosc: u.jezyk, opcje: [
        { w: 'polish', nazwa: 'Polski' },
        { w: 'english', nazwa: 'Angielski' },
        { w: 'ukrainian', nazwa: 'Ukraiński' },
        { w: 'auto', nazwa: 'Rozpoznaj sam (dowolny język)' }
      ]
    },
    { typ: 'kreska' }
  );
  if (modelGotowy) pozycje.push({ typ: 'przycisk', id: 'usun-model', nazwa: `Usuń model mowy z komputera (${MB(RAZEM)} MB)`, ikona: 'kosz' });
  pozycje.push({ typ: 'opis', opis: 'Model Whisper (OpenAI), Transformers.js i ONNX Runtime: licencje Apache 2.0 i MIT.' });
  return {
    tytul: 'Dyktowanie',
    opis: 'Mówisz, a LivePL pisze tam, gdzie jest kursor. Mowa jest rozpoznawana na tym komputerze: głos nie idzie do internetu.',
    pozycje
  };
}

// przycisk obok pobranych: klik włącza i wyłącza mikrofon (bez modelu: okienko z pobieraniem), prawy przycisk: okienko
function przycisk() {
  let tytul = 'Dyktowanie: kliknij i mów (prawy przycisk: ustawienia)';
  if (pobieranie) tytul = `Dyktowanie: pobieram model mowy… ${Math.floor(Math.min(pobieranie.pobrano, RAZEM) / RAZEM * 100)}%`;
  else if (!modelGotowy) tytul = 'Dyktowanie: najpierw pobierz model mowy';
  else if (slucha) tytul = silnikGotowy ? 'Dyktowanie: słucham… Kliknij, żeby skończyć' : 'Dyktowanie: uruchamiam… Możesz już mówić';
  return { ikona: 'mikrofon', tytul, aktywny: false, nagrywa: slucha, laduje: !!pobieranie || (slucha && !silnikGotowy), akcja: 'przelacz' };
}

const skrot = { ctrl: true, shift: true, kod: 'Space', akcja: 'przelacz' };

function menu(k) {
  if (!k.edycja || !modelGotowy) return [];
  return [{ nazwa: slucha ? 'Skończ dyktowanie' : 'Dyktuj tutaj', id: 'przelacz' }];
}

const stan = () => ({ ...u, modelGotowy, slucha, silnikGotowy });

module.exports = { start, zatrzymaj, panel, akcja, przycisk, skrot, menu, stan };
