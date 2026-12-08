// node narzedzia/test-wycieki.mjs [--siec]: test src/wycieki.js (bez sieci; z --siec także prawdziwa baza wycieków)
import { createRequire } from 'module';
import fs from 'fs';
import os from 'os';
import path from 'path';
const require = createRequire(import.meta.url);
const w = require('../src/wycieki.js');

let bledy = 0;
const sprawdz = (warunek, opis) => { if (!warunek) { bledy++; console.log('BŁĄD:', opis); } };

// skrót SHA-1 jak w Have I Been Pwned („password” → 5BAA6…)
sprawdz(w.sha1('password') === '5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8', 'sha1');

// odpowiedź zakresu z dopełnieniem (liczba 0)
const odp = '0018A45C4D1DEF81644B54AB7F969B88D65:1\r\n1E4C9B93F3F0682250B6CF8331B7EE68FD8:9545824\r\n00D4F6E8FA6EECAD2A3AA415EEC418D38EC:0';
sprawdz(w.liczbaZOdpowiedzi(odp, w.sha1('password')) === 9545824, 'liczba z odpowiedzi');
sprawdz(w.liczbaZOdpowiedzi(odp, '5BAA6' + '00D4F6E8FA6EECAD2A3AA415EEC418D38EC') === 0, 'dopełnienie = 0');
sprawdz(w.liczbaZOdpowiedzi('', w.sha1('x')) === 0, 'pusta odpowiedź');

// do bazy idzie tylko 5 znaków skrótu
let wyslano = '';
const udawane = async (url, opcje) => { wyslano = url; sprawdz(opcje.headers['Add-Padding'] === 'true', 'Add-Padding'); return { ok: true, status: 200, text: async () => odp }; };
sprawdz(await w.ileRazy('password', udawane) === 9545824, 'ileRazy');
sprawdz(/\/range\/5BAA6$/.test(wyslano), 'wysłano tylko 5 znaków: ' + wyslano);
sprawdz(new URL(wyslano).pathname === '/range/5BAA6', 'bez hasła i reszty skrótu');

// słabe hasła
sprawdz(w.slabeHaslo('123456') === 'Hasło ma tylko 6 znaków i same cyfry.', 'słabe 6 cyfr: ' + w.slabeHaslo('123456'));
sprawdz(w.slabeHaslo('abc') === 'Hasło ma tylko 3 znaki.', 'odmiana 3 znaki');
sprawdz(w.slabeHaslo('a') === 'Hasło ma tylko 1 znak.', 'odmiana 1 znak');
sprawdz(!!w.slabeHaslo('qwerty123'), 'proste qwerty123');
sprawdz(!!w.slabeHaslo('aaaaaaaaaa'), 'powtórzony znak');
sprawdz(!!w.slabeHaslo('12345678'), 'ciąg cyfr');
sprawdz(!!w.slabeHaslo('samemalelitery'.slice(0, 11)), 'jeden rodzaj znaków < 12');
sprawdz(w.slabeHaslo('Rk7#wq2-Lp9z!Vd4mTx8') === null, 'silne');
sprawdz(w.slabeHaslo('dlugiehaslozmalychliter') === null, 'długie z małych liter ok');
sprawdz(w.odmiana(12, 'znak', 'znaki', 'znaków') === 'znaków' && w.odmiana(22, 'znak', 'znaki', 'znaków') === 'znaki', 'odmiana 12/22');

// nowe hasło
for (let i = 0; i < 200; i++) {
  const h = w.noweHaslo();
  sprawdz(h.length === 20 && /[a-z]/.test(h) && /[A-Z]/.test(h) && /\d/.test(h) && /[-_!#%*+=?]/.test(h) && !/[lIO0]/.test(h), 'nowe hasło: ' + h);
  sprawdz(w.slabeHaslo(h) === null, 'nowe hasło nie jest słabe');
}

// lista wycieków: tylko sprawdzone, z hasłami, z domeną
const pelna = [
  { Name: 'Sklep', Title: 'Sklep', Domain: 'sklep-rowerowy.pl', BreachDate: '2026-03-12', IsVerified: true, DataClasses: ['Email addresses', 'Passwords'] },
  { Name: 'BezHasel', Domain: 'bezhasel.pl', BreachDate: '2026-03-12', IsVerified: true, DataClasses: ['Email addresses'] },
  { Name: 'Falszywy', Domain: 'falszywy.pl', BreachDate: '2026-03-12', IsVerified: true, IsFabricated: true, DataClasses: ['Passwords'] },
  { Name: 'Niesprawdzony', Domain: 'x.pl', BreachDate: '2026-03-12', IsVerified: false, DataClasses: ['Passwords'] },
  { Name: 'BezDomeny', Domain: '', BreachDate: '2026-03-12', IsVerified: true, DataClasses: ['Passwords'] }
];
const lista = w.przytnijListe(pelna);
sprawdz(lista.length === 1 && lista[0].domena === 'sklep-rowerowy.pl', 'przycięta lista');

// wyciek strony: tylko gdy hasło jest starsze niż wyciek; także subdomeny
const marzec = Date.parse('2026-03-12T00:00:00Z');
sprawdz(!!w.wyciekStrony('sklep-rowerowy.pl', marzec - 1000, lista), 'starsze hasło');
sprawdz(!!w.wyciekStrony('www.sklep-rowerowy.pl', marzec - 1000, lista), 'subdomena');
sprawdz(!w.wyciekStrony('sklep-rowerowy.pl', marzec + 1000, lista), 'nowsze hasło');
sprawdz(!w.wyciekStrony('innysklep-rowerowy.pl', 0, lista), 'inna domena z tą samą końcówką');

// kopia listy na dysku i praca bez sieci
const plik = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'livepl-wycieki-')), 'lista.json');
let pobran = 0;
const zListy = async () => { pobran++; return { ok: true, status: 200, json: async () => pelna }; };
sprawdz((await w.listaWyciekow(zListy, plik)).length === 1 && pobran === 1, 'pierwsze pobranie');
await w.listaWyciekow(zListy, plik);
sprawdz(pobran === 1, 'kopia na dobę');
const bezSieci = async () => { throw new Error('brak sieci'); };
sprawdz((await w.listaWyciekow(bezSieci, plik, { wymus: true })).length === 1, 'bez sieci: stara kopia');

// analiza
const wpisy = [
  { id: 'a', origin: 'https://forum.pl', login: 'jan', haslo: 'Wspolne-Haslo-2024!', utworzono: 1, wyciek: { skrot: w.sha1('Wspolne-Haslo-2024!'), liczba: 18430 } },
  { id: 'b', origin: 'https://sklep-rowerowy.pl', login: 'jan', haslo: 'Wspolne-Haslo-2024!', utworzono: marzec - 5000 },
  { id: 'c', origin: 'https://kino.pl', login: 'jan', haslo: '123456', utworzono: 1 },
  { id: 'd', origin: 'https://github.com', login: 'jan', haslo: w.noweHaslo(), utworzono: 1 },
  { id: 'e', origin: 'https://stare.pl', login: 'jan', haslo: 'Inne-Haslo-99', utworzono: 1, wyciek: { skrot: 'INNY', liczba: 5 } }
];
let a = w.analiza(wpisy, lista);
sprawdz(a.wycieki.length === 1 && a.wycieki[0].id === 'a' && a.wycieki[0].liczba === 18430, 'analiza: wycieki');
sprawdz(a.strony.length === 1 && a.strony[0].id === 'b' && a.strony[0].data === '2026-03-12', 'analiza: strony');
sprawdz(a.powtorzone.length === 1 && a.powtorzone[0].ids.join() === 'a,b', 'analiza: powtórzone');
sprawdz(a.slabe.length === 1 && a.slabe[0].id === 'c', 'analiza: słabe');
sprawdz(a.doZmiany === 3 && a.problemy.a === 'wycieki' && a.problemy.b === 'strony' && a.problemy.c === 'slabe' && !a.problemy.d, 'analiza: do zmiany ' + JSON.stringify(a.problemy));
sprawdz(!JSON.stringify(a).includes('Wspolne-Haslo') && !JSON.stringify(a).includes('123456"'), 'analiza bez haseł');
wpisy[0].pomin = [a.wycieki[0].klucz];
a = w.analiza(wpisy, lista);
sprawdz(a.wycieki.length === 0 && a.pominiete === 1, 'pominięty wyciek');
a = w.analiza(wpisy, lista, { pokazPominiete: true });
sprawdz(a.wycieki.length === 1 && a.wycieki[0].pominiety, 'pokaż pominięte');

if (process.argv.includes('--siec')) {
  const pobierz = (u, o) => fetch(u, o);
  const n = await w.ileRazy('password', pobierz);
  console.log('„password” w wyciekach:', n);
  sprawdz(n > 1000000, 'prawdziwa baza: password');
  const m = await w.ileRazy(w.noweHaslo(), pobierz);
  sprawdz(m === 0, 'prawdziwa baza: nowe hasło');
  const l = await w.listaWyciekow(pobierz, path.join(path.dirname(plik), 'prawdziwa.json'), { wymus: true });
  console.log('wycieki stron z hasłami:', l.length, 'np.', l.slice(0, 3).map(x => x.domena).join(', '));
  sprawdz(l.length > 50, 'prawdziwa lista wycieków');
}

console.log(bledy ? `błędów: ${bledy}` : 'wszystko dobrze');
process.exit(bledy ? 1 : 0);
