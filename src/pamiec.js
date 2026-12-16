'use strict';
// Programy, które zajmują najwięcej pamięci, i ich zamykanie (Karol 16.12.2026: „może program zaproponować
// zamknięcie nieużywanych procesów, tak by zwolnić pamięć?”, potem „Tak, z zamykaniem”).
// Pokazujemy tylko programy z oknem na pulpicie, bez programów Windows i bez samego LivePL.
// Zamykanie najpierw jak kliknięcie X (program może zapytać o zapisanie), na siłę dopiero po zgodzie.
// Test części bez Windows: node narzedzia/test-samonaprawa.mjs

const path = require('path');

const MB = 1024 * 1024;
const PROG = 300 * MB; // mniejszych nie warto proponować
const ILE = 3;

// Programy Windows z oknem, których nie proponujemy (pulpit, pasek zadań, ustawienia)
const POMIJANE = new Set(['explorer', 'dwm', 'applicationframehost', 'textinputhost', 'systemsettings',
  'shellexperiencehost', 'searchhost', 'startmenuexperiencehost', 'lockapp', 'shellhost', 'widgets',
  'taskmgr', 'livepl']);

// wiersze z PowerShell: { sciezka, nazwa, opis, pidy, bajty } → najwięksi zjadacze pamięci
function wybierzProgramy(wiersze, { pomin = '', ile = ILE, prog = PROG } = {}) {
  const wlasna = String(pomin || '').toLowerCase();
  return (Array.isArray(wiersze) ? wiersze : [])
    .filter(w => w && w.sciezka && Array.isArray(w.pidy) && w.pidy.length && Number(w.bajty) >= prog)
    .filter(w => String(w.sciezka).toLowerCase() !== wlasna)
    .filter(w => !/^[a-z]:\\windows\\/i.test(w.sciezka))
    .filter(w => !POMIJANE.has(String(w.nazwa || '').toLowerCase()))
    .map(w => ({
      // opis bywa samą spacją (programy bez opisu w pliku .exe), wtedy nazwa procesu
      nazwa: (String(w.opis || '').trim() || String(w.nazwa || '').trim() || path.basename(w.sciezka, '.exe')).slice(0, 40),
      sciezka: w.sciezka,
      pidy: w.pidy.map(Number).filter(Number.isFinite),
      bajty: Number(w.bajty)
    }))
    .sort((a, b) => b.bajty - a.bajty)
    .slice(0, ile);
}

// 10,2 GB / 850 MB
function rozmiar(bajty) {
  if (bajty >= 1024 * MB) return (bajty / (1024 * MB)).toFixed(1).replace('.', ',') + ' GB';
  return Math.round(bajty / MB / 10) * 10 + ' MB';
}

// Pamięć liczymy jak Windows przy ostrzeżeniu o braku pamięci: prywatna (zajęta) pamięć wszystkich procesów
// z tego samego pliku .exe (np. Chrome ma dziesiątki procesów, okno ma tylko jeden). Ścieżkę i opis czytamy
// tylko dla procesów o nazwach programów z oknem: dla wszystkich ~400 procesów trwało to ponad 15 s.
const SKRYPT_LISTA = `
$okna = @{}
foreach ($p in (Get-Process | Where-Object { $_.MainWindowHandle -ne 0 })) { try { if ($p.Path) { $okna[$p.Path] = $p.Description } } catch {} }
$nazwy = @($okna.Keys | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) } | Select-Object -Unique)
if (-not $nazwy.Count) { [Console]::Out.Write('[]'); return }
$wyn = foreach ($g in (Get-Process -Name $nazwy -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $okna.ContainsKey($_.Path) } catch { $false } } | Group-Object Path)) {
  [pscustomobject]@{ sciezka = $g.Name; nazwa = $g.Group[0].ProcessName; opis = $okna[$g.Name]; pidy = @($g.Group | ForEach-Object { $_.Id }); bajty = ($g.Group | Measure-Object PrivateMemorySize64 -Sum).Sum }
}
[Console]::Out.Write((ConvertTo-Json -InputObject @($wyn) -Compress -Depth 3))
`;

async function programyZjadajacePamiec({ pomin = process.execPath } = {}) {
  if (process.platform !== 'win32') return [];
  const { powershell } = require('./powershell');
  const tekst = await powershell(SKRYPT_LISTA, {}, 15000);
  const wiersze = JSON.parse(tekst || '[]');
  // test: LIVEPL_TEST_PAMIEC_SCIEZKA = jedyny program, który wolno pokazać (atrapa z C:\claude\robocze\samonaprawa-test),
  // żeby w teście okienko nigdy nie proponowało zamknięcia prawdziwych programów
  const tylko = String(process.env.LIVEPL_TEST_PAMIEC_SCIEZKA || '').toLowerCase();
  if (tylko) return wybierzProgramy(wiersze.filter(w => w && String(w.sciezka).toLowerCase() === tylko), { pomin, prog: 0 });
  return wybierzProgramy(wiersze, { pomin });
}

function zyje(pid) {
  try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; }
}

const czekaj = (ms) => new Promise(r => setTimeout(r, ms));

// Jak kliknięcie X w głównym oknie każdego procesu z oknem. Tylko raz: drugi WM_CLOSE zamknąłby pytanie
// „Zapisać zmiany?” jako „Anuluj”. true, gdy po kilku sekundach żaden proces programu już nie działa.
async function zamknij(program, czas = 10000) {
  const { powershell } = require('./powershell');
  try {
    await powershell("foreach ($id in $env:LIVEPL_PIDY.Split(',')) { try { $p = Get-Process -Id ([int]$id); if ($p.MainWindowHandle -ne 0) { [void]$p.CloseMainWindow() } } catch {} }",
      { LIVEPL_PIDY: program.pidy.join(',') }, 10000);
  } catch { /* zostaje pytanie o zamknięcie na siłę */ }
  const koniec = Date.now() + czas;
  while (Date.now() < koniec) {
    if (!program.pidy.some(zyje)) return true;
    await czekaj(500);
  }
  return !program.pidy.some(zyje);
}

// Na siłę, jak „Zakończ zadanie” w Menedżerze zadań. Zwraca, ile procesów zostało (np. program administratora).
async function zamknijNaSile(program) {
  for (const pid of program.pidy) {
    try { process.kill(pid); } catch { /* już nie działa albo brak uprawnień */ }
  }
  await czekaj(1500);
  return program.pidy.filter(zyje).length;
}

module.exports = { wybierzProgramy, rozmiar, programyZjadajacePamiec, zamknij, zamknijNaSile };
