#!/bin/bash
# Zrzuty ekranu TVML z symulatora Apple TV (zadanie „Apple TV” w ios.yml, po zbudowaniu na symulator tvOS).
#   ios/narzedzia/zrzuty-tv.sh <ścieżka do TVML.app (tvOS)> <folder na zrzuty>
# Zrzuty z Apple TV 4K mają 3840×2160 (App Store przyjmuje je dla tvOS).
set -euo pipefail

APP="$1"
WYJSCIE="$2"
ID="com.LiveProduction.TVML"
mkdir -p "$WYJSCIE"

szukaj() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
dane = json.load(sys.stdin)["devices"]
def wersja(r):
    m = re.search(r"tvOS-(\d+)-(\d+)", r)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)
k = []
for runtime, lista in dane.items():
    if "tvOS" not in runtime:
        continue
    for u in lista:
        if u["name"].startswith("Apple TV"):
            k.append(("4K" in u["name"], wersja(runtime), u["name"], u["udid"]))
k.sort()
print(k[-1][3] if k else "")
'
}

UDID=$(szukaj)
if [ -z "$UDID" ]; then
  # brak urządzenia: utwórz Apple TV 4K na najnowszym środowisku tvOS
  RUNTIME=$(xcrun simctl list runtimes available | grep -o 'com.apple.CoreSimulator.SimRuntime.tvOS-[0-9-]*' | sort -V | tail -1)
  TYP=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K[^)]*' | sort -V | tail -1)
  echo "Tworzę symulator: $TYP na $RUNTIME"
  xcrun simctl create "Apple TV 4K" "$TYP" "$RUNTIME" > /dev/null
  UDID=$(szukaj)
fi
if [ -z "$UDID" ]; then
  echo "Brak symulatora Apple TV" >&2
  exit 1
fi
xcrun simctl list devices | grep "$UDID" || true

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"

zrzut() {
  local nazwa="$1"
  shift
  xcrun simctl terminate "$UDID" "$ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$ID" "$@"
  sleep 16
  xcrun simctl io "$UDID" screenshot "$WYJSCIE/$nazwa.png"
  echo "zrzut: $nazwa"
}

zrzut tv-1-start
zrzut tv-2-filmy -ekran filmy
zrzut tv-3-wiadomosci -ekran wiadomosci
zrzut tv-4-pogoda -ekran pogoda
zrzut tv-5-artykul -ekran artykul
zrzut tv-6-film -ekran film
