"""Wizytówka aplikacji w Google Play: nazwa, opisy, ikona i grafika z folderu sklep/<aplikacja>.
Nie wysyła wersji, nie zmienia testerów ani ścieżek i nie zgłasza niczego do sprawdzenia przez Google."""
import json, os, sys
from google.oauth2 import service_account
from googleapiclient.discovery import build
from googleapiclient.errors import HttpError

pakiet, folder = sys.argv[1], sys.argv[2]
klucz = service_account.Credentials.from_service_account_info(json.loads(os.environ["PLAY_KONTO_USLUGI"]), scopes=["https://www.googleapis.com/auth/androidpublisher"])
e = build("androidpublisher", "v3", credentials=klucz, cache_discovery=False).edits()
nr = e.insert(packageName=pakiet, body={}).execute()["id"]
jezyk = e.details().get(packageName=pakiet, editId=nr).execute().get("defaultLanguage") or "pl-PL"
istnieja = [x["language"] for x in e.listings().list(packageName=pakiet, editId=nr).execute().get("listings", [])]
print("Język domyślny:", jezyk, "| wizytówki dotąd:", istnieja)
tresc = json.load(open(folder + "/wizytowka.json", encoding="utf8"))
for j in sorted({jezyk, "pl-PL"}):
    e.listings().update(packageName=pakiet, editId=nr, language=j, body={"language": j, **tresc}).execute()
    for typ, plik in (("icon", "ikona.png"), ("featureGraphic", "grafika.png")):
        e.images().deleteall(packageName=pakiet, editId=nr, language=j, imageType=typ).execute()
        e.images().upload(packageName=pakiet, editId=nr, language=j, imageType=typ, media_body=f"{folder}/{plik}", media_mime_type="image/png").execute()
    print("Zapisana wizytówka:", j)
try:
    e.commit(packageName=pakiet, editId=nr, changesNotSentForReview=True).execute()
except HttpError as b:
    sys.exit("Google Play odrzucił zapis: " + str(b))
print("Gotowe.")
