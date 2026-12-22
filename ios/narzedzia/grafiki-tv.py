# Grafiki TVML na Apple TV: ikona z warstwami (paralaksa), obrazy na górną półkę i logo do belki.
# Źródło: narzedzia/tv/logo-tvml.png (przezroczyste logo TELEWIZJA TVML). Wynik: TVMLTV/Assets.xcassets.
#   python ios/narzedzia/grafiki-tv.py
import json
import os
from PIL import Image, ImageDraw

TU = os.path.dirname(os.path.abspath(__file__))
LOGO = Image.open(os.path.join(TU, "tv", "logo-tvml.png")).convert("RGBA")
KAT = os.path.join(TU, "..", "TVMLTV", "Assets.xcassets")
INFO = {"author": "xcode", "version": 1}

# granat jak tło ikony TVML na Android TV (ikona-atv), u góry jaśniej
GORA = (0x13, 0x2C, 0x63)
DOL = (0x07, 0x12, 0x2E)


def zapisz_json(sciezka, dane):
    os.makedirs(os.path.dirname(sciezka), exist_ok=True)
    with open(sciezka, "w", encoding="utf-8") as f:
        json.dump(dane, f, indent=2, ensure_ascii=False)
        f.write("\n")


def tlo(w, h):
    """Nieprzezroczyste tło: pionowy gradient granatu z lekką poświatą w środku."""
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / max(1, h - 1)
        d.line([(0, y), (w, y)], fill=tuple(round(GORA[i] + (DOL[i] - GORA[i]) * t) for i in range(3)))
    poswiata = Image.new("L", (w, h), 0)
    dp = ImageDraw.Draw(poswiata)
    for k in range(40, 0, -1):
        r = k / 40
        dp.ellipse([w / 2 - w * 0.55 * r, h * 0.42 - h * 0.7 * r, w / 2 + w * 0.55 * r, h * 0.42 + h * 0.7 * r],
                   fill=round(36 * (1 - r)))
    jasne = Image.new("RGB", (w, h), (0x2A, 0x4C, 0x96))
    return Image.composite(jasne, im, poswiata)


def logo(w, h, szer):
    """Przezroczysta warstwa z logo o szerokości szer, na środku (lekko nad środkiem)."""
    warstwa = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    s = round(szer)
    l = LOGO.resize((s, round(LOGO.height * s / LOGO.width)), Image.LANCZOS)
    warstwa.alpha_composite(l, ((w - l.width) // 2, (h - l.height) // 2 - round(h * 0.02)))
    return warstwa


def imageset(folder, obrazy):
    """obrazy: lista (nazwa pliku, obraz, skala albo None)"""
    os.makedirs(folder, exist_ok=True)
    wpisy = []
    for nazwa, obraz, skala in obrazy:
        obraz.save(os.path.join(folder, nazwa), optimize=True)
        w = {"filename": nazwa, "idiom": "tv"}
        if skala:
            w["scale"] = skala
        wpisy.append(w)
    zapisz_json(os.path.join(folder, "Contents.json"), {"images": wpisy, "info": INFO})


def stos(folder, w, h, skale):
    """Ikona z dwóch warstw: logo z przodu, granat z tyłu."""
    zapisz_json(os.path.join(folder, "Contents.json"),
                {"info": INFO, "layers": [{"filename": "Front.imagestacklayer"}, {"filename": "Back.imagestacklayer"}]})
    for warstwa in ("Front", "Back"):
        f = os.path.join(folder, f"{warstwa}.imagestacklayer")
        zapisz_json(os.path.join(f, "Contents.json"), {"info": INFO})
        obrazy = []
        for skala in skale:
            k = int(skala[0]) if skala else 1
            ww, hh = w * k, h * k
            obraz = logo(ww, hh, ww * 0.62) if warstwa == "Front" else tlo(ww, hh)
            przyrostek = f"@{k}x" if k > 1 else ""
            obrazy.append((f"{warstwa.lower()}{przyrostek}.png", obraz, skala))
        imageset(os.path.join(f, "Content.imageset"), obrazy)


def polka(folder, w, h, nazwa):
    obrazy = []
    for k in (1, 2):
        ww, hh = w * k, h * k
        obraz = tlo(ww, hh).convert("RGBA")
        obraz.alpha_composite(logo(ww, hh, hh * 1.05))
        obrazy.append((f"{nazwa}{'@2x' if k == 2 else ''}.png", obraz.convert("RGB"), f"{k}x"))
    imageset(folder, obrazy)


zapisz_json(os.path.join(KAT, "Contents.json"), {"info": INFO})
MARKA = os.path.join(KAT, "App Icon & Top Shelf Image.brandassets")
zapisz_json(os.path.join(MARKA, "Contents.json"), {"assets": [
    {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
    {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
    {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"},
], "info": INFO})
stos(os.path.join(MARKA, "App Icon.imagestack"), 400, 240, ["1x", "2x"])
stos(os.path.join(MARKA, "App Icon - App Store.imagestack"), 1280, 768, [None])
polka(os.path.join(MARKA, "Top Shelf Image.imageset"), 1920, 720, "polka")
polka(os.path.join(MARKA, "Top Shelf Image Wide.imageset"), 2320, 720, "polka-szeroka")

# logo do belki u góry ekranu (@2x: 328×154 pt)
f = os.path.join(KAT, "LogoTV.imageset")
os.makedirs(f, exist_ok=True)
LOGO.save(os.path.join(f, "logo-tv.png"), optimize=True)
zapisz_json(os.path.join(f, "Contents.json"),
            {"images": [{"filename": "logo-tv.png", "idiom": "universal", "scale": "2x"}], "info": INFO})


def kolor(nazwa, rgb):
    zapisz_json(os.path.join(KAT, f"{nazwa}.colorset", "Contents.json"), {"colors": [{"idiom": "universal", "color": {
        "color-space": "srgb",
        "components": {"red": f"0x{rgb >> 16:02X}", "green": f"0x{(rgb >> 8) & 0xFF:02X}", "blue": f"0x{rgb & 0xFF:02X}",
                       "alpha": "1.000"}}}], "info": INFO})


kolor("AccentColor", 0xF0B03A)
kolor("TloStartu", 0x0B1220)
print("gotowe:", os.path.normpath(KAT))
