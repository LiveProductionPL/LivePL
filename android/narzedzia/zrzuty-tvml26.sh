#!/bin/bash
# Zrzuty TVML 2.6 z emulatora GitHuba (gałąź android-2.6): telefon albo tablet, na prawdziwym config i pogodzie z tvml.pl.
#   android/narzedzia/zrzuty-tvml26.sh <APK TVML debug> <folder na zrzuty> <telefon|tablet>
# Lokalny emulator odpada (Karol 29.11: za mało pamięci w komputerze). Tylko wersja debug: --ez pogodaZakladki true
# (zakładki pogody bez wyłącznika z panelu), --es pogodaPrzewin mapa|zakladki, --es zakladkaPogody 48h|14|prognozy|pomiary|zrodla,
# --es link <adres>. Każdy zrzut ma limit czasu; gdy emulator padnie, wcześniejsze zrzuty i dziennik zostają.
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
  X=$((w / 2)); Y=$((h * 82 / 100)); DY=$((h * 58 / 100))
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

# nazwa, tryb nocny (yes/no), argumenty am start (wartości z ? i & w pojedynczym cudzysłowie, bo adb shell je łączy)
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

# przewinięcie o [ułamek] ekranu w dół (wolno, bez rzutu); „w-gore” przewija z powrotem
przewin() {
  zywy || koniec "przewijanie"
  adb shell input swipe "$X" "$Y" "$X" $((Y - DY)) 1200
  sleep 4
}
przewin_w_gore() {
  zywy || koniec "przewijanie w górę"
  adb shell input swipe "$X" $((Y - DY)) "$X" "$Y" 1200
  sleep 3
}

Z="--ez pogodaZakladki true"

# 1) Start: na tablecie dwie kolumny jak tvml.pl na komputerze; telefon jak dotąd. Przewijanie na dół i z powrotem
#    na górę (Karol 4.12: „na samym dole jak zjadę to już na górę wrócić się nie da”).
start 01-start no
przewin
zrzut 02-start-nizej
for i in 1 2 3 4 5 6 7 8; do przewin; done
zrzut 03-start-dol
for i in 1 2 3 4 5 6 7 8 9 10; do przewin_w_gore; done
zrzut 04-start-z-powrotem-na-gorze

# 2) Pogoda jak w 2.5 (wyłącznik weatherTabs wyłączony): tablet z większą sceną i dwiema kolumnami
start 05-pogoda-jak-25 no --es ekran pogoda

# 3) Pogoda 2.6 z zakładkami (dane z /api/v1/weather/details)
# shellcheck disable=SC2086
start 06-pogoda-26 no --es ekran pogoda $Z
przewin
zrzut 07-pogoda-26-nizej
# shellcheck disable=SC2086
start 08-pogoda-mapa no --es ekran pogoda $Z --es pogodaPrzewin mapa
for z in 48h prognozy pomiary zrodla; do
  # shellcheck disable=SC2086
  start "09-pogoda-$z" no --es ekran pogoda $Z --es pogodaPrzewin zakladki --es zakladkaPogody "$z"
done
# shellcheck disable=SC2086
start 10-pogoda-14-dni no --es ekran pogoda $Z --es pogodaPrzewin zakladki --es zakladkaPogody 14

# 4) wersje językowe 1:1 (napisy app.wx.* wbudowane po angielsku i ukraińsku) i noc
# shellcheck disable=SC2086
start 11-pogoda-mapa-en no --es ekran pogoda $Z --es pogodaPrzewin mapa --es jezyk en
# shellcheck disable=SC2086
start 12-pogoda-48h-uk no --es ekran pogoda $Z --es pogodaPrzewin zakladki --es zakladkaPogody 48h --es jezyk uk
# shellcheck disable=SC2086
start 13-pogoda-pomiary-noc yes --es ekran pogoda $Z --es pogodaPrzewin zakladki --es zakladkaPogody pomiary

# 5) tablet: artykuł z kolumną „Najnowsze”, wideo w siatce, podstrona w kolumnie do czytania, ekran w pionie
if [ "$URZADZENIE" = "tablet" ]; then
  start 14-artykul no --es ekran artykul
  start 15-wideo no --es ekran wideo
  przewin
  zrzut 15-wideo-siatka
  start 16-podstrona no --es link "'https://tvml.pl/strona/o-nas'"
  adb shell settings put system user_rotation 1
  sleep 3
  ustaw_przewijanie
  start 17-start-pion no
  # shellcheck disable=SC2086
  start 18-pogoda-26-pion no --es ekran pogoda $Z
  # shellcheck disable=SC2086
  start 19-pogoda-mapa-pion no --es ekran pogoda $Z --es pogodaPrzewin mapa
  adb shell settings put system user_rotation 0
fi

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
