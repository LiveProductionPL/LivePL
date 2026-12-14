#!/bin/bash
# Widżet pogody TVML z wersji sklepowej (z R8) na prawdziwym ekranie głównym emulatora: dodany przyciskiem
# „Mały”/„Duży” w arkuszu „Widżet pogody” (okno systemu „Dodać do ekranu głównego?”) musi po chwili pokazać pogodę,
# a nie samo kółko ładowania (Karol 14.12.2026: „dodaje widget pogody i kreci kolko ale nie pokazuje nic”).
# Zrzuty z APK debug pokazują tylko podgląd w aplikacji (GlanceAppWidget.compose), bez WorkManagera i odbiornika.
#   android/narzedzia/widzet-wydania.sh <folder z APK> <folder na dziennik i zrzuty>
# Uruchamiany po start-wydania.sh na tym samym emulatorze.
set -uo pipefail

APKI="$1"
WYJSCIE="$2"
PAKIET=pl.tvml
CZEKAJ="${CZEKAJ_WIDZET:-45}"
mkdir -p "$WYJSCIE"

apk=$(ls "$APKI"/TVML*.apk 2>/dev/null | head -1)
if [ -z "$apk" ]; then
  echo "::warning::Brak APK TVML w $APKI, test widżetu pominięty."
  exit 0
fi

adb install -r -g "$apk" > /dev/null 2>&1 || true
adb shell pm grant "$PAKIET" android.permission.POST_NOTIFICATIONS 2>/dev/null || true

# Bieżący ekran (uiautomator) do pliku $1, jeden węzeł w wierszu
ekran() {
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
  adb shell cat /sdcard/ui.xml 2>/dev/null | tr -d '\r' | sed 's/<node /\n<node /g' > "$1"
}

# Węzeł z tekstem ($1: wyrażenie grep -iE na całym atrybucie text), $2: pakiet okna ("" = dowolny) → środek „x y”
srodek() {
  ekran "$WYJSCIE/ui-ostatni.xml"
  grep -iE "text=\"($1)\"" "$WYJSCIE/ui-ostatni.xml" | grep -E "package=\"${2:-[^\"]*}\"" | head -1 \
    | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' \
    | sed -E 's/.*\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\].*/\1 \2 \3 \4/' \
    | awk '{ print int(($1 + $3) / 2), int(($2 + $4) / 2) }'
}

stuknij() {
  local xy=""
  for _ in 1 2 3 4 5 6; do
    xy=$(srodek "$1" "${2:-}")
    [ -n "$xy" ] && break
    sleep 2
  done
  if [ -z "$xy" ]; then
    echo "Nie widać „$1” na ekranie."
    return 1
  fi
  # shellcheck disable=SC2086
  adb shell input tap $xy
  echo "stuknięte „$1” ($xy)"
}

adb logcat -c
BLAD=0
adb shell am force-stop "$PAKIET"
# arkusz „Widżet pogody” (MainActivity: --es ekran jak-dodac, działa też w wersji sklepowej)
adb shell am start -n "$PAKIET/.MainActivity" --es ekran jak-dodac > /dev/null 2>&1
sleep 15
adb exec-out screencap -p > "$WYJSCIE/TVML-arkusz.png" 2>/dev/null || true
for rozmiar in "Small|Mały" "Large|Duży"; do
  nazwa=${rozmiar%%|*}
  echo "== widżet $nazwa"
  if ! stuknij "$rozmiar" "$PAKIET"; then
    echo "::error::TVML: w arkuszu „Widżet pogody” nie ma przycisku $nazwa."
    BLAD=1
    continue
  fi
  sleep 4
  adb exec-out screencap -p > "$WYJSCIE/TVML-okno-$nazwa.png" 2>/dev/null || true
  # okno ekranu głównego (nie TVML, które też ma napis „Add to home screen”)
  ekran "$WYJSCIE/ui-okno-$nazwa.xml"
  launcher=$(grep -oE 'package="[^"]+"' "$WYJSCIE/ui-okno-$nazwa.xml" | sort | uniq -c | sort -rn | awk '{print $2}' | sed -E 's/package="(.*)"/\1/' | grep -v "^$PAKIET$" | head -1)
  echo "okno: ${launcher:-?}"
  if [ -z "$launcher" ] || ! stuknij "Add to home screen|Add automatically|Add|Dodaj do ekranu głównego|Dodaj automatycznie|Dodaj" "$launcher"; then
    echo "::error::TVML: ekran główny nie pokazał okna dodania widżetu $nazwa."
    BLAD=1
    continue
  fi
  sleep 4
done

adb shell input keyevent KEYCODE_HOME
sleep "$CZEKAJ"
# widżety mogą trafić na pierwszą albo drugą stronę ekranu głównego
adb exec-out screencap -p > "$WYJSCIE/TVML-widzety-1.png" 2>/dev/null || true
ekran "$WYJSCIE/TVML-widzety-ui-1.xml"
adb shell input swipe 950 1300 100 1300 250
sleep 3
adb exec-out screencap -p > "$WYJSCIE/TVML-widzety-2.png" 2>/dev/null || true
ekran "$WYJSCIE/TVML-widzety-ui-2.xml"
cat "$WYJSCIE"/TVML-widzety-ui-[12].xml > "$WYJSCIE/TVML-widzety-ui.xml"
adb shell dumpsys appwidget > "$WYJSCIE/TVML-appwidget.txt" 2>/dev/null || true
adb logcat -d > "$WYJSCIE/TVML-widzet-logcat.txt" 2>/dev/null || true

echo "-- widżety TVML w systemie:"
grep -E "pl\.tvml/" "$WYJSCIE/TVML-appwidget.txt" | head -10
echo "-- dziennik (WorkManager, Glance, błędy TVML):"
grep -E "WM-|Glance|SessionWorker|AppWidget|pl\.tvml|AndroidRuntime|FATAL" "$WYJSCIE/TVML-widzet-logcat.txt" \
  | grep -vE "HWUI|chromium|mesa|MESA|libc  " | tail -80

# widżet z pogodą ma nazwę miejsca (Leszno albo gmina); kółko ładowania to ProgressBar ekranu głównego
miejsca="Leszno|Krzemieniewo|Lipno|Osieczna|Rydzyna|Święciechowa|Wijewo|Włoszakowice"
zPogoda=$(grep -cE "text=\"($miejsca)\"" "$WYJSCIE/TVML-widzety-ui.xml" || true)
kolka=$(grep -c 'class="android.widget.ProgressBar"' "$WYJSCIE/TVML-widzety-ui.xml" || true)
bezDanych=$(grep -ciE "text=\"(The weather will appear|Pogoda pojawi się)" "$WYJSCIE/TVML-widzety-ui.xml" || true)
echo "widżety z pogodą: $zPogoda, kółka ładowania: $kolka, bez danych: $bezDanych"

if [ "$BLAD" -ne 0 ]; then
  exit 1
fi
if [ "${zPogoda:-0}" -lt 1 ] || [ "${kolka:-0}" -gt 0 ]; then
  echo "::error::TVML: widżet pogody na ekranie głównym nie pokazał pogody po ${CZEKAJ} s (wersja sklepowa)."
  exit 1
fi
echo "TVML: widżety pogody pokazują pogodę."
