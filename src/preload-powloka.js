'use strict';
// Pasek boczny i górny: tylko te wywołania widzi strona paska.
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
// tylko gdy LivePL nie jest po polsku (flaga od src/jezyk.js): po polsku okno nie czeka przy starcie na żadną odpowiedź
if (process.argv.some((a) => a.startsWith('--livepl-jezyk='))) {
  try {
    const j = ipcRenderer.sendSync('livepl:jezyk');
    if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
  } catch { /* zostaje po polsku */ }
}

const KANALY = ['stan', 'fokus-adres', 'szukaj-otworz', 'szukaj-zamknij', 'szukaj-wynik', 'pobrano', 'dodatek-otworz'];

contextBridge.exposeInMainWorld('livepl', {
  wyslij: (akcja, ...argumenty) => ipcRenderer.send('powloka', akcja, ...argumenty),
  na: (kanal, fn) => {
    if (!KANALY.includes(kanal)) return;
    ipcRenderer.on(kanal, (e, dane) => fn(dane));
  }
});
