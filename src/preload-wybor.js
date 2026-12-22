'use strict';
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
// tylko gdy LivePL nie jest po polsku (flaga od src/jezyk.js): po polsku okno nie czeka przy starcie na żadną odpowiedź
if (process.argv.some((a) => a.startsWith('--livepl-jezyk='))) {
  try {
    const j = ipcRenderer.sendSync('livepl:jezyk');
    if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
  } catch { /* zostaje po polsku */ }
}

contextBridge.exposeInMainWorld('wybor', {
  lista: () => ipcRenderer.invoke('wybor:lista'),
  wybierz: (id, dzwiek) => ipcRenderer.send('wybor:wynik', { id, dzwiek: !!dzwiek }),
  anuluj: () => ipcRenderer.send('wybor:wynik', null)
});
