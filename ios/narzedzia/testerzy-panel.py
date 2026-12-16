#!/usr/bin/env python3
"""Testerzy aplikacji Panel TVML w TestFlight (App Store Connect API).

Lista osób przychodzi ze zmiennej repozytorium PANEL_TVML_TESTERZY (nie z kodu): jedna osoba w linii,
„email|Imię|Nazwisko”. Dla każdej osoby:
  * nie ma jej w zespole App Store Connect → zaproszenie (rola Developer, widzi tylko Panel TVML, bez certyfikatów);
  * jest w zespole → dopisanie do wewnętrznej grupy TestFlight „Redakcja” (dostęp do wszystkich wersji).
Zaproszenie trzeba przyjąć z maila; następna wysyłka do TestFlight dopisze tę osobę do grupy.
Błędy nie zatrzymują wysyłki aplikacji — tylko je wypisujemy. Dziennik jest publiczny: bez adresów i nazwisk.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # PyJWT (pip install pyjwt cryptography)

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "com.LiveProduction.PanelTVML"
GRUPA = "Redakcja"


def token():
    teraz = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": teraz, "exp": teraz + 600, "aud": "appstoreconnect-v1"},
                      os.environ["ASC_KEY_P8"], algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


TOKEN = None


def api(metoda, sciezka, dane=None):
    req = urllib.request.Request(API + sciezka, method=metoda, data=json.dumps(dane).encode() if dane is not None else None,
                                 headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            tresc = r.read()
            return r.status, (json.loads(tresc) if tresc else {})
    except urllib.error.HTTPError as e:
        tresc = e.read()
        try:
            return e.code, json.loads(tresc)
        except ValueError:
            return e.code, {"raw": tresc.decode(errors="replace")}


def blad(d):
    """Kody błędów Apple bez treści, w której bywa adres testera."""
    return ", ".join(str(e.get("code")) for e in (d.get("errors") or [])) or "bez opisu"


def q(v):
    return urllib.parse.quote(v, safe="")


def main():
    global TOKEN
    osoby = []
    for linia in os.environ.get("TESTERZY", "").splitlines():
        cz = [c.strip() for c in linia.split("|")]
        if cz and "@" in cz[0]:
            osoby.append((cz[0].lower(), cz[1] if len(cz) > 1 else "", cz[2] if len(cz) > 2 else ""))
    if not osoby:
        print("Brak osób w PANEL_TVML_TESTERZY — nic do zrobienia.")
        return
    TOKEN = token()

    s, d = api("GET", "/apps?filter[bundleId]=" + q(BUNDLE))
    if s != 200 or not d.get("data"):
        print(f"::warning::Nie znalazłem aplikacji {BUNDLE} ({s})")
        return
    app = d["data"][0]["id"]
    s3, u = api("GET", f"/apps/{app}/buildUploads?limit=6&sort=-uploadedDate")
    print(f"Wysyłki ({s3}):")
    for x in u.get("data", []):
        at = x["attributes"]
        print(f"Wysyłka {at.get('cfBundleVersion')}: {json.dumps(at.get('state'), ensure_ascii=False)[:600]}")
    if s3 != 200: print(json.dumps(u, ensure_ascii=False)[:500])
    # Stan ostatnich budów (czy Apple je przetworzył) — do sprawdzania, gdy wersja nie pojawia się w TestFlight.
    s2, b = api("GET", f"/builds?filter[app]={app}&sort=-uploadedDate&limit=6&include=buildBetaDetail")
    det = {x["id"]: x["attributes"] for x in b.get("included", []) if x.get("type") == "buildBetaDetails"}
    for x in b.get("data", []):
        at = x["attributes"]; bd = det.get(((x.get("relationships") or {}).get("buildBetaDetail") or {}).get("data", {}) .get("id", ""), {})
        print(f"Budowa {at.get('version')}: {at.get('processingState')} · wygasła={at.get('expired')} · szyfrowanie={at.get('usesNonExemptEncryption')} · wewn={bd.get('internalBuildState')} · {at.get('uploadedDate')}")

    s, d = api("GET", f"/apps/{app}/betaGroups?limit=200")
    grupa = next((g["id"] for g in d.get("data", []) if g["attributes"].get("isInternalGroup") and g["attributes"].get("name") == GRUPA), None)
    if not grupa:
        s, d = api("POST", "/betaGroups", {"data": {"type": "betaGroups",
                   "attributes": {"name": GRUPA, "isInternalGroup": True, "hasAccessToAllBuilds": True},
                   "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})
        if s not in (200, 201):
            print(f"::warning::Nie udało się założyć grupy {GRUPA}: {s} {blad(d)}")
            return
        grupa = d["data"]["id"]
        print(f"Założona wewnętrzna grupa TestFlight „{GRUPA}”.")

    # Kto już jest w którejś z grup, zostaje tam, gdzie go ustawił wydania-panel.py (próba albo wydane wersje).
    wydane = next((g["id"] for g in (api("GET", f"/apps/{app}/betaGroups?limit=200")[1].get("data") or [])
                   if g["attributes"].get("isInternalGroup") and g["attributes"].get("name") == "Redakcja — wydane"), None)
    sa = set()
    for g in filter(None, (grupa, wydane)):
        sa |= {(t["attributes"].get("email") or "").lower() for t in (api("GET", f"/betaGroups/{g}/betaTesters?limit=200")[1].get("data") or [])}
    if wydane and api("GET", f"/betaGroups/{wydane}/builds?limit=1")[1].get("data"):
        grupa = wydane

    for nr, (email, imie, nazwisko) in enumerate(osoby, 1):
        kto = f"Osoba {nr}"
        if email in sa:
            print(f"{kto}: jest już w TestFlight.")
            continue
        s, d = api("GET", "/users?filter[username]=" + q(email))
        if s == 200 and d.get("data"):
            uzyt = d["data"][0]
            # Tester wewnętrzny musi widzieć aplikację w App Store Connect — bez tego Apple odpowiada 409 „Tester(s) cannot be assigned”.
            if not uzyt["attributes"].get("allAppsVisible"):
                s2, d2 = api("GET", f"/users/{uzyt['id']}/visibleApps?limit=200")
                if app not in [a["id"] for a in d2.get("data", [])]:
                    s2, d2 = api("POST", f"/users/{uzyt['id']}/relationships/visibleApps", {"data": [{"type": "apps", "id": app}]})
                    print(f"{kto}: nadany wgląd w Panel TVML ({s2})." if s2 in (200, 201, 204) else f"::warning::{kto}: nie udało się nadać wglądu w Panel TVML: {s2} {blad(d2)}")
            print(f"{kto}: role {uzyt['attributes'].get('roles')}, wszystkie aplikacje: {uzyt['attributes'].get('allAppsVisible')}")
            s, d = api("POST", "/betaTesters", {"data": {"type": "betaTesters",
                       "attributes": {"email": email, "firstName": imie, "lastName": nazwisko},
                       "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": grupa}]}}}})
            if s in (200, 201):
                print(f"{kto}: dopisany do TestFlight (Panel TVML).")
            elif s == 409:
                # Tester już istnieje (np. w innej aplikacji) — dopisz go do grupy tej aplikacji.
                s, d = api("GET", "/betaTesters?filter[email]=" + q(email) + "&limit=5")
                for t in (d.get("data") or []):
                    print(f"{kto}: rekord testera {t['id']} — {t['attributes'].get('inviteType')}, stan {t['attributes'].get('state')}")
                ids = [t["id"] for t in (d.get("data") or [])] if s == 200 else []
                if not ids:
                    print(f"::warning::{kto}: tester istnieje, ale nie udało się go znaleźć: {s}")
                    continue
                s, d = api("POST", f"/betaGroups/{grupa}/relationships/betaTesters",
                           {"data": [{"type": "betaTesters", "id": ids[0]}]})
                if s in (200, 201, 204):
                    print(f"{kto}: dopisany do grupy Panel TVML (był już testerem).")
                else:
                    print(f"::warning::{kto}: nie udało się dopisać do grupy: {s} {blad(d)}")
            else:
                print(f"::warning::{kto}: nie udało się dopisać do TestFlight: {s} {blad(d)}")
            continue
        s, d = api("GET", "/userInvitations?filter[email]=" + q(email))
        if s == 200 and d.get("data"):
            print(f"{kto}: zaproszenie do zespołu czeka na przyjęcie (z maila).")
            continue
        s, d = api("POST", "/userInvitations", {"data": {"type": "userInvitations",
                   "attributes": {"email": email, "firstName": imie or email.split("@")[0], "lastName": nazwisko or "-",
                                  "roles": ["DEVELOPER"], "allAppsVisible": False, "provisioningAllowed": False},
                   "relationships": {"visibleApps": {"data": [{"type": "apps", "id": app}]}}}})
        if s in (200, 201):
            print(f"{kto}: wysłane zaproszenie do zespołu (widzi tylko Panel TVML). Po przyjęciu następna wysyłka doda do TestFlight.")
        else:
            print(f"::warning::{kto}: zaproszenie się nie udało: {s} {blad(d)}")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # noqa: BLE001 — testerzy nie mogą zatrzymać wysyłki
        print(f"::warning::Testerzy Panelu TVML: {e}")
        sys.exit(0)
