#!/bin/bash
# Zrzuty ekranu LivePL z symulatora iPhone'a (na Macach GitHuba, po zbudowaniu na symulator).
#   ios/narzedzia/zrzuty.sh <ścieżka do LivePL.app> <folder na zrzuty> [Poczta.app] [Connect.app] [TVML.app]
set -euo pipefail

APP="$1"
WYJSCIE="$2"
ID="eu.livepl.przegladarka"
mkdir -p "$WYJSCIE"

# najnowszy symulator iPhone'a w wersji Pro (bez Max), a gdy go nie ma, dowolny iPhone
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
dane = json.load(sys.stdin)["devices"]
def wersja(r):
    m = re.search(r"iOS-(\d+)-(\d+)", r)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)
kandydaci = []
for runtime, lista in dane.items():
    if "iOS" not in runtime:
        continue
    for u in lista:
        if u["name"].startswith("iPhone"):
            pro = "Pro" in u["name"] and "Max" not in u["name"]
            kandydaci.append((pro, wersja(runtime), u["name"], u["udid"]))
kandydaci.sort()
print(kandydaci[-1][3] if kandydaci else "")
')
if [ -z "$UDID" ]; then
  echo "Brak symulatora iPhone'a" >&2
  exit 1
fi
xcrun simctl list devices | grep "$UDID" || true

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$UDID" "$APP"

zrzut() {
  local nazwa="$1" wyglad="$2"
  shift 2
  xcrun simctl ui "$UDID" appearance "$wyglad"
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$ID" "$@"
  sleep 14
  xcrun simctl io "$UDID" screenshot "$WYJSCIE/$nazwa.png"
  echo "zrzut: $nazwa"
}

zrzut 1-start-dzien light
zrzut 2-start-noc dark
zrzut 3-poczta-dzien light -otworz poczta
zrzut 4-tvml-noc dark -otworz tvml
zrzut 5-liveproduction-dzien light -otworz liveproduction
zrzut 6-tlumacz-dzien light -otworz https://en.wikipedia.org/wiki/Poland

# Poczta LivePL (trzeci argument: ścieżka do Poczta.app)
if [ -n "${3:-}" ] && [ -d "$3" ]; then
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  ID="eu.livepl.poczta"
  xcrun simctl install "$UDID" "$3"
  zrzut 7-poczta-aplikacja-dzien light
  zrzut 8-poczta-aplikacja-noc dark
fi

# LivePL Connect (czwarty argument: ścieżka do Connect.app)
if [ -n "${4:-}" ] && [ -d "$4" ]; then
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  ID="eu.livepl.connect"
  xcrun simctl install "$UDID" "$4"
  zrzut 9-connect-dzien light
  zrzut 10-connect-noc dark
fi

# TVML (piąty argument: ścieżka do TVML.app)
if [ -n "${5:-}" ] && [ -d "$5" ]; then
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  ID="com.LiveProduction.TVML"
  xcrun simctl install "$UDID" "$5"
  zrzut 11-tvml-dzien light
  zrzut 12-tvml-noc dark
  # po polsku niezależnie od języka symulatora (-tvml-jezyk trafia do UserDefaults tylko na to uruchomienie)
  zrzut 12b-tvml-dzien-pl light -tvml-jezyk pl
  zrzut 13-tvml-pogoda light -ekran pogoda
  zrzut 13b-tvml-powiadomienia light -ekran powiadomienia -tvml-jezyk pl
  zrzut 14-tvml-artykul light -ekran artykul
  # wygląd z motywem: Wigilia (sanie przy logo) i Andrzejki (świeca przy logo, kolory Nocy wróżb)
  zrzut 18-tvml-wigilia dark -motyw wigilia -tvml-jezyk pl
  zrzut 19-tvml-andrzejki dark -motyw andrzejki -tvml-jezyk pl
  # „Zgłoś zdarzenie” w aplikacji (AlertWidok): pusty, wypełniony przykładem (dół), potwierdzenie; nic nie idzie do serwera
  zrzut 20-tvml-alert light -ekran alert -alert-natywny YES -tvml-jezyk pl
  zrzut 21-tvml-alert-wypelniony dark -ekran alert -alert-natywny YES -alert-przyklad YES -tvml-jezyk pl
  zrzut 22-tvml-alert-wyslany light -ekran alert -alert-natywny YES -alert-przyklad wyslane -tvml-jezyk pl
  # odtwarzacz filmu na pełnym ekranie w poziomie (nasz pasek zamiast przycisków YouTube)
  zrzut 23-tvml-film dark -ekran film -tvml-jezyk pl
  # podgląd szkicu aplikacji z panelu (kod QR): pasek pod banerem (bez pobierania szkicu z serwera)
  zrzut 24-tvml-podglad light -ekran podglad -tvml-jezyk pl
  # okno „Włączyć powiadomienia o nowych wpisach?” z pierwszego uruchomienia (w symulatorze tylko na ten zrzut)
  zrzut 25-tvml-pytanie-push dark -ekran pytanie-push -tvml-jezyk pl
  # baner Startu z panelu (blok banner, przykład) i belka motywu z adresem; nic nie idzie do serwera
  zrzut 26-tvml-baner light -ekran baner -tvml-jezyk pl
  zrzut 27-tvml-baner-noc dark -ekran baner -tvml-jezyk pl
  # TVML 2.4: kafelki i podstrona w bloku na Starcie
  zrzut 28-tvml-bloki24 light -ekran bloki24 -tvml-jezyk pl
  zrzut 29-tvml-bloki24-noc dark -ekran bloki24 -tvml-jezyk pl
  # TVML 2.5: treść artykułu w blokach (tabela, galeria, osadzenie, lista, cytat) i linki społecznościowe z panelu
  zrzut 32-tvml-bloki25 light -ekran bloki25 -tvml-jezyk pl
  zrzut 33-tvml-bloki25b dark -ekran bloki25b -tvml-jezyk pl
  zrzut 34-tvml-spolecznosc light -ekran spolecznosc -tvml-jezyk pl
  # TVML 2.6: zakładki pogody (weatherTabs na razie wyłączone w panelu, więc -pogoda-zakladki YES): góra, mapa gmin, zakładki
  # TVML 2.9: zakładki Teraz, Mapa, Godziny, 14 dni, Wideo (mapa z godzinami: -mapa-godziny-test, dopóki serwer ich nie podaje)
  zrzut 35-tvml-pogoda29-teraz light -ekran pogoda -pogoda-zakladki YES -tvml-jezyk pl
  zrzut 36-tvml-pogoda29-mapa light -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka mapa -tvml-jezyk pl
  zrzut 37-tvml-pogoda29-godziny dark -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka godziny -tvml-jezyk pl
  zrzut 38-tvml-pogoda29-dni light -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka dni -tvml-jezyk pl
  zrzut 39-tvml-pogoda29-wideo light -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka wideo -tvml-jezyk en
  zrzut 40-tvml-pogoda29-teraz-uk dark -ekran pogoda -pogoda-zakladki YES -tvml-jezyk uk
  zrzut 50-tvml-pogoda29-mapa-godziny light -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka mapa -mapa-godziny-test YES -mapa-pozycja 2 -tvml-jezyk pl
  zrzut 51-tvml-pogoda29-mapa-zmierzch light -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka mapa -mapa-godziny-test YES -mapa-pozycja 4 -tvml-jezyk pl
  zrzut 52-tvml-pogoda29-mapa-noc dark -ekran pogoda -pogoda-zakladki YES -pogoda-zakladka mapa -mapa-godziny-test YES -mapa-pozycja 9 -tvml-jezyk en
  # TVML 2.10: blok „Tydzień w regionie” w swoim miejscu z panelu (przed „Wideo wyróżnione”), Start przewinięty do niego
  zrzut 53-tvml-tydzien light -ekran tydzien -start-przewin tydzien -tvml-jezyk pl
  zrzut 54-tvml-tydzien-noc dark -ekran tydzien -start-przewin tydzien -tvml-jezyk en
  zrzut 55-tvml-tydzien-uk light -ekran tydzien -start-przewin tydzien -tvml-jezyk uk
  zrzut 56-tvml-tydzien-poprzednie light -ekran tydzien -tydzien-lista YES -tvml-jezyk pl
  # Start bez przewijania: co widać od razu po otwarciu (karuzela, pogoda, Alert, początek „Tygodnia”)
  zrzut 57-tvml-start-gora light -ekran tydzien -tvml-jezyk pl
  # TVML 2.10.1 (Karol 14.12: „Nie można włączyć tydzień w regionie od razu się wyłącza”): film „Tygodnia” otwarty sam
  # (-tydzien-film YES). Zrzut 58 z drugiego symulatora (iPhone Pro Max) usunięty 15.12: jego uruchomienie trwało 31 min
  # i budowa przekraczała limit 75 min; poprawkę Karol sprawdził na telefonie („Działa”).
  zrzut 59-tvml-tydzien-film light -ekran tydzien -start-przewin tydzien -tydzien-film YES -tvml-jezyk pl
  # TVML 2.11 (Karol 15.12: informacja, że program jest na żywo): czerwony pasek na górze Startu z /api/v1/live;
  # przykładowa transmisja (-transmisja-test YES), bo dopóki Facebook jest wyłączony w panelu, serwer odpowiada null
  zrzut 60-tvml-transmisja light -transmisja-test YES -tvml-jezyk pl
  zrzut 61-tvml-transmisja-noc dark -transmisja-test YES -tvml-jezyk en
  zrzut 62-tvml-transmisja-uk light -transmisja-test YES -tvml-jezyk uk
  # TVML 2.12 (Karol 16.12: „Po kliknięciu na zdjęcie może jakiś slider i duże zdjęcie?”, „problem z więcej, wygląd i wielkości
  # liter”, „miała być opcja wcag 2.1”): przeglądarka zdjęć (galeria artykułu 57535, drugie zdjęcie), Więcej, ekran „Wygląd
  # i dostępność” (pl, uk, wszystko włączone), artykuł przy 195% i wysoki kontrast (Start w dzień, artykuł w nocy)
  zrzut 63-tvml-zdjecia light -ekran zdjecia -tvml-jezyk pl
  zrzut 64-tvml-wiecej light -ekran wiecej -tvml-jezyk pl
  zrzut 65-tvml-wiecej-noc dark -ekran wiecej -tvml-jezyk en
  zrzut 66-tvml-dostepnosc light -ekran dostepnosc -tvml-jezyk pl
  zrzut 67-tvml-dostepnosc-uk dark -ekran dostepnosc -tvml-jezyk uk
  zrzut 68-tvml-dostepnosc-wlaczone light -ekran dostepnosc -tvml-tekst 2 -tvml-kontrast YES -tvml-pogrubienie YES -tvml-linki YES -tvml-odstepy YES -tvml-jezyk pl
  zrzut 69-tvml-artykul-195 light -ekran artykul -tvml-tekst 6 -tvml-jezyk pl
  zrzut 70-tvml-start-kontrast light -tvml-kontrast YES -tvml-jezyk pl
  zrzut 71-tvml-artykul-kontrast-noc dark -ekran artykul -tvml-kontrast YES -tvml-linki YES -tvml-jezyk pl
  zrzut 72-tvml-artykul-aa light -ekran artykul -panel-tekstu YES -tvml-tekst 3 -tvml-jezyk pl
  zrzut 73-tvml-zdjecia-en dark -ekran zdjecia -tvml-jezyk en
  # TVML 2.7: pasek ostrzeżeń IMGW nad pogodą na Starcie (homeWarnings na razie wyłączone, więc wymuszone + dwa przykładowe ostrzeżenia)
  zrzut 41-tvml-start-ostrzezenie light -ostrzezenia-start YES -ostrzezenie-testowe YES -tvml-jezyk pl
  zrzut 42-tvml-start-ostrzezenie-noc dark -ostrzezenia-start YES -ostrzezenie-testowe YES -tvml-jezyk en
  zrzut 43-tvml-pogoda-ostrzezenia light -ekran pogoda -ostrzezenia-start YES -ostrzezenie-testowe YES -pogoda-przewin ostrzezenia -tvml-jezyk pl
  # TVML 2.7: karta „Nowości w TVML” po aktualizacji (wymuszona: -nowosci YES) i pasek „Dostępna nowa wersja” (-nowa-wersja-test)
  zrzut 44-tvml-nowosci light -nowosci YES -pogoda-zakladki YES -ostrzezenia-start YES -tvml-jezyk pl
  zrzut 45-tvml-nowosci-uk dark -nowosci YES -pogoda-zakladki YES -ostrzezenia-start YES -tvml-jezyk uk
  zrzut 46-tvml-nowa-wersja light -nowa-wersja-test 2.8 -tvml-jezyk pl
  # TVML 2.8: widżety pogody — wszystkie rozmiary z prawdziwą pogodą (jasne pl, ciemne en), karta na zakładce Pogoda i „Jak dodać” (uk)
  zrzut 47-tvml-widzety light -ekran widzety -tvml-jezyk pl
  zrzut 48-tvml-widzety-noc dark -ekran widzety -tvml-jezyk en
  zrzut 49-tvml-pogoda-widzet light -ekran pogoda -pogoda-zakladki YES -pogoda-przewin widzet -tvml-jezyk pl
  zrzut 50-tvml-jak-dodac light -ekran jak-dodac -tvml-jezyk uk
  # TVML 2.13: warianty z „Edytuj widżet” (tło, układ, prognoza), przezroczysty iOS, ekran blokady i StandBy (Karol 17.12.2026)
  zrzut 74-tvml-widzet-tla light -ekran widzety -widzet-wariant tla -tvml-jezyk pl
  zrzut 75-tvml-widzet-uklady light -ekran widzety -widzet-wariant uklady -tvml-jezyk pl
  zrzut 76-tvml-widzet-duzy dark -ekran widzety -widzet-wariant duzy -tvml-jezyk pl
  zrzut 77-tvml-widzet-przezroczysty light -ekran widzety -widzet-wariant przezroczysty -tvml-jezyk pl
  zrzut 78-tvml-widzet-blokada dark -ekran widzety -widzet-wariant blokada -tvml-jezyk pl
  zrzut 79-tvml-widzet-uklady-uk dark -ekran widzety -widzet-wariant uklady -tvml-jezyk uk
  # TVML 2.14: okno ze zgodą na lokalizację dla widżetu „Moje położenie” (stuknięcie w widżet bez zgody)
  zrzut 80-tvml-polozenie light -ekran polozenie -tvml-jezyk pl
  zrzut 81-tvml-polozenie-uk dark -ekran polozenie -tvml-jezyk uk
  zrzut 82-tvml-widzet-polozenie light -ekran widzety -widzet-wariant polozenie -tvml-jezyk pl
  # TVML 2.4: ikony pogody z pliku serwera (config.weatherIcons, format 1) obok wbudowanych; plik testowy z Panel-TVML#270
  DANE_IKON=$(xcrun simctl get_app_container "$UDID" "$ID" data 2>/dev/null || true)
  if [ -n "$DANE_IKON" ]; then
    mkdir -p "$DANE_IKON/Documents"
    cp "$(dirname "$0")/ikony-pogody-test.json" "$DANE_IKON/Documents/ikony-pogody.json"
    zrzut 30-tvml-ikony light -ekran ikony -tvml-jezyk pl
    zrzut 31-tvml-ikony-noc dark -ekran ikony -tvml-jezyk pl
  fi
  # „Większy tekst” na poziomie AX3 (górna granica w aplikacji)
  xcrun simctl ui "$UDID" content_size accessibility-extra-large || true
  zrzut 15-tvml-duzy-tekst light
  zrzut 16-tvml-artykul-duzy-tekst light -ekran artykul
  zrzut 17-tvml-pogoda-duzy-tekst dark -ekran pogoda
  xcrun simctl ui "$UDID" content_size large || true
  # karta pogody ze Startu we wszystkich scenach (GaleriaPogody.swift) i raport czytelności (galeria-pogody.py)
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$ID" -galeria-pogody YES -tvml-jezyk pl
  DANE=$(xcrun simctl get_app_container "$UDID" "$ID" data 2>/dev/null || true)
  for i in $(seq 1 120); do
    if [ -n "$DANE" ] && [ -f "$DANE/Documents/galeria/gotowe.txt" ]; then break; fi
    sleep 5
  done
  if [ -n "$DANE" ] && [ -f "$DANE/Documents/galeria/gotowe.txt" ]; then
    cp -R "$DANE/Documents/galeria" "$WYJSCIE/galeria"
    { python3 -m venv /tmp/galeria-venv && /tmp/galeria-venv/bin/pip install --quiet pillow numpy \
      && /tmp/galeria-venv/bin/python "$(dirname "$0")/galeria-pogody.py" "$WYJSCIE/galeria"; } || echo "galeria: analiza się nie udała"
    # same tła tylko do liczenia, w artefakcie zbędne
    rm -rf "$WYJSCIE/galeria/scena"
  else
    echo "galeria: aplikacja nie skończyła (brak gotowe.txt)"
  fi
fi

# dziennik aplikacji z ostatnich minut (błędy WebKit, SwiftUI)
xcrun simctl spawn "$UDID" log show --last 5m --style compact \
  --predicate 'process == "LivePL" OR process == "Poczta" OR process == "Connect" OR process == "TVML"' > "$WYJSCIE/dziennik.txt" 2>/dev/null || true
