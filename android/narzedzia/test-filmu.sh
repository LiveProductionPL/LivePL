#!/bin/bash
# Test filmu TVML na emulatorze GitHuba (lokalny emulator odpada: za mało pamięci w komputerze Karola).
# Stuknięcie kafelka filmu na Starcie, gdy kafelek jest w dolnej części ekranu, i wiersza na ekranie Wideo, a potem
# co sekundę przez 12 s: rozmiar ekranu (pion czy poziom) i okno na wierzchu (odtwarzacz czy sama aplikacja).
# Karol 3.12: „nie działają filmy, obraz obraca się poziomo i cofa lub czarny ekran” (iOS działa). Przyczyna: odtwarzacz
# był w kafelku na liście Startu i znikał razem z nim po obróceniu ekranu do poziomu.
#   android/narzedzia/test-filmu.sh <folder na wyniki> <nazwa>=<APK TVML debug> [<nazwa>=<APK> …]
# Wynik: <folder>/<nazwa>/wynik.txt i zrzuty; podsumowanie w <folder>/podsumowanie.txt.
set -uo pipefail

WYJSCIE="$1"
shift
# ID=pl.tvml dla wersji release (jak w sklepie), domyślnie debug
ID="${ID:-pl.tvml.debug}"
mkdir -p "$WYJSCIE"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'
adb shell settings put global hide_error_dialogs 1
# bez systemowej podpowiedzi „Widok pełnoekranowy” (zabierała okno i zasłaniała odtwarzacz w pomiarze)
adb shell settings put secure immersive_mode_confirmations confirmed

ROZMIAR=$(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1)
SZER=${ROZMIAR%x*}
WYS=${ROZMIAR#*x}
echo "ekran: ${SZER}x${WYS}"

zywy() { timeout 20 adb shell true > /dev/null 2>&1; }

# środek elementu, którego opis (czytnik ekranu) albo tekst zaczyna się od $1 i którego środek leży między
# $2 a $3 procent wysokości ekranu; pusto, gdy takiego nie ma
znajdz() {
  local xml
  for _ in 1 2 3; do
    xml=$(timeout 40 adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 && timeout 20 adb shell cat /sdcard/ui.xml)
    [ -n "$xml" ] && break
    sleep 2
  done
  printf '%s' "$xml" | python3 -c '
import re, sys
pref, od, do, wys = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4])
for n in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    w = n.group(0)
    opis = re.search(r"content-desc=\"([^\"]*)\"", w)
    tekst = re.search(r" text=\"([^\"]*)\"", w)
    if not ((opis and opis.group(1).startswith(pref)) or (tekst and tekst.group(1).startswith(pref))):
        continue
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", re.search(r"bounds=\"([^\"]*)\"", w).group(1)))
    cy = (y1 + y2) // 2
    if od * wys / 100 <= cy <= do * wys / 100 and y2 - y1 > 60:
        print((x1 + x2) // 2, cy)
        break
' "$1" "$2" "$3" "$WYS"
}

stan() {
  local ekran okno
  ekran=$(timeout 20 adb shell dumpsys window displays | grep -oE 'cur=[0-9]+x[0-9]+' | head -1)
  okno=$(timeout 20 adb shell dumpsys window | grep -m1 -oE 'mCurrentFocus=[^ ]+ [^ ]+ [^}]+' | sed 's/.* //')
  case "$ekran" in
    cur=${SZER}x${WYS}) ekran="PION" ;;
    cur=${WYS}x${SZER}) ekran="POZIOM" ;;
  esac
  case "$okno" in
    *MainActivity*) okno="aplikacja (bez odtwarzacza)" ;;
    "") okno="?" ;;
    *) okno="okno odtwarzacza ($okno)" ;;
  esac
  echo "$ekran, $okno"
}

# czy w środku ekranu jest obraz (jasność) i czy się rusza (różnica między zrzutami po 8 i 10 s);
# czarny ekran = jasność bliska 0 i brak ruchu
obraz() {
  python3 - "$1" "$2" << 'PY' 2> /dev/null || echo "obraz: nie da się policzyć"
import sys
from PIL import Image, ImageChops, ImageStat
a = Image.open(sys.argv[1]).convert("L")
b = Image.open(sys.argv[2]).convert("L")
w, h = b.size
pole = (int(w * 0.2), int(h * 0.2), int(w * 0.8), int(h * 0.8))
b2 = b.crop(pole)
jasnosc = ImageStat.Stat(b2).mean[0]
jasne = sum(1 for p in b2.getdata() if p > 40) * 100 / (b2.size[0] * b2.size[1])
ruch = ImageStat.Stat(ImageChops.difference(a.crop(pole), b2)).mean[0] if a.size == b.size else -1
print(f"obraz: jasność {jasnosc:.0f}/255, jasne piksele {jasne:.0f}%, ruch {ruch:.1f}")
PY
}

# 12 próbek co sekundę po stuknięciu; zrzuty po 3, 8 i 10 s
obserwuj() {
  local nazwa="$1" folder="$2"
  for s in $(seq 1 12); do
    sleep 1
    echo "  ${s} s: $(stan)" | tee -a "$folder/wynik.txt"
    [ "$s" = 3 ] && timeout 30 adb exec-out screencap -p > "$folder/$nazwa-3s.png"
    [ "$s" = 8 ] && timeout 30 adb exec-out screencap -p > "$folder/$nazwa-8s.png"
    [ "$s" = 10 ] && timeout 30 adb exec-out screencap -p > "$folder/$nazwa-10s.png"
  done
  echo "  $(obraz "$folder/$nazwa-8s.png" "$folder/$nazwa-10s.png")" | tee -a "$folder/wynik.txt"
  # zrzuty jako mały JPEG w base64 w dzienniku (artefakty bywają niedostępne do pobrania); ZRZUTY=1
  if [ "${ZRZUTY:-}" = 1 ]; then
    for k in 3s 10s; do
      echo "=====ZRZUT $nazwa-$k====="
      python3 -c "
import base64, io, sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGB'); im.thumbnail((640, 640))
b = io.BytesIO(); im.save(b, 'JPEG', quality=55); print(base64.b64encode(b.getvalue()).decode())
" "$folder/$nazwa-$k.png" | fold -w 120
      echo "=====KONIEC====="
    done
    echo "  dziennik odtwarzacza (TVML-Film i chromium):"
    timeout 20 adb logcat -d -s TVML-Film:D chromium:W | tail -40 | sed 's/^/    /'
    adb logcat -c || true
  fi
  adb shell input keyevent KEYCODE_BACK
  sleep 3
  echo "  po „Wstecz”: $(stan)" | tee -a "$folder/wynik.txt"
}

start() {
  adb shell am force-stop "$ID"
  adb logcat -c 2> /dev/null || true
  timeout 60 adb shell am start -W -n "$ID/pl.tvml.MainActivity" --es jezyk pl --ez bezPowiadomien true --ez scenaWbudowana true "$@" > /dev/null
  sleep 20
}

for para in "$@"; do
  nazwa="${para%%=*}"
  apk="${para#*=}"
  folder="$WYJSCIE/$nazwa"
  mkdir -p "$folder"
  zywy || { echo "::warning::emulator nie odpowiada przed $nazwa"; break; }
  adb uninstall "$ID" > /dev/null 2>&1 || true
  adb install -r "$apk" > /dev/null
  echo "== $nazwa ==" | tee "$folder/wynik.txt"

  # 1. Start: przewijanie, aż kafelek filmu będzie w dolnej części ekranu (55–88% wysokości)
  start
  xy=""
  for _ in $(seq 1 14); do
    xy=$(znajdz "Film" 55 88)
    [ -n "$xy" ] && break
    adb shell input swipe $((SZER / 2)) $((WYS * 70 / 100)) $((SZER / 2)) $((WYS * 45 / 100)) 900
    sleep 3
  done
  if [ -n "$xy" ]; then
    echo "Start: kafelek filmu w $xy, przed stuknięciem: $(stan)" | tee -a "$folder/wynik.txt"
    timeout 30 adb exec-out screencap -p > "$folder/start-przed.png"
    # shellcheck disable=SC2086
    adb shell input tap $xy
    obserwuj start "$folder"
  else
    echo "Start: nie znalazłem kafelka filmu" | tee -a "$folder/wynik.txt"
    timeout 30 adb exec-out screencap -p > "$folder/start-bez-filmu.png"
  fi

  # 2. ekran Wideo: wiersz listy w dolnej części ekranu
  start --es ekran wideo
  xy=""
  for _ in $(seq 1 4); do
    xy=$(znajdz "Film" 55 88)
    [ -n "$xy" ] && break
    adb shell input swipe $((SZER / 2)) $((WYS * 70 / 100)) $((SZER / 2)) $((WYS * 45 / 100)) 900
    sleep 3
  done
  if [ -n "$xy" ]; then
    echo "Wideo: wiersz filmu w $xy, przed stuknięciem: $(stan)" | tee -a "$folder/wynik.txt"
    # shellcheck disable=SC2086
    adb shell input tap $xy
    obserwuj wideo "$folder"
  else
    echo "Wideo: nie znalazłem wiersza filmu" | tee -a "$folder/wynik.txt"
    timeout 30 adb exec-out screencap -p > "$folder/wideo-bez-filmu.png"
  fi
  cat "$folder/wynik.txt" >> "$WYJSCIE/podsumowanie.txt"
done

find "$WYJSCIE" -name '*.png' -size 0 -delete || true
echo "gotowe"
