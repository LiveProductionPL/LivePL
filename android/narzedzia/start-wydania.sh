#!/bin/bash
# Start podpisanych APK (wersji sklepowej, z R8) na emulatorze: każda aplikacja musi się włączyć i nie paść.
#   android/narzedzia/start-wydania.sh <folder z APK> <folder na dziennik i zrzuty>
# Powód: TVML 2.9 (budowa 60) przeszło zrzuty z APK debug (bez R8), a wersja ze sklepu padała przy każdym
# starcie (R8 i baza WorkManagera widżetów). Ten test sprawdza dokładnie te pliki, które idą do Google Play.
# CZEKAJ=<sekundy> to czas pracy aplikacji po starcie (domyślnie 25).
set -uo pipefail

APKI="$1"
WYJSCIE="$2"
CZEKAJ="${CZEKAJ:-25}"
mkdir -p "$WYJSCIE"

adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done'
adb shell settings put global hide_error_dialogs 1

AAPT2=$(ls "$ANDROID_HOME"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
BLEDY=0
SPRAWDZONE=0

for apk in "$APKI"/*.apk; do
  [ -f "$apk" ] || continue
  nazwa=$(basename "$apk" .apk)
  pakiet=$("$AAPT2" dump packagename "$apk" 2>/dev/null | tr -d '\r')
  echo "== $nazwa ($pakiet)"

  wynik=$(adb install -r "$apk" 2>&1)
  if ! echo "$wynik" | grep -q Success; then
    if echo "$wynik" | grep -q INSTALL_FAILED_NO_MATCHING_ABIS; then
      # APK na app.livepl.eu mają tylko procesory ARM telefonów (-Plivepl.tylkoTelefony); emulator jest x86_64
      echo "::warning::$nazwa: APK tylko dla procesorów ARM, emulator x86_64 go nie zainstaluje (pominięte)."
      continue
    fi
    echo "::error::$nazwa: instalacja nieudana: $wynik"
    BLEDY=$((BLEDY + 1))
    continue
  fi

  adb logcat -c
  adb logcat -b crash -c
  adb shell monkey -p "$pakiet" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
  sleep "$CZEKAJ"

  adb exec-out screencap -p > "$WYJSCIE/$nazwa.png" 2>/dev/null || true
  adb logcat -d > "$WYJSCIE/$nazwa-logcat.txt" 2>/dev/null || true
  # tylko awarie tej aplikacji (Java: „Process: pakiet, PID”, natywne: „>>> pakiet <<<”)
  awarie=$(adb logcat -b crash -d 2>/dev/null | grep -E "Process: $pakiet, |>>> $pakiet <<<" || true)
  proces=$(adb shell pidof "$pakiet" 2>/dev/null | tr -d '\r')

  if [ -n "$awarie" ] || [ -z "$proces" ]; then
    echo "::error::$nazwa padło po starcie (wersja sklepowa). Początek dziennika awarii:"
    adb logcat -b crash -d | head -40
    BLEDY=$((BLEDY + 1))
  else
    echo "$nazwa: działa po ${CZEKAJ} s (proces $proces), bez awarii"
    SPRAWDZONE=$((SPRAWDZONE + 1))
  fi
  adb shell am force-stop "$pakiet"
done

echo "sprawdzone: $SPRAWDZONE, błędy: $BLEDY"
if [ "$BLEDY" -gt 0 ]; then
  exit 1
fi
if [ "$SPRAWDZONE" -eq 0 ]; then
  echo "::error::Żadna wersja sklepowa nie została uruchomiona."
  exit 1
fi
