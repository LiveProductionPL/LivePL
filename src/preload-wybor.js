'use strict';
const { contextBridge, ipcRenderer } = require('electron');

// język LivePL (pakiet języka, src/jezyk.js): słownik dla ui/jezyk.js, zanim strona zacznie się rysować
try {
  const j = ipcRenderer.sendSync('livepl:jezyk');
  if (j) contextBridge.exposeInMainWorld('jezykLivePL', j);
} catch { /* zostaje po polsku */ }

contextBridge.exposeInMainWorld('wybor', {
  lista: () => ipcRenderer.invoke('wybor:lista'),
  wybierz: (id, dzwiek) => ipcRenderer.send('wybor:wynik', { id, dzwiek: !!dzwiek }),
  anuluj: () => ipcRenderer.send('wybor:wynik', null)
});
