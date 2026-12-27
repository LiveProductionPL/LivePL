#!/bin/bash
# Zrzuty ekranu LivePL z emulatora Androida (na GitHubie albo lokalnie, gdy emulator już działa).
#   android/narzedzia/zrzuty.sh <APK przeglądarki> <folder na zrzuty> [APK Poczty LivePL] [APK LivePL Connect] [APK TVML] [APK Pracowni Gier]
# CZEKAJ=<sekundy> zmienia czas na załadowanie strony (domyślnie 15).
set -euo pipefail

APK="$1"
WYJSCIE="$2"
APK_POCZTY="${3:-}"
APK_CONNECT="${4:-}"
APK_TVML="${5:-}"
APK_GRY="${6:-}"
CZEKAJ="${CZEKAJ:-15}"
mkdir -p "$WYJSCIE"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'

adb install -r "$APK"
ID=$(adb shell pm list packages eu.livepl.przegladarka | sed 's/^package://' | tr -d '\r' | head -1)
echo "aplikacja: $ID"

# pasek stanu jak na zdjęciach reklamowych: 9:41, pełna bateria, bez powiadomień
adb shell settings put global sysui_demo_allowed 1
# okna „… nie odpowiada” z przeciążonego emulatora nie zasłaniają zrzutów
adb shell settings put global hide_error_dialogs 1
adb shell am broadcast -a com.android.systemui.demo -e command enter > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false > /dev/null

# nazwa, tryb nocny Androida (yes/no), dodatkowe argumenty dla am start
zrzut() {
  zrzutAplikacji "$ID" MainActivity "$@"
}

# pakiet, aktywność, nazwa, tryb nocny Androida, dodatkowe argumenty
zrzutAplikacji() {
  local id="$1" aktywnosc="$2" nazwa="$3" noc="$4"
  shift 4
  adb shell cmd uimode night "$noc" > /dev/null
  adb shell am force-stop "$id"
  adb shell pm clear "$id" > /dev/null
  # aplikacja po polsku, jak u użytkowników: strony (np. Poczta) dostają Accept-Language: pl.
  # JEZYK=en-GB przed zrzut: LivePL po angielsku (Jezyk.kt), jak na telefonie w Wielkiej Brytanii
  adb shell cmd locale set-app-locales "$id" --locales "${JEZYK:-pl-PL}" > /dev/null 2>&1 || true
  adb shell am start -W -n "$id/eu.livepl.przegladarka.$aktywnosc" "$@" > /dev/null
  sleep "$CZEKAJ"
  adb exec-out screencap -p > "$WYJSCIE/$nazwa.png"
  echo "zrzut: $nazwa"
}

zrzut 1-start-dzien no
zrzut 2-start-noc yes
zrzut 3-poczta-dzien no --es otworz poczta
zrzut 4-poczta-noc yes --es otworz poczta
# domyślna przeglądarka: okienko Androida z pytaniem i link z innej aplikacji (nowa karta pod tym adresem)
zrzut 20-domyslna-pytanie no --ez pytajODomyslna true
zrzut 21-link-z-innej-aplikacji no -a android.intent.action.VIEW -d https://livepl.eu/
# po angielsku
JEZYK=en-GB zrzut 30-start-angielski no
JEZYK=en-GB zrzut 31-link-angielski no -a android.intent.action.VIEW -d https://livepl.eu/

# Poczta LivePL: osobna aplikacja, poczta na cały ekran
if [ -n "$APK_POCZTY" ]; then
  adb install -r "$APK_POCZTY"
  ID_POCZTY=$(adb shell pm list packages eu.livepl.poczta | sed 's/^package://' | tr -d '\r' | head -1)
  echo "aplikacja: $ID_POCZTY"
  zrzutAplikacji "$ID_POCZTY" PocztaActivity 7-poczta-livepl-dzien no
  zrzutAplikacji "$ID_POCZTY" PocztaActivity 8-poczta-livepl-noc yes
fi

# LivePL Connect: zdalny pulpit na cały ekran
if [ -n "$APK_CONNECT" ]; then
  adb install -r "$APK_CONNECT"
  ID_CONNECT=$(adb shell pm list packages eu.livepl.connect | sed 's/^package://' | tr -d '\r' | head -1)
  echo "aplikacja: $ID_CONNECT"
  zrzutAplikacji "$ID_CONNECT" ConnectActivity 9-connect-dzien no
  zrzutAplikacji "$ID_CONNECT" ConnectActivity 10-connect-noc yes
fi

# Pracownia Gier: pracowniagier.eu na cały ekran (portal nie ma trybu nocnego, więc w nocy sprawdzamy jasne paski)
if [ -n "$APK_GRY" ]; then
  adb install -r "$APK_GRY"
  ID_GRY=$(adb shell pm list packages eu.livepl.gry | sed 's/^package://' | tr -d '\r' | head -1)
  echo "aplikacja: $ID_GRY"
  zrzutAplikacji "$ID_GRY" GryActivity 11-gry-dzien no
  zrzutAplikacji "$ID_GRY" GryActivity 12-gry-noc yes
fi

# TVML: natywna aplikacja tvml.pl (osobny moduł android/tvml); ekrany i wersje wyglądu z argumentów
if [ -n "$APK_TVML" ]; then
  adb install -r "$APK_TVML"
  ID_TVML=$(adb shell pm list packages pl.tvml | sed 's/^package://' | tr -d '\r' | head -1)
  echo "aplikacja: $ID_TVML"
  zrzutTvml() {
    local nazwa="$1" noc="$2"
    shift 2
    adb shell cmd uimode night "$noc" > /dev/null
    # TVML 2.13: OBROT=1 — zrzut w poziomie (wygaszacz ekranu w stacji ładującej)
    adb shell settings put system accelerometer_rotation 0
    adb shell settings put system user_rotation "${OBROT:-0}"
    adb shell am force-stop "$ID_TVML"
    adb shell pm clear "$ID_TVML" > /dev/null
    # zrzuty po polsku niezależnie od języka emulatora (TVML ma wybór PL/UK/EN, domyślnie jak w systemie),
    # bez okna zgody na powiadomienia i bez rejestracji urządzenia na serwerze
    # scena wbudowana: animowana scena ze strony w WebView wyłączała emulator GitHuba (budowy 31 i 32, Andrzejki)
    # TVML 2.13: AKTYWNOSC=pl.tvml.WidzetMiejsce — ustawienia widżetu pogody (wersja debug: --ez podglad true)
    adb shell am start -W -n "$ID_TVML/${AKTYWNOSC:-pl.tvml.MainActivity}" --es jezyk pl --ez bezPowiadomien true --ez scenaWbudowana true "$@" > /dev/null
    sleep "$CZEKAJ"
    adb exec-out screencap -p > "$WYJSCIE/$nazwa.png"
    echo "zrzut: $nazwa"
  }
  # bez przerywania, jak tvml.pl w przeglądarce niżej: od motywu Andrzejek (28.11) emulator GitHuba wyłączał się
  # zaraz po starcie TVML także ze sceną wbudowaną (budowy 31–33), a lokalny emulator i telefony działają.
  # Limit czasu, bo zawieszony emulator nie odpowiada na adb; wcześniejsze zrzuty zostają.
  export -f zrzutTvml
  export ID_TVML WYJSCIE CZEKAJ
  # TVML 2.12 (jak zrzuty 63–71 na iPhonie): przeglądarka zdjęć i Wygląd i dostępność (WCAG 2.1) zaraz po starcie
  # i artykule, żeby były, nawet gdy emulator padnie przy dalszych; limit wyższy o 9 zrzutów.
  # TVML 2.13 (Karol 17.12: „pokaż przed”): widżet pogody — rozmiary, tła, układy i ekran ustawień — zaraz po starcie
  timeout 1300 bash -c '
    zrzutTvml 11-tvml-start no &&
    zrzutTvml 35-tvml-widzety no --es ekran widzety &&
    zrzutTvml 36-tvml-widzety-tla no --es ekran widzety --es galeria tla &&
    zrzutTvml 37-tvml-widzety-uklady no --es ekran widzety --es galeria uklady &&
    zrzutTvml 38-tvml-widzety-duzy no --es ekran widzety --es galeria duzy &&
    AKTYWNOSC=pl.tvml.WidzetMiejsce zrzutTvml 39-tvml-widzet-ustawienia no --ez podglad true --es rozmiar sredni &&
    AKTYWNOSC=pl.tvml.WidzetMiejsce zrzutTvml 40-tvml-widzet-ustawienia-dol yes --ez podglad true --es rozmiar sredni --es tlo przezroczyste --ez przewin true &&
    zrzutTvml 41-tvml-wygaszacz yes --es ekran widzety --es galeria wygaszacz &&
    OBROT=1 zrzutTvml 42-tvml-wygaszacz-poziomo yes --es ekran widzety --es galeria wygaszacz &&
    zrzutTvml 43-tvml-widzety-polozenie no --es ekran widzety --es galeria polozenie &&
    AKTYWNOSC=pl.tvml.WidzetMiejsce zrzutTvml 44-tvml-widzet-moje-polozenie no --ez podglad true --es rozmiar sredni --es miejsce moje &&
    AKTYWNOSC=pl.tvml.WidzetMiejsce zrzutTvml 45-tvml-widzet-moje-polozenie-en yes --ez podglad true --es rozmiar sredni --es miejsce moje --es jezyk en --ez przewin true &&
    zrzutTvml 12-tvml-artykul no --es ekran artykul &&
    zrzutTvml 26-tvml-zdjecia no --es ekran zdjecia &&
    zrzutTvml 27-tvml-wiecej no --es ekran wiecej &&
    zrzutTvml 28-tvml-wiecej-noc-en yes --es ekran wiecej --es jezyk en &&
    zrzutTvml 29-tvml-dostepnosc no --es ekran dostepnosc &&
    zrzutTvml 30-tvml-dostepnosc-uk-noc yes --es ekran dostepnosc --es jezyk uk &&
    zrzutTvml 31-tvml-dostepnosc-wlaczone no --es ekran dostepnosc --ei tekst 2 --ez kontrast true --ez pogrubienie true --ez linki true --ez odstepy true &&
    zrzutTvml 32-tvml-artykul-195 no --es ekran artykul --ei tekst 6 &&
    zrzutTvml 33-tvml-start-kontrast no --ez kontrast true &&
    zrzutTvml 34-tvml-artykul-kontrast-noc yes --es ekran artykul --ez kontrast true --ez linki true &&
    zrzutTvml 13-tvml-pogoda no --es ekran pogoda &&
    zrzutTvml 13b-tvml-pogoda-nagrania no --es ekran pogoda --ez pogodaZakladki true --es pogodaPrzewin zakladki --es zakladkaPogody prognozy &&
    zrzutTvml 14-tvml-wideo yes --es ekran wideo &&
    zrzutTvml 15-tvml-zima no --es motyw zima &&
    zrzutTvml 16-tvml-noc yes --es motyw wigilia &&
    zrzutTvml 17-tvml-tydzien no --es ekran tydzien &&
    zrzutTvml 18-tvml-tydzien-noc yes --es ekran tydzien --es jezyk en &&
    zrzutTvml 19-tvml-tydzien-uk no --es ekran tydzien --es jezyk uk &&
    zrzutTvml 20-tvml-tydzien-poprzednie no --es ekran tydzien --ez tydzienLista true &&
    zrzutTvml 21-tvml-tydzien-film no --es ekran tydzien --ez tydzienFilm true &&
    zrzutTvml 22-tvml-nowosci no --ez nowosci true &&
    zrzutTvml 23-tvml-na-zywo no --ez naZywo true &&
    zrzutTvml 24-tvml-na-zywo-en-noc yes --ez naZywo true --es jezyk en &&
    zrzutTvml 25-tvml-na-zywo-uk no --ez naZywo true --es jezyk uk
  ' || echo "::warning::Emulator przestał odpowiadać przy zrzutach TVML; pozostałe zrzuty są."
fi

# tvml.pl w przeglądarce na końcu i bez przerywania: strona z animowaną pogodą potrafi zabić emulator GitHuba
# (przebiegi 44592791704 i 44601060232), a wtedy wszystkie wcześniejsze zrzuty i tak już są.
# Limit czasu, bo zawieszony emulator nie odpowiada na adb.
export -f zrzut zrzutAplikacji
export ID WYJSCIE CZEKAJ
timeout 240 bash -c 'zrzut 5-tvml-dzien no --es otworz tvml && zrzut 6-tvml-noc yes --es otworz tvml' || true

if timeout 20 adb shell true > /dev/null 2>&1; then
  adb shell cmd uimode night no > /dev/null || true
  # dziennik aplikacji (błędy WebView, Compose)
  timeout 60 adb logcat -d -v time > "$WYJSCIE/dziennik.txt" || true
else
  echo "::warning::Emulator przestał odpowiadać przy zrzutach tvml.pl w przeglądarce; pozostałe zrzuty są."
  # puste pliki po nieudanych zrzutach
  find "$WYJSCIE" -name '*.png' -size 0 -delete || true
  # przyczyna: brak pamięci (OOM) albo awaria procesu emulatora
  free -m 2> /dev/null || true
  { sudo -n dmesg -T 2> /dev/null || dmesg -T 2> /dev/null; } | grep -i -E "out of memory|oom|killed process|segfault|qemu|emulator" | tail -20 || true
fi
