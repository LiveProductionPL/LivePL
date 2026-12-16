#!/bin/bash
# Panel tvml.pl dowiaduje się o nowej wersji Panelu TVML po wysłaniu jej do Google Play (strona „Aplikacja redakcji”).
# Budowa przedstawia się podpisem GitHuba (OIDC), bez żadnego wspólnego hasła.   zglos-wersje.sh <numer budowy>
set -euo pipefail
PANEL="$(dirname "$0")/../panel"
WERSJA=$(sed -n 's/.*versionName = "\([0-9.]*\)".*/\1/p' "$PANEL/build.gradle.kts" | head -1)
PODPIS=$(curl -sSf -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=https%3A%2F%2Ftvml.pl%2Faplikacja-budowa" | jq -r .value)
echo "::add-mask::$PODPIS"
jq -n --argjson b "$1" --arg w "$WERSJA" --rawfile o "$PANEL/co-nowego.txt" '{op:"nowa",platforma:"android",build:$b,wersja:$w,opis:$o,gotowa:true}' |
  curl -sSf -o /dev/null --retry 3 --max-time 30 -H "Content-Type: application/json" -H "X-TVML-Budowa: Bearer $PODPIS" --data-binary @- "https://tvml.pl/tvml-db.php?action=aplikacja-budowa"
echo "Panel wie o wersji $WERSJA (budowa $1)."
