#!/bin/bash
# Zrzuty TVML 2.4 z emulatora GitHuba (gałąź android-2.4), na prawdziwym config z tvml.pl:
#   android/narzedzia/zrzuty-tvml24.sh <APK TVML debug> <folder na zrzuty>
# Lokalny emulator odpada (Karol 29.11: za mało pamięci w komputerze). Nowe bloki i zakładkę ze stroną dokłada
# --ez przyklad24 true (tylko wersja debug), bo w panelu ich jeszcze nie ma; linki sprawdza --es link <adres>.
# Każdy zrzut ma limit czasu; gdy emulator padnie, wcześniejsze zrzuty i dziennik zostają.
set -uo pipefail

APK="$1"
WYJSCIE="$2"
CZEKAJ="${CZEKAJ:-20}"
ID=pl.tvml.debug
mkdir -p "$WYJSCIE"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'
adb install -r "$APK"

# dziennik w tle: przy awarii emulatora zostają ostatnie wpisy (od 28.11 emulator GitHuba padał przy starcie TVML)
adb logcat -v time > "$WYJSCIE/dziennik.txt" 2>&1 &
DZIENNIK=$!

adb shell settings put global sysui_demo_allowed 1
adb shell settings put global hide_error_dialogs 1
adb shell am broadcast -a com.android.systemui.demo -e command enter > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 > /dev/null
adb shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false > /dev/null
adb shell cmd locale set-app-locales "$ID" --locales pl-PL > /dev/null 2>&1 || true

zywy() { timeout 20 adb shell true > /dev/null 2>&1; }

koniec() {
  echo "::warning::Emulator przestał odpowiadać ($1); zrzuty do tej chwili są w artefakcie."
  find "$WYJSCIE" -name '*.png' -size 0 -delete || true
  free -m 2> /dev/null || true
  { sudo -n dmesg -T 2> /dev/null || dmesg -T 2> /dev/null; } | grep -i -E "out of memory|oom|killed process|segfault|qemu|emulator" | tail -20 || true
  kill "$DZIENNIK" 2> /dev/null || true
  exit 0
}

zrzut() {
  timeout 30 adb exec-out screencap -p > "$WYJSCIE/$1.png" && echo "zrzut: $1"
}

# nazwa, tryb nocny (yes/no), argumenty am start (wartości z ? i & w pojedynczym cudzysłowie, bo adb shell je łączy)
start() {
  local nazwa="$1" noc="$2"
  shift 2
  zywy || koniec "przed $nazwa"
  adb shell cmd uimode night "$noc" > /dev/null
  adb shell am force-stop "$ID"
  # DODATKI z workflow (np. --es motyw zwykly): wariant przy awarii emulatora z motywem z serwera
  # shellcheck disable=SC2086
  timeout 60 adb shell am start -W -n "$ID/pl.tvml.MainActivity" --es jezyk pl --ez bezPowiadomien true --ez scenaWbudowana true "$@" ${DODATKI:-} > /dev/null
  sleep "$CZEKAJ"
  zywy || koniec "po starcie $nazwa"
  zrzut "$nazwa"
}

# przewinięcie Startu o [px] w górę (wolno, bez rzutu)
przewin() {
  zywy || koniec "przewijanie"
  adb shell input swipe 540 2000 540 $((2000 - $1)) 1200
  sleep 4
}

# 1) prawdziwy config bez przykładów: 2.4 nie psuje Startu z panelu
start 01-start-config no

# 2) linki przez jedną trasę (Trasa.kt), jak z powiadomienia
start 02-link-kategoria no --es link "'https://tvml.pl/lista/aktualnosci/kultura'"
start 03-link-wydarzenie no --es link "'https://tvml.pl/wydarzenia?id=25'"
start 04-link-okno-www no --es link "'https://tvml.pl/lista/ogloszenia?kategoria=dom'"

# 3) Start z kafelkami i blokiem „Strona” (przykład wstawiony po karcie pogody)
start 05-start-przyklad no --ez przyklad24 true
przewin 1500
zrzut 06-kafelki
przewin 1300
sleep 8
zrzut 07-blok-strona

# 4) zakładka ze stroną (target page) zamiast drugiej zakładki
start 08-zakladka-strona no --ez przyklad24 true --es link "'tvml://zakladka/andrzejki'"

# 5) w nocy
start 09-start-noc yes --ez przyklad24 true
przewin 1500
zrzut 10-kafelki-noc

# 6) „Wszystkie wydarzenia” i „Wszystkie ogłoszenia” w aplikacji (jak iOS 4cdba36) i blok ogłoszeń na końcu Startu
start 11-wydarzenia no --es link "'https://tvml.pl/wydarzenia'"
start 12-ogloszenia no --es link "'https://tvml.pl/lista/ogloszenia'"
start 13-start-koniec no
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do przewin 1500; done
zrzut 13-start-koniec

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
