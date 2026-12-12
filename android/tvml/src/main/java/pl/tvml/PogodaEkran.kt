package pl.tvml

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.foundation.layout.BoxWithConstraints

val cienNapisu = Shadow(Color.Black.copy(alpha = 0.45f), Offset(0f, 1f), 12f)

/**
 * Pogoda w Lesznie ze stacji TVML. Scena zmienia się jak na stronie: stan, pora dnia, pora roku i wersja z panelu.
 * TVML 2.6: przy włączonych zakładkach (features.weatherTabs i dane z /api/v1/weather/details) jak pogoda.tvml.pl:
 * ostrzeżenia IMGW, słońce i księżyc, mapa gmin i zakładki ([PogodaSzczegoly.kt]); inaczej ekran jak w 2.5.
 * Na tablecie większa scena i dwie kolumny. Tak samo na iPhonie i iPadzie.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PogodaEkran(m: Magazyn) {
    val b = LocalBarwy.current
    val p = m.pogoda
    val zakres = rememberCoroutineScope()
    PullToRefreshBox(isRefreshing = m.laduje, onRefresh = { zakres.launch { m.odswiezTeraz(wymus = true) } }, modifier = Modifier.fillMaxSize().background(b.tlo)) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val szeroki = UkladTabletu.szeroki(maxWidth)
            val szerokosc = maxWidth
            val przewijanie = rememberScrollState()
            // położenia mapy i zakładek w treści (do zrzutów: --es pogodaPrzewin mapa|zakladki)
            val polozenia = remember { mutableStateMapOf<String, Int>() }
            LaunchedEffect(Unit) {
                val cel = m.pogodaPrzewin ?: return@LaunchedEffect
                for (i in 0 until 24) {
                    // obrysy mapy są pobierane tylko przy zakładkach pogody (2.7: same ostrzeżenia na Starcie bez mapy)
                    if (m.szczegolyPogody != null && (!m.zakladkiPogody || m.geometriaGmin != null)) break
                    delay(500)
                }
                delay(1500)
                polozenia[cel]?.let { przewijanie.scrollTo(it) }
            }
            // TVML 2.7: stuknięty pasek ostrzeżeń na Starcie: przewinięcie do ostrzeżeń (jak .task(id: przewinPogode) na iPhonie)
            LaunchedEffect(m.przewinPogode) {
                val cel = m.przewinPogode ?: return@LaunchedEffect
                delay(400)
                // ekran pogody mógł się dopiero otworzyć: chwila na ułożenie treści
                for (i in 0 until 20) {
                    if (polozenia[cel] != null) break
                    delay(100)
                }
                polozenia[cel]?.let { przewijanie.animateScrollTo(it) }
                m.przewinPogode = null
            }
            val sz = m.szczegolyPogody
            Column(
                Modifier.fillMaxSize().verticalScroll(przewijanie).padding(UkladTabletu.margines(szeroki)),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (sz != null && m.zakladkiPogody) {
                    // TVML 2.6: jak pogoda.tvml.pl
                    if (szeroki) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
                            KartaSceny(m, p, szeroki, Modifier.weight(1f))
                            Column(Modifier.width(UkladTabletu.boczna(szerokosc)), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                DzienPogody(m, p)
                                PomiaryPogody(p)
                                SlonceIKsiezyc(sz.slonce, sz.ksiezyc)
                            }
                        }
                    } else {
                        KartaSceny(m, p, false)
                        DzienPogody(m, p)
                        PomiaryPogody(p)
                    }
                    if (sz.ostrzezenia.isNotEmpty()) {
                        OstrzezeniaIMGW(sz.ostrzezenia, Modifier.onGloballyPositioned { polozenia["ostrzezenia"] = it.positionInParent().y.toInt() })
                    }
                    if (!szeroki) SlonceIKsiezyc(sz.slonce, sz.ksiezyc)
                    val mapa = sz.mapa
                    if (mapa != null && mapa.obszary.isNotEmpty()) {
                        MapaGmin(m, mapa, sz.wygenerowano, szeroki, Modifier.onGloballyPositioned { polozenia["mapa"] = it.positionInParent().y.toInt() })
                    } else if (!sz.dostepneMapa) {
                        Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
                    }
                    ZakladkiPogody(m, sz, szeroki, Modifier.onGloballyPositioned { polozenia["zakladki"] = it.positionInParent().y.toInt() }) { DniPogody(p) }
                } else {
                    // ekran jak w 2.5 (wyłącznik weatherTabs wyłączony albo brak /api/v1/weather/details)
                    KartaSceny(m, p, szeroki)
                    // TVML 2.7: pasek na Starcie prowadzi tutaj także bez zakładek pogody: ostrzeżenia pod sceną
                    if (m.ostrzezeniaNaStarcie && sz != null && sz.ostrzezenia.isNotEmpty()) {
                        OstrzezeniaIMGW(sz.ostrzezenia, Modifier.onGloballyPositioned { polozenia["ostrzezenia"] = it.positionInParent().y.toInt() })
                    }
                    if (szeroki) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                DzienPogody(m, p)
                                PomiaryPogody(p)
                                GodzinyPogody(p)
                            }
                            Box(Modifier.weight(1f)) { DniPogody(p) }
                        }
                    } else {
                        DzienPogody(m, p)
                        PomiaryPogody(p)
                        GodzinyPogody(p)
                        DniPogody(p)
                    }
                }
            }
        }
    }
}

/** Scena z temperaturą i plakietką „Pogoda w Lesznie” (300 dp, na tablecie 460 dp). */
@Composable
private fun KartaSceny(m: Magazyn, p: Pogoda?, szeroki: Boolean, modifier: Modifier = Modifier) {
    Box(
        modifier.fillMaxWidth().height(if (szeroki) 460.dp else 300.dp).clip(RoundedCornerShape(18.dp))
            .semantics(mergeDescendants = true) { contentDescription = tl("app.weatherLeszno", "Pogoda w Lesznie") + ": ${p?.let { Pogoda.stopnie(it.temperatura) + "C" } ?: ""}, ${p?.opis.orEmpty()}" },
    ) {
        // ta sama scena ze strony co na karcie Startu (harmonogram motywów, stan i noc z /api/v1/weather)
        val stan = p?.ikona?.ifEmpty { null } ?: "cloudy"
        // scena prosto ze strony (tryb zakładki), pod nią wbudowana jako zapas, jak na iOS
        ScenaZZapasem(AdresSceny.dla(m, "zakladka"), Modifier.fillMaxSize()) { stoi ->
            ScenaStrony(m.scenaPogody(stan), stan, m.nocSceny(), m.opcjeSceny(stan), p?.efekt, Modifier.fillMaxSize(), m.scenaSvgTeraz(), stoi = stoi)
        }
        Column(Modifier.padding(18.dp).clearAndSetSemantics { }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            val styl = TextStyle(color = Color.White, shadow = cienNapisu)
            Text(p?.let { Pogoda.stopnie(it.temperatura) + "C" } ?: "–", style = styl.copy(fontSize = 52.sp, fontWeight = FontWeight.Black, lineHeight = 56.sp))
            Text(p?.opis.orEmpty(), style = styl.copy(fontSize = 16.sp, fontWeight = FontWeight.SemiBold))
            Text(tl("app.feelsLike", "Odczuwalna") + " " + ((pomiarLeszna(m)?.odczuwalna ?: p?.odczuwalna)?.let { Pogoda.stopnie(it) + "C" } ?: "–"), style = styl.copy(fontSize = 13.sp))
        }
        Text(
            tl("app.weatherLeszno", "Pogoda w Lesznie").uppercase(Jezyk.locale),
            Modifier.align(Alignment.TopEnd).padding(14.dp).clip(RoundedCornerShape(9.dp)).background(Color.Black.copy(alpha = 0.45f))
                .padding(horizontal = 9.dp, vertical = 5.dp).clearAndSetSemantics { },
            color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold,
        )
    }
}

/** Data, imieniny, wschód i zachód słońca. */
@Composable
private fun DzienPogody(m: Magazyn, p: Pogoda?) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(m.motyw.naglowek.first().w(LocalCiemny.current))
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(Modifier.size(30.dp).border(1.5.dp, kolor(0xe8c26a), CircleShape), contentAlignment = Alignment.Center) {
            Canvas(Modifier.size(14.dp)) { drawPath(gwiazda(Rect(Offset.Zero, size)), kolor(0xe8c26a)) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(m.dzisiaj?.etykieta ?: Daty.dzisiaj(), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
            val imieniny = m.dzisiaj?.imieniny.orEmpty()
            if (imieniny.isNotEmpty()) Text(tl("app.nameDays", "Imieniny") + ": ${imieniny.joinToString(", ")}", color = kolor(0xc9d3e3), fontSize = 12.sp)
            Text(
                tl("app.sunriseSunset", "Wschód {sunrise} · zachód {sunset}")
                    .replace("{sunrise}", p?.wschod?.ifEmpty { null } ?: "–").replace("{sunset}", p?.zachod?.ifEmpty { null } ?: "–"),
                color = kolor(0xc9d3e3), fontSize = 12.sp)
        }
    }
}

/**
 * Pomiary „teraz” jak kafelki na pogoda.tvml.pl (Karol 10.12: „brakuje odczuwalnej itp.”): wiatr, porywy, odczuwalna,
 * wilgotność, ciśnienie, a ze stacji TVML (szczegóły pogody) punkt rosy, opady dziś, natężenie opadu i UV. Jak na iOS.
 * Kafelek bez danych się nie pokazuje (poza trzema podstawowymi); po trzy w rzędzie.
 */
@Composable
private fun PomiaryPogody(p: Pogoda?) {
    val m = LocalMagazyn.current
    val st = m.szczegolyPogody?.stacje?.firstOrNull { it.rodzaj == "tvml" && !it.brakDanych }
    // to samo źródło co karta „Leszno” pod mapą (pomiar stacji / IMGW), żeby liczby się zgadzały (Karol 12.12)
    val le = pomiarLeszna(m)
    val wiatr = le?.wiatr ?: p?.wiatr
    val porywy = le?.porywy ?: st?.porywy
    val odcz = le?.odczuwalna ?: p?.odczuwalna ?: st?.odczuwalna
    val kafle = listOfNotNull(
        Triple("wiatr", tl("app.wind", "Wiatr"), wiatr?.let { (NapisyPogody.liczba(it, 1) + " km/h " + (p?.kierunek ?: "")).trim() } ?: "–"),
        porywy?.let { Triple("porywy", tw("app.wx.gusts", "Porywy", "Gusts", "Пориви"), NapisyPogody.liczba(it, 0) + " km/h") },
        odcz?.let { Triple("temp", tl("app.feelsLike", "Odczuwalna"), NapisyPogody.stopnie(it) + "C") },
        Triple("kropla", tl("app.humidity", "Wilgotność"), p?.wilgotnosc?.let { "${Math.round(it)}%" } ?: "–"),
        Triple("cisnienie", tl("app.pressure", "Ciśnienie"), p?.cisnienie?.let { NapisyPogody.liczba(it, 1) + " hPa" } ?: "–"),
        st?.punktRosy?.let { Triple("rosa", tw("app.wx.dewPoint", "Punkt rosy", "Dew point", "Точка роси"), NapisyPogody.stopnie(it) + "C") },
        st?.opadDzien?.let { Triple("opad", tw("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні"), NapisyPogody.liczba(it, 1) + " mm") },
        st?.natezenie?.let { Triple("ulewa", tw("app.wx.precipRate", "Natężenie opadu", "Rain rate", "Інтенсивність опадів"), NapisyPogody.liczba(it, 1) + " mm/h") },
        st?.uv?.let { Triple("uv", tw("app.wx.uv", "Indeks UV", "UV index", "УФ-індекс"), NapisyPogody.liczba(it, 0)) },
    )
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        kafle.chunked(3).forEach { rzad ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                rzad.forEach { (i, n, w) -> Pomiar(n, w, Modifier.weight(1f), ikona = i) }
                repeat(3 - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Pogoda godzina po godzinie (24 h) w przewijanej karcie. */
@Composable
private fun GodzinyPogody(p: Pogoda?) {
    val b = LocalBarwy.current
    val godziny = p?.godziny.orEmpty()
    if (godziny.isEmpty()) return
    // kropki w karcie, pod godzinami (Karol 25.11: przy każdej karuzeli wskaźnik przewijania), jak na iOS
    KaruzelaPozioma(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp)),
        odstepElementow = 14.dp, wewnatrz = 14.dp, odstep = 10.dp, dolnyOdstep = 10.dp,
    ) {
        godziny.take(24).forEach { g ->
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(g.czas, color = b.tekst, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                // ikony 1:1 ze strony (Karol 25.11: „ikony pogody zawsze muszą być zjednolicone”), noc według godziny
                IkonaPogodyStrony(g.ikona, IkonyPogodyStrony.nocO(g.czas, p?.wschod, p?.zachod) ?: false, 28.dp, temp = g.temp)
                Text(Pogoda.stopnie(g.temp), color = b.tekst, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                if (g.opad > 0) Text("${g.opad}%", color = b.link, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

/** Prognoza na kolejne dni (14 dni; w 2.6 także zakładka „14 dni”). */
@Composable
private fun DniPogody(p: Pogoda?) {
    val b = LocalBarwy.current
    val dni = p?.dni.orEmpty()
    if (dni.isEmpty()) return
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp)) {
        dni.forEachIndexed { i, d ->
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(d.nazwa, Modifier.width(36.dp), color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                IkonaPogodyStrony(d.ikona, false, 28.dp, opis = d.opis, temp = d.max)
                Spacer(Modifier.width(8.dp))
                Text(d.opis, Modifier.weight(1f), color = b.slaby, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (d.opad > 0) Text("${d.opad}%", Modifier.padding(start = 6.dp), color = b.link, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Text(Pogoda.stopnie(d.min), Modifier.padding(start = 8.dp), color = b.slaby, fontSize = 13.sp)
                Text(Pogoda.stopnie(d.max), Modifier.padding(start = 8.dp), color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Black)
            }
            if (i < dni.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
        }
    }
}

@Composable
fun Pomiar(nazwa: String, wartosc: String, modifier: Modifier = Modifier, ikona: String? = null) {
    val b = LocalBarwy.current
    Column(
        modifier.clip(RoundedCornerShape(12.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(12.dp)).padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            // mała ikonka przy nazwie (Karol 12.12: kafelki mniej suche), jak na iOS
            if (ikona != null) IkonkaPomiaru(ikona, b.link, Modifier.size(13.dp))
            Text(nazwa, color = b.slaby, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
        // jak minimumScaleFactor na iPhonie: długa wartość (wiatr z kierunkiem) zmniejsza się zamiast urywać
        BasicText(
            wartosc, style = TextStyle(color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Black), maxLines = 1,
            autoSize = TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = 14.sp, stepSize = 0.5.sp),
        )
    }
}

/** Pomiar Leszna z mapy (stacja albo IMGW), to samo co karta „Leszno” pod mapą. */
fun pomiarLeszna(m: Magazyn): SzczegolyPogody.Obszar? =
    m.szczegolyPogody?.mapa?.obszary?.firstOrNull { it.terc == "3063011" && !it.brakDanych && it.zrodlo != "meteo-tvml" }

/** Proste ikonki kafelków pomiarów (kreska jak w ikonach systemowych): wiatr, porywy, termometr, kropla, ciśnienie, rosa, opad, ulewa, UV. */
@Composable
fun IkonkaPomiaru(rodzaj: String, kolor: Color, modifier: Modifier = Modifier) {
    Canvas(modifier) {
        val w = size.width; val h = size.height
        val k = Stroke(width = w * 0.12f, cap = StrokeCap.Round)
        fun kropla(cx: Float, cy: Float, r: Float) {
            val p = Path().apply {
                moveTo(cx, cy - r * 1.6f)
                cubicTo(cx + r * 0.2f, cy - r, cx + r, cy - r * 0.3f, cx + r, cy + r * 0.25f)
                cubicTo(cx + r, cy + r * 0.85f, cx + r * 0.55f, cy + r * 1.2f, cx, cy + r * 1.2f)
                cubicTo(cx - r * 0.55f, cy + r * 1.2f, cx - r, cy + r * 0.85f, cx - r, cy + r * 0.25f)
                cubicTo(cx - r, cy - r * 0.3f, cx - r * 0.2f, cy - r, cx, cy - r * 1.6f)
            }
            drawPath(p, kolor, style = k)
        }
        fun smugi(dl: Float) {
            for ((i, y) in listOf(0.3f, 0.55f, 0.8f).withIndex()) {
                val x2 = w * (if (i == 1) dl else dl - 0.2f)
                drawLine(kolor, Offset(w * 0.08f, h * y), Offset(x2, h * y), k.width, StrokeCap.Round)
                drawArc(kolor, -90f, 180f, false, Offset(x2 - w * 0.1f, h * y - h * 0.2f), Size(w * 0.2f, h * 0.2f), style = k)
            }
        }
        when (rodzaj) {
            "wiatr" -> smugi(0.72f)
            "porywy" -> { smugi(0.6f); drawLine(kolor, Offset(w * 0.78f, h * 0.15f), Offset(w * 0.95f, h * 0.3f), k.width, StrokeCap.Round) }
            "temp" -> {
                drawRoundRect(kolor, Offset(w * 0.4f, h * 0.06f), Size(w * 0.2f, h * 0.6f), androidx.compose.ui.geometry.CornerRadius(w * 0.1f), style = k)
                drawCircle(kolor, w * 0.18f, Offset(w * 0.5f, h * 0.78f))
            }
            "kropla" -> kropla(w * 0.5f, h * 0.5f, w * 0.32f)
            "rosa" -> { kropla(w * 0.42f, h * 0.55f, w * 0.27f); drawCircle(kolor, w * 0.09f, Offset(w * 0.82f, h * 0.18f), style = Stroke(w * 0.09f)) }
            "cisnienie" -> {
                drawArc(kolor, 150f, 240f, false, Offset(w * 0.08f, h * 0.1f), Size(w * 0.84f, h * 0.84f), style = k)
                drawLine(kolor, Offset(w * 0.5f, h * 0.52f), Offset(w * 0.72f, h * 0.3f), k.width, StrokeCap.Round)
            }
            "opad", "ulewa" -> {
                val chmura = Path().apply {
                    moveTo(w * 0.22f, h * 0.55f)
                    cubicTo(w * 0.02f, h * 0.55f, w * 0.05f, h * 0.25f, w * 0.28f, h * 0.28f)
                    cubicTo(w * 0.35f, h * 0.05f, w * 0.7f, h * 0.05f, w * 0.74f, h * 0.3f)
                    cubicTo(w * 0.98f, h * 0.28f, w * 0.98f, h * 0.55f, w * 0.78f, h * 0.55f)
                    close()
                }
                drawPath(chmura, kolor, style = k)
                val krople = if (rodzaj == "ulewa") listOf(0.28f, 0.5f, 0.72f) else listOf(0.38f, 0.62f)
                for (x in krople) drawLine(kolor, Offset(w * x, h * 0.72f), Offset(w * (x - 0.08f), h * 0.95f), k.width, StrokeCap.Round)
            }
            "uv" -> {
                drawCircle(kolor, w * 0.2f, Offset(w * 0.5f, h * 0.5f), style = k)
                for (i in 0 until 8) {
                    val a = Math.toRadians(i * 45.0)
                    val c = Offset(w * 0.5f, h * 0.5f)
                    drawLine(kolor, c + Offset((kotlin.math.cos(a) * w * 0.33f).toFloat(), (kotlin.math.sin(a) * h * 0.33f).toFloat()),
                        c + Offset((kotlin.math.cos(a) * w * 0.46f).toFloat(), (kotlin.math.sin(a) * h * 0.46f).toFloat()), k.width, StrokeCap.Round)
                }
            }
        }
    }
}
