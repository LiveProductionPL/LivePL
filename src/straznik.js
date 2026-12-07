'use strict';
// Strażnik schowka i fałszywych weryfikacji (Karol, 7.12.2026: „Tak, zrób” na pomysł Connect LP po ataku
// ClickFix). Fałszywa strona „czy nie jesteś robotem” sama wkłada do schowka polecenie PowerShella i każe
// wkleić je do okna Uruchom (Win+R). LivePL sprawdza, co strona włożyła do schowka, i ostrzega.
//
// ocenPolecenie(tekst) → null | { poziom: 'grozne' | 'polecenie', powod }
//   'grozne'    – pobiera i uruchamia program, ukrywa okno, omija zasady albo ma zakodowaną treść;
//   'polecenie' – zwykłe polecenie systemowe (powershell, cmd, mshta …), groźne dopiero w ukryciu.
// Tylko rozpoznawanie, bez Electrona (sprawdzane w narzedzia/test-straznik.mjs).

const MAKS = 20000;

// pobieranie z internetu
const POBIERA = /\b(iwr|irm|invoke-webrequest|invoke-restmethod|start-bitstransfer|downloadstring|downloadfile|downloaddata|net\.webclient|wget(\.exe)?|curl(\.exe)?)\b/i;
// uruchamianie pobranego albo tekstu jako kodu
const URUCHAMIA = /\b(iex|invoke-expression|start-process|saps)\b|\|\s*(iex|ba?sh|zsh|sh|cmd|powershell|pwsh)\b|(^|[;&|]\s*)&\s*['"]?\.?[\\/]|-outfile\b|\.ps1\b|\.(bat|cmd|vbs|hta|msi|exe)\b/i;

const GROZNE = [
  [/\bmshta(\.exe)?\b/i, 'mshta'],
  [/\b(rundll32|regsvr32)(\.exe)?\b[^\n]*(https?:|\\\\|\/i:)/i, 'rundll32/regsvr32'],
  [/\bcertutil(\.exe)?\b[^\n]*-(urlcache|decode)/i, 'certutil'],
  [/\bbitsadmin(\.exe)?\b[^\n]*\/transfer/i, 'bitsadmin'],
  [/\bmsiexec(\.exe)?\b[^\n]*https?:/i, 'msiexec z internetu'],
  [/\b(powershell|pwsh)(\.exe)?\b[^\n]*\s-(w|wi|win|window|windowstyle)\s+['"]?(h|hid|hidden|1|min|minimized)\b/i, 'ukryte okno'],
  [/\s-(ep|ex|exe|exec|execution|executionpolicy)\s+['"]?(bypass|unrestricted|remotesigned)\b/i, 'ominięcie zasad'],
  [/\s-(e|ec|en|enc|enco|encod|encodedcommand)\s+[A-Za-z0-9+/=]{24,}/i, 'zakodowane polecenie'],
  [/\bfrombase64string\b/i, 'zakodowana treść'],
  [/\bbase64\s+(-d|--decode|-D)\b[^\n]*\|\s*(ba?sh|zsh|sh)\b/i, 'zakodowana treść'],
  [/\bosascript\b/i, 'osascript'],
  [/\bconhost(\.exe)?\b[^\n]*--headless/i, 'ukryte okno'],
  [/\b(add-mppreference|set-mppreference)\b/i, 'wyłączanie ochrony'],
  [/\bfinger(\.exe)?\s+\S+@\S+[^\n]*\|/i, 'finger']
];

// zwykłe polecenia systemowe (gdy strona kopiuje je po cichu, to i tak podejrzane)
const POLECENIE = /(^|[\s"'`;&|(])(powershell|pwsh|cmd|wscript|cscript|mshta|rundll32|regsvr32|msiexec|certutil|bitsadmin|schtasks|reg)(\.exe)?([\s"'`]|$)|\b(iwr|irm|iex|invoke-webrequest|invoke-restmethod|invoke-expression|start-process)\b|\bsudo\s|\b(curl|wget)\b[^\n]*\|\s*(ba?sh|zsh|sh)\b/i;

// dopisek dla oka ofiary, np. „# ✅ I am not a robot – reCAPTCHA Verification ID: 1234”
const DOPISEK = /(#|rem\s|::)[^\n]*(robot|captcha|recaptcha|verif|human|cloudflare|weryfik|człowiek|czlowiek)/i;

function ocenPolecenie(tekst) {
  if (typeof tekst !== 'string') return null;
  const t = tekst.slice(0, MAKS).replace(/[  -​　]/g, ' ');
  if (!t.trim()) return null;
  // długi tekst bez żadnej nazwy polecenia: zwykły tekst, szkoda czasu na resztę wzorców
  if (!POLECENIE.test(t) && !POBIERA.test(t) && !GROZNE.some(([w]) => w.test(t))) return null;
  if (POBIERA.test(t) && URUCHAMIA.test(t)) return { poziom: 'grozne', powod: 'pobiera i uruchamia program' };
  for (const [w, powod] of GROZNE) if (w.test(t)) return { poziom: 'grozne', powod };
  if (POLECENIE.test(t)) {
    if (DOPISEK.test(t)) return { poziom: 'grozne', powod: 'udaje weryfikację' };
    return { poziom: 'polecenie', powod: 'polecenie systemowe' };
  }
  return null;
}

// Darmowe hostingi, na których najczęściej stoją świeże strony oszustów (wpis bez kropki na początku =
// cała domena i jej poddomeny).
const DARMOWE = [
  'pages.dev', 'workers.dev', 'r2.dev', 'netlify.app', 'vercel.app', 'web.app', 'firebaseapp.com',
  'github.io', 'gitlab.io', 'glitch.me', 'onrender.com', 'fly.dev', 'railway.app', 'surge.sh', 'replit.app',
  'repl.co', 'herokuapp.com', 'azurewebsites.net', 'blob.core.windows.net', 'web.core.windows.net',
  'storage.googleapis.com', 'appspot.com', 's3.amazonaws.com', 'amplifyapp.com', 'deno.dev', 'webflow.io',
  'framer.app', 'framer.website', 'wixsite.com', 'weebly.com', 'square.site', 'godaddysites.com', 'blogspot.com',
  'carrd.co', 'neocities.org', '000webhostapp.com', 'ngrok.io', 'ngrok-free.app', 'trycloudflare.com',
  'my.id', 'biz.id', 'web.id'
];

function darmowyHosting(host) {
  const h = String(host || '').toLowerCase().replace(/\.$/, '');
  return DARMOWE.find(d => h === d || h.endsWith('.' + d)) || null;
}

// powód z ocenPolecenie prostymi słowami, do ostrzeżenia („Polecenie … uruchamia program w ukrytym oknie”)
const OPISY = {
  'pobiera i uruchamia program': 'pobiera z internetu i uruchamia program',
  'ukryte okno': 'uruchamia program w ukrytym oknie',
  'ominięcie zasad': 'omija zabezpieczenia systemu',
  'zakodowane polecenie': 'ma ukrytą, zakodowaną treść',
  'zakodowana treść': 'ma ukrytą, zakodowaną treść',
  'wyłączanie ochrony': 'wyłącza ochronę antywirusową',
  'udaje weryfikację': 'udaje weryfikację „nie jestem robotem”'
};
const opisPowodu = (powod) => OPISY[powod] || 'może uruchomić program albo zmienić ustawienia komputera';

module.exports = { ocenPolecenie, opisPowodu, darmowyHosting, DARMOWE };
