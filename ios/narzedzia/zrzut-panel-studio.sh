#!/bin/bash
# Jeden zrzut ekranu „Wideo i social” Panelu TVML (Debug, przykładowe dane z PrzykladDoZrzutow.swift), bez zrzutów innych aplikacji.
#   ios/narzedzia/zrzut-panel-studio.sh <PanelTVML.app> <folder na zrzuty>
set -euo pipefail
ID="com.LiveProduction.PanelTVML"
mkdir -p "$2"
UDID=$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+ Pro \(' | tail -1 | grep -Eo '[0-9A-F-]{36}')
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$1"
SIMCTL_CHILD_PANEL_PODGLAD=1 xcrun simctl launch "$UDID" "$ID"
sleep 25
xcrun simctl io "$UDID" screenshot "$2/panel-studio.png"
# Artykuły (natywna lista) z przykładowymi danymi
xcrun simctl terminate "$UDID" "$ID" || true
SIMCTL_CHILD_PANEL_PODGLAD=1 SIMCTL_CHILD_PANEL_EKRAN=artykuly xcrun simctl launch "$UDID" "$ID"
sleep 12
xcrun simctl io "$UDID" screenshot "$2/panel-artykuly.png"
# Okienko „Jest nowa wersja” i „Zgłoś problem”
for EKRAN in wersja zglos wiadomosci rozmowa; do
  xcrun simctl terminate "$UDID" "$ID" || true
  SIMCTL_CHILD_PANEL_PODGLAD=1 SIMCTL_CHILD_PANEL_EKRAN=$EKRAN xcrun simctl launch "$UDID" "$ID"
  sleep 12
  xcrun simctl io "$UDID" screenshot "$2/panel-$EKRAN.png"
done
# Edytor artykułu i kontrola, że nietknięta treść wraca co do znaku
xcrun simctl terminate "$UDID" "$ID" || true
SIMCTL_CHILD_PANEL_PODGLAD=1 SIMCTL_CHILD_PANEL_EKRAN=edytor xcrun simctl launch "$UDID" "$ID"
sleep 14
xcrun simctl io "$UDID" screenshot "$2/panel-edytor.png"
WYNIK="$(xcrun simctl get_app_container "$UDID" "$ID" data)/Documents/edytor.txt"
cat "$WYNIK" | tee "$2/edytor.txt"
echo
grep -q TRESC-BEZ-ZMIAN "$WYNIK" || { echo "::error::Edytor Panelu zmienia nietknięty artykuł"; exit 1; }
