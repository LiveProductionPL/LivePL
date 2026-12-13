package pl.tvml

import android.animation.ValueAnimator
import android.view.HapticFeedbackConstants
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.edit
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * TVML 2.9: ekran Pogoda z zakładkami (Karol 12.12.2026: „za dużo na jedno okno”, „Mapa powinna być po Teraz”,
 * „zrób tak, by było ładnie i dobrze”). Projekt: Figma 0ySo08t1v0k4LcHXCXitIe („11 · Pogoda z zakładkami (2.9)”).
 * 1:1 z Pogoda29.swift na iPhonie (opis w notatce tvml-ios-29.md): zakładki Teraz, Mapa, Godziny, 14 dni, Wideo,
 * żywa mapa gmin z dymkami, która płynnie przechodzi w noc, i „Źródła danych i licencje” na dole każdej zakładki.
 */

enum class ZakladkaPogody(val id: String) {
    TERAZ("teraz"), MAPA("mapa"), GODZINY("godziny"), DNI("dni"), WIDEO("wideo");

    val nazwa: String
        get() = when (this) {
            TERAZ -> tw("app.wx29.now", "Teraz", "Now", "Зараз")
            MAPA -> tw("app.wx29.map", "Mapa", "Map", "Мапа")
            GODZINY -> tw("app.wx29.hours", "Godziny", "Hours", "Години")
            DNI -> tw("app.wx.tab14", "14 dni", "14 days", "14 днів")
            WIDEO -> tw("app.wx29.video", "Wideo", "Video", "Відео")
        }

    /** jedna barwa, bez kafelków z ikonkami (zasada „bez wyglądu AI”) */
    val ikona get() = when (this) {
        TERAZ -> Ikony.termometr
        MAPA -> Ikony.gmina
        GODZINY -> Ikony.zegar
        DNI -> Ikony.kalendarz
        WIDEO -> Ikony.wideo
    }

    companion object {
        fun z(id: String?): ZakladkaPogody? = entries.firstOrNull { it.id == id }
    }
}

/** Zakładki u góry ekranu Pogoda: ikona i mały podpis, wybrana w kolorze akcentu. */
@Composable
fun PasekZakladekPogody(wybrana: ZakladkaPogody, modifier: Modifier = Modifier, wybierz: (ZakladkaPogody) -> Unit) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val widok = LocalView.current
    Row(modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        ZakladkaPogody.entries.forEach { z ->
            val jest = z == wybrana
            val kolor = if (jest) m.motyw.napisNaAkcencie.w(ciemny) else b.tekst
            Column(
                Modifier.weight(1f).heightIn(min = 54.dp).clip(RoundedCornerShape(12.dp))
                    .background(if (jest) m.motyw.akcent.w(ciemny) else b.karta)
                    .border(1.dp, if (jest) Color.Transparent else b.ramka, RoundedCornerShape(12.dp))
                    .clickable(role = Role.Tab) {
                        if (!jest) widok.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        wybierz(z)
                    }
                    .semantics(mergeDescendants = true) { selected = jest }
                    .padding(horizontal = 2.dp, vertical = 6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterVertically),
            ) {
                Icon(z.ikona, null, tint = kolor, modifier = Modifier.size(18.dp))
                BasicText(
                    z.nazwa, style = TextStyle(color = kolor, fontSize = 12.sp, fontWeight = FontWeight.SemiBold), maxLines = 1,
                    autoSize = TextAutoSize.StepBased(minFontSize = 8.sp, maxFontSize = 12.sp, stepSize = 0.5.sp),
                )
            }
        }
    }
}

// region noc według prawdziwego wschodu i zachodu, płynnie

object NocPogody {
    private val SLONCE_LESZNO = listOf(475 to 980, 435 to 1035, 370 to 1075, 360 to 1185, 305 to 1235, 275 to 1270,
        295 to 1260, 340 to 1215, 390 to 1150, 440 to 1085, 435 to 970, 475 to 950)

    fun wLesznie(d: ZonedDateTime): ZonedDateTime = d.withZoneSameInstant(Daty.strefa)

    /** „2026-12-12” w Lesznie */
    fun klucz(d: ZonedDateTime): String = wLesznie(d).toLocalDate().toString()

    fun minutaDnia(d: ZonedDateTime): Double = wLesznie(d).let { it.hour * 60.0 + it.minute + it.second / 60.0 }

    /** „HH:MM” albo ISO („2026-11-21T07:12”) → minuty od północy. */
    fun minuty(s: String): Int? {
        val czesc = s.split("T").last()
        val p = czesc.split(":")
        if (p.size < 2) return null
        val h = p[0].trim().toIntOrNull() ?: return null
        val m = p[1].take(2).toIntOrNull() ?: return null
        return h * 60 + m
    }

    /** wschód i zachód (minuty od północy) danego dnia; bez danych z API zapas według miesiąca */
    fun slonce(d: ZonedDateTime, dni: Map<String, Pair<String, String>>): Pair<Int, Int> {
        dni[klucz(d)]?.let { s ->
            val w = minuty(s.first)
            val z = minuty(s.second)
            if (w != null && z != null) return w to z
        }
        return SLONCE_LESZNO[(wLesznie(d).monthValue - 1).coerceIn(0, 11)]
    }

    private fun gladko(x: Double) = if (x <= 0) 0.0 else if (x >= 1) 1.0 else x * x * (3 - 2 * x)

    /**
     * 0 = dzień, 1 = noc. Zmierzch od 20 min przed zachodem do 50 min po nim, świt od 50 min przed wschodem
     * do 20 min po nim (Karol: „płynnie, tak jak wschodzi słońce, a nie gwałtownie”).
     */
    fun f(d: ZonedDateTime, dni: Map<String, Pair<String, String>>): Double {
        val (w, z) = slonce(d, dni)
        val m = minutaDnia(d)
        if (m < (w + z) / 2.0) return 1 - gladko((m - (w - 50)) / 70)
        return gladko((m - (z - 20)) / 70)
    }

    fun hm(minuty: Int): String = String.format(java.util.Locale.US, "%02d:%02d", minuty / 60, minuty % 60)

    /** „Dziś”, „Jutro”, „Pon 14.12” */
    fun dzienKrotko(d: ZonedDateTime): String {
        val dni = ChronoUnit.DAYS.between(ZonedDateTime.now(Daty.strefa).toLocalDate(), wLesznie(d).toLocalDate())
        if (dni == 0L) return tw("app.wx29.today", "Dziś", "Today", "Сьогодні")
        if (dni == 1L) return tw("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра")
        val w = NapisyPogody.dzien(d, "EEE").replace(".", "").replace(",", "").trim()
        val l = wLesznie(d)
        return w.replaceFirstChar { it.titlecase(Jezyk.locale) } + String.format(java.util.Locale.US, " %d.%02d", l.dayOfMonth, l.monthValue)
    }

    /** W nocy nie ma „słonecznie” (opisy z serwera po polsku). */
    fun opis(o: String, noc: Boolean): String {
        if (!noc || Jezyk.biezacy != "pl") return o
        return o.replace("Przeważnie słonecznie", "Przeważnie pogodnie").replace("Słonecznie", "Bezchmurnie")
    }

    /** „0,7°”, „0°”, „−1,2°” (bez „−0,0°”) */
    fun stopnie(v: Double?): String {
        v ?: return "–"
        var r = Math.round(v * 10) / 10.0
        if (kotlin.math.abs(r) < 0.05) r = 0.0
        return NapisyPogody.liczba(r, if (r == Math.round(r).toDouble()) 0 else 1) + "°"
    }
}

// endregion

// region kolory jak na pogoda.tvml.pl

object KoloryMapy {
    val niebieski: Color @Composable get() = if (LocalCiemny.current) kolor(0x7fb2ff) else kolor(0x2f6fd6)

    fun mieszaj(a: Long, b: Long, f: Double): Color = lerp(kolor(a), kolor(b), f.toFloat().coerceIn(0f, 1f))

    /** dzień → ciepły zmierzch → noc */
    fun trzy(dzien: Long, zmrok: Long, noc: Long, f: Double): Color = if (f < 0.5) mieszaj(dzien, zmrok, f * 2) else mieszaj(zmrok, noc, (f - 0.5) * 2)

    const val SZARY = 0xc7ccd4L
    private val TEMP = listOf(-45.0 to 0x180c40L, -30.0 to 0x3a186eL, -20.0 to 0x2634a0L, -12.0 to 0x2f5fc4L, -6.0 to 0x5684deL, -2.0 to 0x96b9f0L,
        0.0 to 0xd6e6fbL, 5.0 to 0xeef0d6L, 12.0 to 0xf6d58aL, 20.0 to 0xf09650L, 30.0 to 0xc8452fL, 40.0 to 0x801830L, 45.0 to 0x540c24L)

    fun kTemp(v: Double?): Color {
        v ?: return kolor(SZARY)
        var i = 0
        while (i < TEMP.size - 2 && v > TEMP[i + 1].first) i++
        val a = TEMP[i]
        val b = TEMP[i + 1]
        return mieszaj(a.second, b.second, (v - a.first) / (b.first - a.first))
    }

    val WIATR_P = listOf(10.0, 20.0, 30.0, 40.0, 55.0, 70.0)
    val WIATR_K = listOf(0xe3f1e8L, 0xbfe3cbL, 0x8fcfa6L, 0xf6d58aL, 0xf3a65aL, 0xe8703dL, 0xc8452fL)
    /** opad w danej godzinie (mm) */
    val OPAD_P = listOf(0.1, 0.3, 0.7, 1.5, 3.0)
    val OPAD_K = listOf(0xeef2f7L, 0xcfe1f6L, 0x9fc3eeL, 0x6b9fe3L, 0x3d75cfL, 0x244f9eL)
    val STOPNIE = listOf(0xe6ebf2L, 0xffd84dL, 0xff9a2eL, 0xe5322dL)

    fun progi(v: Double?, p: List<Double>, k: List<Long>): Color {
        v ?: return kolor(SZARY)
        return kolor(k[min(p.count { v >= it }, k.size - 1)])
    }
}

// endregion

// region Teraz: najbliższe godziny z ruchomymi ikonami

@Composable
fun NajblizszeGodziny(teraz: Pogoda?, godziny: List<SzczegolyPogody.Godzina>, dni: Map<String, Pair<String, String>>, wszystkie: () -> Unit) {
    val b = LocalBarwy.current
    if (godziny.isEmpty()) return
    class Kolumna(val etykieta: String, val stan: String, val noc: Boolean, val temp: Double?, val szansa: Int?)
    val kolumny = buildList {
        val g0 = godziny[0]
        add(
            Kolumna(
                tw("app.wx29.now", "Teraz", "Now", "Зараз"), teraz?.ikona?.ifEmpty { null } ?: stanDzienny(g0.stan),
                teraz?.let { !it.dzien } ?: (NocPogody.f(ZonedDateTime.now(Daty.strefa), dni) >= 0.5), teraz?.temperatura ?: g0.temp, g0.szansaOpadu,
            ),
        )
        for (i in 1 until min(6, godziny.size)) {
            val g = godziny[i]
            val d = g.czas ?: ZonedDateTime.now(Daty.strefa)
            add(Kolumna(NocPogody.wLesznie(d).hour.toString(), stanDzienny(g.stan), NocPogody.f(d, dni) >= 0.5, g.temp, g.szansaOpadu))
        }
    }
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                tw("app.wx29.nextHours", "Najbliższe godziny", "Next hours", "Найближчі години"), Modifier.weight(1f).semantics { heading() },
                color = b.tekst, fontSize = 18.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
            Text(
                tw("app.wx29.hours", "Godziny", "Hours", "Години") + " ›",
                Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = wszystkie).padding(horizontal = 4.dp, vertical = 2.dp),
                color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
            )
        }
        val niebieski = KoloryMapy.niebieski
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
            kolumny.forEach { k ->
                Column(
                    Modifier.weight(1f).semantics(mergeDescendants = true) { },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(k.etykieta, color = b.slaby, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    // ikony się ruszają (Karol: „w Teraz … też muszą być animowane ikony”)
                    IkonaRuchoma(k.stan, k.noc, 40.dp)
                    BasicText(
                        NocPogody.stopnie(k.temp), style = TextStyle(color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.Bold), maxLines = 1,
                        autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 16.sp, stepSize = 0.5.sp),
                    )
                    Text(k.szansa?.let { "$it%" } ?: " ", color = niebieski, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

// endregion

// region Godziny: 48 godzin w dół, podzielone na dni

@Composable
fun ListaGodzin(godziny: List<SzczegolyPogody.Godzina>, dni: Map<String, Pair<String, String>>) {
    val b = LocalBarwy.current
    if (godziny.isEmpty()) {
        Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        return
    }
    val grupy = remember(godziny, Jezyk.biezacy) {
        val wynik = mutableListOf<Pair<String, MutableList<SzczegolyPogody.Godzina>>>()
        var ostatni: String? = null
        for (g in godziny) {
            val d = g.czas ?: ZonedDateTime.now(Daty.strefa)
            val k = NocPogody.klucz(d)
            if (k == ostatni) {
                wynik.last().second += g
            } else {
                ostatni = k
                val kiedy = NocPogody.dzienKrotko(d)
                val pelna = NapisyPogody.dzien(d, "EEEEdMMMM")
                val n = if (kiedy.firstOrNull()?.isDigit() == false && kiedy.length <= 9 && "." !in kiedy) "$kiedy, $pelna" else pelna
                wynik += n to mutableListOf(g)
            }
        }
        wynik
    }
    val pierwsza = godziny.first().id
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(start = 14.dp, end = 14.dp, bottom = 6.dp)) {
        grupy.forEach { (naglowek, lista) ->
            Text(
                naglowek.uppercase(Jezyk.locale), Modifier.padding(top = 14.dp, bottom = 4.dp).semantics { heading() },
                color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.Bold,
            )
            lista.forEachIndexed { i, g ->
                key(g.id) { WierszGodziny(g, g.id == pierwsza, dni) }
                if (i < lista.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
            }
        }
    }
    Text(
        tw(
            "app.wx29.hoursNote", "Wiatr / porywy w km/h. Lista ma 48 godzin, przewija się w dół.",
            "Wind / gusts in km/h. The list covers 48 hours, scroll down.", "Вітер / пориви в км/год. Список охоплює 48 годин, гортайте вниз.",
        ),
        color = b.slaby, fontSize = 12.sp,
    )
}

@Composable
private fun WierszGodziny(g: SzczegolyPogody.Godzina, pierwsza: Boolean, dni: Map<String, Pair<String, String>>) {
    val b = LocalBarwy.current
    val d = g.czas ?: ZonedDateTime.now(Daty.strefa)
    val noc = NocPogody.f(d, dni) >= 0.5
    val czas = if (pierwsza) tw("app.wx29.now", "Teraz", "Now", "Зараз") else NapisyPogody.godzina(g.czas)
    val opis = opisDostepnyGodziny(g, czas, noc)
    Row(Modifier.fillMaxWidth().padding(vertical = 9.dp).clearAndSetSemantics { contentDescription = opis }, verticalAlignment = Alignment.CenterVertically) {
        Text(czas, Modifier.width(54.dp), color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        Spacer(Modifier.width(8.dp))
        IkonaPogodyStrony(stanDzienny(g.stan).ifEmpty { "cloudy" }, noc, 30.dp)
        Spacer(Modifier.weight(1f).widthIn(min = 4.dp))
        Text(NocPogody.stopnie(g.temp), Modifier.widthIn(min = 52.dp), color = b.tekst, fontSize = 17.sp, fontWeight = FontWeight.Bold, textAlign = androidx.compose.ui.text.style.TextAlign.End)
        Spacer(Modifier.width(8.dp))
        Column(Modifier.width(50.dp), horizontalAlignment = Alignment.End) {
            Text(g.szansaOpadu?.let { "$it%" } ?: " ", color = KoloryMapy.niebieski, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            val mm = g.opadMm
            if (mm != null && mm > 0) Text(NapisyPogody.liczba(mm, 1) + " mm", color = b.slaby, fontSize = 11.sp)
        }
        Spacer(Modifier.width(8.dp))
        BasicText(
            NapisyPogody.liczba(g.wiatr, 0) + " / " + NapisyPogody.liczba(g.porywy, 0) + " km/h", Modifier.width(92.dp),
            style = TextStyle(color = b.slaby, fontSize = 13.sp, textAlign = androidx.compose.ui.text.style.TextAlign.End), maxLines = 1,
            autoSize = TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = 13.sp, stepSize = 0.5.sp),
        )
    }
}

fun opisDostepnyGodziny(g: SzczegolyPogody.Godzina, czas: String, noc: Boolean): String {
    var s = czas + ", " + NocPogody.opis(g.opis, noc) + ", " + NocPogody.stopnie(g.temp)
    g.szansaOpadu?.let { s += ", " + tw("app.wx29.chance", "szansa opadu {n}%", "chance of precipitation {n}%", "ймовірність опадів {n}%", "n" to it.toString()) }
    s += ", " + tw("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви")
    s += " " + NapisyPogody.liczba(g.wiatr, 0) + " / " + NapisyPogody.liczba(g.porywy, 0) + " km/h"
    return s
}

// endregion

// region 14 dni: stuknięcie w dzień pokazuje jego godziny

@Composable
fun ListaDni14(dni: List<Pogoda.Dzien>, godziny: List<SzczegolyPogody.Godzina>, slonce: Map<String, Pair<String, String>>) {
    val b = LocalBarwy.current
    if (dni.isEmpty()) {
        Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        return
    }
    var otwarty by remember { mutableStateOf<Int?>(null) }
    val dzis = ZonedDateTime.now(Daty.strefa).toLocalDate()
    fun godzinyDnia(i: Int): List<SzczegolyPogody.Godzina> {
        val k = dzis.plusDays(i.toLong()).toString()
        return godziny.filter { g -> g.czas?.let { NocPogody.klucz(it) } == k }
    }
    val niebieski = KoloryMapy.niebieski
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(horizontal = 14.dp)) {
        dni.forEachIndexed { i, d ->
            val h = remember(godziny, i, dzis) { godzinyDnia(i) }
            val jest = otwarty == i
            Row(
                Modifier.fillMaxWidth()
                    .then(if (h.isEmpty()) Modifier else Modifier.clickable(role = Role.Button) { otwarty = if (jest) null else i })
                    .semantics(mergeDescendants = true) {
                        if (h.isNotEmpty()) stateDescription = tw("app.wx29.dayHint", "Pokazuje godziny tego dnia", "Shows this day's hours", "Показує години цього дня")
                    }
                    .padding(vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // opis pod nazwą dnia (w jednej linii był ucięty, jak poprawka 1ab6fc3 na iPhonie)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text(d.nazwa, color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                    BasicText(
                        d.opis, style = TextStyle(color = b.slaby, fontSize = 12.sp), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        autoSize = TextAutoSize.StepBased(minFontSize = 10.sp, maxFontSize = 12.sp, stepSize = 0.5.sp),
                    )
                }
                Spacer(Modifier.width(8.dp))
                IkonaPogodyStrony(d.ikona, false, 30.dp, opis = d.opis, temp = d.max)
                Text(if (d.opad > 0) "${d.opad}%" else " ", Modifier.width(42.dp), color = niebieski, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, textAlign = androidx.compose.ui.text.style.TextAlign.End)
                Text(NocPogody.stopnie(d.min), Modifier.width(48.dp), color = b.slaby, fontSize = 14.sp, textAlign = androidx.compose.ui.text.style.TextAlign.End)
                Text(NocPogody.stopnie(d.max), Modifier.width(48.dp), color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.Black, textAlign = androidx.compose.ui.text.style.TextAlign.End)
                Spacer(Modifier.width(6.dp))
                Icon(
                    Ikony.wDol, null, tint = b.slaby.copy(alpha = if (h.isEmpty()) 0f else 1f),
                    modifier = Modifier.size(11.dp).rotate(if (jest) 180f else 0f),
                )
            }
            AnimatedVisibility(jest, enter = fadeIn(tween(250)), exit = fadeOut(tween(250))) {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    h.forEach { g ->
                        val noc = NocPogody.f(g.czas ?: ZonedDateTime.now(Daty.strefa), slonce) >= 0.5
                        Column(Modifier.semantics(mergeDescendants = true) { }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(NapisyPogody.godzina(g.czas), color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            IkonaPogodyStrony(stanDzienny(g.stan).ifEmpty { "cloudy" }, noc, 28.dp)
                            Text(NocPogody.stopnie(g.temp), color = b.tekst, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            Text(g.szansaOpadu?.let { "$it%" } ?: " ", color = niebieski, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
            if (i < dni.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
        }
    }
    Text(
        tw(
            "app.wx29.daysNote", "Stuknięcie w dzień pokazuje jego godziny (najbliższe 48 godzin).",
            "Tap a day to see its hours (next 48 hours).", "Торкніться дня, щоб побачити його години (найближчі 48 годин).",
        ),
        color = b.slaby, fontSize = 12.sp,
    )
}

// endregion

// region Źródła danych i licencje (wiersz na dole każdej zakładki i arkusz)

@Composable
fun WierszZrodel() {
    val b = LocalBarwy.current
    var arkusz by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().kartaPogody(b).clickable(role = Role.Button) { arkusz = true }.padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            tw("app.wx29.sourcesRow", "Źródła danych i licencje", "Data sources and licences", "Джерела даних і ліцензії"), Modifier.weight(1f),
            color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
        )
        Icon(Ikony.dalej, null, tint = b.slaby, modifier = Modifier.size(15.dp))
    }
    if (arkusz) ArkuszZrodel { arkusz = false }
}

const val ADRES_ZRODEL = "https://pogoda.tvml.pl/zrodla-danych"

@Composable
fun ArkuszZrodel(zamknij: () -> Unit) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val wiersze = listOf(
        tw("app.wx29.srcMeasure", "Pomiary", "Measurements", "Вимірювання") to
            tw("app.wx29.srcMeasureV", "stacje TVML w Lesznie i powiecie", "TVML stations in Leszno and the county", "станції TVML у Лешні та повіті"),
        tw("app.wx29.srcWarn", "Ostrzeżenia", "Warnings", "Попередження") to
            tw("app.wx29.srcWarnV", "IMGW-PIB, stacja synoptyczna Leszno", "IMGW-PIB, Leszno synoptic station", "IMGW-PIB, синоптична станція Лешно"),
        tw("app.wx29.srcFc", "Prognozy", "Forecasts", "Прогнози") to
            tw(
                "app.wx29.srcFcV", "Meteo TVML (modele DWD, ECMWF, NOAA) i Kasia, meteorolog TVML",
                "Meteo TVML (DWD, ECMWF, NOAA models) and Kasia, TVML meteorologist", "Meteo TVML (моделі DWD, ECMWF, NOAA) і Кася, метеоролог TVML",
            ),
        tw("app.wx29.srcMap", "Mapa gmin", "Municipality map", "Мапа гмін") to "© OpenStreetMap (ODbL), PRG GUGiK",
    )
    Arkusz(tw("app.wx.tabSources", "Źródła danych", "Data sources", "Джерела даних"), zamknij, przycisk = tw("app.wx29.done", "Gotowe", "Done", "Готово")) {
        Column(Modifier.padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(Modifier.fillMaxWidth().kartaPogody(b).padding(horizontal = 14.dp)) {
                wiersze.forEachIndexed { i, (n, w) ->
                    Column(Modifier.fillMaxWidth().padding(vertical = 10.dp).semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(n, color = b.slaby, fontSize = 12.sp)
                        Text(w, color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    }
                    if (i < wiersze.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
                }
            }
            Box(
                Modifier.fillMaxWidth().heightIn(min = 46.dp).clip(RoundedCornerShape(12.dp)).border(1.dp, b.ramka, RoundedCornerShape(12.dp))
                    .clickable(role = Role.Button) { otworzStrone(kontekst, ADRES_ZRODEL) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    tw("app.wx29.licences", "Licencje i pełne podpisy źródeł", "Licences and full source credits", "Ліцензії та повні підписи джерел"),
                    color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
                )
            }
        }
    }
}

/** Krótki link „Źródło: IMGW-PIB” do pełnego podpisu z regulaminu IMGW (pogoda.tvml.pl/zrodla-danych#imgw). */
@Composable
fun LinkIMGW(modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    Text(
        tw("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", "s" to "IMGW-PIB"),
        modifier.clip(RoundedCornerShape(6.dp)).clickable(role = Role.Button) { otworzStrone(kontekst, "$ADRES_ZRODEL#imgw") }.padding(vertical = 2.dp),
        color = b.link, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, textDecoration = TextDecoration.Underline,
    )
}

// endregion

// region Mapa: oś czasu (Teraz + godziny z serwera)

class OsCzasuMapy(mapa: SzczegolyPogody.Mapa, leszno: SzczegolyPogody.Obszar?) {
    /** liczba pozycji: 1 = tylko „Teraz” (serwer jeszcze bez map.areas[].hourly48) */
    val n: Int
    val czasy: List<ZonedDateTime>
    val slonce: Map<String, Pair<String, String>> = leszno?.slonce.orEmpty()
    /** noc 0…1 dla każdej godziny (pasek pod mapą) */
    val noce: List<Double>
    /** „Teraz · pomiar 11:00”, „Dziś · 16:00”, „Jutro · 2:00” */
    val etykiety: List<String>
    /** podpisy pod paskiem: indeks i nazwa dnia */
    val dni: List<Pair<Int, String>>
    val polnoce: Set<Int>

    init {
        val zDanymi = mapa.obszary.filter { !it.brakDanych }
        val ile = zDanymi.minOfOrNull { it.godziny.size } ?: 0
        val g = leszno?.godziny.orEmpty()
        n = if (ile >= 2 && g.size >= ile) ile else 1
        val c = mutableListOf(leszno?.pomiar ?: ZonedDateTime.now(Daty.strefa))
        for (k in 1 until n) c += g[k].czas ?: c[k - 1].plusHours(1)
        czasy = c
        noce = c.map { NocPogody.f(it, slonce) }
        etykiety = c.mapIndexed { k, d ->
            if (k == 0) tw("app.wx29.nowMeasured", "Teraz · pomiar {t}", "Now · measured {t}", "Зараз · вимір {t}", "t" to NapisyPogody.godzina(d))
            else NocPogody.dzienKrotko(d) + " · " + NapisyPogody.godzina(d)
        }
        val p = mutableSetOf<Int>()
        val d = mutableListOf(0 to tw("app.wx29.now", "Teraz", "Now", "Зараз"))
        for (k in 1 until max(n, 1)) {
            if (NocPogody.wLesznie(c[k]).hour != 0) continue
            p += k
            if (k - d.last().first >= 6) d += k to NocPogody.dzienKrotko(c[k]) else d[d.size - 1] = k to NocPogody.dzienKrotko(c[k])
        }
        polnoce = p
        dni = d
    }

    fun czas(x: Double): ZonedDateTime {
        val a = floor(x).toInt().coerceIn(0, n - 1)
        val b = min(a + 1, n - 1)
        val fr = max(0.0, x - a)
        val s = ChronoUnit.SECONDS.between(czasy[a], czasy[b])
        return czasy[a].plusSeconds((s * fr).toLong())
    }

    fun noc(x: Double): Double = NocPogody.f(czas(x), slonce)

    /** „Dzień · zachód 15:42”, „Zmierzch · zachód 15:42”, „Noc · wschód 07:52”, „Świt · wschód 07:52” */
    fun pora(x: Double): String {
        val d = czas(x)
        val f = NocPogody.f(d, slonce)
        val (w, z) = NocPogody.slonce(d, slonce)
        val m = NocPogody.minutaDnia(d)
        val wschod = tw("app.wx29.sunrise", "wschód", "sunrise", "схід")
        val zachod = tw("app.wx29.sunset", "zachód", "sunset", "захід")
        if (f <= 0.02) return tw("app.wx29.day", "Dzień", "Day", "День") + " · " + zachod + " " + NocPogody.hm(z)
        if (f >= 0.98) {
            val nastepny = if (m > z) NocPogody.slonce(d.plusDays(1), slonce).first else w
            return tw("app.wx29.night", "Noc", "Night", "Ніч") + " · " + wschod + " " + NocPogody.hm(nastepny)
        }
        if (m < (w + z) / 2.0) return tw("app.wx29.dawn", "Świt", "Dawn", "Світанок") + " · " + wschod + " " + NocPogody.hm(w)
        return tw("app.wx29.dusk", "Zmierzch", "Dusk", "Сутінки") + " · " + zachod + " " + NocPogody.hm(z)
    }
}

// endregion

// region Mapa: żywa mapa gmin z dymkami, godzina po godzinie

private const val WYS_DYMKA = 94
private const val ODSTEP_DYMKA = 18
private const val POWIAT_29 = "3013"

/**
 * Stan bez wariantu nocnego (noc liczy NocPogody): „clear-night” → „clear”, „cloudy-night” → „cloudy”,
 * ale „partly-night” → „partly-cloudy” (samo odcięcie dawało „partly”, którego nie ma w zestawie ikon,
 * i nocą z chmurami rysował się czysty księżyc). 1:1 z iOS.
 */
fun stanDzienny(stan: String): String = if (stan == "partly-night") "partly-cloudy" else stan.replace("-night", "")

/** pozycja 0 = pomiar teraz, dalej godziny z serwera (hourly48[k]) */
class WartosciGodziny(
    val temp: Double?, val odcz: Double?, val wiatr: Double?, val porywy: Double?, val opad: Double?, val szansa: Int?, val stan: String, val opis: String,
)

fun wartosciGminy(o: SzczegolyPogody.Obszar, k: Int): WartosciGodziny {
    if (k > 0 && k < o.godziny.size) {
        val g = o.godziny[k]
        return WartosciGodziny(g.temp, g.odczuwalna, g.wiatr, g.porywy, g.opadMm, g.szansaOpadu, stanDzienny(g.stan), g.opis)
    }
    return WartosciGodziny(o.temp, o.odczuwalna, o.wiatr, o.porywy, o.natezenie, o.godziny.firstOrNull()?.szansaOpadu, stanDzienny(o.stan), o.opis)
}

/**
 * Każda gmina ma dymek (nazwa, ruchoma ikona, liczba) z kreską do punktu na mapie: 4 dymki nad mapą i 4 pod nią.
 * „Odtwórz” przechodzi przez 48 godzin (Wolno 3 s, Średnio 2 s, Szybko 1 s na godzinę), liczby i kolory płynnie,
 * o zmierzchu mapa ciemnieje powoli (noc według prawdziwego wschodu i zachodu). Godziny dla gmin z serwera TVML
 * (map.areas[].hourly48); bez nich mapa pokazuje „Teraz”, bez odtwarzania.
 */
@Composable
fun MapaZywa(m: Magazyn, mapa: SzczegolyPogody.Mapa, wygenerowano: ZonedDateTime?, szeroki: Boolean) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val widok = LocalView.current
    val os = remember(mapa) { OsCzasuMapy(mapa, mapa.obszary.firstOrNull { it.terc == mapa.domyslny } ?: mapa.obszary.firstOrNull()) }
    val ustawienia = remember { kontekst.getSharedPreferences("tvml", android.content.Context.MODE_PRIVATE) }
    var warstwa by remember { mutableStateOf("temp") }
    var wybrany by remember { mutableStateOf<String?>(null) }
    // zrzuty w CI: --es mapaPozycja 5 (godzina na pasku)
    var p by remember { mutableDoubleStateOf(m.mapaPozycjaTestowa.coerceIn(0.0, (os.n - 1).toDouble())) }
    var gra by remember { mutableStateOf(false) }
    var startGry by remember { mutableDoubleStateOf(0.0) }
    var startP by remember { mutableDoubleStateOf(0.0) }
    var teraz by remember { mutableDoubleStateOf(System.nanoTime() / 1e9) }
    var tempo by remember { mutableStateOf(ustawienia.getString("tvml-tempo-mapy-godz", "srednio") ?: "srednio") }
    val bezRuchu = !ValueAnimator.areAnimatorsEnabled()

    class Warstwa(val id: String, val godzinowa: Boolean, val nazwa: String)
    val warstwy = listOf(
        Warstwa("temp", true, tw("app.wx29.lTemp", "Temperatura", "Temperature", "Температура")),
        Warstwa("feels", true, tw("app.wx29.lFeels", "Odczuwalna", "Feels like", "Відчувається")),
        Warstwa("wind", true, tw("app.wx29.lWind", "Wiatr", "Wind", "Вітер")),
        Warstwa("precip", true, tw("app.wx29.lPrecip", "Opad", "Precipitation", "Опади")),
        Warstwa("tomorrow", false, tw("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра")),
        Warstwa("warnings", false, tw("app.wx29.lWarn", "Ostrzeżenia", "Warnings", "Попередження")),
    )
    val godzinowa = os.n > 1 && warstwy.firstOrNull { it.id == warstwa }?.godzinowa == true
    fun sekundy(t: String) = when (t) { "wolno" -> 3.0; "szybko" -> 1.0; else -> 2.0 }
    fun pozycja(): Double {
        if (!godzinowa) return 0.0
        if (!gra) return p.coerceIn(0.0, (os.n - 1).toDouble())
        val x = min((os.n - 1).toDouble(), startP + (teraz - startGry) / sekundy(tempo))
        return if (bezRuchu) floor(x) else x
    }
    fun stoj() {
        if (!gra) return
        p = Math.round(pozycja()).toDouble()
        gra = false
    }
    fun graj() {
        if (p >= os.n - 1 - 0.01) p = 0.0
        startP = Math.round(p).toDouble()
        p = startP
        startGry = System.nanoTime() / 1e9
        teraz = startGry
        gra = true
    }
    // klatka po klatce w czasie odtwarzania; na końcu stop
    LaunchedEffect(gra) {
        while (gra) {
            withFrameNanos { }
            teraz = System.nanoTime() / 1e9
            if (startP + (teraz - startGry) / sekundy(tempo) >= os.n - 1) {
                gra = false
                p = (os.n - 1).toDouble()
            }
        }
    }
    LaunchedEffect(warstwa) { if (!godzinowa) { stoj(); p = 0.0 } }
    DisposableEffect(Unit) { onDispose { gra = false } }
    LaunchedEffect(wybrany) { if (wybrany != null) widok.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) }

    val obszarWybrany = mapa.obszary.firstOrNull { it.terc == (wybrany ?: mapa.domyslny) } ?: mapa.obszary.firstOrNull()

    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Naglowek(tw("app.wx.mapTitle", "Pogoda w Lesznie i gminach powiatu", "Weather in Leszno and the county", "Погода в Лешні та гмінах повіту"))
            if (wygenerowano != null) {
                Text(tw("app.wx.updated", "Aktualizacja: {t}", "Updated: {t}", "Оновлено: {t}", "t" to NapisyPogody.godzina(wygenerowano)), color = b.slaby, fontSize = 12.sp)
            }
        }
        KaruzelaPozioma(odstepElementow = 8.dp) {
            warstwy.forEach { w ->
                key(w.id) {
                    val jest = warstwa == w.id
                    Box(
                        Modifier.heightIn(min = 38.dp).clip(CircleShape).background(if (jest) b.tekst else b.karta)
                            .border(1.dp, if (jest) Color.Transparent else b.ramka, CircleShape)
                            .clickable(role = Role.Tab) { warstwa = w.id }.semantics { selected = jest }.padding(horizontal = 14.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(w.nazwa, color = if (jest) b.karta else b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
        val geo = m.geometriaGmin
        if (geo == null) {
            // bez obrysów gmin: dotychczasowa mapa (lista obszarów)
            MapaGmin(m, mapa, wygenerowano, szeroki)
            return@Column
        }
        val x = pozycja()
        val k = Math.round(x).toInt().coerceIn(0, os.n - 1)
        KartaMapyZywej(m, mapa, geo, os, warstwa, godzinowa, x, k, obszarWybrany?.terc) { wybrany = it }
        if (godzinowa) {
            SterowanieMapy(m, gra, tempo, graj = { if (gra) stoj() else graj() }) { t ->
                if (gra) {
                    // dalej z tego samego miejsca, w nowym tempie
                    val teraz2 = System.nanoTime() / 1e9
                    startP = min((os.n - 1).toDouble(), startP + (teraz2 - startGry) / sekundy(tempo))
                    startGry = teraz2
                }
                tempo = t
                ustawienia.edit { putString("tvml-tempo-mapy-godz", t) }
            }
        }
        KiedyNaMapie(if (godzinowa || warstwa != "tomorrow") os.etykiety[k] else tw("app.wx29.tomorrow", "Jutro", "Tomorrow", "Завтра"), os.pora(x), os.noc(x))
        if (godzinowa) {
            PasekGodzinMapy(m, os, x) { nowa, koniec ->
                stoj()
                p = if (koniec) Math.round(nowa).toDouble() else nowa
            }
        }
        LegendaMapy(warstwa)
        obszarWybrany?.let { KartaGminy(it, os, if (godzinowa) k else 0) }
    }
}

/** Wartość dymka płynnie między godzinami. */
private fun liczbaGminy(o: SzczegolyPogody.Obszar, os: OsCzasuMapy, x: Double, pole: (WartosciGodziny) -> Double?): Double? {
    val a = floor(x).toInt().coerceIn(0, os.n - 1)
    val b = min(a + 1, os.n - 1)
    val fr = x - a
    val va = pole(wartosciGminy(o, a))
    val vb = pole(wartosciGminy(o, b))
    if (va == null) return vb
    if (vb == null || fr <= 0.001) return va
    return va + (vb - va) * fr
}

private fun kolorGminy(o: SzczegolyPogody.Obszar, os: OsCzasuMapy, warstwa: String, x: Double): Color {
    if (o.brakDanych && warstwa != "warnings") return kolor(0xc9d1dc)
    return when (warstwa) {
        "feels" -> KoloryMapy.kTemp(liczbaGminy(o, os, x) { it.odcz })
        "wind" -> KoloryMapy.progi(liczbaGminy(o, os, x) { it.porywy }, KoloryMapy.WIATR_P, KoloryMapy.WIATR_K)
        "precip" -> KoloryMapy.progi(liczbaGminy(o, os, x) { it.opad }, KoloryMapy.OPAD_P, KoloryMapy.OPAD_K)
        "tomorrow" -> o.kolory["tomorrow"] ?: KoloryMapy.kTemp(o.jutroMax)
        "warnings" -> kolor(KoloryMapy.STOPNIE[o.stopienOstrzezenia.coerceIn(0, 3)])
        else -> KoloryMapy.kTemp(liczbaGminy(o, os, x) { it.temp })
    }
}

private fun tekstGminy(o: SzczegolyPogody.Obszar, os: OsCzasuMapy, warstwa: String, x: Double): Pair<String, String> {
    if (o.brakDanych && warstwa != "warnings") return "–" to ""
    return when (warstwa) {
        "feels" -> NocPogody.stopnie(liczbaGminy(o, os, x) { it.odcz }) to ""
        "wind" -> NapisyPogody.liczba(liczbaGminy(o, os, x) { it.wiatr }, 0) to "/" + NapisyPogody.liczba(liczbaGminy(o, os, x) { it.porywy }, 0)
        "precip" -> NapisyPogody.liczba(liczbaGminy(o, os, x) { it.opad }, 1) to " mm"
        "tomorrow" -> NapisyPogody.liczba(o.jutroMin, 0) + "/" + NapisyPogody.liczba(o.jutroMax, 0) to "°"
        "warnings" -> if (o.stopienOstrzezenia > 0) o.stopienOstrzezenia.toString() to " " + tw("app.wx29.lvl", "st.", "lvl", "рів.") else "–" to ""
        else -> NocPogody.stopnie(liczbaGminy(o, os, x) { it.temp }) to ""
    }
}

/** 13 gwiazdek nocą (x, y względem karty, średnica, jasność) */
private val GWIAZDY = listOf(
    floatArrayOf(0.05f, 0.30f, 2f, 0.9f), floatArrayOf(0.16f, 0.26f, 1.5f, 0.7f), floatArrayOf(0.30f, 0.31f, 2f, 0.8f), floatArrayOf(0.46f, 0.27f, 1.5f, 0.6f),
    floatArrayOf(0.61f, 0.30f, 2f, 0.9f), floatArrayOf(0.76f, 0.26f, 1.5f, 0.7f), floatArrayOf(0.93f, 0.31f, 2f, 0.8f), floatArrayOf(0.04f, 0.55f, 1.5f, 0.6f),
    floatArrayOf(0.95f, 0.52f, 2f, 0.8f), floatArrayOf(0.09f, 0.71f, 1.5f, 0.7f), floatArrayOf(0.33f, 0.73f, 2f, 0.8f), floatArrayOf(0.58f, 0.72f, 1.5f, 0.7f),
    floatArrayOf(0.81f, 0.73f, 2f, 0.9f),
)

/** Karta z mapą gmin: 4 dymki nad mapą, mapa, 4 dymki pod nią, kreski do środków gmin; noc płynnie według [os]. */
@Composable
private fun KartaMapyZywej(
    m: Magazyn, mapa: SzczegolyPogody.Mapa, geo: GeometriaGmin, os: OsCzasuMapy, warstwa: String, godzinowa: Boolean,
    x: Double, k: Int, wybranyT: String?, wybierz: (String) -> Unit,
) {
    val ciemny = LocalCiemny.current
    val f = os.noc(x)
    val akcentM = m.motyw.akcent.w(ciemny)
    val akcent = if (f >= 0.5) kolor(0xff8f9b) else akcentM
    // podział na rzędy: 8 gmin według y środka, górna połowa nad mapą, dolna pod nią, w rzędzie według x
    val (gora, dol) = remember(mapa, geo) {
        val lista = mapa.obszary.filter { geo.ksztalty[it.terc] != null }
        fun srodek(o: SzczegolyPogody.Obszar) = geo.srodki[o.terc] ?: GeometriaGmin.ramka(geo.ksztalty[o.terc]!!).center
        val wg = lista.sortedBy { srodek(it).y }
        val pol = (wg.size + 1) / 2
        wg.take(pol).sortedBy { srodek(it).x } to wg.drop(pol).sortedBy { srodek(it).x }
    }
    val tlo = KoloryMapy.trzy(if (ciemny) 0x1b2640L else 0xffffffL, 0x6e6487, 0x141d36, f)
    val ramka = KoloryMapy.trzy(if (ciemny) 0x2b3a5cL else 0xdde3edL, 0x5d5577, 0x2b3760, f)
    BoxWithConstraints(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(tlo).border(1.dp, ramka, RoundedCornerShape(16.dp)).padding(5.dp)) {
        val w = maxWidth
        val wysMapy = w * (geo.wysokosc / geo.szerokosc)
        val wys = (2 * WYS_DYMKA + 2 * ODSTEP_DYMKA).dp + wysMapy
        val gestosc = LocalDensity.current.density
        val opis = mapa.obszary.joinToString(", ") { o -> o.nazwa + " " + tekstGminy(o, os, warstwa, x).let { it.first + it.second } }
        // ścieżki gmin w pikselach liczone raz na rozmiar
        val sciezki = remember(geo, w, gestosc) {
            val szer = w.value * gestosc
            val wm = wysMapy.value * gestosc
            val s = min(szer / geo.szerokosc, wm / geo.wysokosc)
            val tx = (szer - geo.szerokosc * s) / 2
            val ty = (WYS_DYMKA + ODSTEP_DYMKA) * gestosc + (wm - geo.wysokosc * s) / 2
            fun naEkran(p: Offset) = Offset(tx + p.x * s, ty + p.y * s)
            val sc = geo.ksztalty.mapValues { (_, kk) ->
                Path().apply { for (wiel in kk) { wiel.forEachIndexed { i, p -> val e = naEkran(p); if (i == 0) moveTo(e.x, e.y) else lineTo(e.x, e.y) }; close() } }
            }
            val pkt = geo.ksztalty.mapValues { (t, kk) -> geo.srodki[t]?.let(::naEkran) ?: naEkran(GeometriaGmin.ramka(kk).center) }
            Triple(sc, pkt, Triple(s, tx, ty))
        }
        Canvas(
            Modifier.fillMaxWidth().height(wys).clearAndSetSemantics { contentDescription = opis }
                .pointerInput(geo, mapa, sciezki) {
                    detectTapGestures { e ->
                        val (s, tx, ty) = sciezki.third
                        val pg = Offset((e.x - tx) / s, (e.y - ty) / s)
                        // od najmniejszego obszaru (Leszno leży w środku gmin)
                        mapa.obszary.mapNotNull { o ->
                            val kk = geo.ksztalty[o.terc] ?: return@mapNotNull null
                            if (!GeometriaGmin.zawiera(kk, pg)) null else o.terc to GeometriaGmin.ramka(kk).let { it.width * it.height }
                        }.minByOrNull { it.second }?.let { wybierz(it.first) }
                    }
                },
        ) {
            if (f > 0.01) {
                for (g in GWIAZDY) {
                    drawCircle(kolor(0xffe7a3).copy(alpha = (f * g[3]).toFloat().coerceIn(0f, 1f)), g[2].dp.toPx() / 2, Offset(g[0] * size.width + g[2].dp.toPx() / 2, g[1] * size.height + g[2].dp.toPx() / 2))
                }
            }
            val obrys = KoloryMapy.mieszaj(0xffffff, 0x3a4670, f)
            for (o in mapa.obszary) {
                val pth = sciezki.first[o.terc] ?: continue
                drawPath(pth, kolorGminy(o, os, warstwa, x))
                if (f > 0.01) drawPath(pth, Color.Black.copy(alpha = (0.22 * f).toFloat()))
                drawPath(pth, obrys, style = Stroke(1.dp.toPx()))
            }
            sciezki.first[POWIAT_29]?.let { drawPath(it, KoloryMapy.mieszaj(0x4f5a6e, 0xc3cde6, f).copy(alpha = 0.6f), style = Stroke(1.5.dp.toPx())) }
            // kreski od dymków do punktów na mapie
            val kreska = KoloryMapy.mieszaj(0x0b1830, 0xffffff, f).copy(alpha = 0.35f)
            val kropka = KoloryMapy.mieszaj(0x0b1830, 0xffffff, f)
            fun kresl(lista: List<SzczegolyPogody.Obszar>, y: Float) {
                val kol = size.width / max(lista.size, 1)
                lista.forEachIndexed { i, o ->
                    val cel = sciezki.second[o.terc] ?: return@forEachIndexed
                    val jest = o.terc == wybranyT
                    drawLine(if (jest) akcent else kreska, Offset((i + 0.5f) * kol, y), cel, if (jest) 2.dp.toPx() else 1.2.dp.toPx())
                    drawCircle(if (jest) akcent else kropka, 3.dp.toPx(), cel)
                }
            }
            kresl(gora, WYS_DYMKA.dp.toPx())
            kresl(dol, size.height - WYS_DYMKA.dp.toPx())
            wybranyT?.let { t -> sciezki.first[t]?.let { drawPath(it, akcent, style = Stroke(2.5.dp.toPx())) } }
        }
        Column(Modifier.fillMaxWidth().height(wys)) {
            // stacja w Lesznie podaje pomiar bez stanu nieba: ikona z pogody „teraz” (ta sama co na scenie),
            // inaczej z pierwszej godziny, na końcu „cloudy” (jak stanZapas na iPhonie, 1ab6fc3)
            val ikonaTeraz = m.pogoda?.ikona.orEmpty()
            val zapas: (SzczegolyPogody.Obszar) -> String = { o ->
                if (o.terc == mapa.domyslny && ikonaTeraz.isNotEmpty()) ikonaTeraz
                else o.godziny.firstOrNull()?.stan?.takeIf { it.isNotEmpty() }?.let(::stanDzienny) ?: "cloudy"
            }
            RzadDymkow(gora, os, warstwa, godzinowa, x, k, f, wybranyT, akcentM, zapas, wybierz)
            Spacer(Modifier.weight(1f))
            RzadDymkow(dol, os, warstwa, godzinowa, x, k, f, wybranyT, akcentM, zapas, wybierz)
        }
    }
}

@Composable
private fun RzadDymkow(
    lista: List<SzczegolyPogody.Obszar>, os: OsCzasuMapy, warstwa: String, godzinowa: Boolean, x: Double, k: Int, f: Double,
    wybranyT: String?, akcent: Color, zapas: (SzczegolyPogody.Obszar) -> String, wybierz: (String) -> Unit,
) {
    Row(Modifier.fillMaxWidth().height(WYS_DYMKA.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        lista.forEach { o ->
            key(o.terc) {
                val t = tekstGminy(o, os, warstwa, x)
                val v = wartosciGminy(o, if (godzinowa) k else 0)
                val noc = (if (godzinowa) os.noce[k] else os.noce[0]) >= 0.5
                val opisO = NocPogody.opis(v.opis, noc)
                val jest = o.terc == wybranyT
                DymekGminy(
                    o.nazwa, t.first, t.second, v.stan.ifEmpty { zapas(o) }, noc, jest, f, LocalCiemny.current, akcent,
                    Modifier.weight(1f).fillMaxSize().clickable(role = Role.Button) { wybierz(o.terc) }
                        .clearAndSetSemantics { contentDescription = o.nazwa + ", " + t.first + t.second + ", " + opisO; selected = jest; role = Role.Button },
                )
            }
        }
    }
}

/** Dymek gminy: nazwa, ruchoma ikona pogody, liczba. Kolory dnia, zmierzchu i nocy płynnie ([f]). */
@Composable
fun DymekGminy(
    nazwa: String, wartosc: String, jednostka: String, stan: String, noc: Boolean, wybrany: Boolean, f: Double, ciemnyTryb: Boolean,
    akcent: Color, modifier: Modifier = Modifier,
) {
    val jasny = f >= 0.5 || ciemnyTryb
    val kNazwa by animateColorAsState(if (jasny) kolor(0xc3cde6) else kolor(0x3d4758), tween(400), label = "nazwa")
    val kWartosc by animateColorAsState(if (jasny) Color.White else kolor(0x0b1830), tween(400), label = "wartosc")
    val kJedn by animateColorAsState(if (jasny) kolor(0xaab6d3) else kolor(0x4f5a6e), tween(400), label = "jednostka")
    val ksztalt = RoundedCornerShape(12.dp)
    Column(
        modifier.clip(ksztalt).background(KoloryMapy.trzy(if (ciemnyTryb) 0x22304aL else 0xffffffL, 0x7f7396, 0x1f2a4b, f))
            .border(
                if (wybrany) 2.dp else 1.dp,
                if (wybrany) (if (f >= 0.5) kolor(0xff8f9b) else akcent) else KoloryMapy.trzy(if (ciemnyTryb) 0x34426eL else 0xdde3edL, 0x8e84a6, 0x34426e, f),
                ksztalt,
            )
            .padding(horizontal = 2.dp, vertical = 5.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(1.dp, Alignment.CenterVertically),
    ) {
        BasicText(
            nazwa, style = TextStyle(color = kNazwa, fontSize = 12.sp, fontWeight = FontWeight.SemiBold), maxLines = 1,
            autoSize = TextAutoSize.StepBased(minFontSize = 8.sp, maxFontSize = 12.sp, stepSize = 0.5.sp),
        )
        // nowa ikona przy zmianie stanu przenika się ze starą (0,35 s)
        Crossfade(stan + if (noc) "-n" else "-d", Modifier.size(38.dp), animationSpec = tween(350), label = "ikona") { klucz ->
            IkonaRuchoma(klucz.substringBeforeLast("-"), klucz.endsWith("-n"), 38.dp)
        }
        Row(verticalAlignment = Alignment.Bottom) {
            BasicText(
                wartosc, Modifier.alignByBaseline(), style = TextStyle(color = kWartosc, fontSize = 18.sp, fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum"), maxLines = 1,
                autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 18.sp, stepSize = 0.5.sp),
            )
            if (jednostka.isNotEmpty()) {
                Text(jednostka, Modifier.alignByBaseline().padding(start = 1.dp), color = kJedn, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
    }
}

/** Przycisk ▶/❚❚ i tempo: Wolno 3 s, Średnio 2 s, Szybko 1 s na godzinę (zapamiętane). */
@Composable
private fun SterowanieMapy(m: Magazyn, gra: Boolean, tempo: String, graj: () -> Unit, zmienTempo: (String) -> Unit) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val tempa = listOf(
        "wolno" to tw("app.wx29.slow", "Wolno", "Slow", "Повільно"),
        "srednio" to tw("app.wx29.medium", "Średnio", "Medium", "Середньо"),
        "szybko" to tw("app.wx29.fast", "Szybko", "Fast", "Швидко"),
    )
    val opis = if (gra) tw("app.wx29.pause", "Zatrzymaj", "Pause", "Пауза") else tw("app.wx29.play", "Odtwórz godziny", "Play the hours", "Відтворити години")
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).background(m.motyw.akcent.w(ciemny)).clickable(role = Role.Button, onClick = graj)
                .clearAndSetSemantics { contentDescription = opis; role = Role.Button },
            contentAlignment = Alignment.Center,
        ) {
            Icon(if (gra) Ikony.pauza else Ikony.odtworz, null, tint = m.motyw.napisNaAkcencie.w(ciemny), modifier = Modifier.size(20.dp))
        }
        Row(Modifier.weight(1f).clip(CircleShape).background(b.karta).border(1.dp, b.ramka, CircleShape).padding(3.dp)) {
            tempa.forEach { (id, n) ->
                val jest = tempo == id
                Box(
                    Modifier.weight(1f).heightIn(min = 40.dp).clip(CircleShape).background(if (jest) b.tekst else Color.Transparent)
                        .clickable(role = Role.Tab) { zmienTempo(id) }.semantics { selected = jest },
                    contentAlignment = Alignment.Center,
                ) {
                    BasicText(
                        n, style = TextStyle(color = if (jest) b.karta else b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold), maxLines = 1,
                        autoSize = TextAutoSize.StepBased(minFontSize = 11.sp, maxFontSize = 15.sp, stepSize = 0.5.sp),
                    )
                }
            }
        }
    }
}

/** „Teraz · pomiar 11:00” i znaczek pory dnia („Dzień · zachód 15:42”). */
@Composable
private fun KiedyNaMapie(etykieta: String, pora: String, f: Double) {
    val b = LocalBarwy.current
    val noc = f >= 0.5
    val napis by animateColorAsState(if (noc) Color.White else kolor(0x3a2600), tween(400), label = "pora")
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        BasicText(
            etykieta, Modifier.weight(1f), style = TextStyle(color = b.tekst, fontSize = 18.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow), maxLines = 1,
            autoSize = TextAutoSize.StepBased(minFontSize = 13.sp, maxFontSize = 18.sp, stepSize = 0.5.sp),
        )
        Row(
            Modifier.clip(CircleShape).background(KoloryMapy.trzy(0xfff1c4, 0xe7b08f, 0x1f2a4b, f)).padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Icon(if (noc) Ikony.ksiezyc else Ikony.slonce, null, tint = napis, modifier = Modifier.size(13.dp))
            Text(pora, color = napis, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }
}

/** Pasek 48 godzin: komórka na godzinę w kolorze pory dnia, znacznik i przeciąganie palcem (puszczenie = najbliższa godzina). */
@Composable
private fun PasekGodzinMapy(m: Magazyn, os: OsCzasuMapy, x: Double, ustaw: (Double, Boolean) -> Unit) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val akcent = m.motyw.akcent.w(ciemny)
    val k = Math.round(x).toInt().coerceIn(0, os.n - 1)
    val etykieta = os.etykiety[k]
    val opis = tw("app.wx29.hourOnMap", "Godzina na mapie", "Hour on the map", "Година на мапі")
    Column(
        Modifier.fillMaxWidth().clearAndSetSemantics {
            contentDescription = opis
            stateDescription = etykieta
            progressBarRangeInfo = ProgressBarRangeInfo(k.toFloat(), 0f..(os.n - 1).toFloat(), max(0, os.n - 2))
            setProgress { v -> ustaw(v.toDouble().coerceIn(0.0, (os.n - 1).toDouble()), true); true }
        },
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        BoxWithConstraints(Modifier.fillMaxWidth().height(30.dp)) {
            val szer = constraints.maxWidth.toFloat()
            val kom = szer / os.n
            Canvas(
                Modifier.fillMaxWidth().padding(top = 4.dp).height(22.dp).clip(RoundedCornerShape(6.dp))
                    .pointerInput(os.n, kom) {
                        awaitEachGesture {
                            val d = awaitFirstDown()
                            ustaw((d.position.x / kom - 0.5).coerceIn(0.0, (os.n - 1).toDouble()), false)
                            var ostatnia = d.position.x
                            while (true) {
                                val e = awaitPointerEvent()
                                val zm = e.changes.firstOrNull { it.id == d.id } ?: break
                                if (!zm.pressed) break
                                ostatnia = zm.position.x
                                zm.consume()
                                ustaw((ostatnia / kom - 0.5).coerceIn(0.0, (os.n - 1).toDouble()), false)
                            }
                            ustaw((ostatnia / kom - 0.5).coerceIn(0.0, (os.n - 1).toDouble()), true)
                        }
                    },
            ) {
                for (i in 0 until os.n) {
                    val l = i * kom
                    drawRect(if (i == 0) akcent else KoloryMapy.trzy(0xf3d57c, 0xd9826a, 0x27335c, os.noce[i]), Offset(l, 0f), Size(kom + 0.6f, size.height))
                    if (i in os.polnoce) drawRect(Color.White, Offset(l, 0f), Size(1.5.dp.toPx(), size.height))
                }
            }
            val gestosc = LocalDensity.current.density
            Box(
                Modifier.offset { IntOffset(((x + 0.5) * kom - 4 * gestosc).roundToInt(), 0) }.size(8.dp, 30.dp)
                    .clip(RoundedCornerShape(3.dp)).background(Color.White).border(2.dp, kolor(0x0b1830), RoundedCornerShape(3.dp)),
            )
        }
        BoxWithConstraints(Modifier.fillMaxWidth().height(15.dp)) {
            val szer = maxWidth
            os.dni.forEach { (i, n) ->
                Text(
                    n, Modifier.offset(x = minOf(szer * (i.toFloat() / os.n), szer - 60.dp)),
                    color = b.slaby, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, softWrap = false,
                )
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LegendaMapy(warstwa: String) {
    val b = LocalBarwy.current
    val poz: List<Pair<Color, String>>
    val podpis: String
    when (warstwa) {
        "wind" -> {
            poz = (listOf(0.0) + KoloryMapy.WIATR_P).zip(KoloryMapy.WIATR_K).map { (v, k) -> kolor(k) to NapisyPogody.liczba(v, 0) }
            podpis = tw("app.wx29.legWind", "Wiatr i porywy, km/h. Kolor według porywów.", "Wind and gusts, km/h. Colour by gusts.", "Вітер і пориви, км/год. Колір за поривами.")
        }
        "precip" -> {
            poz = (listOf(0.0) + KoloryMapy.OPAD_P).zip(KoloryMapy.OPAD_K).map { (v, k) -> kolor(k) to NapisyPogody.liczba(v, if (v == Math.round(v).toDouble()) 0 else 1) }
            podpis = tw("app.wx29.legPrecip", "Opad w danej godzinie, mm. Teraz: natężenie, mm/h.", "Precipitation in the hour, mm. Now: rate, mm/h.", "Опади за годину, мм. Зараз: інтенсивність, мм/год.")
        }
        "warnings" -> {
            poz = KoloryMapy.STOPNIE.mapIndexed { i, k -> kolor(k) to if (i == 0) tw("app.wx29.none", "brak", "none", "немає") else i.toString() }
            podpis = tw("app.wx29.legWarn", "Ostrzeżenia IMGW, stopień.", "IMGW warnings, level.", "Попередження IMGW, рівень.")
        }
        else -> {
            poz = listOf(-10.0, -5.0, 0.0, 5.0, 10.0, 15.0).map { KoloryMapy.kTemp(it) to NapisyPogody.liczba(it, 0) + "°" }
            podpis = when (warstwa) {
                "feels" -> tw("app.wx29.legFeels", "Temperatura odczuwalna, °C.", "Feels-like temperature, °C.", "Відчутна температура, °C.")
                "tomorrow" -> tw("app.wx29.legTomorrow", "Jutro: najniższa i najwyższa temperatura, °C.", "Tomorrow: lowest and highest temperature, °C.", "Завтра: найнижча і найвища температура, °C.")
                else -> tw("app.wx29.legTemp", "Temperatura, °C.", "Temperature, °C.", "Температура, °C.")
            }
        }
    }
    Column(Modifier.semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            poz.forEach { (k, n) ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    Box(Modifier.size(14.dp, 10.dp).clip(RoundedCornerShape(3.dp)).background(k).border(1.dp, b.ramka, RoundedCornerShape(3.dp)))
                    Text(n, color = b.slaby, fontSize = 11.sp, maxLines = 1)
                }
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(podpis, color = b.slaby, fontSize = 12.sp)
            if (warstwa == "warnings") LinkIMGW()
        }
    }
}

/** Karta wybranej gminy pod legendą: nazwa, kiedy, źródło, temperatura, opis, odczuwalna, wiatr, opad, jutro. */
@Composable
private fun KartaGminy(o: SzczegolyPogody.Obszar, os: OsCzasuMapy, k: Int) {
    val b = LocalBarwy.current
    val v = wartosciGminy(o, k)
    val noc = os.noce[k.coerceIn(0, os.n - 1)] >= 0.5
    val zrodlo = if (k > 0) tw("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") else {
        val godz = o.pomiar?.let { " · " + NapisyPogody.godzina(it) } ?: ""
        when (o.zrodlo) {
            "stacja" -> tw("app.wx.fromStation", "pomiar: stacja w Lesznie", "measured: Leszno station", "вимірювання: станція в Лешні") + godz
            "imgw" -> tw("app.wx.fromImgw", "pomiar: IMGW", "measured: IMGW", "вимірювання: IMGW") + godz
            else -> tw("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") + godz
        }
    }
    val opad = if (k == 0) {
        var s = tw("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні") + " " + NapisyPogody.liczba(o.opadDzis, 1) + " mm"
        o.natezenie?.takeIf { it > 0 }?.let { s += ", " + NapisyPogody.liczba(it, 1) + " mm/h" }
        s
    } else {
        var s = NapisyPogody.liczba(v.opad, 1) + " mm"
        v.szansa?.let { s += " · " + tw("app.wx29.chance", "szansa opadu {n}%", "chance of precipitation {n}%", "ймовірність опадів {n}%", "n" to it.toString()) }
        s
    }
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(14.dp).semantics(mergeDescendants = true) { }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            Text(o.nazwa, Modifier.weight(1f).alignByBaseline(), color = b.tekst, fontSize = 20.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow)
            Text(os.etykiety[k.coerceIn(0, os.n - 1)], Modifier.alignByBaseline().padding(start = 6.dp), color = b.slaby, fontSize = 12.sp, maxLines = 1)
        }
        if (o.brakDanych) {
            Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        } else {
            Text(zrodlo, color = b.slaby, fontSize = 12.sp)
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(NocPogody.stopnie(v.temp) + "C", Modifier.alignByBaseline(), color = b.tekst, fontSize = 30.sp, fontWeight = FontWeight.Black)
                Text(NocPogody.opis(v.opis, noc), Modifier.alignByBaseline(), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
            SiatkaGminy(
                listOf(
                    tl("app.feelsLike", "Odczuwalna") to NocPogody.stopnie(v.odcz) + "C",
                    tw("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви") to NapisyPogody.liczba(v.wiatr, 0) + " / " + NapisyPogody.liczba(v.porywy, 0) + " km/h",
                    tw("app.wx29.lPrecip", "Opad", "Precipitation", "Опади") to opad,
                    tw("app.wx.tomorrow", "Jutro", "Tomorrow", "Завтра") to NapisyPogody.stopnie(o.jutroMin, 0) + " / " + NapisyPogody.stopnie(o.jutroMax, 0),
                ),
            )
            if (o.zrodlo == "imgw" && k == 0) LinkIMGW()
        }
    }
}

/** Etykieta → wartość jak Grid na iPhonie: kolumna etykiet tak szeroka jak najdłuższa, wartość może się zawinąć. */
@Composable
private fun SiatkaGminy(pary: List<Pair<String, String>>) {
    val b = LocalBarwy.current
    val pomiar = rememberTextMeasurer()
    val styl = TextStyle(fontSize = 13.sp)
    val gestosc = LocalDensity.current
    val szer = with(gestosc) { (pary.maxOfOrNull { pomiar.measure(it.first, styl).size.width } ?: 0).toDp() }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        pary.forEach { (e, w) ->
            Row(verticalAlignment = Alignment.Top) {
                Text(e, Modifier.width(szer + 2.dp), color = b.slaby, style = styl, maxLines = 1)
                Spacer(Modifier.width(16.dp))
                Text(w, Modifier.weight(1f), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            }
        }
    }
}

// endregion

/**
 * Napis na dole sceny (data i imieniny), jeden wiersz. Dół sceny w dzień jest jasny (śnieg, łąka), więc napis jest wtedy
 * ciemny z jasną poświatą; w nocy biały z ciemnym cieniem (Karol 12.12.2026: „jak jest jasne tło, teksty są ciemne, bo na
 * pogodzie nie widzę tego”).
 */
@Composable
fun NapisNaScenie(tekst: String, noc: Boolean, modifier: Modifier = Modifier) {
    val styl = if (noc) {
        TextStyle(color = Color.White, shadow = Shadow(Color.Black.copy(alpha = 0.75f), Offset(0f, 1f), 10f))
    } else {
        TextStyle(color = kolor(0x0b1830), shadow = Shadow(Color.White.copy(alpha = 0.9f), Offset(0f, 0f), 12f))
    }
    BasicText(
        tekst, modifier, style = styl.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
        maxLines = 1, autoSize = TextAutoSize.StepBased(minFontSize = 9.sp, maxFontSize = 13.sp, stepSize = 0.5.sp),
    )
}
