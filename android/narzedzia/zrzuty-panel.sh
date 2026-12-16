#!/bin/bash
# Zrzut Panelu TVML (wersja debug) z emulatora, po zrzuty.sh na tym samym emulatorze.
#   android/narzedzia/zrzuty-panel.sh <panel-debug.apk> <folder na zrzuty>
# Emulator nie ma blokady ekranu, więc Panel od razu wpuszcza; widać ekran logowania panelu.
# Błąd zrzutu Panelu nie przerywa całego przebiegu (zrzuty pozostałych aplikacji już są).
set -uo pipefail
APK="$1"
WYJSCIE="$2"
mkdir -p "$WYJSCIE"
adb install -r "$APK" || { echo "::warning::Nie udało się zainstalować Panelu TVML"; exit 0; }
adb shell cmd uimode night no > /dev/null 2>&1 || true
adb shell am start -W -n pl.tvml.panel.debug/pl.tvml.panel.PanelActivity
sleep 25
adb exec-out screencap -p > "$WYJSCIE/panel-tvml.png" && echo "zrzut: panel-tvml"
# „Wideo i social” z przykładowymi danymi (PodgladActivity, tylko debug): karta Studio to środkowa z pięciu
adb shell am start -W -n pl.tvml.panel.debug/pl.tvml.panel.start.PodgladActivity
sleep 8
read -r SZER WYS < <(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1 | tr 'x' ' ')
adb shell input tap $((SZER / 2)) $((WYS - 190))
sleep 12
adb exec-out screencap -p > "$WYJSCIE/panel-studio.png" && echo "zrzut: panel-studio"
# Artykuły (natywna lista) z przykładowymi danymi
adb shell am start -W -S -n pl.tvml.panel.debug/pl.tvml.panel.start.PodgladActivity --es ekran artykuly
sleep 12
adb exec-out screencap -p > "$WYJSCIE/panel-artykuly.png" && echo "zrzut: panel-artykuly"
# Okienko „Jest nowa wersja” i „Zgłoś problem”
for EKRAN in wersja zglos wiadomosci rozmowa; do
  adb shell am start -W -S -n pl.tvml.panel.debug/pl.tvml.panel.start.PodgladActivity --es ekran $EKRAN
  sleep 8
  adb exec-out screencap -p > "$WYJSCIE/panel-$EKRAN.png" && echo "zrzut: panel-$EKRAN"
done
# Edytor artykułu (natywny)
adb shell am start -W -S -n pl.tvml.panel.debug/pl.tvml.panel.start.PodgladActivity --es ekran edytor
sleep 12
adb exec-out screencap -p > "$WYJSCIE/panel-edytor.png" && echo "zrzut: panel-edytor"
ZLE=0
if adb logcat -d | grep -q "TRESC-BEZ-ZMIAN"; then echo "edytor: treść bez zmian"
elif adb logcat -d | grep "TRESC-ZMIENIONA"; then echo "::error::Edytor Panelu zmienia nietknięty artykuł"; ZLE=1
else echo "::error::Edytor Panelu nie wczytał przykładowego artykułu"; ZLE=1; fi
adb logcat -d | grep -E "AndroidRuntime|pl.tvml.panel" | tail -40 > "$WYJSCIE/panel-tvml-logcat.txt" || true
exit $ZLE
