'use strict';

// Pasek LivePL w układzie „Reżyserka”: kanały po lewej, na dole nawigacja,
// pasek wiadomości, pole adresu (Ctrl+K), pobrane pliki, menu i zegar.

const api = window.livepl;
// macOS: skróty z ⌘ zamiast Ctrl (LivePL na Macu przyjmuje oba, a pokazuje te z Maca)
const NA_MACU = /Mac/.test(navigator.platform);
// „w dzień jak Windows” / „jak macOS” / „jak Linux” w opisie trybu automatycznego
const SYSTEM = NA_MACU ? 'macOS' : /Linux/.test(navigator.platform) ? 'Linux' : 'Windows';
const klaw = (t) => (NA_MACU ? String(t)
  .replace(/Ctrl\+Shift\+/g, '⇧⌘').replace(/Ctrl\s?\+\s?/g, '⌘').replace(/Ctrl /g, '⌘ ')
  .replace(/\(F5\)/g, '(⌘R)').replace(/Alt\+/g, '⌥').replace(/^F12$/, '⇧⌘I') : t);
if (NA_MACU) {
  document.documentElement.classList.add('mac');
  for (const e of document.querySelectorAll('[title]')) e.title = klaw(e.title);
  for (const e of document.querySelectorAll('kbd')) e.textContent = klaw(e.textContent);
}
const $ = (s) => document.querySelector(s);

// okno incognito: kolory i znak od pierwszej klatki (main.js dopisuje ?incognito=1), potem potwierdza w stanie
function ustawIncognito(tak) {
  document.documentElement.classList.toggle('incognito', tak);
  const znak = $('#znak-incognito');
  znak.hidden = !tak;
  if (tak && !znak.firstChild) znak.innerHTML = ikona('incognito') + '<span>Incognito</span>';
  // logo zawsze w wersji na ciemne tło
  const zrodlo = document.querySelector('#logo-start source');
  const img = document.querySelector('#logo-start img');
  if (zrodlo && img) {
    if (tak) { zrodlo.media = 'all'; } else { zrodlo.media = '(prefers-color-scheme: dark)'; }
  }
}
ustawIncognito(new URLSearchParams(location.search).get('incognito') === '1');

let S = null;
let ostatniaNakladka = -1;

$('#nowa').innerHTML = ikona('plus');
$('#wstecz').innerHTML = ikona('wstecz');
$('#odswiez').innerHTML = ikona('odswiez');
$('#pobrane').innerHTML = ikona('pobrane');
$('#przypnij').innerHTML = ikona('plus') + '<span>Dodaj</span>';
$('#przypnij').addEventListener('click', () => api.wyslij('przypnij'));
$('#tlumacz-glowny').insertAdjacentHTML('afterbegin', ikona('tlumacz'));
$('#tlumacz-opcje').innerHTML = ikona('dol');
$('#tlumacz-glowny').addEventListener('click', () => api.wyslij('tlumacz'));
$('#tlumacz-opcje').addEventListener('click', (e) => api.wyslij('tlumacz-opcje', ...podPrzyciskiem(e.currentTarget)));
$('#menu').innerHTML = ikona('menu');
$('#adres-ikona').innerHTML = ikona('szukaj');
$('#szukaj-ikona').innerHTML = ikona('szukaj');
$('#szukaj-wstecz').innerHTML = ikona('gora');
$('#szukaj-dalej').innerHTML = ikona('dol');
$('#szukaj-zamknij').innerHTML = ikona('zamknij');

// ---------------------------------------------------------------- kanały (programy)

const elementyProgramow = new Map();

// ikona programu: nasze mają swoje rysunki, przypięte strony ikonkę strony (albo globus)
function ustawIkoneProgramu(el, p) {
  const klucz = p.ikonka ? 'img:' + p.ikonka + (p.szeroki ? ':s' : '') : 'ik:' + p.ikona;
  if (el.dataset.ikona === klucz) return;
  el.dataset.ikona = klucz;
  const stara = el.querySelector('.ik');
  let nowa;
  if (p.ikonka) {
    nowa = new Image();
    nowa.className = 'ik ikonka-strony' + (p.szeroki ? ' szeroka' : '');
    nowa.alt = '';
    nowa.draggable = false;
    nowa.onerror = () => { el.dataset.ikona = ''; ustawIkoneProgramu(el, { ...p, ikonka: '' }); };
    nowa.src = p.ikonka;
  } else {
    const t = document.createElement('template');
    t.innerHTML = ikona(p.ikona);
    nowa = t.content.firstElementChild;
  }
  if (stara) stara.replaceWith(nowa);
  else el.prepend(nowa);
}

function rysujProgramy() {
  const nav = $('#programy');
  const obecne = new Set(S.programy.map((p) => p.id));
  for (const [id, el] of elementyProgramow) {
    if (!obecne.has(id)) {
      el.remove();
      elementyProgramow.delete(id);
    }
  }
  S.programy.forEach((p, idx) => {
    let el = elementyProgramow.get(p.id);
    if (!el) {
      el = document.createElement('button');
      el.type = 'button';
      el.className = 'program';
      el.dataset.id = p.id;
      el.draggable = true;
      el.addEventListener('click', () => api.wyslij('program', p.id));
      el.addEventListener('contextmenu', (e) => {
        e.preventDefault();
        api.wyslij('menu-programu', p.id, Math.round(e.clientX), Math.round(e.clientY));
      });
      elementyProgramow.set(p.id, el);
    }
    if (!przeciagany && nav.children[idx] !== el) nav.insertBefore(el, nav.children[idx] || null);
    ustawIkoneProgramu(el, p);
    // podpis pod ikoną tylko wtedy, gdy ktoś go ustawił w menu ikony (prawy klik)
    let podpis = el.querySelector('.podpis-ikony');
    if (p.podpis) {
      if (!podpis) {
        podpis = document.createElement('span');
        podpis.className = 'podpis-ikony';
        podpis.setAttribute('aria-hidden', 'true');
        el.appendChild(podpis);
      }
      podpis.textContent = p.podpis;
    } else if (podpis) {
      podpis.remove();
    }
    el.classList.toggle('z-podpisem', !!p.podpis);
    el.classList.toggle('wlasny', !!p.wlasny);
    // bez podpisów pod ikonami: nazwa jest w podpowiedzi i dla czytników ekranu
    el.title = p.nazwa + (idx < 8 ? klaw(` (Ctrl+${idx + 1})`) : '');
    el.setAttribute('aria-label', p.nazwa);
    el.classList.toggle('aktywny', !!S.aktywna && S.aktywna.id === p.id);
    el.classList.toggle('otwarty', p.otwarty);
    el.classList.toggle('laduje', p.laduje && !p.licznik);
    el.classList.toggle('uspiony', !!p.uspiony);
    el.classList.toggle('miga', !!p.miga && !(S.aktywna && S.aktywna.id === p.id));

    ustawLicznik(el, p.licznik);

    let kropka = el.querySelector('.kropka');
    if (p.blad && !kropka) {
      kropka = document.createElement('span');
      kropka.className = 'kropka';
      kropka.title = 'Strona się nie wczytała';
      el.appendChild(kropka);
    } else if (!p.blad && kropka) {
      kropka.remove();
    }
  });
  pokazAktywna(nav, '.program.aktywny');
  odswiezWskazniki();
}

// czerwona liczba nieprzeczytanych na ikonie (z tytułu strony, np. „(3) Facebook”)
function ustawLicznik(el, ile) {
  let licznik = el.querySelector('.licznik');
  if (ile > 0) {
    if (!licznik) {
      licznik = document.createElement('span');
      licznik.className = 'licznik';
      el.appendChild(licznik);
    }
    licznik.textContent = ile > 99 ? '99+' : String(ile);
  } else if (licznik) {
    licznik.remove();
  }
}

// ---------------------------------------------------------------- dodatkowe karty

const elementyKart = new Map();

function rysujKarty() {
  const nav = $('#karty');
  const obecne = new Set(S.karty.map((k) => k.id));
  for (const [id, el] of elementyKart) {
    if (!obecne.has(id)) {
      el.remove();
      elementyKart.delete(id);
    }
  }
  S.karty.forEach((k, i) => {
    let el = elementyKart.get(k.id);
    if (!el) {
      el = document.createElement('button');
      el.type = 'button';
      el.className = 'karta';
      el.dataset.id = k.id;
      el.draggable = true;
      el.innerHTML = '<span class="ikonka"></span><span class="x" title="' + klaw('Zamknij kartę (Ctrl+W)') + '">' + ikona('zamknij') + '</span>';
      el.addEventListener('click', (e) => {
        if (e.target.closest('.x')) api.wyslij('zamknij', k.id);
        else api.wyslij('karta', k.id);
      });
      el.addEventListener('auxclick', (e) => { if (e.button === 1) api.wyslij('zamknij', k.id); });
      el.addEventListener('mousedown', (e) => { if (e.button === 1) e.preventDefault(); });
      el.addEventListener('contextmenu', (e) => {
        e.preventDefault();
        api.wyslij('menu-karty', k.id, Math.round(e.clientX), Math.round(e.clientY));
      });
      elementyKart.set(k.id, el);
    }
    if (!przeciagany && nav.children[i] !== el) nav.insertBefore(el, nav.children[i] || null);
    el.title = (k.odAI ? `${k.tytul} (otwarta przez AI)` : k.tytul) + (k.uspiona ? ' · uśpiona, otworzy się od nowa' : '');
    el.classList.toggle('od-ai', !!k.odAI);
    el.classList.toggle('uspiona', !!k.uspiona);
    el.classList.toggle('miga', !!k.miga && !(S.aktywna && S.aktywna.id === k.id));
    ustawLicznik(el, k.licznik);
    el.classList.toggle('aktywna', !!S.aktywna && S.aktywna.id === k.id);
    el.classList.toggle('laduje', k.laduje);
    const miejsce = el.querySelector('.ikonka');
    const zrodlo = k.ikonka || '';
    // karta bez ikonki strony: globus, a w oknie incognito kapelusz z okularami (projekt w Figmie)
    const zastepcza = S.okno && S.okno.incognito ? 'incognito' : 'strona';
    if (miejsce.dataset.zrodlo !== zrodlo + '|' + zastepcza) {
      miejsce.dataset.zrodlo = zrodlo + '|' + zastepcza;
      if (zrodlo) {
        const img = new Image();
        img.alt = '';
        img.draggable = false;
        img.onerror = () => { miejsce.innerHTML = ikona(zastepcza); };
        img.src = zrodlo;
        miejsce.replaceChildren(img);
      } else {
        miejsce.innerHTML = ikona(zastepcza);
      }
    }
  });
  // kreska dzieli programy i karty: w nowym oknie (bez programów) jej nie ma
  $('#kreska').hidden = S.karty.length === 0 || S.programy.length === 0;
  pokazAktywna(nav, '.karta.aktywna');
  odswiezWskazniki();
}

// ---------------------------------------------------------------- dużo ikon: przewijanie i strzałki
// Gdy programy albo karty się nie mieszczą, lista przewija się kółkiem myszy, a nad i pod nią
// pojawia się strzałka z liczbą ukrytych ikon. Aktywna karta zawsze jest widoczna.

const LISTY = [
  { nav: $('#programy'), gora: $('#programy-gora'), dol: $('#programy-dol'), co: 'programów' },
  { nav: $('#karty'), gora: $('#karty-gora'), dol: $('#karty-dol'), co: 'kart' }
];

const ostatnioAktywna = new WeakMap();
function pokazAktywna(nav, selektor) {
  const el = nav.querySelector(selektor);
  if (!el || ostatnioAktywna.get(nav) === el) return;
  ostatnioAktywna.set(nav, el);
  el.scrollIntoView({ block: 'nearest' });
}

// ikona liczy się jako schowana, gdy nie widać jej całej (Karol, 25.11: ucięta ikona też potrzebuje strzałki);
// gdy wszystko się mieści, strzałek nie ma
function ukryteIkony(nav) {
  const gora = nav.scrollTop;
  const dol = gora + nav.clientHeight;
  let nad = 0;
  let pod = 0;
  let migaNad = false;
  let migaPod = false;
  for (const el of nav.children) {
    if (el.offsetTop < gora - 1) { nad++; migaNad = migaNad || el.classList.contains('miga'); }
    else if (el.offsetTop + el.offsetHeight > dol + 1) { pod++; migaPod = migaPod || el.classList.contains('miga'); }
  }
  return { nad, pod, migaNad, migaPod };
}

function odswiezWskazniki() {
  ulozPasek();
  for (const l of LISTY) {
    const { nad, pod, migaNad, migaPod } = ukryteIkony(l.nav);
    l.gora.classList.toggle('miga', migaNad);
    l.dol.classList.toggle('miga', migaPod);
    const ustaw = (b, ile, kierunek) => {
      b.hidden = ile === 0;
      if (!ile) return;
      const tekst = String(ile);
      if (b.dataset.tekst !== kierunek + tekst) {
        b.dataset.tekst = kierunek + tekst;
        b.innerHTML = ikona(kierunek) + '<span>' + tekst + '</span>';
      }
      b.title = `${kierunek === 'gora' ? 'Wyżej' : 'Niżej'}: jeszcze ${ile} ${l.co}. Kliknij albo przewiń kółkiem myszy`;
    };
    ustaw(l.gora, nad, 'gora');
    ustaw(l.dol, pod, 'dol');
    l.nav.classList.toggle('dalej-gora', l.nav.scrollTop > 1);
    l.nav.classList.toggle('dalej-dol', l.nav.scrollTop + l.nav.clientHeight < l.nav.scrollHeight - 1);
  }
}

for (const l of LISTY) {
  const przewin = (kierunek) => l.nav.scrollBy({ top: kierunek * Math.max(40, l.nav.clientHeight - 48), behavior: 'smooth' });
  l.gora.addEventListener('click', () => przewin(-1));
  l.dol.addEventListener('click', () => przewin(1));
  // przy przeciąganiu: najechanie na strzałkę przewija listę
  l.gora.addEventListener('dragover', (e) => { e.preventDefault(); l.nav.scrollBy({ top: -14 }); });
  l.dol.addEventListener('dragover', (e) => { e.preventDefault(); l.nav.scrollBy({ top: 14 }); });
  l.nav.addEventListener('scroll', odswiezWskazniki, { passive: true });
  new ResizeObserver(odswiezWskazniki).observe(l.nav);
}

// ---------------------------------------------------------------- kreska między zapisanymi a kartami
// Kreskę można złapać myszą (albo strzałkami na klawiaturze) i przesunąć: w dół widać więcej zapisanych stron,
// w górę więcej kart (Karol, 25.11). Wysokość listy programów jest zapamiętana w ustawieniach; pod kreską
// zawsze zostaje miejsce na jedną kartę. Dwuklik wraca do układu automatycznego.

const kreskaEl = $('#kreska');
// najmniej około dwóch ikon: strzałki leżą na krawędziach listy, więc między nimi zostaje cała ikona
const NAJMNIEJ_PROGRAMOW = 100;
const NAJMNIEJ_KART = 100;
const WSZYSTKIE_PROGRAMY = 9999; // „pokaż wszystkie zapisane”, ile zmieści okno
let wysokoscProgramow = null; // null: automatycznie
let ciagniecie = null;

const wysokoscTresci = (nav) => {
  const ost = nav.lastElementChild;
  if (!ost) return 0;
  return ost.offsetTop + ost.offsetHeight + parseFloat(getComputedStyle(nav).paddingBottom || 0);
};

// Dzieli miejsce między listę programów (zapisanych stron) a listę kart. Automatycznie karty dostają tyle,
// ile potrzebują, ale najwyżej 30% miejsca (co najmniej jedną kartę), a programy resztę. Po przesunięciu
// kreski programy mają zapamiętaną wysokość, a pod kreską zostaje miejsce na jedną kartę.
// (Liczymy sami, bo flexbox przy ukrytych strzałkach potrafił wypchnąć przycisk nowej karty poza pasek.)
function ulozPasek() {
  const programy = $('#programy');
  const karty = $('#karty');
  // miejsce na obie listy: wysokość boku bez logo, strzałek, kreski i przycisku nowej karty
  let inne = 0;
  for (const el of $('#bok').children) {
    if (el.classList.contains('lista') || el.hidden) continue;
    const s = getComputedStyle(el);
    if (s.display === 'none') continue;
    inne += el.getBoundingClientRect().height + parseFloat(s.marginTop) + parseFloat(s.marginBottom);
  }
  const miejsce = $('#bok').clientHeight - inne;
  if (miejsce <= 0) return;
  const tresc = wysokoscTresci(programy);
  const trescKart = wysokoscTresci(karty);
  let h;
  if (wysokoscProgramow && !$('#kreska').hidden) {
    h = Math.min(wysokoscProgramow, tresc, miejsce - Math.min(NAJMNIEJ_KART, trescKart));
  } else {
    h = Math.min(tresc, miejsce - Math.min(trescKart, Math.max(NAJMNIEJ_KART, Math.round(miejsce * 0.3))));
  }
  h = Math.round(Math.max(Math.min(NAJMNIEJ_PROGRAMOW, tresc), h));
  if (programy.style.height !== h + 'px') {
    programy.style.flex = '0 0 auto';
    programy.style.height = h + 'px';
    // po zmianie wysokości aktywny program i aktywna karta zostają widoczne
    for (const [nav, sel] of [[programy, '.program.aktywny'], [karty, '.karta.aktywna']]) {
      const a = nav.querySelector(sel);
      if (a) a.scrollIntoView({ block: 'nearest' });
    }
  }
}

function zapiszWysokosc() {
  const programy = $('#programy');
  const h = Math.round(programy.getBoundingClientRect().height);
  // kreska pod ostatnią zapisaną stroną: wszystkie zapisane strony zostają widoczne, także po dodaniu nowych
  wysokoscProgramow = h >= wysokoscTresci(programy) - 1 ? WSZYSTKIE_PROGRAMY : h;
  api.wyslij('wysokosc-programow', wysokoscProgramow);
}

kreskaEl.title = 'Przeciągnij w dół, by widzieć więcej zapisanych stron, albo w górę, by widzieć więcej kart. Dwuklik: jak na początku';
kreskaEl.addEventListener('pointerdown', (e) => {
  if (e.button !== 0) return;
  e.preventDefault();
  kreskaEl.setPointerCapture(e.pointerId);
  ciagniecie = { y: e.clientY, h: $('#programy').getBoundingClientRect().height };
  kreskaEl.classList.add('ciagnie');
  document.body.classList.add('ciagnie-kreske');
});
kreskaEl.addEventListener('pointermove', (e) => {
  if (!ciagniecie) return;
  wysokoscProgramow = Math.max(NAJMNIEJ_PROGRAMOW, Math.round(ciagniecie.h + e.clientY - ciagniecie.y));
  odswiezWskazniki();
});
const puscKreske = () => {
  if (!ciagniecie) return;
  ciagniecie = null;
  kreskaEl.classList.remove('ciagnie');
  document.body.classList.remove('ciagnie-kreske');
  zapiszWysokosc();
};
kreskaEl.addEventListener('pointerup', puscKreske);
kreskaEl.addEventListener('pointercancel', puscKreske);
kreskaEl.addEventListener('lostpointercapture', puscKreske);
kreskaEl.addEventListener('dblclick', () => {
  wysokoscProgramow = null;
  odswiezWskazniki();
  api.wyslij('wysokosc-programow', null);
});
kreskaEl.addEventListener('keydown', (e) => {
  if (e.key !== 'ArrowUp' && e.key !== 'ArrowDown') return;
  e.preventDefault();
  const teraz = $('#programy').getBoundingClientRect().height;
  wysokoscProgramow = Math.max(NAJMNIEJ_PROGRAMOW, Math.round(teraz + (e.key === 'ArrowDown' ? 48 : -48)));
  odswiezWskazniki();
  zapiszWysokosc();
});
new ResizeObserver(() => odswiezWskazniki()).observe($('#bok'));

// ---------------------------------------------------------------- przestawianie ikon przeciąganiem
// Ikonę programu albo kartę można chwycić myszą i upuścić wyżej lub niżej. Programy zapamiętują
// kolejność w ustawieniach, karty tylko do zamknięcia LivePL. Przeciąganie działa w obrębie jednej listy.

let przeciagany = null;
let kolejnoscPrzed = '';

const idsListy = (nav) => [...nav.children].map((el) => el.dataset.id).filter(Boolean);

for (const l of LISTY) {
  const nav = l.nav;
  nav.addEventListener('dragstart', (e) => {
    const el = e.target.closest && e.target.closest('.program, .karta');
    if (!el || el.parentNode !== nav) return;
    przeciagany = el;
    kolejnoscPrzed = idsListy(nav).join(',');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('application/x-livepl-ikona', '1');
    setTimeout(() => { if (przeciagany === el) { el.classList.add('przeciagana'); nav.classList.add('przeciaganie'); } }, 0);
  });
  nav.addEventListener('dragover', (e) => {
    if (!przeciagany || przeciagany.parentNode !== nav) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = 'move';
    // wstawiamy przed pierwszą ikonę, której środek jest pod kursorem
    const przed = [...nav.children].find((el) => el !== przeciagany && e.clientY < el.getBoundingClientRect().top + el.offsetHeight / 2) || null;
    if (przed !== przeciagany.nextSibling) nav.insertBefore(przeciagany, przed);
  });
  nav.addEventListener('drop', (e) => { if (przeciagany) e.preventDefault(); });
  nav.addEventListener('dragend', (e) => {
    const el = przeciagany;
    przeciagany = null;
    if (!el) return;
    el.classList.remove('przeciagana');
    nav.classList.remove('przeciaganie');
    // karta upuszczona poza oknem LivePL otwiera się w nowym oknie, w miejscu upuszczenia (projekt w Figmie, 16.12)
    const pozaOknem = (e.screenX || e.screenY) && (e.screenX < window.screenX || e.screenY < window.screenY ||
      e.screenX > window.screenX + window.outerWidth || e.screenY > window.screenY + window.outerHeight);
    if (nav.id === 'karty' && e.dataTransfer.dropEffect === 'none' && pozaOknem) {
      api.wyslij('karta-do-okna', el.dataset.id, Math.round(e.screenX), Math.round(e.screenY));
      odswiezWskazniki();
      return;
    }
    const ids = idsListy(nav);
    if (ids.join(',') !== kolejnoscPrzed) {
      if (nav.id === 'programy') api.wyslij('kolejnosc-programow', ids);
      else api.wyslij('przesun-karte', el.dataset.id, ids.indexOf(el.dataset.id));
    }
    odswiezWskazniki();
  });
}

// ---------------------------------------------------------------- pasek na dole

const forma = $('#adres-forma');
const pole = $('#adres');

function ladnyAdres(url) {
  try {
    const u = new URL(url);
    if (!/^https?:$/.test(u.protocol)) return url;
    let reszta = u.pathname + u.search;
    if (reszta === '/') reszta = '';
    try { reszta = decodeURI(reszta); } catch { /* zostaje zakodowane */ }
    return u.host.replace(/^www\./, '') + reszta;
  } catch {
    return url;
  }
}

function rysujDol() {
  const a = S.aktywna;
  $('#przypnij').hidden = !(a && a.przypinalna);
  $('#wstecz').disabled = !a || !a.wstecz;

  const odswiez = $('#odswiez');
  const laduje = !!(a && a.laduje);
  if (odswiez.dataset.tryb !== String(laduje)) {
    odswiez.dataset.tryb = String(laduje);
    odswiez.innerHTML = ikona(laduje ? 'stop' : 'odswiez');
    odswiez.title = laduje ? 'Zatrzymaj' : klaw('Odśwież (F5)');
    odswiez.setAttribute('aria-label', laduje ? 'Zatrzymaj' : 'Odśwież');
  }
  $('#ladowanie').classList.toggle('tak', laduje);

  // gdzie jesteśmy
  let nazwa = '';
  let adres = '';
  if (a) {
    const p = a.program ? S.programy.find((x) => x.id === a.id) : null;
    nazwa = p ? p.nazwa : (a.adres ? (a.tytul || 'Strona') : 'Nowa karta');
    adres = a.blad ? 'strona się nie wczytała' : ladnyAdres(a.adres || '');
  }
  $('#miejsce-nazwa').textContent = nazwa;
  $('#miejsce-adres').textContent = adres;
  $('#miejsce').title = a && a.adres ? a.adres : '';
  rysujSsl(a ? a.ssl : null);
  rysujAI();
  rysujTlumacza(a ? a.tlumacz : null);

  rysujWiadomosci();

  const zoom = $('#zoom');
  zoom.hidden = !a || a.zoom === 100;
  if (a) zoom.textContent = a.zoom + '%';

  const menu = $('#menu');
  menu.classList.toggle('nowe', !!S.aktualizacjaGotowa);
  menu.title = S.aktualizacjaGotowa ? 'Menu: jest nowa wersja LivePL (O programie)' : 'Menu';

  const pob = $('#pobrane');
  pob.classList.toggle('trwa', S.pobieranie.trwa > 0);
  pob.style.setProperty('--postep', String(S.pobieranie.procent || 0));

  if (document.activeElement === pole && a && !pole.dataset.edytowane) {
    pole.value = a.adres || '';
  }

  const nazwaOkna = S.okno && S.okno.incognito ? 'LivePL (incognito)' : 'LivePL';
  document.title = a && a.tytul ? `${a.tytul} – ${nazwaOkna}` : nazwaOkna;
}

// tłumacz przy adresie: widać go tylko na stronach w innym języku (albo już przetłumaczonych).
// Kliknięcie tłumaczy całą stronę albo wraca do oryginału; strzałka obok otwiera opcje.
function rysujTlumacza(t) {
  const box = $('#tlumacz');
  box.hidden = !t;
  if (!t) return;
  const opisy = {
    propozycja: ['Przetłumacz', `Język strony: ${t.nazwa}. Przetłumaczyć na polski?`],
    pobieranie: [t.pobieranie != null ? `Pobieram ${t.pobieranie}%` : 'Przygotowuję…', 'Pobieram słownik do tłumaczenia (tylko za pierwszym razem dla tego języka)'],
    trwa: [t.procent != null && t.procent < 100 ? `Tłumaczę ${t.procent}%` : 'Tłumaczę…', `Tłumaczę z języka: ${t.nazwa}. Kliknij, żeby pokazać oryginał`],
    gotowe: ['Pokaż oryginał', `Przetłumaczono z języka: ${t.nazwa}. Kliknij, żeby wrócić do oryginału`],
    blad: ['Nie przetłumaczono', (t.blad || 'Tłumacz napotkał błąd') + '. Kliknij, żeby spróbować jeszcze raz']
  };
  const [tekst, tytul] = opisy[t.stan] || opisy.propozycja;
  const glowny = $('#tlumacz-glowny');
  box.dataset.stan = t.stan;
  glowny.querySelector('.napis').textContent = tekst;
  glowny.title = tytul;
  glowny.setAttribute('aria-label', tytul);
  const postep = t.stan === 'pobieranie' ? t.pobieranie : t.stan === 'trwa' ? t.procent : null;
  box.style.setProperty('--postep', String(postep == null ? 0 : postep));
}

// wyraźna informacja, czy strona ma aktywny certyfikat SSL
function rysujSsl(ssl) {
  const b = $('#ssl');
  b.hidden = !ssl;
  if (!ssl) return;
  let klasa = 'ok';
  let ik = 'klodka';
  let tekst = 'SSL aktywny';
  let opis = 'Połączenie szyfrowane. Kliknij, żeby zobaczyć certyfikat.';
  const dni = ssl.waznyDo ? Math.floor((ssl.waznyDo - Date.now()) / 86400000) : null;
  if (ssl.stan === 'brak') {
    klasa = 'zly'; ik = 'klodka-otwarta'; tekst = 'Brak SSL';
    opis = 'Połączenie nieszyfrowane. Nie wpisuj tu haseł.';
  } else if (ssl.stan === 'zly') {
    klasa = 'zly'; ik = 'uwaga'; tekst = 'Certyfikat nieprawidłowy';
    opis = 'Certyfikat strony jest nieprawidłowy.';
  } else if (dni !== null && dni < 14) {
    klasa = 'uwaga'; tekst = dni <= 0 ? 'SSL wygasa dziś' : `SSL wygasa za ${dni} ${dni === 1 ? 'dzień' : 'dni'}`;
  }
  if (b.dataset.klucz !== klasa + tekst) {
    b.dataset.klucz = klasa + tekst;
    b.className = klasa;
    b.innerHTML = ikona(ik) + '<span></span>';
    b.querySelector('span').textContent = klasa === 'ok' ? '' : tekst;
    b.querySelector('span').hidden = klasa === 'ok';
  }
  b.title = klasa === 'ok' ? 'SSL aktywny. ' + opis : opis;
  b.setAttribute('aria-label', klasa === 'ok' ? 'SSL aktywny' : tekst);
}

// Pasek wiadomości u góry pokazuje jedną wiadomość naraz. Nowe (z ostatnich 15 minut) i wszystkie miejsca,
// gdzie czekają nieprzeczytane, zmieniają się w tym samym miejscu co kilka sekund, np. Poczta, potem Facebook
// (Karol, 25.11 i 6.12: „miało przenikać, gdzie czekają nieodebrane wiadomości”). Najnowsza wiadomość
// pokazuje się od razu. Najechanie myszą zatrzymuje zmianę, a „2/3” przełącza na następną.
const ROTACJA_MS = 4500;
const SWIEZA_MS = 8000; // świeża wiadomość stoi dłużej
const rotacja = { kolejka: [], id: null, widziane: new Set(), pauza: false, pierwszy: true, zegar: null };

// każda pokazana wiadomość stoi pełny czas; najechanie myszą albo schowane okno wstrzymuje zmianę
function zaplanujRotacje(ms) {
  clearTimeout(rotacja.zegar);
  if (rotacja.kolejka.length < 2) return;
  rotacja.zegar = setTimeout(() => {
    if (rotacja.pauza || document.hidden) return zaplanujRotacje(ROTACJA_MS);
    nastepnaWiadomosc();
  }, ms || ROTACJA_MS);
}

function zrodloWiadomosci(w) {
  if (!w.zrodlo || !S) return null;
  return (S.programy || []).find((p) => p.id === w.zrodlo) || (S.karty || []).find((k) => k.id === w.zrodlo) || null;
}

function przyciskWiadomosci(w, ktora, ile) {
  const b = document.createElement('button');
  b.type = 'button';
  b.className = 'wiad' + (w.nowa ? ' nowa' : '');
  b.title = w.tekst;
  // ikona strony, z której przyszła wiadomość; bez niej kropka jak dotąd
  const zr = zrodloWiadomosci(w);
  let znak;
  if (zr && (zr.ikonka || zr.ikona)) {
    znak = document.createElement('span');
    znak.className = 'zrodlo-wiad' + (zr.szeroki ? ' szerokie' : '');
    if (zr.ikonka) {
      const img = new Image();
      img.alt = '';
      img.draggable = false;
      img.onerror = () => { znak.innerHTML = window.ikona('strona'); };
      img.src = zr.ikonka;
      znak.appendChild(img);
    } else {
      znak.innerHTML = window.ikona(zr.ikona);
    }
  } else {
    znak = document.createElement('span');
    znak.className = 'kropka-wiad';
  }
  const czas = document.createElement('span');
  czas.className = 'czas';
  czas.textContent = w.czas;
  const t = document.createElement('span');
  t.className = 'tekst-wiad';
  t.textContent = w.tekst;
  b.append(znak, czas, t);
  if (ile > 1) {
    const nr = document.createElement('span');
    nr.className = 'ktora-wiad';
    nr.setAttribute('role', 'button');
    nr.title = 'Następna wiadomość';
    nr.textContent = `${ktora + 1}/${ile}`;
    b.appendChild(nr);
  }
  const x = document.createElement('span');
  x.className = 'usun-wiad';
  x.setAttribute('role', 'button');
  x.setAttribute('aria-label', 'Usuń z paska');
  x.title = 'Usuń z paska';
  x.innerHTML = window.ikona('zamknij');
  b.appendChild(x);
  b.addEventListener('click', (e) => {
    if (e.target.closest('.usun-wiad')) api.wyslij('wiadomosc-usun', w.id);
    else if (e.target.closest('.ktora-wiad')) nastepnaWiadomosc();
    else api.wyslij('wiadomosc', w.id);
  });
  return b;
}

function pokazWiadomosc(animuj) {
  const box = $('#wiadomosci');
  const lista = S.wiadomosci || [];
  const i = rotacja.kolejka.indexOf(rotacja.id);
  const w = lista.find((x) => x.id === rotacja.id);
  if (!w) return;
  const b = przyciskWiadomosci(w, Math.max(0, i), rotacja.kolejka.length);
  if (animuj) b.classList.add('wchodzi');
  box.replaceChildren(b);
}

function nastepnaWiadomosc() {
  const k = rotacja.kolejka;
  if (k.length < 2) return;
  rotacja.id = k[(k.indexOf(rotacja.id) + 1) % k.length];
  pokazWiadomosc(true);
  zaplanujRotacje(ROTACJA_MS);
}

function rysujWiadomosci() {
  const box = $('#wiadomosci');
  const lista = S.wiadomosci || [];
  // ikony źródeł też w kluczu: ikonka karty dochodzi zwykle chwilę po wiadomości
  const ikony = lista.map((w) => { const z = zrodloWiadomosci(w); return z ? (z.ikonka || z.ikona || '') : ''; });
  const klucz = JSON.stringify(lista) + '|' + ikony.join(',') + '|' + (S.aktywna ? S.aktywna.tytul : '');
  if (box.dataset.klucz === klucz) return;
  box.dataset.klucz = klucz;
  if (!lista.length) {
    rotacja.kolejka = [];
    rotacja.id = null;
    box.replaceChildren();
    const c = document.createElement('span');
    c.className = 'cisza';
    c.translate = false; // tytuł strony: tekst ze strony, nie z LivePL
    c.textContent = S.aktywna && S.aktywna.tytul ? S.aktywna.tytul : '';
    box.appendChild(c);
    return;
  }
  const nowe = lista.filter((w) => w.nowa || w.czeka).map((w) => w.id);
  rotacja.kolejka = nowe.length ? nowe : [lista[0].id];
  // świeża wiadomość (której pasek jeszcze nie pokazał) wchodzi od razu; przy starcie bez animacji
  const swieza = lista.find((w) => !rotacja.widziane.has(w.id));
  for (const w of lista) rotacja.widziane.add(w.id);
  let animuj = false;
  let czas = 0;
  if (swieza && rotacja.kolejka.includes(swieza.id)) {
    animuj = !rotacja.pierwszy && rotacja.id !== swieza.id;
    rotacja.id = swieza.id;
    czas = SWIEZA_MS;
  } else if (!rotacja.kolejka.includes(rotacja.id)) {
    rotacja.id = rotacja.kolejka[0];
    czas = ROTACJA_MS;
  }
  rotacja.pierwszy = false;
  pokazWiadomosc(animuj);
  // zmiana kolejki bez nowej wiadomości (np. usunięta) nie skraca czasu pokazywanej
  if (czas || !rotacja.zegar) zaplanujRotacje(czas || ROTACJA_MS);
}

$('#wiadomosci').addEventListener('mouseenter', () => { rotacja.pauza = true; });
$('#wiadomosci').addEventListener('mouseleave', () => { rotacja.pauza = false; });

// pole adresu
forma.addEventListener('submit', (e) => {
  e.preventDefault();
  const tekst = pole.value.trim();
  if (!tekst) return;
  api.wyslij('idz', tekst, false);
  pole.blur();
});

pole.addEventListener('keydown', (e) => {
  if (e.key === 'Enter' && e.altKey) {
    e.preventDefault();
    api.wyslij('idz', pole.value.trim(), true);
    pole.blur();
  } else if (e.key === 'Escape') {
    e.preventDefault();
    pole.blur();
    api.wyslij('oddaj-fokus');
  }
});

pole.addEventListener('input', () => { pole.dataset.edytowane = '1'; });

pole.addEventListener('focus', () => {
  if (!pole.dataset.edytowane && S && S.aktywna) pole.value = S.aktywna.adres || '';
  requestAnimationFrame(() => pole.select());
});

pole.addEventListener('blur', () => {
  pole.value = '';
  delete pole.dataset.edytowane;
});

api.na('fokus-adres', (adres) => {
  delete pole.dataset.edytowane;
  pole.value = typeof adres === 'string' ? adres : (S && S.aktywna ? S.aktywna.adres || '' : '');
  pole.focus();
  pole.select();
});

$('#wstecz').addEventListener('click', () => api.wyslij('wstecz'));
$('#odswiez').addEventListener('click', () => {
  api.wyslij(S && S.aktywna && S.aktywna.laduje ? 'zatrzymaj' : 'odswiez');
});
$('#nowa').addEventListener('click', () => api.wyslij('nowa'));
// logo LivePL u góry paska: strona startowa (Karol, 6.12)
$('#logo-start').addEventListener('click', () => api.wyslij('start'));
$('#zoom').addEventListener('click', () => api.wyslij('powiekszenie', 0));

// panel otwiera się pod przyciskiem (górny pasek), wyrównany do jego prawej krawędzi
function podPrzyciskiem(el) {
  const r = el.getBoundingClientRect();
  return [Math.round(r.right), Math.round(r.bottom)];
}

// lampka „AI” jak „na antenie” w studiu: przygaszona, gdy dostęp jest włączony, czerwona, gdy AI działa;
// ramka strony świeci, gdy AI działa na karcie, którą właśnie widać
function rysujAI() {
  const ai = S.ai || { poziom: 'wylaczony' };
  const b = $('#ai');
  const wlaczony = ai.poziom && ai.poziom !== 'wylaczony';
  b.hidden = !wlaczony;
  b.classList.toggle('dziala', !!ai.dziala);
  $('#ai-opis').textContent = ai.dziala ? `${ai.kto} ${ai.opis}` : '';
  const rodzaj = ai.poziom === 'pelny' ? 'czytanie i działanie' : 'tylko czytanie';
  b.title = ai.dziala
    ? `${ai.kto} ${ai.opis}. Kliknij, żeby zobaczyć albo zatrzymać`
    : `Dostęp dla AI włączony (${rodzaj}). Kliknij, żeby zmienić albo wyłączyć`;
  b.setAttribute('aria-label', b.title);
  $('#ramka-strony').classList.toggle('ai', !!ai.dziala && !!S.aktywna && ai.kartaId === S.aktywna.id);
}

$('#ai').addEventListener('click', (e) => {
  const r = e.currentTarget.getBoundingClientRect();
  api.wyslij('ai', Math.round(r.right), Math.round(r.top));
});

$('#ssl').addEventListener('click', (e) => {
  const r = e.currentTarget.getBoundingClientRect();
  api.wyslij('ssl', Math.round(r.left), Math.round(r.top));
});

$('#menu').addEventListener('click', (e) => api.wyslij('menu', ...podPrzyciskiem(e.currentTarget)));
$('#pobrane').addEventListener('click', (e) => {
  e.currentTarget.classList.remove('nowe');
  api.wyslij('pobrane', ...podPrzyciskiem(e.currentTarget));
});

// przyciski wtyczek (.livepl-dodatek) obok pobranych, np. Dostępność; klik otwiera okienko wtyczki,
// a przycisk z akcją (mikrofon Dyktowania) od razu ją robi; jego okienko jest pod prawym przyciskiem myszy
function rysujDodatki() {
  const lista = S.dodatkiPasek || [];
  const pasek = $('#dodatki-pasek');
  const klucz = JSON.stringify(lista);
  if (pasek.dataset.klucz === klucz) return;
  pasek.dataset.klucz = klucz;
  pasek.replaceChildren(...lista.map(d => {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'dodatek-przycisk' + (d.aktywny ? ' aktywny' : '') + (d.nagrywa ? ' nagrywa' : '') + (d.laduje ? ' laduje' : '');
    if (d.klik) b.setAttribute('aria-pressed', d.nagrywa ? 'true' : 'false');
    b.dataset.id = d.id;
    b.title = d.tytul + (d.skrot ? ` (${d.skrot})` : '');
    b.setAttribute('aria-label', d.tytul);
    b.innerHTML = ikona(d.ikona);
    b.addEventListener('click', (e) => {
      if (d.klik) api.wyslij('dodatek-klik', d.id);
      else api.wyslij('dodatek-panel', d.id, ...podPrzyciskiem(e.currentTarget));
    });
    b.addEventListener('contextmenu', (e) => {
      e.preventDefault();
      api.wyslij('dodatek-panel', d.id, ...podPrzyciskiem(e.currentTarget));
    });
    return b;
  }));
}

// skrót klawiszowy wtyczki: okienko pod jej przyciskiem
api.na('dodatek-otworz', (id) => {
  const b = [...document.querySelectorAll('#dodatki-pasek .dodatek-przycisk')].find(x => x.dataset.id === id);
  if (b) api.wyslij('dodatek-panel', id, ...podPrzyciskiem(b));
});

// ---------------------------------------------------------------- szukanie na stronie

const dol = $('#dol');
const szukajBox = $('#szukaj');
const szukajPole = $('#szukaj-tekst');
const szukajWynik = $('#szukaj-wynik');

function otworzSzukanie(opcje) {
  const bylo = !szukajBox.hidden;
  szukajBox.hidden = false;
  dol.classList.add('szuka');
  szukajPole.focus();
  szukajPole.select();
  if (opcje && opcje.dalej && szukajPole.value) {
    api.wyslij('szukaj', szukajPole.value, { wstecz: !!opcje.wstecz, nowe: !bylo });
  }
}

function zamknijSzukanie(oddajFokus) {
  if (szukajBox.hidden) return;
  szukajBox.hidden = true;
  dol.classList.remove('szuka');
  szukajWynik.textContent = '';
  if (oddajFokus) api.wyslij('szukaj-koniec');
}

szukajPole.addEventListener('input', () => {
  api.wyslij('szukaj', szukajPole.value, { nowe: true });
  if (!szukajPole.value) szukajWynik.textContent = '';
});

szukajPole.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') {
    e.preventDefault();
    if (szukajPole.value) api.wyslij('szukaj', szukajPole.value, { wstecz: e.shiftKey, nowe: false });
  } else if (e.key === 'Escape') {
    e.preventDefault();
    zamknijSzukanie(true);
  }
});

$('#szukaj-dalej').addEventListener('click', () => { if (szukajPole.value) api.wyslij('szukaj', szukajPole.value, { nowe: false }); });
$('#szukaj-wstecz').addEventListener('click', () => { if (szukajPole.value) api.wyslij('szukaj', szukajPole.value, { wstecz: true, nowe: false }); });
$('#szukaj-zamknij').addEventListener('click', () => zamknijSzukanie(true));

api.na('szukaj-otworz', otworzSzukanie);
api.na('szukaj-zamknij', () => zamknijSzukanie(false));
api.na('szukaj-wynik', (w) => {
  if (!szukajPole.value) { szukajWynik.textContent = ''; return; }
  szukajWynik.textContent = w.wszystkie ? `${w.biezacy} z ${w.wszystkie}` : 'brak';
  szukajWynik.classList.toggle('brak', !w.wszystkie);
});

api.na('pobrano', (p) => {
  if (!p.blad) $('#pobrane').classList.add('nowe');
});

// ---------------------------------------------------------------- zegar

function zegar() {
  const d = new Date();
  $('#zegar').textContent = String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
}
zegar();
setInterval(zegar, 10000);

// ---------------------------------------------------------------- tryb dzień i noc (przy zegarze)
// klik: auto → dzień → noc → auto; LivePL zapamiętuje wybór.
// Automatycznie: noc od zachodu do wschodu słońca (Leszno), w dzień jak Windows.

const MOTYWY = {
  auto: { ikona: 'automat', nazwa: 'automatycznie', dalej: 'dzien' },
  dzien: { ikona: 'slonce', nazwa: 'dzień', dalej: 'noc' },
  noc: { ikona: 'ksiezyc', nazwa: 'noc', dalej: 'auto' }
};
const przyciskMotywu = $('#motyw');
let narysowanyMotyw = '';

function rysujMotyw() {
  const m = MOTYWY[S && S.motyw] ? S.motyw : 'auto';
  const noc = S && S.motywNoc;
  let opis = MOTYWY[m].nazwa;
  if (m === 'auto') {
    opis += noc ? `, noc od zachodu do wschodu słońca (${noc.od}–${noc.do}), w dzień jak ${SYSTEM}`
      : `, noc od zachodu do wschodu słońca, w dzień jak ${SYSTEM}`;
  }
  const tytul = 'Tryb: ' + opis + '. Kliknij: ' + MOTYWY[MOTYWY[m].dalej].nazwa;
  if (m + tytul === narysowanyMotyw) return;
  narysowanyMotyw = m + tytul;
  przyciskMotywu.innerHTML = ikona(MOTYWY[m].ikona);
  przyciskMotywu.title = tytul;
  przyciskMotywu.dataset.motyw = m;
}

przyciskMotywu.addEventListener('click', () => {
  const m = MOTYWY[S && S.motyw] ? S.motyw : 'auto';
  api.wyslij('motyw', MOTYWY[m].dalej);
});

// ---------------------------------------------------------------- liczba nieprzeczytanych na pasku zadań

function rysujNakladke() {
  const n = S.nieprzeczytane || 0;
  if (n === ostatniaNakladka) return;
  ostatniaNakladka = n;
  if (!n) { api.wyslij('nakladka', null); return; }
  const c = document.createElement('canvas');
  c.width = 32;
  c.height = 32;
  const g = c.getContext('2d');
  g.fillStyle = '#b0261f';
  g.beginPath();
  g.roundRect(1, 1, 30, 30, 7);
  g.fill();
  const tekst = n > 99 ? '99+' : String(n);
  g.fillStyle = '#fff';
  g.font = `bold ${tekst.length >= 3 ? 13 : tekst.length === 2 ? 17 : 20}px "Segoe UI", sans-serif`;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText(tekst, 16, 17);
  api.wyslij('nakladka', c.toDataURL('image/png'), `Nieprzeczytane: ${n}`);
}

// ---------------------------------------------------------------- start

api.na('stan', (s) => {
  S = s;
  ustawIncognito(!!(S.okno && S.okno.incognito));
  if (!ciagniecie) wysokoscProgramow = S.wysokoscProgramow || null;
  rysujProgramy();
  rysujKarty();
  rysujDol();
  rysujNakladke();
  rysujMotyw();
  rysujDodatki();
});

document.addEventListener('contextmenu', (e) => {
  if (!e.target.closest('input')) e.preventDefault();
});

api.wyslij('gotowa');
