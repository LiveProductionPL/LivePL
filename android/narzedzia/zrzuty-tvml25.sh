#!/bin/bash
# Zrzuty TVML 2.5 z emulatora GitHuba (gałąź android-2.5), na prawdziwym config i artykułach z tvml.pl:
#   android/narzedzia/zrzuty-tvml25.sh <APK TVML debug> <folder na zrzuty>
# Lokalny emulator odpada (Karol 29.11: za mało pamięci w komputerze). Tylko wersja debug: --ez spolecznoscNaGorze true
# (blok „social” na górze Startu), --ez blokiTestowe true (bloki z zapasem html na końcu artykułu), --es link <adres>.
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

# 1) prawdziwy config: Start bez zmian (2.5 nie psuje tego, co było)
start 01-start-config no

# 2) linki społecznościowe z panelu (config.social, features.socialFromConfig): blok „social” na górze Startu
#    (jak 34-tvml-spolecznosc na iPhonie) i „Obserwuj nas” na dole „Więcej”
start 02-spolecznosc-start no --ez spolecznoscNaGorze true
start 03-wiecej no --es ekran wiecej
for i in 1 2 3 4 5 6; do przewin 1500; done
zrzut 03-wiecej-obserwuj

# 3) treść w blokach (features.articleBlocks), te same artykuły co zrzuty iOS 32–33:
#    57535 śródtytuł, tabela 3 kolumny i galeria (w dzień)
start 04-art-57535 no --es link "'https://tvml.pl/artykul/57535'"
przewin 1500
zrzut 05-art-57535
przewin 1500
zrzut 06-art-57535-tabela
# tabela ma 14 wierszy, galeria jest na samym końcu artykułu
for i in 1 2 3 4; do przewin 1500; done
sleep 6
zrzut 07-art-57535-galeria

#    78581 dwa cytaty (w nocy)
start 08-art-78581-noc yes --es link "'https://tvml.pl/artykul/78581'"
przewin 1500
zrzut 09-art-78581-noc
przewin 1500
zrzut 10-art-78581-cytaty-noc

#    73010 osadzenie z tvml.pl i lista (w nocy), na końcu bloki z zapasem html (kreska, nieznany typ, tabela 5 kolumn)
start 11-art-73010-noc yes --ez blokiTestowe true --es link "'https://tvml.pl/artykul/73010'"
przewin 1500
zrzut 12-art-73010-osadzenie-noc
przewin 1300
zrzut 13-art-73010-lista-noc
for i in 1 2 3 4; do przewin 1500; done
sleep 6
zrzut 14-art-73010-zapas-noc

# 4) podstrona w blokach (o-nas: lista z „- ” na początku punktów) i Andrzejki z preferAppUrl dalej jako strona ze skryptami
start 15-o-nas no --es link "'https://tvml.pl/strona/o-nas'"
przewin 1500
zrzut 16-o-nas-lista
start 17-andrzejki no --es link "'https://tvml.pl/strona/andrzejki'"

adb shell cmd uimode night no > /dev/null || true
kill "$DZIENNIK" 2> /dev/null || true
echo "gotowe"
