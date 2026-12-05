#!/bin/bash
# Zrzuty TVML 2.7, część 2 (gałąź android-2.7-nowosci): karta „Nowości w TVML” i pasek „Dostępna nowa wersja” na Starcie.
#   android/narzedzia/zrzuty-tvml27-nowosci.sh <APK TVML debug> <folder na zrzuty> <telefon|tablet>
# Tylko wersja debug: --ez nowosci true (karta bez sprawdzania wersji, jak -nowosci na iPhonie), --es nowaWersjaTest 2.8
# (pasek z wersją 2.8), --es komunikat aktualizacja (pasek jak z Play In-App Updates, bez nazwy wersji),
# --ez ostrzezeniaStart true (pozycja o ostrzeżeniach na Starcie bez wyłącznika homeWarnings).
set -uo pipefail

APK="$1"
WYJSCIE="$2"
URZADZENIE="${3:-telefon}"
CZEKAJ="${CZEKAJ:-20}"
ID=pl.tvml.debug
mkdir -p "$WYJSCIE"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'
adb install -r "$APK"

# dziennik w tle: przy awarii emulatora zostają ostatnie wpisy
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
# ekran bez obracania czujnikiem: tablet w poziomie (naturalne ustawienie), telefon w pionie
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 0
adb shell wm size
adb shell wm density

# środek ekranu i długość przesunięcia przy przewijaniu (piksele w bieżącym ustawieniu ekranu)
ustaw_przewijanie() {
  local r
  r=$(adb shell wm size | tr -d '\r' | sed -n 's/.*size: \([0-9]*\)x\([0-9]*\).*/\1 \2/p' | tail -1)
  local w="${r% *}" h="${r#* }"
  if [ "$(adb shell settings get system user_rotation | tr -d '\r')" = "1" ]; then local t="$w"; w="$h"; h="$t"; fi
  X=$((w / 2)); Y=$((h * 82 / 100)); DY=$((h * 30 / 100))
  echo "ekran ${w}x${h}, przewijanie z $X,$Y o $DY"
}
ustaw_przewijanie

zywy() { timeout 20 adb shell true > /dev/null 2>&1; }

koniec() {
  echo "::warning::Emulator przestał odpowiadać ($1); zrzuty do tej chwili są w artefakcie."
  find "$WYJSCIE" -name '*.png' -size 0 -delete || true
  free -m 2> /dev/null || true
  kill "$DZIENNIK" 2> /dev/null || true
  adb shell cmd uimode night no > /dev/null 2>&1 || true
  exit 0
}

zrzut() {
  timeout 30 adb exec-out screencap -p > "$WYJSCIE/$1.png" && echo "zrzut: $1"
}

# nazwa, tryb nocny (yes/no), argumenty am start
start() {
  local nazwa="$1" noc="$2"
  shift 2
  zywy || koniec "przed $nazwa"
  adb shell cmd uimode night "$noc" > /dev/null
  adb shell am force-stop "$ID"
  timeout 60 adb shell am start -W -n "$ID/pl.tvml.MainActivity" --es jezyk pl --ez bezPowiadomien true --ez scenaWbudowana true "$@" > /dev/null
  sleep "$CZEKAJ"
  zywy || koniec "po starcie $nazwa"
  zrzut "$nazwa"
}

# przewinięcie o mniej niż pół ekranu w dół (pasek i cały kafel pogody na jednym zrzucie)
przewin() {
  zywy || koniec "przewijanie"
  adb shell input swipe "$X" "$Y" "$X" $((Y - DY)) 1200
  sleep 4
}

# stuknięcie elementu o dokładnie tym tekście albo opisie dla czytnika ekranu (uiautomator)
stuknij() {
  zywy || koniec "stukanie: $1"
  local xml="" xy
  for _ in 1 2 3; do
    xml=$(timeout 40 adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 && timeout 20 adb shell cat /sdcard/ui.xml)
    [ -n "$xml" ] && break
    sleep 2
  done
  xy=$(printf '%s' "$xml" | python3 -c '
import re, sys
szukane = sys.argv[1]
for n in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    w = n.group(0)
    opis = re.search(r"content-desc=\"([^\"]*)\"", w)
    tekst = re.search(r" text=\"([^\"]*)\"", w)
    if (opis and opis.group(1) == szukane) or (tekst and tekst.group(1) == szukane):
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", re.search(r"bounds=\"([^\"]*)\"", w).group(1)))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
' "$1")
  if [ -z "$xy" ]; then echo "::warning::Nie znalazłem: $1"; return 1; fi
  echo "stuknięcie „$1”: $xy"
  # shellcheck disable=SC2086
  adb shell input tap $xy
  sleep 8
  return 0
}

N="--ez nowosci true --ez ostrzezeniaStart true"

# 1) karta „Nowości w TVML” (wymuszona; pozycja o pogodzie, bo weatherTabs jest włączone w panelu; na tablecie też tablet)
# shellcheck disable=SC2086
start 01-nowosci no $N
# shellcheck disable=SC2086
start 02-nowosci-uk-noc yes $N --es jezyk uk
# shellcheck disable=SC2086
start 03-nowosci-en no $N --es jezyk en
# „Zobacz pogodę”: zamyka kartę i otwiera Pogodę
# shellcheck disable=SC2086
start 04-nowosci-przed-stuknieciem no $N
stuknij "Zobacz pogodę" && zrzut 04-po-zobacz-pogode

# 2) pasek „Dostępna nowa wersja” na górze Startu
start 05-nowa-wersja no --es nowaWersjaTest 2.8
start 06-nowa-wersja-en-noc yes --es nowaWersjaTest 2.8 --es jezyk en
start 07-nowa-wersja-uk no --es nowaWersjaTest 2.8 --es jezyk uk
# jak z Google Play (Play In-App Updates podaje tylko numer budowy): bez nazwy wersji
start 08-nowa-wersja-bez-numeru no --es komunikat aktualizacja
# krzyżyk: pasek znika i nie wraca po ponownym uruchomieniu (ta sama wersja)
start 09-przed-zamknieciem no --es nowaWersjaTest 2.8
stuknij "Zamknij" && zrzut 09-po-zamknieciu
start 10-po-ponownym-uruchomieniu no --es nowaWersjaTest 2.8

# 3) zwykły Start: bez karty (ta wersja już widziana) i bez paska
start 11-start-zwykly no

# 4) tablet w pionie
if [ "$URZADZENIE" = "tablet" ]; then
  adb shell settings put system user_rotation 1
  sleep 3
  ustaw_przewijanie
  # shellcheck disable=SC2086
  start 12-nowosci-pion no $N
  start 13-nowa-wersja-pion no --es nowaWersjaTest 2.9
  adb shell settings put system user_rotation 0
fi

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
