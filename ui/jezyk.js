'use strict';

// Język interfejsu LivePL. Polski jest wbudowany i jest językiem źródłowym: teksty w kodzie zostają po polsku.
// Inny język przychodzi w pakiecie języka (dodatek .livepl-dodatek, np. „jezyk-en”): słownik „polski tekst → tłumaczenie”
// i wzory dla tekstów z liczbami albo nazwami, np. „Pobrano {1} z {2}” → „Downloaded {1} of {2}”.
// Ten sam plik działa w procesie głównym (require) i na stronach LivePL (<script src="jezyk.js">).
// Na stronach słownik daje preload (window.jezykLivePL); bez niego wszystko zostaje po polsku.
// Strony nie wołają tłumaczenia przy każdym tekście: obserwator sam tłumaczy węzły tekstu i podpowiedzi
// (title, placeholder, aria-label, alt), gdy pojawią się w dokumencie. Treść stron i nazwy plików
// zostają, jak są: tłumaczą się tylko teksty, które są w słowniku. Element z translate="no" jest pomijany.

(function (glob) {
  const ATRYBUTY = ['title', 'placeholder', 'aria-label', 'alt'];
  const POMIN = new Set(['SCRIPT', 'STYLE', 'TEXTAREA', 'CODE', 'PRE']);

  function utworz(dane) {
    const kod = (dane && typeof dane.kod === 'string') ? dane.kod : 'pl';
    const slownik = (dane && dane.slownik) || {};
    const locale = (dane && dane.locale) || 'pl-PL';
    // wzór: polski tekst z {1}, {2}… → wyrażenie; najpierw dłuższe (więcej stałego tekstu), żeby ogólne nie wygrywały
    const wzory = ((dane && dane.wzory) || [])
      .filter(w => Array.isArray(w) && typeof w[0] === 'string' && typeof w[1] === 'string')
      .map(([z, na]) => {
        const nr = [];
        const zrodlo = z.replace(/[.*+?^$()|[\]\\]/g, '\\$&').replace(/\{(\d+)\}/g, (_, n) => { nr.push(n); return '([\\s\\S]*?)'; });
        const staly = z.replace(/\{\d+\}/g, '');
        return { re: new RegExp('^' + zrodlo + '$'), nr, na, stalyLen: staly.length, poczatek: z.split('{')[0] };
      })
      .sort((a, b) => b.stalyLen - a.stalyLen);
    const aktywny = kod !== 'pl' && (Object.keys(slownik).length > 0 || wzory.length > 0);

    function rdzen(s, glebokosc) {
      if (Object.prototype.hasOwnProperty.call(slownik, s)) return slownik[s];
      // „Gotowe.” przy „Gotowe” w słowniku: ta sama kropka na końcu
      const kropka = /[.:]$/.exec(s);
      if (kropka && Object.prototype.hasOwnProperty.call(slownik, s.slice(0, -1))) return slownik[s.slice(0, -1)] + kropka[0];
      if (glebokosc > 2) return null;
      for (const w of wzory) {
        if (w.poczatek && !s.startsWith(w.poczatek)) continue;
        const m = w.re.exec(s);
        if (!m) continue;
        const wartosci = {};
        w.nr.forEach((n, i) => { wartosci[n] = tekst(m[i + 1], glebokosc + 1); });
        return w.na.replace(/\{(\d+)\}/g, (_, n) => (n in wartosci ? wartosci[n] : ''));
      }
      // liczba i słowo z odmiany: „5 razy”, „0 zapisanych haseł”
      const liczba = /^(\d[\d\s.,]*?)\s+(\D[\s\S]*)$/.exec(s);
      if (liczba) { const w = rdzen(liczba[2], glebokosc + 1); if (w != null) return liczba[1] + ' ' + w; }
      // kawałki sklejone kropką środkową, a wewnątrz wartości także przecinkiem („Poczta, Panel serwera”)
      for (const sep of glebokosc > 0 ? [' · ', ', '] : [' · ']) {
        if (!s.includes(sep)) continue;
        let zmiana = false;
        const wynik = s.split(sep).map(z => { const w = rdzen(z, glebokosc + 1); if (w != null) { zmiana = true; return w; } return z; });
        if (zmiana) return wynik.join(sep);
      }
      // tekst sklejony z kilku zdań: każde zdanie osobno (np. „Gotowe. Windows ufa teraz urzędowi LivePL.”)
      const zdania = s.split(/(?<=[.!?…:])\s+(?=[A-ZĄĆĘŁŃÓŚŹŻ(„"0-9])/);
      if (zdania.length > 1) {
        let zmiana = false;
        const wynik = zdania.map(z => { const w = rdzen(z, glebokosc + 1); if (w != null) { zmiana = true; return w; } return z; });
        if (zmiana) return wynik.join(' ');
      }
      return null;
    }

    // tłumaczy jeden tekst; spacje na początku i końcu zostają (teksty sklejane z kawałków)
    function tekst(s, glebokosc = 0) {
      if (!aktywny || typeof s !== 'string' || !s) return s;
      const m = /^(\s*)([\s\S]*?)(\s*)$/.exec(s);
      if (!m[2] || !/[A-Za-ząćęłńóśźżĄĆĘŁŃÓŚŹŻ]/.test(m[2])) return s;
      const wynik = rdzen(m[2], glebokosc);
      return wynik == null ? s : m[1] + wynik + m[3];
    }

    // t('Pobrano {1} z {2}', a, b): tekst z miejscami na wartości, gdy kod składa go sam
    function t(s, ...wartosci) {
      let w = wartosci.length ? (aktywny ? (rdzen(s, 0) ?? s) : s) : tekst(s);
      if (wartosci.length) w = w.replace(/\{(\d+)\}/g, (c, n) => (wartosci[n - 1] !== undefined ? String(wartosci[n - 1]) : c));
      return w;
    }

    // menu Electrona: etykiety i podpowiedzi w szablonie, razem z podmenu
    function menu(szablon) {
      if (!aktywny || !Array.isArray(szablon)) return szablon;
      return szablon.map(p => {
        if (!p || typeof p !== 'object') return p;
        const n = { ...p };
        if (typeof n.label === 'string') n.label = tekst(n.label);
        if (typeof n.sublabel === 'string') n.sublabel = tekst(n.sublabel);
        if (typeof n.toolTip === 'string') n.toolTip = tekst(n.toolTip);
        if (Array.isArray(n.submenu)) n.submenu = menu(n.submenu);
        return n;
      });
    }

    // ---- strony LivePL

    const nasze = new WeakMap(); // węzeł → tekst, który sami wpisaliśmy (żeby nie tłumaczyć drugi raz)

    function pominiety(el) {
      for (let e = el; e && e.nodeType === 1; e = e.parentElement) {
        if (POMIN.has(e.tagName) || e.isContentEditable) return true;
        if (e.getAttribute && e.getAttribute('translate') === 'no') return true;
      }
      return false;
    }

    // test (LIVEPL_JEZYK_BRAKI=1): teksty, które zostały po polsku, do uzupełnienia słownika
    const braki = dane && dane.braki ? new Set() : null;
    const POLSKIE = /[ąćęłńóśźżĄĆĘŁŃÓŚŹŻ]|\b(i|w|z|na|nie|do|się|jest|oraz|albo|lub|tylko|strony?|karty?|wersja)\b/;
    if (braki && typeof glob === 'object') glob.__brakiJezyka = braki;

    function wezelTekstu(n) {
      const v = n.nodeValue;
      if (!v || nasze.get(n) === v) return;
      if (n.parentElement && pominiety(n.parentElement)) return;
      const w = tekst(v);
      nasze.set(n, w);
      if (w !== v) n.nodeValue = w;
      else if (braki && POLSKIE.test(v)) braki.add(v.trim());
    }

    function atrybuty(el) {
      for (const a of ATRYBUTY) {
        const v = el.getAttribute(a);
        if (!v) continue;
        const klucz = 'a:' + a;
        if (el[klucz] === v) continue;
        const w = tekst(v);
        el[klucz] = w;
        if (w !== v) el.setAttribute(a, w);
      }
      if (el.tagName === 'INPUT' && (el.type === 'button' || el.type === 'submit') && el.value && el['a:value'] !== el.value) {
        const w = tekst(el.value);
        el['a:value'] = w;
        if (w !== el.value) el.value = w;
      }
    }

    function tlumaczDom(korzen) {
      if (!aktywny || !korzen) return;
      if (korzen.nodeType === 3) { wezelTekstu(korzen); return; }
      if (korzen.nodeType === 1) {
        if (pominiety(korzen)) return;
        atrybuty(korzen);
      }
      if (korzen.nodeType !== 1 && korzen.nodeType !== 9 && korzen.nodeType !== 11) return;
      const doc = korzen.ownerDocument || korzen;
      const it = doc.createTreeWalker(korzen, 5 /* ELEMENT | TEXT */, {
        acceptNode: (n) => (n.nodeType === 1 && (POMIN.has(n.tagName) || n.getAttribute('translate') === 'no') ? 2 /* REJECT */ : 1)
      });
      for (let n = it.nextNode(); n; n = it.nextNode()) {
        if (n.nodeType === 3) wezelTekstu(n);
        else atrybuty(n);
      }
    }

    function obserwuj(doc) {
      if (!aktywny || !doc || !doc.documentElement) return;
      doc.documentElement.lang = kod;
      const o = new MutationObserver((zmiany) => {
        for (const z of zmiany) {
          if (z.type === 'childList') z.addedNodes.forEach(tlumaczDom);
          else if (z.type === 'characterData') wezelTekstu(z.target);
          else if (z.type === 'attributes' && z.target.nodeType === 1 && !pominiety(z.target)) atrybuty(z.target);
        }
      });
      o.observe(doc.documentElement, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: [...ATRYBUTY, 'value'] });
      tlumaczDom(doc.documentElement);
      if (doc.readyState === 'loading') doc.addEventListener('DOMContentLoaded', () => tlumaczDom(doc.documentElement));
    }

    return { kod, locale, aktywny, nazwa: (dane && dane.nazwa) || 'Polski', tekst, t, menu, tlumaczDom, obserwuj };
  }

  if (typeof module === 'object' && module.exports) {
    module.exports = { utworz };
  } else {
    const L = utworz(glob.jezykLivePL || null);
    glob.L = L;
    glob.JEZYK = L.kod;
    glob.LOCALE = L.locale;
    if (glob.document) L.obserwuj(glob.document);
  }
})(typeof window !== 'undefined' ? window : globalThis);
