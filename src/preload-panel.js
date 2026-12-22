'use strict';
// Panel LivePL (menu, ustawienia, pobrane pliki): tylko te wywołania widzi strona panelu.
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
// tylko gdy LivePL nie jest po polsku (flaga od src/jezyk.js): po polsku okno nie czeka przy starcie na żadną odpowiedź
if (process.argv.some((a) => a.startsWith('--livepl-jezyk='))) {
  try {
    const j = ipcRenderer.sendSync('livepl:jezyk');
    if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
  } catch { /* zostaje po polsku */ }
}

contextBridge.exposeInMainWorld('panel', {
  na: (fn) => ipcRenderer.on('panel:dane', (e, dane) => fn(dane)),
  akcja: (nazwa, arg) => ipcRenderer.send('panel:akcja', nazwa, arg),
  wysokosc: (h) => ipcRenderer.send('panel:wysokosc', h)
});
