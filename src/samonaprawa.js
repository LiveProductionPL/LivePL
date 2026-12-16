'use strict';
// Samonaprawa szarego okna (zgłoszenie Karola 16.12.2026: „przeglądarka LivePL coś mi chyba robi problemy”).
// 15.12 inne programy zajęły na jego komputerze prawie całą pamięć (59,6 z 63,6 GB). Windows zamknął zawieszony
// LivePL, a po ponownym starcie padł proces grafiki (GPU) i już nie wstał. Bez niego okno jest jednolicie szare,
// choć program działa. Tu są same decyzje, bez Electronu, żeby dało się je sprawdzić:
// node narzedzia/test-samonaprawa.mjs

const GB = 1024 * 1024; // process.getSystemMemoryInfo() podaje kilobajty

const CZEKAJ_NA_GRAFIKE = 8000; // Chromium zwykle sam uruchamia proces grafiki w ciągu sekundy
const PRZERWA_MIEDZY_NAPRAWAMI = 30 * 60 * 1000; // druga awaria w ciągu 30 min: bez kolejnego samego restartu
const PRZERWA_MIEDZY_PYTANIAMI = 15 * 60 * 1000;

// true: brakuje pamięci, false: jest dość, null: nie wiadomo (np. Mac nie podaje pamięci wirtualnej).
// Windows: swapTotal to limit pamięci wirtualnej (RAM + plik wymiany), swapFree to ile jeszcze można zająć.
// Linux: swap to osobna partycja, więc tam patrzymy tylko na wolną pamięć RAM.
function brakPamieci(info, platforma = process.platform) {
  if (!info || !(info.total > 0)) return null;
  const { total, free, swapTotal, swapFree } = info;
  if (platforma === 'win32' && swapTotal > 0 && Number.isFinite(swapFree)) {
    if (swapFree < Math.max(1.5 * GB, swapTotal * 0.1)) return true;
  }
  if (platforma === 'darwin') return null; // macOS trzyma pamięć w podręcznej, „wolna” bywa zawsze mała
  if (Number.isFinite(free)) return free < total * 0.05;
  return null;
}

// Proces grafiki nie wrócił. Co robimy:
//  'pamiec'   – brakuje pamięci: okienko z prośbą o zamknięcie programów (sam restart nic by nie dał),
//  'znowu'    – LivePL już niedawno sam się uruchomił z tego powodu: okienko z radą o restarcie komputera,
//  'restart'  – LivePL uruchamia się ponownie sam, karty wracają jak po aktualizacji.
function decyzja({ brakPamieci: brak, ostatniaNaprawa, teraz = Date.now() }) {
  if (brak === true) return 'pamiec';
  if (ostatniaNaprawa && teraz - ostatniaNaprawa < PRZERWA_MIEDZY_NAPRAWAMI) return 'znowu';
  return 'restart';
}

// Treść okienka: 'pamiec' (z listą programów do zamknięcia albo bez), 'pamiec-ok' (po zamknięciu jest już dość)
// i 'znowu'.
function komunikat(rodzaj, zLista = false) {
  if (rodzaj === 'pamiec') {
    const wstep = 'Inne programy zajęły prawie całą pamięć komputera. Przez to LivePL przestał wyświetlać strony i jego okno może być szare.\n\n';
    return {
      message: 'Na komputerze brakuje pamięci',
      detail: wstep + (zLista
        ? 'Najwięcej pamięci zajmują programy poniżej. Zamknij te, których nie używasz. Każdy zamknie się jak po kliknięciu X, więc zdąży zapytać o zapisanie pracy. Potem uruchom LivePL ponownie.'
        : 'Zamknij programy, których nie używasz, i uruchom LivePL ponownie. Jeśli to nie pomoże, uruchom ponownie komputer.')
    };
  }
  if (rodzaj === 'pamiec-ok') {
    return {
      message: 'Pamięci jest już dość',
      detail: 'Uruchom LivePL ponownie, żeby jego okno znowu działało. Karty wrócą.'
    };
  }
  return {
    message: 'LivePL znowu przestał wyświetlać obraz',
    detail: 'Przed chwilą LivePL już uruchomił się ponownie z tego powodu. Uruchom ponownie komputer, to zwykle pomaga.'
  };
}

module.exports = { brakPamieci, decyzja, komunikat, CZEKAJ_NA_GRAFIKE, PRZERWA_MIEDZY_NAPRAWAMI, PRZERWA_MIEDZY_PYTANIAMI };
