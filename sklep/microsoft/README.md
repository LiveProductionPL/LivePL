# LivePL w Microsoft Store

Karol 27.12.2026: „Najpierw LivePL” (pierwsza aplikacja Live Production w Microsoft Store).

Microsoft Store przyjmuje zwykły instalator EXE (bez paczki MSIX). LivePL zostaje taki sam jak z app.livepl.eu:
instaluje się dla jednego użytkownika, bez uprawnień administratora, i sam się aktualizuje. Store tylko
pokazuje stronę LivePL i uruchamia nasz instalator.

## Warunki Store i jak je spełniamy

| Warunek | LivePL |
|---|---|
| Instalator offline, nie pobierający | `LivePL-Instalator-<wersja>-pelny.exe` (pakiet w środku) |
| Instalacja po cichu (zasada 10.2.9) | `--cicho`: bez okien, kod 0 to sukces, 1 to błąd, opis błędu w `%TEMP%\LivePL-instalacja.txt` (od 0.1.43) |
| Plik pod adresem się nie zmienia | adres z numerem wersji, a budowa odmawia nadpisania gotowej wersji |
| Podpis certyfikatem z zaufanego urzędu | Certum Open Source Code Signing, znacznik czasu Certum |
| Aplikacja sama się aktualizuje | tak, aktualizacje LivePL (`src/aktualizacje.js`) |
| Przeglądarka: Chromium albo Gecko najwyżej 2 wersje za najnowszą (zasada 10.2.1) | Electron 45 ma Chromium 156, a Chrome 159 (27.12.2026), więc dziś 3 wersje za. Electron 46 (Chromium 160) jest w becie |

W trybie cichym instalator robi skrót tylko w menu Start, bez skrótu na pulpicie, i nie dodaje urzędu LivePL do
Windows. LivePL zaproponuje urząd po pierwszym starcie, jak dziś.

## Pola zgłoszenia (Partner Center → Aplikacje i gry → Nowy produkt → Aplikacja EXE lub MSI)

**Pakiet**
- Adres pakietu: `https://app.livepl.eu/pobierz/LivePL-Instalator-<wersja>-pelny.exe`
- Architektura: x64
- Typ aplikacji: EXE
- Parametry instalatora: `--cicho`
- Języki: polski, angielski
- Kody wyjścia: 0 sukces, 1 błąd instalacji

**Strona w Store** (pl-PL i en-US)
- Nazwa: LivePL
- Opis: [pl-PL/opis.txt](pl-PL/opis.txt), [en-US/opis.txt](en-US/opis.txt)
- Krótki opis: „Przeglądarka Live Production: programy firmy, karty i tłumacz stron” / „The Live Production browser: company apps, tabs and a page translator”
- Słowa do wyszukiwania: przeglądarka, LivePL, Live Production, poczta, tłumacz stron
- Ikona 1:1: `assets/icon.png` (512 × 512)
- Zrzuty ekranu: co najmniej 1, najlepiej 4, 1366 × 768 albo większe, z czystego profilu testowego (`LIVEPL_DANE`), bez prywatnej poczty
- Polityka prywatności: https://livepl.eu/polityka-prywatnosci
- Strona: https://app.livepl.eu/
- Prawa autorskie: Copyright © 2026 Live Production Karol Kowalski
- Kategoria: Produktywność
- Cena: bezpłatna, wszystkie rynki
- Klasyfikacja wiekowa: ankieta IARC w Partner Center (przeglądarka z dostępem do całego internetu)

## Kolejność

1. Karol zakłada konto w Partner Center, typ „Firma”, na Live Production, i rezerwuje nazwę „LivePL”.
2. Wydanie LivePL z trybem `--cicho` (0.1.43), za zgodą Karola. Najlepiej razem z Electronem 46, gdy wyjdzie stabilny.
3. Zrzuty ekranu i zgłoszenie. Microsoft sprawdza aplikację zwykle kilka dni.
