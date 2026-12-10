#!/bin/bash
# TVML na iPadzie: testy interfejsu (TVMLTestyUI/IPadTesty.swift) na najnowszym symulatorze iPada 13"
# (IPAD_WZOR="iPad Pro 11" — mniejszy iPad, Karol 10.12).
# Zrzuty w pionie i w poziomie oraz przewijanie Startu trafiają do folderu podanego jako pierwszy argument.
#   bash ios/narzedzia/ipad-test.sh zrzuty-ipad
set -u
WYJSCIE="$(cd "$(dirname "${1:-zrzuty-ipad}")" && pwd)/$(basename "${1:-zrzuty-ipad}")"
mkdir -p "$WYJSCIE"
export SIMCTL_CHILD_TZ=Europe/Warsaw
WZOR="${IPAD_WZOR:-iPad Pro 13}"

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
r = [x for x in json.load(sys.stdin)["runtimes"] if x.get("isAvailable") and x["platform"] == "iOS"]
r.sort(key=lambda x: [int(p) for p in x["version"].split(".")])
print(r[-1]["identifier"] if r else "")
')
TYP=$(xcrun simctl list devicetypes -j | python3 -c "
import json, re, sys
t = [d for d in json.load(sys.stdin)['devicetypes'] if re.search(r'iPad Pro 13', d['name'])]
num = lambda d: [int(x) for x in re.findall(r'\d+', d['name'])] or [0]
t.sort(key=num)
print(t[-1]['identifier'] if t else '')
")
[ -z "$TYP" ] && { echo "Brak symulatora: $WZOR" >&2; exit 1; }
UDID=$(xcrun simctl create "iPad TVML" "$TYP" "$RUNTIME")
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b
xcrun simctl spawn "$UDID" defaults write -g AppleLanguages -array pl
xcrun simctl spawn "$UDID" defaults write -g AppleLocale pl_PL
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 || true
echo "Symulator: $TYP ($RUNTIME), $UDID"

# TEST_RUNNER_*: zmienne dla procesu testów (folder na zrzuty)
set -o pipefail
TEST_RUNNER_ZRZUTY_UI="$WYJSCIE" xcodebuild test -project ios/LivePL.xcodeproj -scheme TVML -configuration Debug \
  -destination "id=$UDID" -derivedDataPath "build-ipad-${WZOR// /-}" CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$WYJSCIE/test.log" \
  | grep -E "IPAD |error:|Test Case|TEST (SUCCEEDED|FAILED)|\*\* " || true
grep "IPAD " "$WYJSCIE/test.log" > "$WYJSCIE/przewijanie.txt" || true
ls "$WYJSCIE"
