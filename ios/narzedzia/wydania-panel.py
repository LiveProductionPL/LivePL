#!/usr/bin/env python3
"""Wydania Panelu TVML: najpierw osoby z próby, potem cała redakcja (Karol 16.12.2026).

  wydania-panel.py nowa <budowa>   po wysyłce: panel dowiaduje się o nowej wersji (jeszcze nieprzetworzonej przez Apple)
  wydania-panel.py czekaj          czeka, aż Apple przetworzy zgłoszone wersje, i ustawia grupy
  wydania-panel.py grupy           tylko ustawia grupy TestFlight (uruchamiane co kwadrans)

Grupy wewnętrzne w TestFlight:
  „Redakcja”            dostaje każdą wersję od razu — zostają w niej osoby z próby;
  „Redakcja — wydane”   dostaje tylko wersję wydaną w panelu przyciskiem „Wydaj wszystkim”.
Nikt nie traci dostępu: do nowej grupy przechodzi się dopiero, gdy jest w niej wydana wersja i gdy ktoś z próby
jest w TestFlight; najpierw dopisanie do nowej grupy, potem wypisanie ze starej.
Dziennik tego repozytorium jest publiczny, więc skrypt nie wypisuje adresów ani nazwisk.
"""
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

PANEL = "https://tvml.pl/tvml-db.php?action=aplikacja-budowa"
ODBIORCA = "https://tvml.pl/aplikacja-budowa"
ASC = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "com.LiveProduction.PanelTVML"
KAZDA, WYDANE = "Redakcja", "Redakcja — wydane"
TU = os.path.dirname(os.path.abspath(__file__))


def zapytaj(adres, metoda="GET", dane=None, naglowki=None):
    r = urllib.request.Request(adres, method=metoda, data=None if dane is None else json.dumps(dane).encode(),
                               headers={"Accept": "application/json", "Content-Type": "application/json", "User-Agent": "PanelTVML-budowa/1", **(naglowki or {})})
    try:
        with urllib.request.urlopen(r, timeout=30) as o:
            t = o.read()
            return o.status, (json.loads(t) if t else {})
    except urllib.error.HTTPError as e:
        t = e.read()
        try:
            return e.code, json.loads(t)
        except ValueError:
            return e.code, {}


def panel(dane):
    """Budowa przedstawia się podpisem GitHuba (OIDC), bez żadnego wspólnego hasła."""
    s, d = zapytaj(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"] + "&audience=" + urllib.parse.quote(ODBIORCA, safe=""),
                   naglowki={"Authorization": "Bearer " + os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"]})
    if s != 200:
        raise RuntimeError(f"GitHub nie dał podpisu ({s})")
    s, o = zapytaj(PANEL, "POST", dane, {"X-TVML-Budowa": "Bearer " + d["value"]})
    if s != 200 or not o.get("success"):
        raise RuntimeError(f"Panel odpowiedział {s}")
    return o


def asc(metoda, sciezka, dane=None):
    import jwt
    teraz = int(time.time())
    t = jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": teraz, "exp": teraz + 600, "aud": "appstoreconnect-v1"},
                   os.environ["ASC_KEY_P8"], algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
    return zapytaj(ASC + sciezka, metoda, dane, {"Authorization": "Bearer " + t})


def dane(sciezka):
    s, d = asc("GET", sciezka)
    if s != 200:
        raise RuntimeError(f"App Store Connect odpowiedział {s}")
    return d.get("data") or []


def aplikacja():
    return dane("/apps?filter[bundleId]=" + BUNDLE)[0]["id"]


def wersja():
    """MARKETING_VERSION celu PanelTVML z project.yml."""
    t = open(os.path.join(TU, "..", "project.yml"), encoding="utf8").read()
    return re.search(r'PRODUCT_NAME: PanelTVML\s+MARKETING_VERSION: "([\d.]+)"', t).group(1)


def nowa(build):
    opis = open(os.path.join(TU, "panel-co-nowego.txt"), encoding="utf8").read().strip()
    panel({"op": "nowa", "platforma": "ios", "build": int(build), "wersja": wersja(), "opis": opis, "gotowa": False})
    print(f"Panel wie o budowie {build}.")


def sprawdz_czekajace(app):
    """Oznacza jako gotowe wersje, które testerzy mogą już zainstalować. Zwraca, ile jeszcze czeka."""
    czeka = 0
    for w in panel({"op": "wydane"})["czekaja"]:
        b = dane(f"/builds?filter[app]={app}&filter[version]={int(w['build'])}&limit=1")
        stan = b[0]["attributes"].get("processingState") if b else "PROCESSING"
        print(f"Budowa {w['build']}: {stan}")
        if stan == "VALID":
            panel({"op": "nowa", "platforma": "ios", "build": int(w["build"]), "wersja": w["wersja"], "gotowa": True})
        elif stan == "PROCESSING":
            czeka += 1
    return czeka


def norm(s):
    s = unicodedata.normalize("NFD", (s or "").lower().replace("ł", "l"))
    return " ".join(sorted("".join(c for c in s if not unicodedata.combining(c)).split()))


def grupa(app, nazwa, kazda, zaloz):
    for g in dane(f"/apps/{app}/betaGroups?limit=200"):
        if g["attributes"].get("isInternalGroup") and g["attributes"].get("name") == nazwa:
            return g["id"]
    if not zaloz:
        return None
    s, d = asc("POST", "/betaGroups", {"data": {"type": "betaGroups", "attributes": {"name": nazwa, "isInternalGroup": True, "hasAccessToAllBuilds": kazda},
                                                "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
    if s not in (200, 201):
        raise RuntimeError(f"nie udało się założyć grupy ({s})")
    return d["data"]["id"]


def zmien(gid, co, metoda, typ, ids):
    if ids:
        s, _ = asc(metoda, f"/betaGroups/{gid}/relationships/{co}", {"data": [{"type": typ, "id": i} for i in ids]})
        if s not in (200, 201, 204):
            raise RuntimeError(f"grupa TestFlight, {co}: {s}")


def ustaw_grupy(app):
    p = panel({"op": "wydane"})
    wydana = int(p["wydana"]["ios"])
    if not wydana:
        return "Żadna wersja nie jest jeszcze wydana wszystkim, więc każdy w TestFlight dostaje nowe wersje od razu.", True
    b = dane(f"/builds?filter[app]={app}&filter[version]={wydana}&filter[processingState]=VALID&limit=1")
    if not b or b[0]["attributes"].get("expired"):
        return f"Nie ma już w TestFlight wydanej wersji {wydana}. Grupy zostają bez zmian.", False
    stara = grupa(app, KAZDA, True, False)
    if not stara:
        return "Nie ma w TestFlight grupy „Redakcja”.", False
    nowa_ = grupa(app, WYDANE, False, True)
    w_grupie = [x["id"] for x in dane(f"/betaGroups/{nowa_}/builds?limit=200")]
    if b[0]["id"] not in w_grupie:
        zmien(nowa_, "builds", "POST", "builds", [b[0]["id"]])
    # po cofnięciu nic nowszego niż wydane nie może zostać w tej grupie
    nowsze = [x["id"] for x in dane(f"/betaGroups/{nowa_}/builds?limit=200") if int(x["attributes"].get("version") or 0) > wydana]
    zmien(nowa_, "builds", "DELETE", "builds", nowsze)

    w_starej = {t["id"]: t["attributes"] for t in dane(f"/betaGroups/{stara}/betaTesters?limit=200")}
    w_nowej = {t["id"]: t["attributes"] for t in dane(f"/betaGroups/{nowa_}/betaTesters?limit=200")}
    wszyscy = {**w_starej, **w_nowej}
    proba, brak = set(), []
    for o in p["proba"]:
        ma = [i for i, a in wszyscy.items() if (o["email"] and (a.get("email") or "").lower() == o["email"].lower())
              or (norm(o["nazwa"]) and norm(f"{a.get('firstName') or ''} {a.get('lastName') or ''}") == norm(o["nazwa"]))]
        proba.update(ma)
        if not ma:
            brak.append(o["nazwa"])
    # najpierw dopisanie, potem wypisanie, żeby nikt ani na chwilę nie stracił aplikacji
    zmien(stara, "betaTesters", "POST", "betaTesters", [i for i in proba if i not in w_starej])
    zmien(nowa_, "betaTesters", "DELETE", "betaTesters", [i for i in proba if i in w_nowej])
    if not proba:
        return "Nie znalazłem w TestFlight nikogo z próby, więc nowe wersje dostają wszyscy od razu.", False
    reszta = [i for i in w_starej if i not in proba]
    zmien(nowa_, "betaTesters", "POST", "betaTesters", [i for i in reszta if i not in w_nowej])
    zmien(stara, "betaTesters", "DELETE", "betaTesters", reszta)
    return (f"Wszyscy mają budowę {wydana}. Nowe wersje dostaje najpierw próba ({len(proba)}), pozostałych osób: {len(wszyscy) - len(proba)}."
            + (f" W TestFlight nie ma: {', '.join(brak)} (z Androidem to normalne)." if brak else "")), True


def main():
    co = sys.argv[1]
    if co == "nowa":
        return nowa(sys.argv[2])
    app = aplikacja()
    koniec = time.time() + (50 * 60 if co == "czekaj" else 0)
    while sprawdz_czekajace(app) and time.time() < koniec:
        time.sleep(60)
    try:
        tekst, ok = ustaw_grupy(app)
    except RuntimeError as e:
        tekst, ok = f"Nie udało się ustawić grup: {e}.", False
    panel({"op": "raport", "tekst": tekst, "ok": ok})
    print("Grupy ustawione." if ok else "::warning::Grupy TestFlight bez zmian, powód jest w panelu (Aplikacja redakcji).")


if __name__ == "__main__":
    main()
