#!/bin/bash
# Zrzuty TVML 2.8 (gałąź android-2.8): widżety pogody.
#   android/narzedzia/zrzuty-tvml28.sh <APK TVML debug> <folder na zrzuty> <telefon|tablet>
# Tylko wersja debug: --es ekran widzety (galeria wszystkich rozmiarów, jak -ekran widzety na iPhonie),
# --es ekran jak-dodac (arkusz „Widżet pogody”), --es pogodaPrzewin widzet (karta „Pogoda na ekranie głównym”),
# --ez nowosci true (karta „Nowości w TVML 2.8”). Na telefonie także prawdziwe dodanie widżetów na ekran główny
# (okno systemu „Dodać do ekranu głównego?”), wybór miejsca i stuknięcie widżetu.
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
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 0
adb shell wm size
adb shell wm density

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
  kill "$DZIENNIK" 2> /dev/null || true
  adb shell cmd uimode night no > /dev/null 2>&1 || true
  exit 0
}

# okno „… isn't responding” (np. Pixel Launcher na tablecie przy starcie emulatora) zasłania zrzuty — „Wait”
zamknij_anr() {
  if timeout 15 adb shell "dumpsys window | grep -q 'Not Responding'" 2> /dev/null; then
    echo "okno ANR na ekranie — zamykam"
    stuknij "wait|czekaj|zaczekaj" || adb shell input keyevent KEYCODE_BACK
    sleep 3
  fi
}

zrzut() {
  zamknij_anr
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

przewin() {
  zywy || koniec "przewijanie"
  adb shell input swipe "$X" "$Y" "$X" $((Y - DY)) 1200
  sleep 4
}

ekran_glowny() {
  adb shell input keyevent KEYCODE_HOME
  sleep "${1:-8}"
}

# następna strona ekranu głównego (widżety, na które brakło miejsca, launcher kładzie na nowych stronach)
nastepna_strona() {
  adb shell input swipe $((X * 3 / 2)) $((Y / 2)) $((X / 2)) $((Y / 2)) 400
  sleep 5
}

# zrzuty stron 2 i 3 ekranu głównego (HOME wraca na pierwszą)
strony_z_widzetami() {
  ekran_glowny "${2:-10}"
  nastepna_strona
  zrzut "$1-a"
  nastepna_strona
  zrzut "$1-b"
}

# stuknięcie elementu, którego tekst albo opis pasuje do wyrażenia (bez wielkości liter); uiautomator
stuknij() {
  zywy || koniec "stukanie: $1"
  local xml="" xy
  for _ in 1 2 3; do
    xml=$(timeout 40 adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 && timeout 20 adb shell cat /sdcard/ui.xml)
    [ -n "$xml" ] && break
    sleep 2
  done
  xy=$(printf '%s' "$xml" | python3 -c '
import html, re, sys
wzor = re.compile(sys.argv[1], re.I)
for n in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    w = n.group(0)
    opis = re.search(r"content-desc=\"([^\"]*)\"", w)
    tekst = re.search(r" text=\"([^\"]*)\"", w)
    if any(m and wzor.fullmatch(html.unescape(m.group(1))) for m in (opis, tekst)):
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", re.search(r"bounds=\"([^\"]*)\"", w).group(1)))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
' "$1")
  if [ -z "$xy" ]; then echo "::warning::Nie znalazłem: $1"; return 1; fi
  echo "stuknięcie „$1”: $xy"
  # shellcheck disable=SC2086
  adb shell input tap $xy
  sleep "${2:-8}"
  return 0
}

DODAJ="add to home screen|add|dodaj do ekranu głównego|dodaj"

# 1) galeria wszystkich rozmiarów (prawdziwa pogoda Leszna; drugi mały: przykład z ostrzeżeniem IMGW)
start 01-galeria no --es ekran widzety
start 02-galeria-noc yes --es ekran widzety
start 03-galeria-en no --es ekran widzety --es jezyk en
start 04-galeria-uk-noc yes --es ekran widzety --es jezyk uk
start 04b-galeria-uk no --es ekran widzety --es jezyk uk

# 2) karta „Pogoda na ekranie głównym” na zakładce Pogoda
start 05-pogoda-karta no --es ekran pogoda --es pogodaPrzewin widzet
start 06-pogoda-karta-noc yes --es ekran pogoda --es pogodaPrzewin widzet
start 07-pogoda-karta-en no --es ekran pogoda --es pogodaPrzewin widzet --es jezyk en

# 3) arkusz „Widżet pogody” (jak Więcej → Widżety pogody)
start 08-jak-dodac no --es ekran jak-dodac
przewin
zrzut 09-jak-dodac-kroki
start 10-jak-dodac-uk-noc yes --es ekran jak-dodac --es jezyk uk

# 4) Więcej: wiersz „Widżety pogody”
start 11-wiecej no --es ekran wiecej

# 5) „Nowości w TVML 2.8” (wymuszona karta)
start 12-nowosci no --ez nowosci true
start 13-nowosci-en-noc yes --ez nowosci true --es jezyk en

# 6) telefon: prawdziwe dodanie widżetów, wybór miejsca i stuknięcie
if [ "$URZADZENIE" = "telefon" ]; then
  start 14-przed-dodaniem no --es ekran pogoda --es pogodaPrzewin widzet
  if stuknij "Dodaj widżet"; then
    zrzut 15-okno-dodawania
    stuknij "$DODAJ" 20 || true
  fi
  start 16-arkusz no --es ekran jak-dodac
  if stuknij "Średni"; then
    zrzut 17-okno-sredni
    stuknij "$DODAJ" 10 || true
  fi
  if stuknij "Duży"; then stuknij "$DODAJ" 10 || true; fi
  sleep 20
  ekran_glowny 20
  zrzut 18-ekran-glowny
  strony_z_widzetami 19-ekran-glowny-strona 10
  adb shell dumpsys appwidget | tr -d '\r' > "$WYJSCIE/appwidget.txt"
  # numer średniego widżetu: ostatnie „id=N” przed wierszem z WidzetSredniOdbiornik
  IDW=$(awk '/ id=[0-9]+/ { match($0, /id=[0-9]+/); n = substr($0, RSTART + 3, RLENGTH - 3) } /WidzetSredniOdbiornik/ && n != "" { print n; exit }' "$WYJSCIE/appwidget.txt")
  echo "średni widżet: ${IDW:-brak}"
  if [ -n "$IDW" ]; then
    adb shell am start -n "$ID/pl.tvml.WidzetMiejsce" --ei appWidgetId "$IDW" > /dev/null
    sleep 6
    zrzut 20-miejsce
    stuknij "Rydzyna" 25 || true
  fi
  strony_z_widzetami 21-ekran-glowny-rydzyna 10
  adb shell cmd uimode night yes > /dev/null
  sleep 6
  strony_z_widzetami 22-ekran-glowny-noc 15
  adb shell cmd uimode night no > /dev/null
  sleep 6
  # stuknięcie widżetu z napisem „Leszno” (strona 2 albo 3): TVML na zakładce Pogoda
  ekran_glowny 10
  for _ in 1 2 3; do
    nastepna_strona
    if stuknij "Leszno"; then sleep 12; zrzut 23-po-stuknieciu-widzetu; break; fi
  done
fi

# 7) tablet w pionie: galeria i karta
if [ "$URZADZENIE" = "tablet" ]; then
  adb shell settings put system user_rotation 1
  sleep 3
  ustaw_przewijanie
  start 14-galeria-pion no --es ekran widzety
  start 15-pogoda-karta-pion no --es ekran pogoda --es pogodaPrzewin widzet
  adb shell settings put system user_rotation 0
fi

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
