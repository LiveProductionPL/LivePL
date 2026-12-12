#!/bin/bash
# Zrzuty TVML 2.9 (gałąź android-2.9): Pogoda w zakładkach Teraz, Mapa, Godziny, 14 dni, Wideo, żywa mapa gmin.
#   android/narzedzia/zrzuty-tvml29.sh <APK TVML debug> <folder na zrzuty> <telefon|tablet>
# Tylko wersja debug: --es pogodaZakladka teraz|mapa|godziny|dni|wideo (zakładka na starcie), --ez mapaGodzinyTest true
# (godziny gmin z godzin Leszna ±0,4°, dopóki serwer nie podaje map.areas[].hourly48; tylko do zrzutów),
# --es mapaPozycja 6 (godzina na pasku mapy), --ez nowosci true (karta „Nowości w TVML 2.9”). Jak 35–52 na iPhonie.
set -uo pipefail

APK="$1"
WYJSCIE="$2"
URZADZENIE="${3:-telefon}"
# pelny = wszystkie zrzuty; odtwarzanie = tylko ruch ikon i odtwarzanie godzin na mapie (krótki przebieg)
ZAKRES="${4:-pelny}"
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
# ruchome ikony i żywa mapa: animacje włączone (emulator startuje z wyłączonymi, wtedy aplikacja pokazuje ikony bez ruchu)
adb shell settings put global window_animation_scale 1
adb shell settings put global transition_animation_scale 1
adb shell settings put global animator_duration_scale 1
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

# przewijanie przy lewym brzegu (w marginesie), żeby palec nie trafił w pasek godzin mapy
przewin_brzeg() {
  zywy || koniec "przewijanie"
  adb shell input swipe $((X / 25)) "$Y" $((X / 25)) $((Y - DY)) 1200
  sleep 4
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

P="--es ekran pogoda --ez pogodaZakladki true"

# ruchome ikony (dwa zrzuty co sekundę) i odtwarzanie godzin na mapie: ▶, po 4 i 9 s, stop, szybko
odtwarzanie() {
  start 29-ruch-a no $P
  przewin_brzeg
  zrzut 29-ruch-b
  sleep 1
  zrzut 29-ruch-c
  start 47-mapa-odtwarzanie no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true
  przewin_brzeg
  zrzut 47a-mapa-przed
  if stuknij "Odtwórz godziny" 4; then
    zrzut 47b-mapa-gra-4s
    sleep 5
    zrzut 47c-mapa-gra-9s
    if stuknij "Zatrzymaj" 3; then zrzut 47d-mapa-stop; fi
    stuknij "Szybko" 2 || true
    if stuknij "Odtwórz godziny" 6; then zrzut 47e-mapa-szybko-6s; fi
  fi
}

if [ "$ZAKRES" = "odtwarzanie" ]; then
  odtwarzanie
  adb shell cmd uimode night no > /dev/null || true
  kill "$DZIENNIK" 2> /dev/null || true
  echo "gotowe"
  exit 0
fi

# 1) Teraz: scena z datą i imieninami, ostrzeżenia, najbliższe godziny (ruchome ikony), pomiar, słońce, wiersze, widżet
start 30-teraz no $P
przewin
zrzut 31-teraz-godziny
przewin
zrzut 32-teraz-pomiar
przewin
przewin
zrzut 33-teraz-dol
start 34-teraz-noc yes $P
start 35-teraz-en no $P --es jezyk en
start 36-teraz-uk-noc yes $P --es jezyk uk

# 2) arkusz „Źródła danych i licencje” i „Pomiary na żywo” (dół Teraz)
start 37-teraz-zrodla no $P --es pogodaPrzewin widzet
if stuknij "Źródła danych i licencje"; then zrzut 38-arkusz-zrodla; adb shell input keyevent KEYCODE_BACK; sleep 3; fi
if stuknij "Pomiary na żywo ze stacji"; then zrzut 39-arkusz-pomiary; adb shell input keyevent KEYCODE_BACK; sleep 3; fi

# 3) Mapa bez godzin gmin z serwera: „Teraz”, bez odtwarzania
start 40-mapa-teraz no $P --es pogodaZakladka mapa
przewin
zrzut 41-mapa-teraz-legenda

# 4) Mapa z godzinami (test): pasek, odtwarzanie, noc
start 42-mapa-godziny no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true
przewin
zrzut 43-mapa-pasek
start 44-mapa-6h no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true --es mapaPozycja 6
start 45-mapa-12h no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true --es mapaPozycja 12
start 46-mapa-18h-ciemny yes $P --es pogodaZakladka mapa --ez mapaGodzinyTest true --es mapaPozycja 18
odtwarzanie
start 48-mapa-wiatr no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true
if stuknij "Wiatr" 4; then zrzut 48b-mapa-wiatr; fi
if stuknij "Opad" 4; then zrzut 48c-mapa-opad; fi
if stuknij "Ostrzeżenia" 4; then zrzut 48d-mapa-ostrzezenia; fi
if stuknij "Jutro" 4; then zrzut 48e-mapa-jutro; fi
if stuknij "Rydzyna.*" 4; then przewin; przewin; zrzut 48f-mapa-rydzyna; fi
start 49-mapa-en no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true --es jezyk en --es mapaPozycja 9

# 5) Godziny, 14 dni, Wideo
start 50-godziny no $P --es pogodaZakladka godziny
przewin
zrzut 51-godziny-dalej
start 52-godziny-noc yes $P --es pogodaZakladka godziny
start 53-dni no $P --es pogodaZakladka dni
if stuknij "Jutro.*|.*Jutro.*" 5; then zrzut 54-dni-rozwiniety; fi
start 55-dni-uk-noc yes $P --es pogodaZakladka dni --es jezyk uk
start 56-wideo no $P --es pogodaZakladka wideo

# 6) „Nowości w TVML 2.9” (wymuszona karta)
start 57-nowosci no --ez nowosci true --ez pogodaZakladki true
start 58-nowosci-en-noc yes --ez nowosci true --ez pogodaZakladki true --es jezyk en

# 7) tablet w pionie
if [ "$URZADZENIE" = "tablet" ]; then
  adb shell settings put system user_rotation 1
  sleep 3
  ustaw_przewijanie
  start 60-teraz-pion no $P
  start 61-mapa-pion no $P --es pogodaZakladka mapa --ez mapaGodzinyTest true --es mapaPozycja 6
  start 62-godziny-pion no $P --es pogodaZakladka godziny
  adb shell settings put system user_rotation 0
fi

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
