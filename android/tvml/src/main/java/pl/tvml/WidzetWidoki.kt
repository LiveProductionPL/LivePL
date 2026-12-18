package pl.tvml

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxHeight
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.caverock.androidsvg.SVG
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import java.time.ZonedDateTime
import kotlin.math.roundToInt
import androidx.glance.color.ColorProvider as DzienNoc

/**
 * TVML 2.8: wygląd widżetów pogody jak w projekcie (Figma 0ySo08t1v0k4LcHXCXitIe, ekrany 1–3) i jak na iPhonie
 * (ios/WidzetPogody/WidzetWidoki.swift). TVML 2.13 (Karol 17.12.2026: „więcej opcji i funkcji … wyglądem i wielkością …
 * opcja też tła przezroczystego”, „Da się to profesjonalniej zrobić?”): każdy widżet ma tło, układ (standardowy, ze
 * szczegółami, duża temperatura), prognozę (godziny albo dni), ostrzeżenia i logo do wyboru (WidzetUstawienia.kt,
 * ekran WidzetMiejsce.kt). Średni bez pustej lewej kolumny: na górze miejsce i temperatura oraz ikona, opis i min./maks.,
 * na dole prognoza na całą szerokość. Rozmiary: pasek 4 × 1 (i mniejsze), mały, średni, duży — po zmianie rozmiaru
 * widżet sam przechodzi na właściwy układ. Stuknięcie otwiera TVML na zakładce Pogoda, logo i „Najnowsze informacje” —
 * stronę główną. Bez gradientów, pasków bocznych i emoji.
 */
object WzAdres {
    const val POGODA = "tvml://pogoda"
    /** Trasa.kt: tvml://index = Start */
    const val START = "tvml://index"
}

/** Zakres do odświeżania widżetów poza ekranami (ustawienia widżetu, aplikacja po pobraniu pogody). */
internal val zakresWidzetow = CoroutineScope(SupervisorJob() + Dispatchers.Default)

private val MINI = DpSize(100.dp, 48.dp)
private val PASEK = DpSize(180.dp, 48.dp)
private val MALY = DpSize(110.dp, 110.dp)
private val SREDNI_NISKI = DpSize(250.dp, 110.dp)
private val SREDNI = DpSize(250.dp, 150.dp)
private val SREDNI_SZEROKI = DpSize(300.dp, 150.dp)
private val DUZY = DpSize(250.dp, 250.dp)
private val DUZY_SZEROKI = DpSize(300.dp, 250.dp)

/** Co widżet pokazuje: ustawienia, pogoda i chwila (wczytywane razem, od nowa po każdej zmianie). */
data class WzDane(val opcje: WzOpcje, val stan: WzStan?, val jezyk: String, val teraz: ZonedDateTime) {
    companion object {
        suspend fun wczytaj(k: Context, idWidzetu: Int): WzDane {
            val jezyk = WzJezyk.aplikacji(k)
            val o = WzUstawienia.wczytaj(k, idWidzetu)
            val pogoda = WzMagazyn.pogoda(k, o.miejsce)
            val teraz = ZonedDateTime.now(Daty.strefa)
            return WzDane(o, pogoda?.stan(teraz, jezyk), jezyk, teraz)
        }
    }
}

class WidzetPogody : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(setOf(MINI, PASEK, MALY, SREDNI_NISKI, SREDNI, SREDNI_SZEROKI, DUZY, DUZY_SZEROKI))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val idWidzetu = runCatching { GlanceAppWidgetManager(context).getAppWidgetId(id) }.getOrDefault(AppWidgetManager.INVALID_APPWIDGET_ID)
        val start = WzDane.wczytaj(context, idWidzetu)
        val wersjaStartu = WzZmiany.wersja.value
        provideContent {
            // sesja Glance żyje jeszcze chwilę po rysowaniu: nowe ustawienia albo pogoda muszą ją przeładować
            val wersja by WzZmiany.wersja.collectAsState()
            var d by remember { mutableStateOf(start) }
            LaunchedEffect(wersja) {
                if (wersja != wersjaStartu) d = WzDane.wczytaj(context, idWidzetu)
            }
            WzWidzet(d.stan, d.opcje, d.jezyk, d.teraz, klik = true, idWidzetu = idWidzetu)
        }
    }
}

/** Podgląd w aplikacji (karta na Pogodzie, „Widżet pogody”, ustawienia widżetu, galeria do zrzutów): bez stuknięć. */
class WidzetPodglad(private val s: WzStan?, private val opcje: WzOpcje) : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val teraz = ZonedDateTime.now(Daty.strefa)
        val jezyk = s?.jezyk ?: WzJezyk.aplikacji(context)
        provideContent { WzWidzet(s, opcje, jezyk, teraz, klik = false) }
    }
}

open class WidzetOdbiornik : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = WidzetPogody()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WzMagazyn.usunMiejsca(context, appWidgetIds)
        WzUstawienia.usun(context, appWidgetIds)
    }
}

/** Cztery rozmiary w galerii widżetów (4 × 1, 2 × 2, 4 × 2, 4 × 4), ten sam widżet. */
class WidzetPasekOdbiornik : WidzetOdbiornik()
class WidzetMalyOdbiornik : WidzetOdbiornik()
class WidzetSredniOdbiornik : WidzetOdbiornik()
class WidzetDuzyOdbiornik : WidzetOdbiornik()

private fun kol(c: Long, alfa: Float = 1f) = Color(0xff000000 or c).copy(alpha = alfa)
private fun stala(c: Color) = DzienNoc(c, c)

/**
 * Barwy według wybranego tła. [tlo] null = przezroczyste; [tloStare] — Android 11 i starsze nie zaokrąglają rogów
 * w kodzie: tam tło to zaokrąglony kształt w pełnym kolorze ([tloPelne]) albo gotowy obrazek ([obrazStary]).
 */
private class WzBarwy(
    val tlo: ColorProvider?,
    val tloPelne: ColorProvider?,
    val obrazStary: Int?,
    val logo: Int,
    val tekst: ColorProvider,
    val slaby: ColorProvider,
    val niebieski: ColorProvider,
    val ramka: ColorProvider,
) {
    companion object {
        fun dla(o: WzOpcje, stan: String, noc: Boolean): WzBarwy {
            val a = o.krycie.coerceIn(0, 100) / 100f
            fun jednolite(c: Long, logo: Int, tekst: Color, slaby: Color, niebieski: Color, ramka: Color) =
                WzBarwy(stala(kol(c, a)), stala(kol(c)), null, logo, stala(tekst), stala(slaby), stala(niebieski), stala(ramka))
            return when (o.tlo) {
                WzTlo.AUTOMATYCZNE -> WzBarwy(
                    DzienNoc(kol(0xffffff, a), kol(0x131c2e, a)), null, R.drawable.widzet_tlo, R.drawable.logo_widzet,
                    DzienNoc(kol(0x0b1830), kol(0xe8ecf4)), DzienNoc(kol(0x4f5a6e), kol(0xa8b3c8)),
                    DzienNoc(kol(0x1f6fd1), kol(0x7fb2ff)), DzienNoc(kol(0xe3e8f0), kol(0x26334d)),
                )
                WzTlo.JASNE -> jednolite(0xffffff, R.drawable.logo_widzet_dzien, kol(0x0b1830), kol(0x4f5a6e), kol(0x1f6fd1), kol(0xe3e8f0))
                WzTlo.CIEMNE -> jednolite(0x131c2e, R.drawable.logo_noc, kol(0xe8ecf4), kol(0xa8b3c8), kol(0x7fb2ff), kol(0x26334d))
                WzTlo.GRANAT -> jednolite(0x0a1f44, R.drawable.logo_noc, Color.White, kol(0xb7c3dc), kol(0x8fc6ff), Color.White.copy(alpha = 0.16f))
                WzTlo.POGODA -> jednolite(
                    WzNiebo.kolor(stan, noc), R.drawable.logo_noc, Color.White, Color.White.copy(alpha = 0.8f), kol(0xc4e2ff), Color.White.copy(alpha = 0.22f),
                )
                WzTlo.PRZEZROCZYSTE -> if (o.jasnyTekst) {
                    WzBarwy(
                        null, null, null, R.drawable.logo_noc, stala(Color.White), stala(Color.White.copy(alpha = 0.84f)),
                        stala(kol(0xcfe6ff)), stala(Color.White.copy(alpha = 0.3f)),
                    )
                } else {
                    WzBarwy(
                        null, null, null, R.drawable.logo_widzet_dzien, stala(kol(0x0b1830)), stala(kol(0x0b1830, 0.74f)),
                        stala(kol(0x0d4f9e)), stala(kol(0x0b1830, 0.22f)),
                    )
                }
            }
        }

        /** „#ffd84d” z API ostrzeżeń */
        fun zHex(hex: String): Color {
            val h = hex.trim().removePrefix("#")
            val v = if (h.length == 6) h.toLongOrNull(16) else null
            return kol(v ?: 0xffd84d)
        }
    }
}

/** Małe ikony szczegółów (kreskowe jak w aplikacji, siatka 24) i strzałka wiatru — białe, kolor nadaje tint. */
private object WzObrazki {
    private val sciezki = mapOf(
        "odczuwalna" to listOf("M14 4v10.54a4 4 0 1 1-4 0V4a2 2 0 0 1 4 0z"),
        "wiatr" to listOf("M3 9h10.5a2.5 2.5 0 1 0-2.5-2.5", "M3 13h15a2.5 2.5 0 1 1-2.5 2.5", "M3 17h7"),
        "wilgotnosc" to listOf("M12 3.5s-6 6.4-6 10.6a6 6 0 0 0 12 0c0-4.2-6-10.6-6-10.6z"),
        "cisnienie" to listOf("M4.6 17.5a8.5 8.5 0 1 1 14.8 0", "M12 13l3.5-4"),
        "opad" to listOf("M16.5 13H8a4 4 0 1 1 .9-7.9A5 5 0 0 1 18 7.5a3 3 0 0 1-1.5 5.5z", "M8 16.5l-1 2.5M12 16.5l-1 2.5M16 16.5l-1 2.5"),
        "slonce" to listOf("M3 19h18", "M7 19a5 5 0 0 1 10 0", "M12 4v7", "M9.5 6.5L12 4l2.5 2.5"),
        // TVML 2.14: „Moje położenie” (strzałka jak Ikony.polozenie w aplikacji)
        "polozenie" to listOf("M20 4L4 11l7 2 2 7z"),
    )
    private val pamiec = LruCache<String, Bitmap>(32)

    fun ikona(nazwa: String, px: Int): Bitmap? = rysuj("$nazwa|$px", px) {
        sciezki[nazwa].orEmpty().joinToString("") {
            """<path d="$it" fill="none" stroke="#ffffff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>"""
        }
    }

    /** Strzałka pokazuje, dokąd wieje ([skad] + 180°), co 22,5° (16 kierunków). */
    fun strzalka(skad: Double, px: Int): Bitmap? {
        val kat = (Math.round(skad / 22.5) * 22.5 + 180) % 360
        return rysuj("strzalka|$kat|$px", px) { """<path d="M12 2.5l6.5 18-6.5-4-6.5 4z" fill="#ffffff" transform="rotate($kat 12 12)"/>""" }
    }

    private fun rysuj(klucz: String, px: Int, tresc: () -> String): Bitmap? {
        pamiec.get(klucz)?.let { return it }
        return runCatching {
            val svg = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24">${tresc()}</svg>"""
            val bmp = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
            SVG.getFromString(svg).renderToCanvas(Canvas(bmp), RectF(0f, 0f, px.toFloat(), px.toFloat()))
            bmp
        }.getOrNull()?.also { pamiec.put(klucz, it) }
    }
}

private fun akcja(k: Context, adres: String): Action =
    actionStartActivity(Intent(Intent.ACTION_VIEW, Uri.parse(adres)).setClass(k, MainActivity::class.java))

/** TVML 2.14: „Moje położenie” bez zgody — ustawienia tego widżetu z przyciskiem „Zezwól” (adres odróżnia widżety). */
private fun akcjaUstawien(k: Context, id: Int): Action =
    actionStartActivity(
        Intent(k, WidzetMiejsce::class.java).setData(Uri.parse("tvml-widzet://ustawienia/$id")).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id),
    )

private fun styl(rozmiar: Int, kolor: ColorProvider, waga: FontWeight = FontWeight.Normal, wyrownanie: TextAlign? = null) =
    TextStyle(color = kolor, fontSize = rozmiar.sp, fontWeight = waga, textAlign = wyrownanie)

/**
 * Widżet w rozmiarze z [LocalSize]: pasek do wysokości 100 dp (najwęższy: tylko ikona i temperatura), duży od
 * 240 × 240 dp, średni od szerokości 240 dp (niski bez prognozy), inaczej mały.
 */
@Composable
fun WzWidzet(s: WzStan?, o: WzOpcje, jezyk: String, teraz: ZonedDateTime, klik: Boolean, idWidzetu: Int = AppWidgetManager.INVALID_APPWIDGET_ID) {
    val k = LocalContext.current
    val b = WzBarwy.dla(o, s?.stan.orEmpty(), s?.noc ?: false)
    val r = LocalSize.current
    var m = GlanceModifier.fillMaxSize().appWidgetBackground()
    if (Build.VERSION.SDK_INT >= 31) {
        b.tlo?.let { m = m.background(it) }
        m = if (klik) m.cornerRadius(android.R.dimen.system_app_widget_background_radius) else m.cornerRadius(22.dp)
    } else if (b.obrazStary != null) {
        m = m.background(ImageProvider(b.obrazStary))
    }
    if (klik) {
        // „Moje położenie” bez zgody: ustawienia widżetu z „Zezwól”; inaczej Pogoda w aplikacji (tam też nowe położenie)
        val ustawienia = s?.dopisek != null && idWidzetu != AppWidgetManager.INVALID_APPWIDGET_ID
        m = m.clickable(if (ustawienia) akcjaUstawien(k, idWidzetu) else akcja(k, WzAdres.POGODA))
    }
    val pasek = r.height < 100.dp
    val sredni = !pasek && r.width >= 240.dp && r.height < 240.dp
    val wnetrze = when {
        pasek -> GlanceModifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 6.dp)
        sredni && r.height < 140.dp -> GlanceModifier.fillMaxSize().padding(12.dp)
        sredni -> GlanceModifier.fillMaxSize().padding(14.dp)
        else -> GlanceModifier.fillMaxSize().padding(16.dp)
    }
    Box(m) {
        val pelne = b.tloPelne
        if (Build.VERSION.SDK_INT < 31 && b.obrazStary == null && pelne != null) {
            Image(
                ImageProvider(R.drawable.widzet_tlo_jasne), null, GlanceModifier.fillMaxSize(),
                contentScale = ContentScale.FillBounds, colorFilter = ColorFilter.tint(pelne),
            )
        }
        Box(wnetrze, contentAlignment = if (pasek) Alignment.CenterStart else Alignment.TopStart) {
            when {
                s == null -> WzBrak(jezyk, b, pasek)
                pasek && r.width < 150.dp -> WzMini(s, b)
                pasek -> WzPasekWidzetu(s, o, b, teraz)
                r.height >= 240.dp && r.width >= 240.dp -> WzDuzy(s, o, b, teraz, klik, szeroki = r.width >= 300.dp)
                sredni -> WzSredni(s, o, b, teraz, klik, szeroki = r.width >= 300.dp, niski = r.height < 140.dp)
                else -> WzMaly(s, o, b, teraz)
            }
        }
    }
}

@Composable
private fun px(d: Dp): Int = (d.value * LocalContext.current.resources.displayMetrics.density).roundToInt().coerceAtLeast(8)

@Composable
private fun WzLogo(b: WzBarwy, modifier: GlanceModifier = GlanceModifier) {
    // logo 270 × 126: wysokość 16 dp
    Image(ImageProvider(b.logo), "TVML", modifier.width(34.dp).height(16.dp), contentScale = ContentScale.Fit)
}

@Composable
private fun WzIkona(stan: String, noc: Boolean, szer: Dp, wys: Dp) {
    val k = LocalContext.current
    val p = (maxOf(szer, wys).value * k.resources.displayMetrics.density).roundToInt().coerceAtLeast(24)
    val obraz = IkonyPogodyStrony.obraz(WzOpis.zestaw(stan), noc, p)?.asAndroidBitmap()
    if (obraz == null) {
        Spacer(GlanceModifier.size(szer, wys))
        return
    }
    Image(ImageProvider(obraz), null, GlanceModifier.size(szer, wys), contentScale = ContentScale.Fit)
}

/** Mała ikona w kolorze [kolor] (szczegóły, strzałka wiatru). */
@Composable
private fun WzObrazek(obraz: Bitmap?, rozmiar: Dp, kolor: ColorProvider) {
    if (obraz == null) {
        Spacer(GlanceModifier.size(rozmiar))
        return
    }
    Image(ImageProvider(obraz), null, GlanceModifier.size(rozmiar), contentScale = ContentScale.Fit, colorFilter = ColorFilter.tint(kolor))
}

@Composable
private fun WzNaglowek(s: WzStan, o: WzOpcje, b: WzBarwy, logoDoStartu: Boolean, modifier: GlanceModifier = GlanceModifier, dopisek: Boolean = true) {
    val k = LocalContext.current
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        if (o.logo) {
            WzLogo(b, if (logoDoStartu) GlanceModifier.clickable(akcja(k, WzAdres.START)) else GlanceModifier)
            Spacer(GlanceModifier.width(5.dp))
        }
        WzNazwa(s, b, 14, dopisek)
    }
}

/** Nazwa miejsca: przy „Moim położeniu” ze strzałką, bez zgody z dopiskiem „Włącz lokalizację” (TVML 2.14). */
@Composable
private fun WzNazwa(s: WzStan, b: WzBarwy, rozmiar: Int, dopisek: Boolean = true) {
    if (s.zPolozenia) {
        val r = (rozmiar - 3).dp
        WzObrazek(WzObrazki.ikona("polozenie", px(r)), r, b.tekst)
        Spacer(GlanceModifier.width(3.dp))
    }
    Text(s.nazwa, style = styl(rozmiar, b.tekst, FontWeight.Medium), maxLines = 1)
    if (dopisek) s.dopisek?.let { Text(" · $it", style = styl(rozmiar - 2, b.slaby, FontWeight.Medium), maxLines = 1) }
}

@Composable
private fun WzTemperatura(s: WzStan, b: WzBarwy, rozmiar: Int, modifier: GlanceModifier = GlanceModifier) {
    Text(s.tempTekst, modifier, style = styl(rozmiar, b.tekst, if (rozmiar >= 44) FontWeight.Medium else FontWeight.Bold), maxLines = 1)
}

private fun kolorOstrzezenia(o: WzOstrzezenie): Pair<ColorProvider, ColorProvider> {
    val tlo = WzBarwy.zHex(o.kolor)
    val napis = if (o.stopien >= 3) Color.White else Color(0xff1a1300)
    return stala(tlo) to stala(napis)
}

/** Pasek ostrzeżenia IMGW w kolorze stopnia: w dwóch wierszach albo w jednym. */
@Composable
private fun WzPasekOstrzezenia(o: WzOstrzezenie, jezyk: String, teraz: ZonedDateTime, dwaWiersze: Boolean) {
    val (tlo, kolor) = kolorOstrzezenia(o)
    var m = GlanceModifier.fillMaxWidth().background(tlo)
    if (Build.VERSION.SDK_INT >= 31) m = m.cornerRadius(8.dp)
    if (dwaWiersze) {
        Column(m.padding(horizontal = 8.dp, vertical = 5.dp)) {
            Text("${o.zdarzenie} · ${o.stopienTekst(jezyk)}", style = styl(12, kolor, FontWeight.Bold), maxLines = 1)
            Text("IMGW, ${o.doTekst(jezyk, teraz)}", style = styl(11, kolor, FontWeight.Medium), maxLines = 1)
        }
    } else {
        val zdarzenie = if (jezyk == "pl") o.zdarzenie.replaceFirstChar { it.lowercase() } else o.zdarzenie
        Box(m.padding(horizontal = 8.dp, vertical = 4.dp)) {
            Text("IMGW · $zdarzenie ${o.doTekst(jezyk, teraz)}", style = styl(12, kolor, FontWeight.Bold), maxLines = 1)
        }
    }
}

/** Krótkie ostrzeżenie w rogu („Oblodzenie do 8:00”) — gdy na pełny pasek nie ma miejsca. */
@Composable
private fun WzPigulka(o: WzOstrzezenie, jezyk: String, teraz: ZonedDateTime) {
    val (tlo, kolor) = kolorOstrzezenia(o)
    var m = GlanceModifier.background(tlo)
    if (Build.VERSION.SDK_INT >= 31) m = m.cornerRadius(10.dp)
    Box(m.padding(horizontal = 7.dp, vertical = 3.dp)) {
        Text("${o.zdarzenie} ${o.doTekst(jezyk, teraz)}", style = styl(11, kolor, FontWeight.Bold), maxLines = 1)
    }
}

@Composable
private fun WzLinia(b: WzBarwy) {
    Spacer(GlanceModifier.fillMaxWidth().height(1.dp).background(b.ramka))
}

/** Prognoza w pasku: kolejne godziny (godzina, ikona, temperatura, szansa opadu od 20%) albo dni (dzień, ikona, maks. i min.). */
@Composable
private fun WzPasmo(s: WzStan, b: WzBarwy, prognoza: WzPrognoza, ile: Int, zwarte: Boolean) {
    val wysIkony = if (zwarte) 20.dp else 22.dp
    val odstep = if (zwarte) 2.dp else 3.dp
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        if (prognoza == WzPrognoza.DNI) {
            s.dni.take(ile).forEachIndexed { i, d ->
                Column(GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(WzCzas.dzienKrotki(d.data, i, s.jezyk), style = styl(12, b.slaby, FontWeight.Medium, TextAlign.Center), maxLines = 1)
                    Box(GlanceModifier.padding(vertical = odstep)) { WzIkona(d.stan, false, 24.dp, wysIkony) }
                    if (zwarte) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(WzLiczba.stopnie(d.max), style = styl(12, b.tekst, FontWeight.Bold), maxLines = 1)
                            Spacer(GlanceModifier.width(3.dp))
                            Text(WzLiczba.stopnie(d.min), style = styl(11, b.slaby), maxLines = 1)
                        }
                    } else {
                        Text(WzLiczba.stopnie(d.max), style = styl(12, b.tekst, FontWeight.Bold, TextAlign.Center), maxLines = 1)
                        Text(WzLiczba.stopnie(d.min), style = styl(11, b.slaby, wyrownanie = TextAlign.Center), maxLines = 1)
                    }
                }
            }
        } else {
            s.godziny.take(ile).forEach { g ->
                Column(GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("${WzCzas.godzina(g.czas)}", style = styl(12, b.slaby, FontWeight.Medium, TextAlign.Center), maxLines = 1)
                    Box(GlanceModifier.padding(vertical = odstep)) { WzIkona(g.stan, s.nocGodziny(g.czas, g.stan), 24.dp, wysIkony) }
                    Text(WzLiczba.temp(g.temp, s.jezyk), style = styl(12, b.tekst, FontWeight.Bold, TextAlign.Center), maxLines = 1)
                    if (!zwarte) {
                        Text(if (g.szansa >= 20) "${g.szansa}%" else " ", style = styl(10, b.niebieski, FontWeight.Medium, TextAlign.Center), maxLines = 1)
                    }
                }
            }
        }
    }
}

/** Jeden szczegół: ikona, wartość (przy wietrze strzałka kierunku) i podpis. */
@Composable
private fun WzKomorka(e: WzSzczegol, b: WzBarwy, podpis: Boolean, modifier: GlanceModifier) {
    val p15 = px(15.dp)
    val p9 = px(9.dp)
    Row(modifier, verticalAlignment = Alignment.Top) {
        Box(GlanceModifier.padding(top = 2.dp)) { WzObrazek(WzObrazki.ikona(e.ikona, p15), 15.dp, b.slaby) }
        Spacer(GlanceModifier.width(5.dp))
        Column {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(e.wartosc, style = styl(13, b.tekst, FontWeight.Bold), maxLines = 1)
                e.kierunek?.let {
                    Spacer(GlanceModifier.width(3.dp))
                    WzObrazek(WzObrazki.strzalka(it, p9), 9.dp, b.slaby)
                }
            }
            if (podpis) Text(e.nazwa, style = styl(10, b.slaby, FontWeight.Medium), maxLines = 1)
        }
    }
}

/** Szczegóły w kolumnach. */
@Composable
private fun WzSiatka(lista: List<WzSzczegol>, b: WzBarwy, kolumny: Int, podpisy: Boolean = true) {
    Column(GlanceModifier.fillMaxWidth()) {
        lista.chunked(kolumny).forEachIndexed { i, w ->
            if (i > 0) Spacer(GlanceModifier.height(6.dp))
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                w.forEachIndexed { j, e ->
                    if (j > 0) Spacer(GlanceModifier.width(8.dp))
                    WzKomorka(e, b, podpisy, GlanceModifier.defaultWeight())
                }
                repeat(kolumny - w.size) {
                    Spacer(GlanceModifier.width(8.dp))
                    Spacer(GlanceModifier.defaultWeight())
                }
            }
        }
    }
}

/** Szczegół w jednym wierszu: „Odczuwalna −4°” (mały widżet). */
@Composable
private fun WzLiniaSzczegolu(e: WzSzczegol, b: WzBarwy) {
    val p9 = px(9.dp)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(e.nazwa, style = styl(12, b.slaby, FontWeight.Medium), maxLines = 1)
        Spacer(GlanceModifier.width(4.dp))
        Text(e.wartosc, style = styl(12, b.tekst, FontWeight.Bold), maxLines = 1)
        e.kierunek?.let {
            Spacer(GlanceModifier.width(3.dp))
            WzObrazek(WzObrazki.strzalka(it, p9), 9.dp, b.slaby)
        }
    }
}

/** Dzień w liście: nazwa, ikona, szansa opadu, min. i maks. */
@Composable
private fun WzWierszDnia(s: WzStan, b: WzBarwy, i: Int, modifier: GlanceModifier) {
    val d = s.dni[i]
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(WzCzas.dzienTygodnia(d.data, i, s.jezyk), GlanceModifier.width(82.dp), style = styl(15, b.tekst, FontWeight.Medium), maxLines = 1)
        WzIkona(d.stan, false, 28.dp, 24.dp)
        Spacer(GlanceModifier.defaultWeight())
        Text("${d.szansa}%", GlanceModifier.width(44.dp), style = styl(13, b.niebieski, FontWeight.Medium, TextAlign.End), maxLines = 1)
        Text(WzLiczba.temp(d.min, s.jezyk), GlanceModifier.width(50.dp), style = styl(14, b.slaby, wyrownanie = TextAlign.End), maxLines = 1)
        Text(WzLiczba.temp(d.max, s.jezyk), GlanceModifier.width(50.dp), style = styl(14, b.tekst, FontWeight.Bold, TextAlign.End), maxLines = 1)
    }
}

/** Kolejne dni z kreskami, dzielą między siebie wolne miejsce (najwyżej 10 elementów w kolumnie Glance). */
@Composable
private fun WzDni(s: WzStan, b: WzBarwy, ile: Int, modifier: GlanceModifier) {
    Column(modifier.fillMaxWidth()) {
        (0 until minOf(ile, s.dni.size)).forEach { i ->
            Column(GlanceModifier.fillMaxWidth().defaultWeight()) {
                WzWierszDnia(s, b, i, GlanceModifier.defaultWeight())
                WzLinia(b)
            }
        }
    }
}

/** Góra średniego i dużego widżetu: miejsce i temperatura po lewej, ikona, opis i min./maks. (albo ostrzeżenie) po prawej. */
@Composable
private fun WzGora(s: WzStan, o: WzOpcje, b: WzBarwy, teraz: ZonedDateTime, klik: Boolean, ostrzezenieWRogu: WzOstrzezenie?, rozmiar: Int) {
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(GlanceModifier.defaultWeight()) {
            WzNaglowek(s, o, b, klik)
            WzTemperatura(s, b, rozmiar)
        }
        Spacer(GlanceModifier.width(8.dp))
        Column(horizontalAlignment = Alignment.End) {
            WzIkona(s.stan, s.noc, 28.dp, 26.dp)
            Text(s.opis, style = styl(13, b.tekst, FontWeight.Medium, TextAlign.End), maxLines = 1)
            if (ostrzezenieWRogu != null) {
                Spacer(GlanceModifier.height(2.dp))
                WzPigulka(ostrzezenieWRogu, s.jezyk, teraz)
            } else {
                Text(s.minMax, style = styl(12, b.slaby, wyrownanie = TextAlign.End), maxLines = 1)
            }
        }
    }
}

@Composable
private fun WzStopka(s: WzStan, b: WzBarwy, klik: Boolean) {
    val k = LocalContext.current
    Row(GlanceModifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
        Text(
            WzJezyk.t(s.jezyk, "Najnowsze informacje", "Latest news", "Останні новини"),
            if (klik) GlanceModifier.clickable(akcja(k, WzAdres.START)) else GlanceModifier,
            style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1,
        )
    }
}

@Composable
private fun WzMaly(s: WzStan, o: WzOpcje, b: WzBarwy, teraz: ZonedDateTime) {
    val ostrz = if (o.ostrzezenia) s.ostrzezenie else null
    Column(GlanceModifier.fillMaxSize()) {
        when (o.uklad) {
            WzUklad.DUZA_TEMPERATURA -> {
                WzNaglowek(s, o, b, logoDoStartu = false, dopisek = false)
                Spacer(GlanceModifier.defaultWeight())
                WzTemperatura(s, b, 52)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    WzIkona(s.stan, s.noc, 22.dp, 22.dp)
                    Spacer(GlanceModifier.width(5.dp))
                    if (ostrz != null) WzPigulka(ostrz, s.jezyk, teraz)
                    else if (s.dopisek != null) Text(s.dopisek, style = styl(12, b.slaby, FontWeight.Medium), maxLines = 1)
                    else Text(s.opis, style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1)
                }
            }
            WzUklad.SZCZEGOLY -> {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                    WzNaglowek(s, o, b, logoDoStartu = false, modifier = GlanceModifier.defaultWeight().padding(top = 3.dp), dopisek = false)
                    WzIkona(s.stan, s.noc, 26.dp, 26.dp)
                }
                WzTemperatura(s, b, 30)
                Spacer(GlanceModifier.defaultWeight())
                s.szczegoly(if (ostrz != null) 1 else if (s.dopisek != null) 2 else 3).forEach { WzLiniaSzczegolu(it, b) }
                if (ostrz == null && s.dopisek != null) Text(s.dopisek, style = styl(12, b.slaby, FontWeight.Medium), maxLines = 1)
                if (ostrz != null) Box(GlanceModifier.padding(top = 4.dp)) { WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = false) }
            }
            WzUklad.STANDARDOWY -> {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                    WzNaglowek(s, o, b, logoDoStartu = false, modifier = GlanceModifier.defaultWeight().padding(top = 4.dp), dopisek = false)
                    WzIkona(s.stan, s.noc, 30.dp, 30.dp)
                }
                WzTemperatura(s, b, 36)
                Spacer(GlanceModifier.defaultWeight())
                if (ostrz != null) {
                    WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = true)
                } else {
                    Text(s.opis, style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1)
                    // TVML 2.14: „Włącz lokalizację” zamiast min./maks. (w nagłówku małego widżetu byłby ucięty)
                    if (s.dopisek != null) Text(s.dopisek, style = styl(12, b.slaby, FontWeight.Medium), maxLines = 1)
                    else Text(s.minMax, style = styl(12, b.slaby), maxLines = 1)
                }
            }
        }
    }
}

@Composable
private fun WzSredni(s: WzStan, o: WzOpcje, b: WzBarwy, teraz: ZonedDateTime, klik: Boolean, szeroki: Boolean, niski: Boolean) {
    val ostrz = if (o.ostrzezenia) s.ostrzezenie else null
    val ile = if (szeroki) 6 else 5
    when (o.uklad) {
        WzUklad.DUZA_TEMPERATURA -> Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.Top) {
            Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
                WzNaglowek(s, o, b, klik)
                Spacer(GlanceModifier.defaultWeight())
                WzTemperatura(s, b, if (niski) 48 else 62)
            }
            Spacer(GlanceModifier.width(10.dp))
            Column(GlanceModifier.fillMaxHeight(), horizontalAlignment = Alignment.End) {
                if (niski) WzIkona(s.stan, s.noc, 40.dp, 36.dp) else WzIkona(s.stan, s.noc, 54.dp, 50.dp)
                Spacer(GlanceModifier.defaultWeight())
                Text(s.opis, style = styl(14, b.tekst, FontWeight.Medium, TextAlign.End), maxLines = 1)
                if (ostrz != null) WzPigulka(ostrz, s.jezyk, teraz)
                else Text(s.minMax, style = styl(12, b.slaby, wyrownanie = TextAlign.End), maxLines = 1)
            }
        }
        WzUklad.SZCZEGOLY -> Column(GlanceModifier.fillMaxSize()) {
            Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                Column(GlanceModifier.width(128.dp)) {
                    WzNaglowek(s, o, b, klik)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        WzTemperatura(s, b, 32)
                        Spacer(GlanceModifier.width(4.dp))
                        WzIkona(s.stan, s.noc, 28.dp, 26.dp)
                    }
                }
                Spacer(GlanceModifier.width(10.dp))
                Column(GlanceModifier.defaultWeight()) {
                    if (ostrz != null) {
                        WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = true)
                        Spacer(GlanceModifier.height(4.dp))
                        WzSiatka(s.szczegoly(2), b, 2, podpisy = false)
                    } else {
                        WzSiatka(s.szczegoly(4), b, 2)
                    }
                }
            }
            if (!niski) {
                Spacer(GlanceModifier.defaultWeight())
                WzPasmo(s, b, o.prognoza, ile, zwarte = true)
            }
        }
        WzUklad.STANDARDOWY -> Column(GlanceModifier.fillMaxSize()) {
            WzGora(s, o, b, teraz, klik, ostrz, if (niski) 40 else 34)
            if (!niski) {
                Spacer(GlanceModifier.defaultWeight())
                WzPasmo(s, b, o.prognoza, ile, zwarte = true)
            }
        }
    }
}

@Composable
private fun WzDuzy(s: WzStan, o: WzOpcje, b: WzBarwy, teraz: ZonedDateTime, klik: Boolean, szeroki: Boolean) {
    val ostrz = if (o.ostrzezenia) s.ostrzezenie else null
    val ile = if (szeroki) 6 else 5
    Column(GlanceModifier.fillMaxSize()) {
        when (o.uklad) {
            WzUklad.DUZA_TEMPERATURA -> {
                WzNaglowek(s, o, b, klik)
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    WzTemperatura(s, b, 72, GlanceModifier.defaultWeight())
                    Column(horizontalAlignment = Alignment.End) {
                        WzIkona(s.stan, s.noc, 62.dp, 56.dp)
                        Text(s.opis, style = styl(15, b.tekst, FontWeight.Medium, TextAlign.End), maxLines = 1)
                        Text(s.minMax, style = styl(13, b.slaby, wyrownanie = TextAlign.End), maxLines = 1)
                    }
                }
                if (ostrz != null) Box(GlanceModifier.padding(top = 6.dp)) { WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = false) }
                Box(GlanceModifier.padding(top = 8.dp)) { WzPasmo(s, b, WzPrognoza.GODZINY, ile, zwarte = false) }
                Box(GlanceModifier.padding(top = 6.dp)) { WzLinia(b) }
                WzDni(s, b, if (ostrz == null) 3 else 2, GlanceModifier.defaultWeight())
            }
            WzUklad.SZCZEGOLY -> {
                WzGora(s, o, b, teraz, klik, null, 38)
                if (ostrz != null) Box(GlanceModifier.padding(top = 8.dp)) { WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = false) }
                Box(GlanceModifier.padding(top = 12.dp)) { WzSiatka(s.szczegoly(6), b, 3) }
                Box(GlanceModifier.padding(top = 10.dp)) { WzLinia(b) }
                if (o.prognoza == WzPrognoza.GODZINY) {
                    Box(GlanceModifier.padding(top = 8.dp)) { WzPasmo(s, b, WzPrognoza.GODZINY, ile, zwarte = false) }
                    Box(GlanceModifier.padding(top = 6.dp)) { WzLinia(b) }
                }
                // bez pustych pasów (jak iOS dd57293): pod godzinami 2 dni (z ostrzeżeniem 1), przy prognozie na dni 4 (z ostrzeżeniem 3)
                val ileDni = if (o.prognoza == WzPrognoza.GODZINY) (if (ostrz == null) 2 else 1) else (if (ostrz == null) 4 else 3)
                WzDni(s, b, ileDni, GlanceModifier.defaultWeight())
            }
            WzUklad.STANDARDOWY -> {
                WzGora(s, o, b, teraz, klik, null, 38)
                if (ostrz != null) Box(GlanceModifier.padding(top = 8.dp)) { WzPasekOstrzezenia(ostrz, s.jezyk, teraz, dwaWiersze = false) }
                if (o.prognoza == WzPrognoza.GODZINY) Box(GlanceModifier.padding(top = 10.dp)) { WzPasmo(s, b, WzPrognoza.GODZINY, ile, zwarte = false) }
                Box(GlanceModifier.padding(top = 8.dp)) { WzLinia(b) }
                WzDni(s, b, if (o.prognoza == WzPrognoza.DNI) 7 else 5, GlanceModifier.defaultWeight())
            }
        }
        Box(GlanceModifier.padding(top = 8.dp)) { WzStopka(s, b, klik) }
    }
}

/** Pasek 4 × 1: logo, ikona, temperatura, miejsce i drugi wiersz (opis, szczegóły albo ostrzeżenie z kropką w jego kolorze). */
@Composable
private fun WzPasekWidzetu(s: WzStan, o: WzOpcje, b: WzBarwy, teraz: ZonedDateTime) {
    val ostrz = if (o.ostrzezenia) s.ostrzezenie else null
    val druga = when {
        ostrz != null -> "${ostrz.zdarzenie} ${ostrz.doTekst(s.jezyk, teraz)}"
        o.uklad == WzUklad.SZCZEGOLY -> s.szczegoly(3).let { l ->
            if (l.isEmpty()) s.minMax else (listOf("${l[0].nazwa} ${l[0].wartosc}") + l.drop(1).map { it.wartosc }).joinToString(" · ")
        }
        else -> "${s.opis} · ${s.minMax}"
    }
    Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
        if (o.logo) {
            WzLogo(b)
            Spacer(GlanceModifier.width(10.dp))
        }
        WzIkona(s.stan, s.noc, 30.dp, 30.dp)
        Spacer(GlanceModifier.width(6.dp))
        WzTemperatura(s, b, if (o.uklad == WzUklad.DUZA_TEMPERATURA) 28 else 24)
        Spacer(GlanceModifier.width(10.dp))
        Column(GlanceModifier.defaultWeight()) {
            Row(verticalAlignment = Alignment.CenterVertically) { WzNazwa(s, b, 13) }
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (ostrz != null) {
                    var kropka = GlanceModifier.size(8.dp).background(kolorOstrzezenia(ostrz).first)
                    if (Build.VERSION.SDK_INT >= 31) kropka = kropka.cornerRadius(4.dp)
                    Spacer(kropka)
                    Spacer(GlanceModifier.width(4.dp))
                }
                Text(druga, style = styl(12, if (ostrz != null) b.tekst else b.slaby, FontWeight.Medium), maxLines = 1)
            }
        }
    }
}

/** Najwęższy pasek (1 × 1, 2 × 1): ikona i temperatura. */
@Composable
private fun WzMini(s: WzStan, b: WzBarwy) {
    Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically, horizontalAlignment = Alignment.CenterHorizontally) {
        WzIkona(s.stan, s.noc, 26.dp, 26.dp)
        Spacer(GlanceModifier.width(4.dp))
        WzTemperatura(s, b, 20)
    }
}

/** Brak danych (pierwsze dodanie bez internetu). */
@Composable
private fun WzBrak(jezyk: String, b: WzBarwy, pasek: Boolean) {
    val tekst = WzJezyk.t(
        jezyk, "Pogoda pojawi się, gdy telefon połączy się z internetem.",
        "The weather will appear when the phone is online.",
        "Погода з’явиться, коли телефон під’єднається до інтернету.",
    )
    if (pasek) {
        Row(GlanceModifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
            WzLogo(b)
            Spacer(GlanceModifier.width(8.dp))
            Text(tekst, GlanceModifier.defaultWeight(), style = styl(12, b.slaby, FontWeight.Medium), maxLines = 2)
        }
        return
    }
    Column(GlanceModifier.fillMaxSize()) {
        WzLogo(b)
        Text(tekst, GlanceModifier.padding(top = 6.dp), style = styl(12, b.slaby, FontWeight.Medium))
    }
}
