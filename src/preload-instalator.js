'use strict';
// Okno instalatora LivePL: tylko te wywołania widzi strona instalatora.
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
// tylko gdy LivePL nie jest po polsku (flaga od src/jezyk.js): po polsku okno nie czeka przy starcie na żadną odpowiedź
if (process.argv.some((a) => a.startsWith('--livepl-jezyk='))) {
  try {
    const j = ipcRenderer.sendSync('livepl:jezyk');
    if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
  } catch { /* zostaje po polsku */ }
}

contextBridge.exposeInMainWorld('instalator', {
  stan: () => ipcRenderer.invoke('instalator:stan'),
  instaluj: (opcje) => ipcRenderer.invoke('instalator:instaluj', { pulpit: !!(opcje && opcje.pulpit), ca: !!(opcje && opcje.ca) }),
  odinstaluj: (opcje) => ipcRenderer.invoke('instalator:odinstaluj', { dane: !!(opcje && opcje.dane) }),
  naPostep: (fn) => ipcRenderer.on('postep', (e, d) => fn(d)),
  uruchomLivePL: () => ipcRenderer.send('instalator:uruchom-livepl'),
  zamknij: () => ipcRenderer.send('instalator:zamknij'),
  restartuj: () => ipcRenderer.send('instalator:restart'),
  minimalizuj: () => ipcRenderer.send('instalator:minimalizuj')
});
