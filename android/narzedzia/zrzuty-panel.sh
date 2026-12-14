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
adb logcat -d | grep -E "AndroidRuntime|pl.tvml.panel" | tail -40 > "$WYJSCIE/panel-tvml-logcat.txt" || true
