#!/bin/bash
# Zrzuty TVML 2.7 z emulatora GitHuba (gałąź android-2.7): pasek ostrzeżeń IMGW nad pogodą na Starcie, telefon albo tablet.
#   android/narzedzia/zrzuty-tvml27.sh <APK TVML debug> <folder na zrzuty> <telefon|tablet>
# Tylko wersja debug: --ez ostrzezeniaStart true (pasek bez wyłącznika homeWarnings z panelu), --ez ostrzezenieTestowe true
# (dwa przykłady jak na iPhonie: Silny wiatr 2. st. do +6 h, Opady marznące 1. st. do +26 h), --ez pogodaZakladki true
# (zakładki pogody 2.6). Stuknięcie paska przez uiautomator; gdy się nie uda, ten sam ekran z --es pogodaPrzewin ostrzezenia.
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

# stuknięcie paska ostrzeżeń: węzeł, którego opis dla czytnika ekranu zawiera „IMGW” (cały pasek to jeden przycisk)
stuknij_pasek() {
  zywy || koniec "stukanie paska"
  local xml="" xy
  for _ in 1 2 3; do
    xml=$(timeout 40 adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 && timeout 20 adb shell cat /sdcard/ui.xml)
    [ -n "$xml" ] && break
    sleep 2
  done
  xy=$(printf '%s' "$xml" | python3 -c '
import re, sys
for n in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    w = n.group(0)
    opis = re.search(r"content-desc=\"([^\"]*)\"", w)
    if opis and "IMGW" in opis.group(1) and "clickable=\"true\"" in w:
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", re.search(r"bounds=\"([^\"]*)\"", w).group(1)))
        print(opis.group(1), file=sys.stderr)
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
')
  if [ -z "$xy" ]; then echo "::warning::Nie znalazłem paska ostrzeżeń do stuknięcia"; return 1; fi
  echo "stuknięcie paska: $xy"
  # shellcheck disable=SC2086
  adb shell input tap $xy
  sleep 8
  return 0
}

S="--ez ostrzezeniaStart true --ez ostrzezenieTestowe true"
Z="--ez pogodaZakladki true"

# 1) Start z paskiem nad pogodą (dwa przykładowe ostrzeżenia: „Ostrzeżenia IMGW · Stopień 2”, „+1”)
# shellcheck disable=SC2086
start 01-start-ostrzezenie no $S
przewin
zrzut 02-start-ostrzezenie-nizej
# shellcheck disable=SC2086
start 03-start-ostrzezenie-en-noc yes $S --es jezyk en
[ "$URZADZENIE" = "telefon" ] && przewin && zrzut 03-start-ostrzezenie-en-noc-nizej
# shellcheck disable=SC2086
start 04-start-ostrzezenie-uk no $S --es jezyk uk
[ "$URZADZENIE" = "telefon" ] && przewin && zrzut 04-start-ostrzezenie-uk-nizej

# 2) Start bez paska: wyłącznik homeWarnings wyłączony (jak 2.6) i włączony na prawdziwych danych IMGW
start 05-start-bez-ostrzezenia no
[ "$URZADZENIE" = "telefon" ] && przewin && zrzut 05-start-bez-ostrzezenia-nizej
start 06-start-prawdziwe-dane no --ez ostrzezeniaStart true
[ "$URZADZENIE" = "telefon" ] && przewin && zrzut 06-start-prawdziwe-dane-nizej

# 3) stuknięcie paska: pogoda przewinięta do ostrzeżeń, z zakładkami (2.6) i bez nich (układ 2.5)
# shellcheck disable=SC2086
start 07-start-przed-stuknieciem no $S $Z
# shellcheck disable=SC2086
stuknij_pasek && zrzut 07-pogoda-26-po-stuknieciu || start 07-pogoda-26-ostrzezenia no $S $Z --es ekran pogoda --es pogodaPrzewin ostrzezenia
# shellcheck disable=SC2086
start 08-start-przed-stuknieciem-25 no $S
# shellcheck disable=SC2086
stuknij_pasek && zrzut 08-pogoda-25-po-stuknieciu || start 08-pogoda-25-ostrzezenia no $S --es ekran pogoda --es pogodaPrzewin ostrzezenia
# shellcheck disable=SC2086
start 09-start-przed-stuknieciem-en no $S $Z --es jezyk en
# shellcheck disable=SC2086
stuknij_pasek && zrzut 09-pogoda-26-po-stuknieciu-en || true

# 4) tablet w pionie
if [ "$URZADZENIE" = "tablet" ]; then
  adb shell settings put system user_rotation 1
  sleep 3
  ustaw_przewijanie
  # shellcheck disable=SC2086
  start 10-start-ostrzezenie-pion no $S
  # shellcheck disable=SC2086
  stuknij_pasek && zrzut 11-pogoda-26-po-stuknieciu-pion || true
  start 12-start-bez-ostrzezenia-pion no
  adb shell settings put system user_rotation 0
fi

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
