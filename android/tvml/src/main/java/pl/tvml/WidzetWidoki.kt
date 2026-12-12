package pl.tvml

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import java.time.ZonedDateTime
import kotlin.math.roundToInt
import androidx.glance.color.ColorProvider as DzienNoc

/**
 * TVML 2.8: wygląd widżetów pogody jak w projekcie (Figma 0ySo08t1v0k4LcHXCXitIe, ekrany 1–3) i jak na iPhonie
 * (ios/WidzetPogody/WidzetWidoki.swift): mały (teraz + opis albo ostrzeżenie), średni (teraz + 5 godzin + ostrzeżenie),
 * duży (to samo + 5 dni + „Najnowsze informacje”). Stuknięcie w pogodę otwiera TVML na zakładce Pogoda, logo TVML
 * (średni i duży) i „Najnowsze informacje” — Start. Bez gradientów, pasków bocznych i emoji (grafika bez „wyglądu AI”).
 * Jeden widżet w trzech rozmiarach do wyboru w galerii (WidzetMaly/Sredni/DuzyOdbiornik); po zmianie rozmiaru
 * widżet sam przechodzi na właściwy układ.
 */
object WzAdres {
    const val POGODA = "tvml://pogoda"
    /** Trasa.kt: tvml://index = Start */
    const val START = "tvml://index"
}

/** Zakres do odświeżania widżetów poza ekranami (wybór miejsca, aplikacja po pobraniu pogody). */
internal val zakresWidzetow = CoroutineScope(SupervisorJob() + Dispatchers.Default)

private val MALY = DpSize(110.dp, 110.dp)
private val SREDNI_WASKI = DpSize(250.dp, 110.dp)
private val SREDNI = DpSize(300.dp, 110.dp)
private val DUZY_WASKI = DpSize(250.dp, 250.dp)
private val DUZY = DpSize(300.dp, 250.dp)

class WidzetPogody : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(setOf(MALY, SREDNI_WASKI, SREDNI, DUZY_WASKI, DUZY))

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val idWidzetu = runCatching { GlanceAppWidgetManager(context).getAppWidgetId(id) }.getOrDefault(AppWidgetManager.INVALID_APPWIDGET_ID)
        val jezyk = WzJezyk.aplikacji(context)
        val pogoda = WzMagazyn.pogoda(context, WzMagazyn.miejsce(context, idWidzetu))
        val teraz = ZonedDateTime.now(Daty.strefa)
        val stan = pogoda?.stan(teraz, jezyk)
        provideContent { WzWidzet(stan, jezyk, teraz, jasne = null, klik = true) }
    }
}

/** Podgląd w aplikacji (karta na zakładce Pogoda, „Widżet pogody”, galeria do zrzutów): ta sama treść bez stuknięć. */
class WidzetPodglad(private val s: WzStan?, private val jasne: Boolean?) : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val teraz = ZonedDateTime.now(Daty.strefa)
        provideContent { WzWidzet(s, s?.jezyk ?: WzJezyk.aplikacji(context), teraz, jasne, klik = false) }
    }
}

open class WidzetOdbiornik : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = WidzetPogody()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        WzMagazyn.usunMiejsca(context, appWidgetIds)
    }
}

/** Trzy rozmiary w galerii widżetów (2 × 2, 4 × 2, 4 × 4), ten sam widżet. */
class WidzetMalyOdbiornik : WidzetOdbiornik()
class WidzetSredniOdbiornik : WidzetOdbiornik()
class WidzetDuzyOdbiornik : WidzetOdbiornik()

private class WzBarwy(val tlo: Int, val logo: Int, val tekst: ColorProvider, val slaby: ColorProvider, val niebieski: ColorProvider, val ramka: ColorProvider) {
    companion object {
        private fun s(c: Long) = Color(0xff000000 or c)
        private fun stala(c: Long) = DzienNoc(s(c), s(c))

        /** [jasne]: null = jak w telefonie (dzień i noc), true/false = na stałe (podgląd w aplikacji na granatowym tle). */
        fun dla(jasne: Boolean?): WzBarwy = when (jasne) {
            null -> WzBarwy(
                R.drawable.widzet_tlo, R.drawable.logo_widzet,
                DzienNoc(s(0x0b1830), s(0xe8ecf4)), DzienNoc(s(0x4f5a6e), s(0xa8b3c8)),
                DzienNoc(s(0x1f6fd1), s(0x7fb2ff)), DzienNoc(s(0xe3e8f0), s(0x26334d)),
            )
            true -> WzBarwy(R.drawable.widzet_tlo_jasne, R.drawable.logo_widzet_dzien, stala(0x0b1830), stala(0x4f5a6e), stala(0x1f6fd1), stala(0xe3e8f0))
            false -> WzBarwy(R.drawable.widzet_tlo_ciemne, R.drawable.logo_noc, stala(0xe8ecf4), stala(0xa8b3c8), stala(0x7fb2ff), stala(0x26334d))
        }

        /** „#ffd84d” z API ostrzeżeń */
        fun zHex(hex: String): Color {
            val h = hex.trim().removePrefix("#")
            val v = if (h.length == 6) h.toLongOrNull(16) else null
            return s(v ?: 0xffd84d)
        }
    }
}

private fun akcja(k: Context, adres: String): Action =
    actionStartActivity(Intent(Intent.ACTION_VIEW, Uri.parse(adres)).setClass(k, MainActivity::class.java))

private fun styl(rozmiar: Int, kolor: ColorProvider, waga: FontWeight = FontWeight.Normal, wyrownanie: TextAlign? = null) =
    TextStyle(color = kolor, fontSize = rozmiar.sp, fontWeight = waga, textAlign = wyrownanie)

/** Widżet w rozmiarze z [LocalSize]: duży od 250 × 250 dp, średni od szerokości 250 dp, inaczej mały. */
@Composable
fun WzWidzet(s: WzStan?, jezyk: String, teraz: ZonedDateTime, jasne: Boolean?, klik: Boolean) {
    val k = LocalContext.current
    val b = WzBarwy.dla(jasne)
    val r = LocalSize.current
    var m = GlanceModifier.fillMaxSize().appWidgetBackground().background(ImageProvider(b.tlo))
    if (klik && Build.VERSION.SDK_INT >= 31) m = m.cornerRadius(android.R.dimen.system_app_widget_background_radius)
    if (klik) m = m.clickable(akcja(k, WzAdres.POGODA))
    Box(m) {
        Box(GlanceModifier.fillMaxSize().padding(16.dp)) {
            when {
                s == null -> WzBrak(jezyk, b)
                r.height >= 240.dp && r.width >= 240.dp -> WzDuzy(s, teraz, b, klik, waski = r.width < 300.dp)
                r.width >= 240.dp -> WzSredni(s, teraz, b, klik, waski = r.width < 300.dp)
                else -> WzMaly(s, teraz, b)
            }
        }
    }
}

@Composable
private fun WzLogo(b: WzBarwy, modifier: GlanceModifier = GlanceModifier) {
    // logo 270 × 126: wysokość 16 dp
    Image(ImageProvider(b.logo), "TVML", modifier.width(34.dp).height(16.dp), contentScale = ContentScale.Fit)
}

@Composable
private fun WzIkona(stan: String, noc: Boolean, szer: Dp, wys: Dp) {
    val k = LocalContext.current
    val px = (maxOf(szer, wys).value * k.resources.displayMetrics.density).roundToInt().coerceAtLeast(24)
    val obraz = IkonyPogodyStrony.obraz(WzOpis.zestaw(stan), noc, px)?.asAndroidBitmap()
    if (obraz == null) {
        Spacer(GlanceModifier.size(szer, wys))
        return
    }
    Image(ImageProvider(obraz), null, GlanceModifier.size(szer, wys), contentScale = ContentScale.Fit)
}

@Composable
private fun WzNaglowek(s: WzStan, b: WzBarwy, logoDoStartu: Boolean, modifier: GlanceModifier = GlanceModifier) {
    val k = LocalContext.current
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        WzLogo(b, if (logoDoStartu) GlanceModifier.clickable(akcja(k, WzAdres.START)) else GlanceModifier)
        Text(s.nazwa, GlanceModifier.padding(start = 5.dp), style = styl(14, b.tekst, FontWeight.Medium), maxLines = 1)
    }
}

/** Pasek ostrzeżenia IMGW w kolorze stopnia: mały widżet w dwóch wierszach, średni i duży w jednym. */
@Composable
private fun WzPasek(o: WzOstrzezenie, jezyk: String, teraz: ZonedDateTime, dwaWiersze: Boolean) {
    val tlo = WzBarwy.zHex(o.kolor)
    val napis = if (o.stopien >= 3) Color.White else Color(0xff1a1300)
    val kolor = DzienNoc(napis, napis)
    var m = GlanceModifier.fillMaxWidth().background(DzienNoc(tlo, tlo))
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

@Composable
private fun WzMaly(s: WzStan, teraz: ZonedDateTime, b: WzBarwy) {
    Column(GlanceModifier.fillMaxSize()) {
        Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
            WzNaglowek(s, b, logoDoStartu = false, modifier = GlanceModifier.defaultWeight().padding(top = 4.dp))
            WzIkona(s.stan, s.noc, 30.dp, 30.dp)
        }
        Text(s.tempTekst, style = styl(34, b.tekst, FontWeight.Bold), maxLines = 1)
        Spacer(GlanceModifier.defaultWeight())
        val o = s.ostrzezenie
        if (o != null) {
            WzPasek(o, s.jezyk, teraz, dwaWiersze = true)
        } else {
            Text(s.opis, style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1)
            Text(s.minMax, style = styl(12, b.slaby), maxLines = 1)
        }
    }
}

/** Kolejne godziny: godzina, ikona, temperatura i szansa opadu (od 20%). */
@Composable
private fun WzGodziny(s: WzStan, b: WzBarwy, ile: Int) {
    Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        s.godziny.take(ile).forEach { g ->
            Column(GlanceModifier.defaultWeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("${WzCzas.godzina(g.czas)}", style = styl(12, b.slaby, FontWeight.Medium, TextAlign.Center), maxLines = 1)
                Box(GlanceModifier.padding(vertical = 3.dp)) { WzIkona(g.stan, s.nocGodziny(g.czas, g.stan), 24.dp, 22.dp) }
                Text(WzLiczba.temp(g.temp, s.jezyk), style = styl(12, b.tekst, FontWeight.Bold, TextAlign.Center), maxLines = 1)
                Text(if (g.szansa >= 20) "${g.szansa}%" else " ", style = styl(10, b.niebieski, FontWeight.Medium, TextAlign.Center), maxLines = 1)
            }
        }
    }
}

@Composable
private fun WzSredni(s: WzStan, teraz: ZonedDateTime, b: WzBarwy, klik: Boolean, waski: Boolean, modifier: GlanceModifier = GlanceModifier.fillMaxSize()) {
    Row(modifier, verticalAlignment = Alignment.Top) {
        Column(GlanceModifier.width(if (waski) 104.dp else 118.dp).fillMaxHeight()) {
            WzNaglowek(s, b, logoDoStartu = klik)
            Text(s.tempTekst, GlanceModifier.padding(top = 2.dp), style = styl(34, b.tekst, FontWeight.Bold), maxLines = 1)
            Spacer(GlanceModifier.defaultWeight())
            Text(s.opis, style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1)
            Text(s.minMax, style = styl(12, b.slaby), maxLines = 1)
        }
        Spacer(GlanceModifier.width(10.dp))
        Column(GlanceModifier.defaultWeight().fillMaxHeight()) {
            WzGodziny(s, b, if (waski) 4 else 5)
            Spacer(GlanceModifier.defaultWeight())
            s.ostrzezenie?.let { WzPasek(it, s.jezyk, teraz, dwaWiersze = false) }
        }
    }
}

@Composable
private fun WzLinia(b: WzBarwy) {
    Spacer(GlanceModifier.fillMaxWidth().height(1.dp).background(b.ramka))
}

@Composable
private fun WzDuzy(s: WzStan, teraz: ZonedDateTime, b: WzBarwy, klik: Boolean, waski: Boolean) {
    val k = LocalContext.current
    Column(GlanceModifier.fillMaxSize()) {
        WzSredni(s, teraz, b, klik, waski, GlanceModifier.fillMaxWidth().height(132.dp))
        Box(GlanceModifier.fillMaxWidth().padding(top = 8.dp)) { WzLinia(b) }
        // najwyżej 10 elementów w kolumnie Glance: 5 dni i 5 kresek
        Column(GlanceModifier.fillMaxWidth().defaultWeight()) {
            s.dni.take(5).forEachIndexed { i, d ->
                Row(GlanceModifier.fillMaxWidth().defaultWeight(), verticalAlignment = Alignment.CenterVertically) {
                    Text(WzCzas.dzienTygodnia(d.data, i, s.jezyk), GlanceModifier.width(82.dp), style = styl(15, b.tekst, FontWeight.Medium), maxLines = 1)
                    WzIkona(d.stan, false, 28.dp, 24.dp)
                    Spacer(GlanceModifier.defaultWeight())
                    Text("${d.szansa}%", GlanceModifier.width(44.dp), style = styl(13, b.niebieski, FontWeight.Medium, TextAlign.End), maxLines = 1)
                    Text(WzLiczba.temp(d.min, s.jezyk), GlanceModifier.width(50.dp), style = styl(14, b.slaby, wyrownanie = TextAlign.End), maxLines = 1)
                    Text(WzLiczba.temp(d.max, s.jezyk), GlanceModifier.width(50.dp), style = styl(14, b.tekst, FontWeight.Bold, TextAlign.End), maxLines = 1)
                }
                WzLinia(b)
            }
        }
        Row(GlanceModifier.fillMaxWidth().padding(top = 8.dp), horizontalAlignment = Alignment.End) {
            Text(
                WzJezyk.t(s.jezyk, "Najnowsze informacje", "Latest news", "Останні новини"),
                if (klik) GlanceModifier.clickable(akcja(k, WzAdres.START)) else GlanceModifier,
                style = styl(13, b.tekst, FontWeight.Medium), maxLines = 1,
            )
        }
    }
}

/** Brak danych (pierwsze dodanie bez internetu). */
@Composable
private fun WzBrak(jezyk: String, b: WzBarwy) {
    Column(GlanceModifier.fillMaxSize()) {
        WzLogo(b)
        Text(
            WzJezyk.t(
                jezyk, "Pogoda pojawi się, gdy telefon połączy się z internetem.",
                "The weather will appear when the phone is online.",
                "Погода з’явиться, коли телефон під’єднається до інтернету.",
            ),
            GlanceModifier.padding(top = 6.dp), style = styl(12, b.slaby, FontWeight.Medium),
        )
    }
}
