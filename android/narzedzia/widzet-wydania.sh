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
# przycisk dodania w oknie ekranu głównego (pakiet inny niż TVML, bo arkusz TVML ma nagłówek „ADD TO HOME SCREEN”):
# „x y” środka przycisku, „-” gdy okna nie ma, pusto gdy nie udało się odczytać ekranu (np. w czasie animacji)
DODAJ="Add to home screen|Add automatically|Dodaj do ekranu głównego|Dodaj automatycznie"
przyciskOkna() {
  ekran "$WYJSCIE/ui-ostatni.xml"
  grep -q "<node " "$WYJSCIE/ui-ostatni.xml" || return 0
  local xy
  xy=$(grep -iE "text=\"($DODAJ)\"" "$WYJSCIE/ui-ostatni.xml" | grep -v "package=\"$PAKIET\"" | head -1 \
    | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' \
    | sed -E 's/.*\[([0-9]+),([0-9]+)\]\[([0-9]+),([0-9]+)\].*/\1 \2 \3 \4/' \
    | awk '{ print int(($1 + $3) / 2), int(($2 + $4) / 2) }')
  echo "${xy:--}"
}
# widżety TVML w systemie (dumpsys appwidget, część „Widgets”): „wszystkie z_obrazem”. Kółko ładowania = brak „views=”,
# bo TVML jeszcze nie przysłało obrazu widżetu (budowy 61–77); działający widżet ma views=RemoteViews.
widzety() {
  adb shell dumpsys appwidget 2>/dev/null | tr -d '\r' | awk '
    /^ *\[[0-9]+\] id=[0-9]+$/ { if (t) { n++; if (v) z++ } t = 0; v = 0; next }
    /provider=ProviderId.*pl\.tvml\// { t = 1 }
    /^ *views=android\.widget\.RemoteViews/ { v = 1 }
    END { if (t) { n++; if (v) z++ } print n + 0, z + 0 }'
}
DODANE=0

# bez stałych przerw: na wolnym emulatorze okno pojawiało się później, stuknięcie przepadało i widżet znikał (budowa 82)
for rozmiar in "Small|Mały" "Large|Duży"; do
  nazwa=${rozmiar%%|*}
  echo "== widżet $nazwa"
  if ! stuknij "$rozmiar" "$PAKIET"; then
    echo "::error::TVML: w arkuszu „Widżet pogody” nie ma przycisku $nazwa."
    BLAD=1
    continue
  fi
  # czekaj na okno ekranu głównego (do ok. 40 s), potem jeszcze chwila, aż się wsunie
  xy=""
  for _ in $(seq 1 20); do
    sleep 2
    xy=$(przyciskOkna)
    case "$xy" in [0-9]*) break ;; esac
  done
  case "$xy" in
    [0-9]*) ;;
    *)
      adb exec-out screencap -p > "$WYJSCIE/TVML-okno-$nazwa.png" 2>/dev/null || true
      echo "::error::TVML: ekran główny nie pokazał okna dodania widżetu $nazwa."
      BLAD=1
      continue
      ;;
  esac
  sleep 3
  adb exec-out screencap -p > "$WYJSCIE/TVML-okno-$nazwa.png" 2>/dev/null || true
  # stuknij „dodaj” i czekaj, aż okno zniknie; gdy stuknięcie przepadło, stuknij jeszcze raz (do 3 razy)
  zamkniete=0
  for proba in 1 2 3; do
    xy=$(przyciskOkna)
    case "$xy" in
      -) zamkniete=1; break ;;
      [0-9]*)
        # shellcheck disable=SC2086
        adb shell input tap $xy
        echo "stuknięte „dodaj” ($xy), próba $proba"
        ;;
    esac
    for _ in $(seq 1 8); do
      sleep 2
      if [ "$(przyciskOkna)" = "-" ]; then zamkniete=1; break 2; fi
    done
  done
  sleep 3
  # anulowane okno usuwa swój widżet, więc liczba widżetów TVML mówi, czy dodanie się udało
  read -r jest _ <<< "$(widzety)"
  if [ "$zamkniete" -ne 1 ] || [ "${jest:-0}" -le "$DODANE" ]; then
    adb exec-out screencap -p > "$WYJSCIE/TVML-okno-$nazwa-po.png" 2>/dev/null || true
    echo "::error::TVML: widżet $nazwa nie trafił na ekran główny (okno zamknięte: $zamkniete, widżetów TVML: ${jest:-0})."
    BLAD=1
    continue
  fi
  DODANE=$jest
  echo "dodany widżet $nazwa (widżetów TVML: $jest)"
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
read -r wszystkie zObrazem <<< "$(widzety)"
echo "widżety TVML: $wszystkie, z obrazem od TVML: $zObrazem"
if [ "${wszystkie:-0}" -lt 2 ] || [ "${zObrazem:-0}" -lt "${wszystkie:-0}" ] || [ "${zPogoda:-0}" -lt 1 ] || [ "${kolka:-0}" -gt 0 ]; then
  echo "::error::TVML: widżet pogody na ekranie głównym nie pokazał pogody po ${CZEKAJ} s (wersja sklepowa)."
  exit 1
fi
echo "TVML: widżety pogody pokazują pogodę."
