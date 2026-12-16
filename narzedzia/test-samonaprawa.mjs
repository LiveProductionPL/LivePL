// Test decyzji samonaprawy szarego okna: node narzedzia/test-samonaprawa.mjs
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const s = require('../src/samonaprawa.js');

const GB = 1024 * 1024;
let bledy = 0;
const sprawdz = (w, opis) => { console.log((w ? 'OK   ' : 'BŁĄD ') + opis); if (!w) bledy++; };

// komputer Karola 16.12.2026: RAM 16 GB, wolne 1,15 GB; pamięć wirtualna 63,6 GB, zajęte 59,6 GB
const karol = { total: 16 * GB, free: 1.15 * GB, swapTotal: 63.6 * GB, swapFree: 4.0 * GB };
sprawdz(s.brakPamieci(karol, 'win32') === true, 'Windows Karola 15–16.12: brak pamięci');
sprawdz(s.brakPamieci({ total: 16 * GB, free: 6 * GB, swapTotal: 63.6 * GB, swapFree: 30 * GB }, 'win32') === false, 'Windows ze sporym zapasem: pamięci dość');
sprawdz(s.brakPamieci({ total: 8 * GB, free: 3 * GB, swapTotal: 12 * GB, swapFree: 1 * GB }, 'win32') === true, 'Windows: mniej niż 1,5 GB pamięci wirtualnej to brak');
sprawdz(s.brakPamieci({ total: 16 * GB, free: 0.5 * GB, swapTotal: 63 * GB, swapFree: 40 * GB }, 'win32') === true, 'Windows: wolne poniżej 5% RAM to brak');
sprawdz(s.brakPamieci({ total: 16 * GB, free: 4 * GB, swapTotal: 2 * GB, swapFree: 0 }, 'linux') === false, 'Linux: pełny swap przy wolnym RAM to nie brak');
sprawdz(s.brakPamieci({ total: 16 * GB, free: 0.4 * GB, swapTotal: 0, swapFree: 0 }, 'linux') === true, 'Linux: wolne poniżej 5% RAM to brak');
sprawdz(s.brakPamieci({ total: 16 * GB, free: 0.1 * GB }, 'darwin') === null, 'Mac: nie oceniamy');
sprawdz(s.brakPamieci(null, 'win32') === null, 'brak danych: nie wiadomo');

const teraz = Date.parse('2026-12-16T08:00:00Z');
sprawdz(s.decyzja({ brakPamieci: true, ostatniaNaprawa: 0, teraz }) === 'pamiec', 'brak pamięci: okienko, bez samego restartu');
sprawdz(s.decyzja({ brakPamieci: false, ostatniaNaprawa: undefined, teraz }) === 'restart', 'pamięci dość, pierwszy raz: sam restart');
sprawdz(s.decyzja({ brakPamieci: null, ostatniaNaprawa: teraz - 2 * 3600e3, teraz }) === 'restart', 'nie wiadomo, poprzednia naprawa 2 h temu: sam restart');
sprawdz(s.decyzja({ brakPamieci: false, ostatniaNaprawa: teraz - 5 * 60e3, teraz }) === 'znowu', 'naprawa 5 min temu: okienko zamiast drugiego restartu');
for (const r of ['pamiec', 'znowu']) {
  const t = s.komunikat(r);
  sprawdz(t.message && t.detail && t.detail.length < 400, `okienko „${r}” ma tytuł i krótki opis`);
}
sprawdz(s.komunikat('pamiec', true).detail.includes('jak po kliknięciu X'), 'okienko z listą mówi, że zamykanie jest jak kliknięcie X');
sprawdz(s.komunikat('pamiec-ok').message === 'Pamięci jest już dość', 'po zamknięciu programów: „Pamięci jest już dość”');

// lista programów do zamknięcia (wiersze jak z PowerShell na komputerze Karola 16.12)
const p = require('../src/pamiec.js');
const MB = 1024 * 1024;
const wiersze = [
  { sciezka: 'C:\\Program Files\\WindowsApps\\Claude_19\\app\\Claude.exe', nazwa: 'claude', opis: 'Claude', pidy: [1, 2, 3], bajty: 13.2 * 1024 * MB },
  { sciezka: 'C:\\Users\\vecik\\AppData\\Local\\Discord\\app-1\\Discord.exe', nazwa: 'Discord', opis: 'Discord', pidy: [4], bajty: 990 * MB },
  { sciezka: 'C:\\Windows\\Explorer.EXE', nazwa: 'explorer', opis: 'Eksplorator Windows', pidy: [5], bajty: 440 * MB },
  { sciezka: 'C:\\Users\\vecik\\AppData\\Local\\Programs\\LivePL\\LivePL.exe', nazwa: 'LivePL', opis: 'LivePL', pidy: [6], bajty: 1500 * MB },
  { sciezka: 'C:\\Program Files\\WindowsApps\\OpenAI.Codex\\app\\Codex.exe', nazwa: 'Codex', opis: 'Codex', pidy: [7], bajty: 1.1 * 1024 * MB },
  { sciezka: 'C:\\Program Files\\Notepad\\Notepad.exe', nazwa: 'Notepad', opis: 'Notatnik', pidy: [8], bajty: 110 * MB },
  { sciezka: 'C:\\Program Files\\X\\Duzy.exe', nazwa: 'Duzy', opis: '', pidy: [9], bajty: 500 * MB }
];
const wybrane = p.wybierzProgramy(wiersze, { pomin: 'C:\\Users\\vecik\\AppData\\Local\\Programs\\LivePL\\LivePL.exe' });
sprawdz(wybrane.map(x => x.nazwa).join(',') === 'Claude,Codex,Discord', 'trzy największe: Claude, Codex, Discord (bez LivePL, Eksploratora i małych)');
sprawdz(wybrane[0].pidy.join() === '1,2,3', 'program ma wszystkie swoje procesy do zamknięcia');
sprawdz(p.wybierzProgramy(wiersze, { pomin: '', ile: 5 }).some(x => x.nazwa === 'Duzy'), 'bez opisu: nazwa procesu');
sprawdz(p.wybierzProgramy([{ sciezka: 'C:\\x\\atrapa.exe', nazwa: 'atrapa', opis: ' ', pidy: [1], bajty: 400 * MB }])[0].nazwa === 'atrapa', 'opis ze spacji: nazwa procesu (test 16.12)');
sprawdz(!p.wybierzProgramy(wiersze, { pomin: '', ile: 9 }).some(x => /livepl/i.test(x.nazwa)), 'LivePL nigdy nie proponuje zamknięcia siebie');
sprawdz(p.wybierzProgramy(null).length === 0 && p.wybierzProgramy([{}]).length === 0, 'zła odpowiedź PowerShell: pusta lista');
sprawdz(p.rozmiar(13.2 * 1024 * MB) === '13,2 GB' && p.rozmiar(990 * MB) === '990 MB', 'rozmiary: 13,2 GB i 990 MB');

console.log(bledy ? `\nbłędów: ${bledy}` : '\nwszystko dobrze');
process.exit(bledy ? 1 : 0);
