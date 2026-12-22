// Składa pakiet języka LivePL (dodatek .livepl-dodatek) ze słownika w plikach .tsv.
// Uruchom:  node narzedzia/jezyk-pakiet.mjs en   (potem: npm run dodatek -- jezyk-en)
//
// dodatki/jezyk-<kod>/teksty/*.tsv: jedna linia = tekst po polsku, tabulator, tłumaczenie.
// Tekst po polsku dokładnie jak w kodzie (spacje na początku i końcu nie mają znaczenia).
// {1}, {2}…: miejsca na wartości (nazwa strony, liczba); takie linie stają się wzorami.
// \n w linii to nowa linia. Linie zaczynające się od # to komentarze.
// Do pakietu trafiają też teksty instalatora (ui/jezyk-instalator-<kod>.js) i nazwy języków
// tłumacza stron (src/jezyki.js), te drugie z Intl.DisplayNames.
// Wynik: dodatki/jezyk-<kod>/jezyk-<kod>.js (nie edytuj ręcznie, zmieniaj pliki .tsv).

import { readFileSync, writeFileSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const katalog = join(dirname(fileURLToPath(import.meta.url)), '..');
const JEZYKI = { en: { nazwa: 'English', locale: 'en-GB' } };

const kod = process.argv[2];
if (!JEZYKI[kod]) {
  console.error('Użycie: node narzedzia/jezyk-pakiet.mjs <kod>   (' + Object.keys(JEZYKI).join(', ') + ')');
  process.exit(1);
}
const folder = join(katalog, 'dodatki', 'jezyk-' + kod);
const slownik = {};
const wzory = new Map();
const bledy = [];
const miejsca = (s) => (s.match(/\{\d+\}/g) || []).sort().join(',');

function dodaj(z, na, skad) {
  z = z.trim();
  na = na.trim();
  if (!z || !na) return;
  if (miejsca(z) !== miejsca(na)) { bledy.push(`${skad}: inne {n} w tłumaczeniu: ${z}`); return; }
  const cel = /\{\d+\}/.test(z) ? wzory : null;
  const byl = cel ? cel.get(z) : slownik[z];
  if (byl !== undefined && byl !== na) bledy.push(`${skad}: dwa różne tłumaczenia „${z}”: „${byl}” i „${na}”`);
  if (cel) cel.set(z, na); else slownik[z] = na;
}

// 1. teksty instalatora (wbudowane w LivePL, w pakiecie dla porządku i dla okien po instalacji)
try {
  const inst = require(join(katalog, 'ui', `jezyk-instalator-${kod}.js`));
  for (const [z, na] of Object.entries(inst.slownik || {})) dodaj(z, na, 'instalator');
  for (const [z, na] of inst.wzory || []) dodaj(z, na, 'instalator');
} catch { /* brak instalatora w tym języku */ }

// 2. nazwy języków dla tłumacza stron („niemiecki” → „German”)
const { NAZWY } = require(join(katalog, 'src', 'jezyki.js'));
const nazwy = new Intl.DisplayNames([kod], { type: 'language' });
const WLASNE = { en: { nb: 'Norwegian', nn: 'Norwegian (Nynorsk)', 'zh-Hans': 'Chinese (Simplified)', 'zh-Hant': 'Chinese (Traditional)' } };
for (const [k, pl] of Object.entries(NAZWY)) {
  const na = (WLASNE[kod] || {})[k] || nazwy.of(k);
  if (na && na !== k) dodaj(pl, na, 'jezyki.js');
}

// 3. słownik z plików .tsv (wygrywa z powyższymi, jeśli coś się powtarza)
const zTsv = new Set();
for (const plik of readdirSync(join(folder, 'teksty')).filter(f => f.endsWith('.tsv')).sort()) {
  readFileSync(join(folder, 'teksty', plik), 'utf8').split(/\r?\n/).forEach((linia, i) => {
    if (!linia.trim() || linia.startsWith('#')) return;
    const tab = linia.indexOf('\t');
    if (tab < 0) { bledy.push(`${plik}:${i + 1}: brak tabulatora`); return; }
    const z = linia.slice(0, tab).replace(/\\n/g, '\n');
    const na = linia.slice(tab + 1).replace(/\\n/g, '\n');
    if (!zTsv.has(z.trim())) { delete slownik[z.trim()]; wzory.delete(z.trim()); }
    zTsv.add(z.trim());
    dodaj(z, na, `${plik}:${i + 1}`);
  });
}

if (bledy.length) {
  console.error(bledy.join('\n'));
  process.exit(1);
}

const jezyk = { kod, nazwa: JEZYKI[kod].nazwa, locale: JEZYKI[kod].locale, slownik, wzory: [...wzory] };
const wynik = join(folder, `jezyk-${kod}.js`);
writeFileSync(wynik,
  "'use strict';\n\n" +
  `// Pakiet języka LivePL: ${jezyk.nazwa}. Plik złożony przez narzedzia/jezyk-pakiet.mjs z dodatki/jezyk-${kod}/teksty/*.tsv.\n` +
  '// Nie edytuj ręcznie: zmień plik .tsv i złóż pakiet od nowa.\n\n' +
  'module.exports = { jezyk: ' + JSON.stringify(jezyk, null, 1) + ' };\n');
console.log(`Pakiet ${jezyk.nazwa}: ${Object.keys(slownik).length} tekstów, ${wzory.size} wzorów → ${wynik}`);
