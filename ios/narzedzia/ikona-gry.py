# Rysuje ikonę Pracowni Gier na iOS z wektorów Androida (gry_tlo.xml + gry_pierwszy_plan.xml).
# Użycie: python -I ikona_gry_ios.py <folder res Androida> <folder Assets.xcassets>
import re, sys, os, json
import xml.etree.ElementTree as ET
from PIL import Image, ImageDraw

RES, ASSETS = sys.argv[1], sys.argv[2]
A = '{http://schemas.android.com/apk/res/android}'
SS = 4  # nadpróbkowanie

def kolor(s):
    s = s.lstrip('#')
    if len(s) == 8:
        a, r, g, b = (int(s[i:i+2], 16) for i in (0, 2, 4, 6))
    else:
        a, r, g, b = 255, *(int(s[i:i+2], 16) for i in (0, 2, 4))
    return (r, g, b, a)

def kontury(d):
    tok = re.findall(r'[MLCHVZmlchvz]|-?\d+(?:\.\d+)?', d)
    i, wynik, biezacy, p = 0, [], [], (0.0, 0.0)
    cmd = None
    while i < len(tok):
        t = tok[i]
        if t.isalpha():
            cmd = t; i += 1
            if cmd in 'Zz':
                if biezacy: wynik.append(biezacy); biezacy = []
            continue
        if cmd == 'M':
            p = (float(tok[i]), float(tok[i+1])); i += 2
            if biezacy: wynik.append(biezacy)
            biezacy = [p]; cmd = 'L'
        elif cmd == 'L':
            p = (float(tok[i]), float(tok[i+1])); i += 2
            biezacy.append(p)
        elif cmd == 'H':
            p = (float(tok[i]), p[1]); i += 1
            biezacy.append(p)
        elif cmd == 'V':
            p = (p[0], float(tok[i])); i += 1
            biezacy.append(p)
        elif cmd == 'C':
            x1, y1, x2, y2, x, y = (float(v) for v in tok[i:i+6]); i += 6
            x0, y0 = p
            for k in range(1, 25):
                t_ = k / 24
                u = 1 - t_
                bx = u**3*x0 + 3*u*u*t_*x1 + 3*u*t_*t_*x2 + t_**3*x
                by = u**3*y0 + 3*u*u*t_*y1 + 3*u*t_*t_*y2 + t_**3*y
                biezacy.append((bx, by))
            p = (x, y)
        else:
            raise ValueError(cmd)
    if biezacy: wynik.append(biezacy)
    return wynik

def gradient(rozmiar, start, koniec, przystanki, transf):
    # gradient liniowy w układzie 768; przystanki: [(offset, (r,g,b,a))]
    w, h = rozmiar
    sx, sy = transf(*start); ex, ey = transf(*koniec)
    dx, dy = ex - sx, ey - sy
    dl = dx*dx + dy*dy or 1
    img = Image.new('RGBA', (w, h))
    px = img.load()
    # liczone w mniejszej siatce i powiększane (gradient jest gładki)
    krok = 8
    mala = Image.new('RGBA', (w // krok + 1, h // krok + 1))
    mp = mala.load()
    for y in range(mala.size[1]):
        for x in range(mala.size[0]):
            t = ((x*krok - sx)*dx + (y*krok - sy)*dy) / dl
            t = min(1, max(0, t))
            for j in range(len(przystanki) - 1):
                o0, c0 = przystanki[j]; o1, c1 = przystanki[j+1]
                if t <= o1 or j == len(przystanki) - 2:
                    f = 0 if o1 == o0 else min(1, max(0, (t - o0) / (o1 - o0)))
                    mp[x, y] = tuple(round(c0[k] + (c1[k] - c0[k]) * f) for k in range(4))
                    break
    return mala.resize((w, h), Image.BILINEAR)

def rysuj(plik, plotno, transf):
    drzewo = ET.parse(plik)
    for sciezka in drzewo.getroot().iter('path'):
        d = sciezka.get(A + 'pathData')
        maska = Image.new('L', plotno.size, 0)
        md = ImageDraw.Draw(maska)
        for k in kontury(d):
            md.polygon([transf(x, y) for x, y in k], fill=255)
        wypelnienie = sciezka.get(A + 'fillColor')
        if wypelnienie:
            warstwa = Image.new('RGBA', plotno.size, kolor(wypelnienie))
        else:
            g = sciezka.find('.//gradient')
            start = (float(g.get(A + 'startX')), float(g.get(A + 'startY')))
            koniec = (float(g.get(A + 'endX')), float(g.get(A + 'endY')))
            if g.get(A + 'startColor'):
                przyst = [(0.0, kolor(g.get(A + 'startColor'))), (1.0, kolor(g.get(A + 'endColor')))]
            else:
                przyst = [(float(it.get(A + 'offset')), kolor(it.get(A + 'color'))) for it in g.findall('item')]
            warstwa = gradient(plotno.size, start, koniec, przyst, transf)
        plotno.paste(warstwa, (0, 0), maska)

def obraz(px, tlo, srodek, pole):
    # pole = (x0, y0, x1, y1) w układzie 768, które ma wypełnić obraz px × px
    x0, y0, x1, y1 = pole
    duzy = px * SS
    skala = duzy / (x1 - x0)
    transf = lambda x, y: ((x - x0) * skala, (y - y0) * skala)
    plotno = Image.new('RGBA', (duzy, duzy), (0, 0, 0, 0))
    if tlo:
        rysuj(os.path.join(RES, 'drawable', 'gry_tlo.xml'), plotno, transf)
    rysuj(os.path.join(RES, 'drawable', 'gry_pierwszy_plan.xml'), plotno, transf)
    return plotno.resize((px, px), Image.LANCZOS)

# ikona aplikacji: widoczny kwadrat 128…640, bez przezroczystości (wymóg App Store)
ikona = obraz(1024, True, None, (128, 128, 640, 640)).convert('RGB')
katalog = os.path.join(ASSETS, 'AppIcon.appiconset')
os.makedirs(katalog, exist_ok=True)
ikona.save(os.path.join(katalog, 'ikona-gry.png'))

# znak na ekranie startowym: samo logo A8 na przezroczystym tle (pole 170…610 obejmuje P z głębią i trójkąt)
katalog = os.path.join(ASSETS, 'LogoGry.imageset')
os.makedirs(katalog, exist_ok=True)
for mnoznik in (1, 2, 3):
    obraz(120 * mnoznik, False, None, (170, 170, 610, 610)).save(os.path.join(katalog, f'logo-gry@{mnoznik}x.png'))
print('gotowe')
