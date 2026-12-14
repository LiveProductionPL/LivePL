#!/bin/bash
# Zrzuty Panelu TVML z symulatora (po zrzuty.sh, na tym samym uruchomionym symulatorze iPhone'a).
#   ios/narzedzia/zrzuty-panel.sh <ścieżka do PanelTVML.app> <folder na zrzuty>
# Symulator nie ma kodu ani Face ID, więc blokada od razu przepuszcza; widać ekran logowania panelu.
set -euo pipefail
APP="$1"
WYJSCIE="$2"
ID="com.LiveProduction.PanelTVML"
mkdir -p "$WYJSCIE"
UDID=$(xcrun simctl list devices booted | grep -Eo '[0-9A-F-]{36}' | head -1)
if [ -z "$UDID" ]; then echo "Brak uruchomionego symulatora" >&2; exit 1; fi
xcrun simctl install "$UDID" "$APP"
for wyglad in light dark; do
  xcrun simctl ui "$UDID" appearance "$wyglad"
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$ID"
  sleep 15
  xcrun simctl io "$UDID" screenshot "$WYJSCIE/panel-$wyglad.png"
  echo "zrzut: panel-$wyglad"
done
