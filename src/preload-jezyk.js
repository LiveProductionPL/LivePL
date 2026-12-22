'use strict';
// Okienka LivePL bez innych wywołań (np. Licencje): tylko słownik pakietu języka (zob. src/jezyk.js).
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
try {
  const j = ipcRenderer.sendSync('livepl:jezyk');
  if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
} catch { /* zostaje po polsku */ }
