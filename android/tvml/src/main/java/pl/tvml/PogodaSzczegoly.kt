package pl.tvml

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/*
 * TVML 2.6 (API 1.13.0, Panel-TVML#367): zakładki pogody jak na pogoda.tvml.pl, natywnie (Karol 4.12.2026:
 * „w pogodzie brakuje nowych zakładek co są na stronie”, „Natywnie w aplikacji”). Dane z /api/v1/weather/details:
 * 48 godzin, słońce i księżyc, ostrzeżenia IMGW, stacje, mapa Leszna i 7 gmin, prognozy Kasi i źródła.
 * Włącza je config.features.weatherTabs (od 2.6, domyślnie wyłączone); bez niego albo bez danych ekran jak w 2.5.
 * 1:1 z PogodaSzczegoly.swift w TVML na iPhonie.
 */

// region napisy pl / en / uk

/**
 * Napisy zakładek pogody: wbudowane po polsku, angielsku i ukraińsku (1:1 od pierwszego dnia); gdy serwer doda ten sam
 * klucz w config.i18n, wygrywa serwer. Liczby z przecinkiem (pl, uk) albo kropką (en) i ze znakiem minus „−”.
 */
object NapisyPogody {
    fun t(klucz: String, pl: String, en: String, uk: String, vararg zamiany: Pair<String, String>): String {
        val j = Jezyk.biezacy
        var s = if (j == "pl") pl else Jezyk.tekst(klucz, pl).let { z -> if (z != pl) z else if (j == "uk") uk else en }
        for ((k, v) in zamiany) s = s.replace("{$k}", v)
        return s
    }

    val brakDanych: String get() = t("app.wx.noData", "brak danych", "no data", "немає даних")
    val poPolsku: String get() = t("app.wx.inPolish", "po polsku", "in Polish", "польською")

    /** Godzina w czasie Leszna (telefon może być w innej strefie). */
    fun godzina(d: ZonedDateTime?): String =
        d?.let { DateTimeFormatter.ofPattern("HH:mm").format(it.withZoneSameInstant(Daty.strefa)) } ?: "–"

    /** Data według wzoru dla języka (jak setLocalizedDateFormatFromTemplate na iPhonie), np. „EEEdMMM” → „pt., 4 gru”. */
    fun dzien(d: ZonedDateTime?, szablon: String = "EEEdMMM"): String {
        d ?: return ""
        val l = Jezyk.locale
        val f = android.icu.text.SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(l, szablon), l)
        f.timeZone = android.icu.util.TimeZone.getTimeZone("Europe/Warsaw")
        return f.format(java.util.Date.from(d.toInstant()))
    }

    fun dzienIGodzina(d: ZonedDateTime?): String = if (d == null) "" else dzien(d, "EEEdMMM") + ", " + godzina(d)

    fun data(s: String): ZonedDateTime? = if (s.isEmpty()) null else Daty.iso(s)

    /** „2026-12-04” → północ w Lesznie */
    fun dataDnia(s: String): ZonedDateTime? = runCatching { LocalDate.parse(s).atStartOfDay(Daty.strefa) }.getOrNull()

    /** Liczba z przecinkiem (pl, uk) albo kropką (en); null = „–”. */
    fun liczba(v: Double?, miejsca: Int = 1): String {
        v ?: return "–"
        val z = String.format(java.util.Locale.US, "%.${miejsca}f", v)
        // po zaokrągleniu do zera bez minusa: „0°”, nie „−0°” (np. −0,3 przy 0 miejscach)
        val s = if (z.startsWith("-") && z.none { it in '1'..'9' }) z.drop(1) else z
        return (if (Jezyk.biezacy == "en") s else s.replace('.', ',')).replace("-", "−")
    }

    fun stopnie(v: Double?, miejsca: Int = 1): String = if (v == null) "–" else liczba(v, miejsca) + "°"

    /** „1,0°C”, a bez danych samo „–” (nie „–C”). */
    fun stopnieC(v: Double?, miejsca: Int = 1): String = if (v == null) "–" else stopnie(v, miejsca) + "C"
}

internal fun tw(klucz: String, pl: String, en: String, uk: String, vararg zamiany: Pair<String, String>) =
    NapisyPogody.t(klucz, pl, en, uk, *zamiany)

/** Tekst po polsku przy innym języku aplikacji: TalkBack czyta go polskim głosem (jak w artykule). */
private fun poPolskuDlaCzytnika(t: String): AnnotatedString =
    if (Jezyk.biezacy != "pl") AnnotatedString(t, SpanStyle(localeList = LocaleList("pl-PL"))) else AnnotatedString(t)

// endregion

// region dane

class SzczegolyPogody private constructor(j: JSONObject) {
    class Godzina(
        val id: String, val czas: ZonedDateTime?, val temp: Double?, val odczuwalna: Double?, val opadMm: Double?,
        val szansaOpadu: Int?, val wiatr: Double?, val porywy: Double?, val stan: String, val opis: String,
    )

    class Slonce(val wschod: String, val zachod: String, val dlugoscMin: Int?, val zmianaJutroMin: Int?)
    class FazaKsiezyca(val typ: String, val nazwa: String, val kiedy: ZonedDateTime?)
    class Ksiezyc(val faza: Double, val oswietlenie: Double, val nazwa: String, val nastepne: List<FazaKsiezyca>)

    class Ostrzezenie(
        val id: String, val zdarzenie: String, val stopien: Int, val kolor: Color, val prawdopodobienstwo: Int?,
        val od: ZonedDateTime?, val doKiedy: ZonedDateTime?, val tekst: String, val zrodlo: String, val adres: String?,
        val przetlumaczone: Boolean,
    )

    class Stacja(
        val kod: String, val nazwa: String, val rodzaj: String, val miejsce: String, val podpis: String,
        val pomiar: ZonedDateTime?, val minutTemu: Int?, val brakDanych: Boolean, val temp: Double?, val odczuwalna: Double?,
        val punktRosy: Double?, val wilgotnosc: Double?, val cisnienie: Double?, val wiatr: Double?, val porywy: Double?,
        val kierunek: Double?, val opadDzien: Double?, val natezenie: Double?, val uv: Double?,
    )

    class Warstwa(val id: String, val nazwa: String, val jednostka: String, val progi: List<Double>, val kolory: List<Color>)

    class Obszar(
        val terc: String, val nazwa: String, val brakDanych: Boolean, val zrodlo: String, val pomiar: ZonedDateTime?,
        val temp: Double?, val odczuwalna: Double?, val wiatr: Double?, val porywy: Double?, val opadDzis: Double?,
        val opis: String, val stan: String, val jutroMin: Double?, val jutroMax: Double?, val stopienOstrzezenia: Int,
        /** warstwa → kolor wypełnienia z serwera (brak = szary „brak danych”) */
        val kolory: Map<String, Color>,
        /**
         * TVML 2.9: natężenie opadu teraz (mm/h), godziny dla gminy (map.areas[].hourly48, te same pola co hourly48;
         * pusto, dopóki serwer ich nie podaje) i wschód/zachód według dni (days[].date → sunrise, sunset)
         */
        val natezenie: Double? = null,
        val godziny: List<Godzina> = emptyList(),
        val slonce: Map<String, Pair<String, String>> = emptyMap(),
    )

    class Mapa(val geometria: String?, val wersjaGeometrii: String, val domyslny: String, val warstwy: List<Warstwa>, val obszary: List<Obszar>)

    class TekstPrognozy(
        val data: String, val rodzaj: String, val nazwaRodzaju: String, val tytul: String, val tekst: String,
        val autor: String, val opublikowano: ZonedDateTime?, val przetlumaczony: Boolean,
    ) { val id get() = rodzaj + data }

    class Nagranie(val id: String, val data: String, val tytul: String, val notka: String, val plik: String?, val youtube: String?, val miniatura: String?)
    class Zrodlo(val id: String, val nazwa: String, val adres: String?)

    val wygenerowano: ZonedDateTime? = NapisyPogody.data(j.s("generatedAt"))
    private val dost = j.o("available")
    val dostepneMapa = !dost.has("map") || dost.b("map")
    val dostepneOstrzezenia = !dost.has("warnings") || dost.b("warnings")
    val dostepneStacje = !dost.has("stations") || dost.b("stations")

    val godziny: List<Godzina> = godziny(j.lista("hourly48"))

    val slonce: Slonce? = j.o("sun").takeIf { it.length() > 0 }?.let { s ->
        Slonce(s.s("sunrise"), s.s("sunset"), s.d("dayLengthMin")?.toInt(), s.d("tomorrowChangeMin")?.toInt())
    }

    val ksiezyc: Ksiezyc? = j.o("moon").takeIf { it.ma("phase") }?.let { k ->
        Ksiezyc(
            k.d("phase") ?: 0.0, k.d("illumination") ?: 0.0, k.s("name"),
            k.lista("next").map { FazaKsiezyca(it.s("type"), it.s("name"), NapisyPogody.data(it.s("at"))) },
        )
    }

    val ostrzezenia: List<Ostrzezenie> = j.lista("warnings").mapIndexed { i, w ->
        Ostrzezenie(
            "$i-" + w.s("event") + w.s("from"), w.s("event"), w.i("level"), kolor(w.s("color").ifEmpty { "#ffd84d" }, kolor(0xffd84d)),
            w.d("probability")?.toInt(), NapisyPogody.data(w.s("from")), NapisyPogody.data(w.s("to")), w.s("text"),
            w.s("source").ifEmpty { "IMGW-PIB" }, w.s("url").ifEmpty { null }, w.b("translated"),
        )
    }

    val stacje: List<Stacja> = j.lista("stations").map { t ->
        Stacja(
            t.s("code"), t.s("name"), t.s("kind"), t.s("place"), t.s("credit"), NapisyPogody.data(t.s("observedAt")),
            t.d("ageMin")?.toInt(), t.b("noData"), t.d("temperature"), t.d("feelsLike"), t.d("dewPoint"), t.d("humidity"),
            t.d("pressure"), t.d("windKmh"), t.d("gustKmh"), t.d("windDir"), t.d("precipDayMm"), t.d("precipRateMmh"), t.d("uv"),
        )
    }

    val mapa: Mapa? = j.o("map").takeIf { it.length() > 0 }?.let { m ->
        val warstwy = m.lista("layers").map { w ->
            val progi = (w.optJSONArray("steps") ?: w.optJSONArray("stops"))?.let { a -> (0 until a.length()).mapNotNull { (a.opt(it) as? Number)?.toDouble() } }.orEmpty()
            val kolory = w.optJSONArray("colors")?.let { a -> (0 until a.length()).mapNotNull { (a.opt(it) as? String)?.let { h -> kolor(h) } } }.orEmpty()
            Warstwa(w.s("id"), w.s("name"), w.s("unit"), progi, kolory)
        }
        val obszary = m.lista("areas").map { a ->
            val kolory = mutableMapOf<String, Color>()
            val warstwyObszaru = a.o("layers")
            for (id in warstwyObszaru.keys()) {
                warstwyObszaru.optJSONObject(id)?.s("color")?.takeIf { it.isNotEmpty() }?.let { kolory[id] = kolor(it) }
            }
            Obszar(
                a.s("terc"), a.s("name"), a.b("noData"), a.s("source"), NapisyPogody.data(a.s("observedAt")), a.d("temperature"),
                a.d("feelsLike"), a.d("windKmh"), a.d("gustKmh"), a.d("precipTodayMm"),
                a.s("description").replace(" - Noc", "").replace(" - Dzień", ""), a.s("state"),
                a.o("tomorrow").d("min"), a.o("tomorrow").d("max"), a.i("warningLevel"), kolory,
                a.d("precipRateMmh"), godziny(a.lista("hourly48")),
                a.lista("days").filter { it.s("date").isNotEmpty() && it.s("sunrise").isNotEmpty() && it.s("sunset").isNotEmpty() }
                    .associate { it.s("date") to (it.s("sunrise") to it.s("sunset")) },
            )
        }
        // zrzuty w CI (--ez mapaGodzinyTest true): godziny gmin z godzin Leszna z małym przesunięciem, dopóki serwer
        // nie podaje map.areas[].hourly48 (tylko do sprawdzenia wyglądu odtwarzania; w aplikacji nigdy), jak na iPhonie
        val obszaryG = if (godzinyGminTestowe && obszary.all { it.godziny.isEmpty() }) {
            val wzor = godziny(j.lista("hourly48"))
            obszary.mapIndexed { i, o ->
                val d = (i % 5 - 2) * 0.4
                SzczegolyPogody.Obszar(
                    o.terc, o.nazwa, o.brakDanych, o.zrodlo, o.pomiar, o.temp, o.odczuwalna, o.wiatr, o.porywy, o.opadDzis, o.opis, o.stan,
                    o.jutroMin, o.jutroMax, o.stopienOstrzezenia, o.kolory, o.natezenie,
                    wzor.map { g -> Godzina(g.id, g.czas, g.temp?.plus(d), g.odczuwalna?.plus(d), g.opadMm, g.szansaOpadu, g.wiatr, g.porywy, g.stan, g.opis) },
                    o.slonce,
                )
            }
        } else obszary
        Mapa(m.s("geometryUrl").ifEmpty { null }, m.s("geometryVersion"), m.s("defaultArea"), warstwy, obszaryG)
    }

    val teksty: List<TekstPrognozy> = j.o("forecasts").o("texts").let { t -> listOf("current", "shortTerm", "longTerm").mapNotNull { t.optJSONObject(it) }.map { tekst(it) } }
    val nagrania: List<Nagranie> = j.o("forecasts").lista("videos").map { nagranie(it) }
    val zrodla: List<Zrodlo> = j.lista("sources").map { Zrodlo(it.s("id"), it.s("name"), it.s("url").ifEmpty { null }) }

    companion object {
        /** Do zrzutów w wersji debug (--ez mapaGodzinyTest true, jak -mapa-godziny-test na iPhonie). */
        @Volatile var godzinyGminTestowe = false

        fun godziny(lista: List<JSONObject>): List<Godzina> = lista.mapIndexed { i, g ->
            Godzina(
                "$i-" + g.s("time"), NapisyPogody.data(g.s("time")), g.d("temperature"), g.d("feelsLike"), g.d("precipMm"),
                g.d("precipChance")?.let { Math.round(it).toInt() }, g.d("windKmh"), g.d("gustKmh"), g.s("state"), g.s("description"),
            )
        }

        fun z(j: JSONObject): SzczegolyPogody? = if (!j.ma("hourly48") && !j.ma("map")) null else runCatching { SzczegolyPogody(j) }.getOrNull()

        fun tekst(x: JSONObject) = TekstPrognozy(
            x.s("date"), x.s("kind"), x.s("kindName"), x.s("title"), x.s("text"), x.s("author"),
            NapisyPogody.data(x.s("publishedAt")), x.b("translated"),
        )

        fun nagranie(x: JSONObject): Nagranie {
            val yt = x.s("youtubeId").takeIf { x.s("type") == "youtube" && it.isNotEmpty() }
            return Nagranie(
                x.s("id"), x.s("date"), x.s("title"), x.s("note"), x.s("url").takeIf { x.s("type") == "file" && it.isNotEmpty() }, yt,
                x.s("thumbnail").ifEmpty { null } ?: yt?.let { "https://i.ytimg.com/vi/$it/hqdefault.jpg" },
            )
        }
    }
}

/** Archiwum prognoz Kasi (/api/v1/weather/forecasts): miesiące z danymi i treści jednego miesiąca. */
class ArchiwumPrognoz(j: JSONObject) {
    data class Miesiac(val rok: Int, val miesiac: Int)

    val miesiace = j.lista("months").map { Miesiac(it.i("year"), it.i("month")) }.filter { it.rok > 0 && it.miesiac > 0 }
    val teksty = j.lista("texts").map { SzczegolyPogody.tekst(it) }
    val nagrania = j.lista("videos").map { SzczegolyPogody.nagranie(it) }
}

/**
 * Obrysy gmin (geometryUrl): ścieżki SVG z poleceniami M, L, Z w układzie w × h (wielokąty w tym układzie).
 * Pobierane raz na wersję. „3013” to obrys całego powiatu (bez wypełnienia).
 */
class GeometriaGmin(val szerokosc: Float, val wysokosc: Float, val ksztalty: Map<String, List<List<Offset>>>, val srodki: Map<String, Offset>) {
    companion object {
        /** Pobrana geometria według geometryVersion (na czas działania aplikacji). */
        val wPamieci = mutableMapOf<String, GeometriaGmin>()

        private val liczbaRe = Regex("""-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?""")
        private val elementRe = Regex("""[MLZmlz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?""")

        fun z(j: JSONObject): GeometriaGmin? {
            val w = (j.d("w") ?: 600.0).toFloat()
            val h = (j.d("h") ?: 350.0).toFloat()
            if (w <= 0f || h <= 0f) return null
            val k = mutableMapOf<String, List<List<Offset>>>()
            val sr = mutableMapOf<String, Offset>()
            for (o in j.lista("obszary")) {
                val d = o.s("d")
                k[o.s("terc")] = wielokaty(d)
                srodek(d)?.let { sr[o.s("terc")] = it }
            }
            if (k.isEmpty()) return null
            return GeometriaGmin(w, h, k, sr)
        }

        /** Środek ciężkości wielokąta z punktów ścieżki (wzór Gaussa na pole), jak na iPhonie. */
        fun srodek(d: String): Offset? {
            val l = liczbaRe.findAll(d).mapNotNull { it.value.toDoubleOrNull() }.toList()
            if (l.size < 6) return null
            val pkt = (0 until l.size / 2).map { l[2 * it] to l[2 * it + 1] }
            var a = 0.0
            var cx = 0.0
            var cy = 0.0
            for (n in pkt.indices) {
                val (x0, y0) = pkt[n]
                val (x1, y1) = pkt[(n + 1) % pkt.size]
                val c = x0 * y1 - x1 * y0
                a += c; cx += (x0 + x1) * c; cy += (y0 + y1) * c
            }
            if (abs(a) <= 0.0001) return null
            a /= 2
            return Offset((cx / (6 * a)).toFloat(), (cy / (6 * a)).toFloat())
        }

        /** Ścieżka SVG (M, L, Z) jako lista wielokątów. */
        fun wielokaty(d: String): List<List<Offset>> {
            val wynik = mutableListOf<MutableList<Offset>>()
            var biezacy: MutableList<Offset>? = null
            var x: Float? = null
            for (e in elementRe.findAll(d).map { it.value }) {
                when (e) {
                    "M", "m" -> { biezacy = mutableListOf<Offset>().also { wynik += it }; x = null }
                    "L", "l" -> x = null
                    "Z", "z" -> { biezacy = null; x = null }
                    else -> {
                        val v = e.toFloatOrNull() ?: continue
                        val px = x
                        if (px == null) x = v else {
                            (biezacy ?: mutableListOf<Offset>().also { wynik += it; biezacy = it }).add(Offset(px, v))
                            x = null
                        }
                    }
                }
            }
            return wynik.filter { it.size >= 3 }
        }

        /** Punkt w kształcie (reguła niezerowego nawinięcia, jak Path.contains na iPhonie). */
        fun zawiera(ksztalt: List<List<Offset>>, p: Offset): Boolean {
            var nawiniecie = 0
            for (w in ksztalt) {
                for (i in w.indices) {
                    val a = w[i]
                    val b = w[(i + 1) % w.size]
                    if (a.y <= p.y) {
                        if (b.y > p.y && (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y) > 0) nawiniecie++
                    } else if (b.y <= p.y && (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y) < 0) nawiniecie--
                }
            }
            return nawiniecie != 0
        }

        fun ramka(ksztalt: List<List<Offset>>): Rect {
            val pkt = ksztalt.flatten()
            if (pkt.isEmpty()) return Rect.Zero
            return Rect(pkt.minOf { it.x }, pkt.minOf { it.y }, pkt.maxOf { it.x }, pkt.maxOf { it.y })
        }
    }
}

/** Zakładki pogody: wyłącznik weatherTabs (od 2.6) albo --ez pogodaZakladki true (zrzuty i testy w wersji debug). */
val Magazyn.zakladkiPogody: Boolean get() = funkcjaJawna(Funkcje.ZAKLADKI_POGODY) || zakladkiPogodyTestowe

/** TVML 2.7: pasek ostrzeżeń IMGW na Starcie: wyłącznik homeWarnings (od 2.7) albo --ez ostrzezeniaStart true (zrzuty). */
val Magazyn.ostrzezeniaNaStarcie: Boolean get() = funkcjaJawna(Funkcje.OSTRZEZENIA_START) || ostrzezeniaStartTestowe

/**
 * Szczegóły pogody (/api/v1/weather/details) dla zakładek pogody (2.6) i paska ostrzeżeń na Starcie (2.7);
 * błąd albo oba wyłączniki wyłączone = ekrany jak w 2.5.
 */
suspend fun Magazyn.wczytajSzczegolyPogody() {
    if (!zakladkiPogody && !ostrzezeniaNaStarcie) { szczegolyPogody = null; return }
    var j = Siec.v1Obiekt("weather/details") ?: return
    // zrzuty (--ez ostrzezenieTestowe true): dwa przykładowe ostrzeżenia na górze listy, żeby pokazać pasek i „+1”
    if (ostrzezenieTestowe) j = zPrzykladowymiOstrzezeniami(j)
    val s = SzczegolyPogody.z(j) ?: return
    szczegolyPogody = s
    // TVML 2.8: te same dane do podglądu widżetu w aplikacji i do widżetów na ekranie (WidzetyWAplikacji.kt)
    WidzetyPogody.poPobraniu(j)
    if (!zakladkiPogody) return
    val wersja = s.mapa?.wersjaGeometrii.orEmpty()
    val zapisana = GeometriaGmin.wPamieci[wersja]
    val adres = s.mapa?.geometria
    if (zapisana != null) {
        geometriaGmin = zapisana
    } else if (adres != null) {
        val g = runCatching { Siec.json(adres) as? JSONObject }.getOrNull()?.let { GeometriaGmin.z(it) } ?: return
        GeometriaGmin.wPamieci[wersja] = g
        geometriaGmin = g
    }
}

/** Kopia odpowiedzi z dwoma przykładami jak na iPhonie (-ostrzezenie-testowe): Silny wiatr 2. st. do +6 h, Opady marznące 1. st. do +26 h. */
private fun zPrzykladowymiOstrzezeniami(j: JSONObject): JSONObject {
    val teraz = java.time.OffsetDateTime.now(Daty.strefa).truncatedTo(java.time.temporal.ChronoUnit.SECONDS)
    fun przyklad(zdarzenie: String, stopien: Int, kolor: String, szansa: Int, doGodzin: Long, tekst: String) = JSONObject()
        .put("event", zdarzenie).put("level", stopien).put("color", kolor).put("probability", szansa)
        .put("from", teraz.minusHours(1).toString()).put("to", teraz.plusHours(doGodzin).toString()).put("text", tekst)
        .put("source", "IMGW-PIB").put("url", "https://meteo.imgw.pl/").put("lang", "pl").put("translated", false)
    return JSONObject(j.toString()).put(
        "warnings",
        org.json.JSONArray()
            .put(przyklad("Silny wiatr", 2, "#ff9a2e", 70, 6, "Wiatr o średniej prędkości do 40 km/h, w porywach do 80 km/h, z południowego zachodu."))
            .put(przyklad("Opady marznące", 1, "#ffd84d", 80, 26, "Słabe opady marznącej mżawki powodujące gołoledź.")),
    )
}

suspend fun Magazyn.archiwumPrognoz(m: ArchiwumPrognoz.Miesiac?): ArchiwumPrognoz? {
    val p = if (m == null) emptyMap() else mapOf("year" to m.rok.toString(), "month" to m.miesiac.toString())
    return Siec.v1Obiekt("weather/forecasts", p)?.let { ArchiwumPrognoz(it) }
}

// endregion

// region widoki

/** Karta jak inne na ekranie pogody: tło karty, ramka, rogi 14. */
internal fun Modifier.kartaPogody(b: Barwy, ramka: Color = b.ramka, grubosc: Dp = 1.dp): Modifier =
    clip(RoundedCornerShape(14.dp)).background(b.karta).border(grubosc, ramka, RoundedCornerShape(14.dp))

/** Przycisk w kształcie pigułki (warstwy mapy, zakładki, miesiące archiwum), wybrany w kolorze akcentu motywu. */
@Composable
internal fun Pigulka(tekst: String, wybrana: Boolean, wysokosc: Dp = 34.dp, rozmiar: Int = 13, poziomo: Dp = 12.dp, onClick: () -> Unit) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    Box(
        Modifier.heightIn(min = wysokosc).clip(CircleShape)
            .background(if (wybrana) m.motyw.akcent.w(ciemny) else b.karta)
            .border(1.dp, if (wybrana) Color.Transparent else b.ramka, CircleShape)
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics { selected = wybrana }
            .padding(horizontal = poziomo),
        contentAlignment = Alignment.Center,
    ) {
        Text(tekst, color = if (wybrana) m.motyw.napisNaAkcencie.w(ciemny) else b.tekst, fontSize = rozmiar.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** Ostrzeżenia IMGW dla Leszna i powiatu: stopień, zjawisko, czas, treść (po polsku) i źródło. Bez ozdobników. */
@Composable
fun OstrzezeniaIMGW(ostrzezenia: List<SzczegolyPogody.Ostrzezenie>, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ostrzezenia.forEach { o ->
            key(o.id) {
                Column(
                    Modifier.fillMaxWidth().kartaPogody(b, o.kolor.copy(alpha = 0.8f), 1.5.dp).padding(12.dp).semantics(mergeDescendants = true) { },
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.size(12.dp).clip(CircleShape).background(o.kolor).border(1.dp, Color.Black.copy(alpha = 0.15f), CircleShape))
                        Text(
                            "IMGW · " + tw("app.wx.imgwLevel", "{n}. stopień", "level {n}", "{n}-й ступінь", "n" to o.stopien.toString()) + " · " + o.zdarzenie,
                            color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold,
                        )
                    }
                    Text(
                        tw("app.wx.imgwArea", "Leszno i powiat leszczyński", "Leszno and Leszno County", "Лешно і Лешненський повіт") +
                            (o.doKiedy?.let { ", " + tw("app.wx.until", "do {t}", "until {t}", "до {t}", "t" to NapisyPogody.dzienIGodzina(it)) } ?: ""),
                        color = b.slaby, fontSize = 13.sp,
                    )
                    if (o.tekst.isNotEmpty()) {
                        Text(
                            poPolskuDlaCzytnika(o.tekst + if (!o.przetlumaczone && Jezyk.biezacy != "pl") " (" + NapisyPogody.poPolsku + ")" else ""),
                            color = b.tekst, fontSize = 14.sp, lineHeight = 19.sp,
                        )
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        // TVML 2.9: „Źródło: IMGW-PIB” jako link do pełnego podpisu z regulaminu IMGW
                        if ("IMGW" in o.zrodlo) {
                            Box(Modifier.weight(1f)) { LinkIMGW() }
                        } else {
                            Text(tw("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", "s" to o.zrodlo), Modifier.weight(1f), color = b.slaby, fontSize = 12.sp)
                        }
                        o.adres?.let { u ->
                            Text(
                                tw("app.wx.details", "Szczegóły", "Details", "Подробиці"),
                                Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) { otworzStrone(kontekst, u) }.padding(horizontal = 6.dp, vertical = 4.dp),
                                color = b.link, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                }
            }
        }
    }
}

/** Wschód, długość dnia, zachód i księżyc (tarcza z fazy, jak na stronie). */
@Composable
fun SlonceIKsiezyc(slonce: SzczegolyPogody.Slonce?, ksiezyc: SzczegolyPogody.Ksiezyc?, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    Column(modifier.fillMaxWidth().kartaPogody(b).padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        slonce?.let { s ->
            val mWsch = minutySlonca(s.wschod)
            val mZach = minutySlonca(s.zachod)
            // animowana droga słońca, nocą księżyc w dzisiejszej fazie — jak na pogoda.tvml.pl (Karol 10.12)
            if (mWsch != null && mZach != null && mZach > mWsch) DrogaSlonca(mWsch, mZach, ksiezyc?.faza ?: 0.5)
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                WartoscSlonca(tw("app.wx.sunrise", "Wschód", "Sunrise", "Схід"), s.wschod.ifEmpty { "–" }, Alignment.Start)
                Spacer(Modifier.weight(1f))
                WartoscSlonca(tw("app.wx.dayLength", "Dzień trwa", "Day length", "Тривалість дня"), dlugoscDnia(s.dlugoscMin), Alignment.CenterHorizontally)
                Spacer(Modifier.weight(1f))
                WartoscSlonca(tw("app.wx.sunset", "Zachód", "Sunset", "Захід"), s.zachod.ifEmpty { "–" }, Alignment.End)
            }
            val z = s.zmianaJutroMin
            if (z != null && z != 0) {
                Text(
                    if (z > 0) tw("app.wx.tomorrowLonger", "Jutro dzień dłuższy o {n} min", "Tomorrow the day is {n} min longer", "Завтра день довший на {n} хв", "n" to z.toString())
                    else tw("app.wx.tomorrowShorter", "Jutro dzień krótszy o {n} min", "Tomorrow the day is {n} min shorter", "Завтра день коротший на {n} хв", "n" to (-z).toString()),
                    Modifier.fillMaxWidth(), color = b.slaby, fontSize = 12.sp, textAlign = TextAlign.Center,
                )
            }
        }
        ksiezyc?.let { k ->
            if (slonce != null) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                TarczaKsiezyca(k.faza, Modifier.size(38.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(tw("app.wx.moon", "Księżyc", "Moon", "Місяць") + ": " + k.nazwa, color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                    Text(
                        tw("app.wx.illumination", "oświetlenie {n}%", "{n}% illuminated", "освітлення {n}%", "n" to Math.round(k.oswietlenie * 100).toString()),
                        color = b.slaby, fontSize = 12.sp,
                    )
                }
            }
            if (k.nastepne.isNotEmpty()) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
                    k.nastepne.forEach { f ->
                        Column(
                            Modifier.weight(1f).semantics(mergeDescendants = true) { },
                            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            TarczaKsiezyca(TarczaKsiezycaFazy.faza(f.typ), Modifier.size(22.dp))
                            Text(f.nazwa, color = b.tekst, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 2, lineHeight = 14.sp)
                            Text(NapisyPogody.dzien(f.kiedy, "dMMM"), color = b.slaby, fontSize = 11.sp)
                        }
                    }
                }
            }
        }
    }
}

/** „07:49” → minuty od północy */
private fun minutySlonca(t: String): Int? {
    val c = t.split(":").mapNotNull { it.trim().toIntOrNull() }
    if (c.size < 2 || c[0] !in 0..23 || c[1] !in 0..59) return null
    return c[0] * 60 + c[1]
}

/**
 * Słońce po łuku od wschodu do zachodu (nocą księżyc wraca łukiem do rana), niebo wg pory, pigułka „Zachód za …” /
 * „Słońce wróci za …”. Odświeżane co 30 s. Jak DrogaSlonca na iOS i scenaSlonca na pogoda.tvml.pl.
 */
@Composable
private fun DrogaSlonca(wschod: Int, zachod: Int, fazaKsiezyca: Double) {
    val teraz by produceState(java.time.LocalTime.now(Daty.strefa)) {
        while (true) { value = java.time.LocalTime.now(Daty.strefa); kotlinx.coroutines.delay(30_000) }
    }
    val m = teraz.hour * 60 + teraz.minute
    val dzien = m in wschod until zachod
    val swit = kotlin.math.abs(m - wschod) < 40 || kotlin.math.abs(m - zachod) < 40
    val t = if (dzien) (m - wschod).toFloat() / (zachod - wschod)
        else (if (m >= zachod) m - zachod else m + 1440 - zachod).toFloat() / (1440 - (zachod - wschod))
    val ile = if (dzien) zachod - m else if (m >= zachod) 1440 - m + wschod else wschod - m
    val niebo = if (dzien) (if (swit) listOf(kolor(0xf6a15a), kolor(0xffd6a0)) else listOf(kolor(0x3a86d0), kolor(0xa9d4f5)))
        else (if (swit) listOf(kolor(0x2b2a5e), kolor(0xc06a6a)) else listOf(kolor(0x0b1230), kolor(0x2a2f63)))
    val tekst = if (dzien) tw("app.wx.sunsetIn", "Zachód za {h} h {m} min", "Sunset in {h} h {m} min", "Захід через {h} год {m} хв", "h" to (ile / 60).toString(), "m" to (ile % 60).toString())
        else tw("app.wx.sunBackIn", "Słońce wróci za {h} h {m} min", "Sun returns in {h} h {m} min", "Сонце повернеться через {h} год {m} хв", "h" to (ile / 60).toString(), "m" to (ile % 60).toString())
    Box(Modifier.fillMaxWidth().height(118.dp).clip(RoundedCornerShape(14.dp))) {
        Canvas(Modifier.fillMaxSize().clearAndSetSemantics { }) {
            val W = size.width; val H = size.height
            drawRect(androidx.compose.ui.graphics.Brush.verticalGradient(niebo))
            val p0 = Offset(W * 0.08f, H * 0.86f); val p1 = Offset(W * 0.5f, -H * 0.38f); val p2 = Offset(W * 0.92f, H * 0.86f)
            drawPath(Path().apply { moveTo(p0.x, p0.y); quadraticTo(p1.x, p1.y, p2.x, p2.y) }, Color.White.copy(alpha = 0.35f),
                style = androidx.compose.ui.graphics.drawscope.Stroke(1.5.dp.toPx(), pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 5.dp.toPx()))))
            val ziemia = Path().apply {
                moveTo(0f, H); lineTo(0f, H * 0.84f)
                quadraticTo(W * 0.25f, H * 0.78f, W * 0.5f, H * 0.86f)
                quadraticTo(W * 0.75f, H * 0.93f, W, H * 0.83f)
                lineTo(W, H); close()
            }
            drawPath(ziemia, androidx.compose.ui.graphics.Brush.verticalGradient(
                if (dzien) listOf(kolor(0xffffff), kolor(0xdfe8f7)) else listOf(kolor(0x8e99b5), kolor(0x5d6886)), startY = H * 0.78f, endY = H))
            val x = (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * p1.x + t * t * p2.x
            val y = (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * p1.y + t * t * p2.y
            if (dzien) {
                drawCircle(kolor(0xffcf3a).copy(alpha = 0.35f), 23.dp.toPx(), Offset(x, y))
                drawCircle(kolor(0xffd34d), 13.dp.toPx(), Offset(x, y))
            } else {
                drawCircle(kolor(0xf4f1d0).copy(alpha = 0.18f), 20.dp.toPx(), Offset(x, y))
            }
        }
        if (!dzien) {
            // księżyc w dzisiejszej fazie w tym samym miejscu łuku
            BoxWithConstraintsKsiezyc(t, fazaKsiezyca)
        }
        Text(
            tekst, Modifier.padding(10.dp).clip(RoundedCornerShape(50)).background(Color(0xFF060C1A).copy(alpha = 0.6f)).padding(horizontal = 10.dp, vertical = 4.dp),
            color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold,
        )
    }
}

@Composable
private fun BoxWithConstraintsKsiezyc(t: Float, faza: Double) {
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
        val W = maxWidth; val H = maxHeight
        val x = W * ((1 - t) * (1 - t) * 0.08f + 2 * (1 - t) * t * 0.5f + t * t * 0.92f)
        val y = H * ((1 - t) * (1 - t) * 0.86f + 2 * (1 - t) * t * -0.38f + t * t * 0.86f)
        TarczaKsiezyca(faza, Modifier.offset(x - 12.dp, y - 12.dp).size(24.dp))
    }
}

@Composable
private fun WartoscSlonca(etykieta: String, w: String, wyrownanie: Alignment.Horizontal) {
    val b = LocalBarwy.current
    Column(Modifier.semantics(mergeDescendants = true) { }, horizontalAlignment = wyrownanie, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(etykieta.uppercase(Jezyk.locale), color = b.slaby, fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.6.sp)
        Text(w, color = b.tekst, fontSize = 18.sp, fontWeight = FontWeight.Bold)
    }
}

private fun dlugoscDnia(min: Int?): String =
    if (min == null) "–" else tw("app.wx.hm", "{h} h {m} min", "{h} h {m} min", "{h} год {m} хв", "h" to (min / 60).toString(), "m" to (min % 60).toString())

object TarczaKsiezycaFazy {
    fun faza(typ: String): Double = when (typ) {
        "new" -> 0.0
        "first" -> 0.25
        "full" -> 0.5
        "last" -> 0.75
        else -> 0.0
    }
}

/** Tarcza księżyca z fazy 0–1 (0 nów, 0,5 pełnia): półkula północna, przybywa z prawej. */
@Composable
fun TarczaKsiezyca(faza: Double, modifier: Modifier = Modifier) {
    val ramka = LocalBarwy.current.ramka
    Canvas(modifier.clearAndSetSemantics { }) {
        val r = min(size.width, size.height) / 2 - 1.dp.toPx()
        val c = Offset(size.width / 2, size.height / 2)
        drawCircle(kolor(0x3b4559), r, c)
        val p = faza - floor(faza)
        val t = cos(2 * Math.PI * p).toFloat()
        val przybywa = p < 0.5
        val swiatlo = Path().apply {
            moveTo(c.x, c.y - r)
            // krawędź oświetlona: półokrąg z prawej (przybywa) albo z lewej (ubywa)
            arcTo(Rect(c.x - r, c.y - r, c.x + r, c.y + r), -90f, if (przybywa) 180f else -180f, false)
            // terminator: półelipsa od dołu do góry
            for (i in 0..32) {
                val y = c.y + r - i * 2 * r / 32
                val dy = (y - c.y) / r
                val szer = r * t * sqrt(max(0f, 1 - dy * dy))
                lineTo(if (przybywa) c.x + szer else c.x - szer, y)
            }
            close()
        }
        drawPath(swiatlo, kolor(0xf1e6bf))
        drawCircle(ramka, r, c, style = Stroke(1.dp.toPx()))
    }
}

/** Mapa Leszna i 7 gmin z warstwami (kolory liczy serwer) i kartą wybranego obszaru, jak na pogoda.tvml.pl. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MapaGmin(m: Magazyn, mapa: SzczegolyPogody.Mapa, wygenerowano: ZonedDateTime?, szeroki: Boolean, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    var warstwa by remember { mutableStateOf("temp") }
    var wybrany by remember { mutableStateOf<String?>(null) }
    val t = wybrany ?: mapa.domyslny
    val obszarWybrany = mapa.obszary.firstOrNull { it.terc == t } ?: mapa.obszary.firstOrNull()
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Naglowek(tw("app.wx.mapTitle", "Pogoda w Lesznie i gminach powiatu", "Weather in Leszno and the county", "Погода в Лешні та гмінах повіту"))
            if (wygenerowano != null) {
                Text(tw("app.wx.updated", "Aktualizacja: {t}", "Updated: {t}", "Оновлено: {t}", "t" to NapisyPogody.godzina(wygenerowano)), color = b.slaby, fontSize = 12.sp)
            }
        }
        KaruzelaPozioma(odstepElementow = 8.dp) {
            mapa.warstwy.forEach { w -> key(w.id) { Pigulka(w.nazwa, warstwa == w.id) { warstwa = w.id } } }
        }
        val geometria = m.geometriaGmin
        val rysunek: @Composable (Modifier) -> Unit = { mod ->
            if (geometria != null) {
                Box(mod.aspectRatio(geometria.szerokosc / geometria.wysokosc).kartaPogody(b)) {
                    RysunekMapy(geometria, mapa.obszary, warstwa, obszarWybrany?.terc, Modifier.fillMaxSize()) { wybrany = it }
                }
            } else {
                // bez obrysów: lista obszarów z wartością warstwy
                Column(mod.clip(RoundedCornerShape(14.dp)).background(b.karta).padding(horizontal = 14.dp)) {
                    mapa.obszary.forEach { o ->
                        Row(
                            Modifier.fillMaxWidth().clickable(role = Role.Button) { wybrany = o.terc }.padding(vertical = 9.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Box(Modifier.size(12.dp).clip(CircleShape).background(o.kolory[warstwa] ?: kolor(0xc9d1dc)))
                            Text(o.nazwa, Modifier.weight(1f), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            Text(wartoscObszaru(o, warstwa), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
        }
        if (szeroki) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
                rysunek(Modifier.weight(1f))
                obszarWybrany?.let { KartaObszaru(it, Modifier.width(320.dp)) }
            }
        } else {
            rysunek(Modifier.fillMaxWidth())
            obszarWybrany?.let { KartaObszaru(it) }
        }
        // legenda dla warstw z progami i kolorami (wiatr, opad, ostrzeżenia); temperatura ma kolory na mapie
        mapa.warstwy.firstOrNull { it.id == warstwa }?.takeIf { it.kolory.isNotEmpty() }?.let { w ->
            FlowRow(
                Modifier.semantics(mergeDescendants = true) { },
                horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                w.kolory.forEachIndexed { i, k ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box(Modifier.size(14.dp).clip(RoundedCornerShape(3.dp)).background(k).border(1.dp, b.ramka, RoundedCornerShape(3.dp)))
                        Text(opisProgu(w, i), color = b.slaby, fontSize = 11.sp)
                    }
                }
            }
        }
    }
}

private fun opisProgu(w: SzczegolyPogody.Warstwa, i: Int): String {
    if (w.id == "warnings") return i.toString()
    if (w.progi.isEmpty()) return ""
    if (i == 0) return "< " + NapisyPogody.liczba(w.progi[0], if (w.progi[0] < 1) 1 else 0)
    val p = w.progi[min(i - 1, w.progi.size - 1)]
    return "≥ " + NapisyPogody.liczba(p, if (p < 1) 1 else 0)
}

/** Wartość warstwy w obszarze: temp „−0,5°”, feels „−4°”, wind „14/33”, precip „1,2 mm”, tomorrow „−3°/1°”, warnings stopień. */
fun wartoscObszaru(o: SzczegolyPogody.Obszar, warstwa: String): String {
    if (o.brakDanych && warstwa != "warnings") return "–"
    return when (warstwa) {
        "feels" -> NapisyPogody.stopnie(o.odczuwalna, 0)
        "wind" -> NapisyPogody.liczba(o.wiatr, 0) + "/" + NapisyPogody.liczba(o.porywy, 0)
        "precip" -> NapisyPogody.liczba(o.opadDzis, 1) + " mm"
        "tomorrow" -> NapisyPogody.stopnie(o.jutroMin, 0) + "/" + NapisyPogody.stopnie(o.jutroMax, 0)
        "warnings" -> if (o.stopienOstrzezenia > 0) o.stopienOstrzezenia.toString() else "–"
        else -> NapisyPogody.stopnie(o.temp, 1)
    }
}

private const val LESZNO = "3063011"
private const val POWIAT = "3013"

/** Rysunek mapy: obszary wypełnione kolorem warstwy, obrys powiatu, nazwy i wartości; stuknięcie wybiera obszar. */
@Composable
fun RysunekMapy(
    geometria: GeometriaGmin, obszary: List<SzczegolyPogody.Obszar>, warstwa: String, wybrany: String?,
    modifier: Modifier = Modifier, wybierz: (String) -> Unit,
) {
    val b = LocalBarwy.current
    val pomiar = rememberTextMeasurer()
    val granat = kolor(0x0b1830)
    val opis = obszary.joinToString(", ") { it.nazwa + " " + wartoscObszaru(it, warstwa) }
    Canvas(
        modifier
            .clearAndSetSemantics { contentDescription = opis }
            .pointerInput(geometria, obszary) {
                detectTapGestures { e ->
                    val skala = min(size.width / geometria.szerokosc, size.height / geometria.wysokosc)
                    val przes = Offset((size.width - geometria.szerokosc * skala) / 2, (size.height - geometria.wysokosc * skala) / 2)
                    val p = (e - przes) / skala
                    // od najmniejszego obszaru (Leszno leży w środku gmin)
                    obszary.mapNotNull { o ->
                        val k = geometria.ksztalty[o.terc] ?: return@mapNotNull null
                        if (!GeometriaGmin.zawiera(k, p)) null else o.terc to GeometriaGmin.ramka(k).let { it.width * it.height }
                    }.minByOrNull { it.second }?.let { wybierz(it.first) }
                }
            },
    ) {
        val skala = min(size.width / geometria.szerokosc, size.height / geometria.wysokosc)
        val przes = Offset((size.width - geometria.szerokosc * skala) / 2, (size.height - geometria.wysokosc * skala) / 2)
        fun naEkran(p: Offset) = przes + p * skala
        fun sciezka(k: List<List<Offset>>) = Path().apply {
            for (w in k) {
                w.forEachIndexed { i, p -> val e = naEkran(p); if (i == 0) moveTo(e.x, e.y) else lineTo(e.x, e.y) }
                close()
            }
        }
        geometria.ksztalty[POWIAT]?.let { drawPath(sciezka(it), b.slaby.copy(alpha = 0.6f), style = Stroke(1.5.dp.toPx())) }
        for (o in obszary) {
            val k = geometria.ksztalty[o.terc] ?: continue
            val p = sciezka(k)
            drawPath(p, o.kolory[warstwa] ?: kolor(0xc9d1dc))
            drawPath(p, Color.White.copy(alpha = 0.9f), style = Stroke(1.dp.toPx()))
        }
        wybrany?.let { w -> geometria.ksztalty[w]?.let { drawPath(sciezka(it), granat, style = Stroke(2.5.dp.toPx())) } }
        // napis Leszna (najmniejszy obszar w środku) i odsuwanie od niego zbyt bliskich napisów gmin
        val leszno = geometria.srodki[LESZNO]?.let(::naEkran)
        val odstep = 64.dp.toPx()
        val krokPx = 4.dp.toPx()
        for (o in obszary) {
            val k = geometria.ksztalty[o.terc] ?: continue
            val r = GeometriaGmin.ramka(k)
            var srodek = geometria.srodki[o.terc]?.let(::naEkran) ?: naEkran(r.center)
            if (o.terc != LESZNO && leszno != null) {
                val dx = srodek.x - leszno.x
                val dy = srodek.y - leszno.y
                val dl = max(sqrt(dx * dx + dy * dy), 1f)
                var krok = 0f
                while (dl + krok < odstep && krok < odstep) {
                    val nowy = Offset(leszno.x + dx / dl * (dl + krok + krokPx), leszno.y + dy / dl * (dl + krok + krokPx))
                    if (!GeometriaGmin.zawiera(k, (nowy - przes) / skala)) break
                    srodek = nowy
                    krok += krokPx
                }
            }
            val male = r.width * skala < 70.dp.toPx()
            val nazwa = pomiar.measure(o.nazwa, TextStyle(color = granat, fontSize = if (male) 10.sp else 11.sp, fontWeight = FontWeight.SemiBold))
            val wartosc = pomiar.measure(wartoscObszaru(o, warstwa), TextStyle(color = granat, fontSize = if (male) 12.sp else 14.sp, fontWeight = FontWeight.Bold))
            val y = 8.dp.toPx()
            drawText(nazwa, topLeft = Offset(srodek.x - nazwa.size.width / 2f, srodek.y - y - nazwa.size.height / 2f))
            drawText(wartosc, topLeft = Offset(srodek.x - wartosc.size.width / 2f, srodek.y + y - wartosc.size.height / 2f))
        }
    }
}

/** Karta wybranego obszaru mapy: skąd pomiar, temperatura, opis, odczuwalna, wiatr i porywy, opad dziś, jutro. */
@Composable
fun KartaObszaru(obszar: SzczegolyPogody.Obszar, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    val godz = obszar.pomiar?.let { " · " + NapisyPogody.godzina(it) } ?: ""
    val zrodlo = when (obszar.zrodlo) {
        "stacja" -> tw("app.wx.fromStation", "pomiar: stacja w Lesznie", "measured: Leszno station", "вимірювання: станція в Лешні") + godz
        "imgw" -> tw("app.wx.fromImgw", "pomiar: IMGW", "measured: IMGW", "вимірювання: IMGW") + godz
        else -> tw("app.wx.fromModel", "prognoza: Meteo TVML", "forecast: Meteo TVML", "прогноз: Meteo TVML") + godz
    }
    Column(
        modifier.fillMaxWidth().kartaPogody(b).padding(14.dp).semantics(mergeDescendants = true) { },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(obszar.nazwa, color = b.tekst, fontSize = 20.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow)
        if (obszar.brakDanych) {
            Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        } else {
            Text(zrodlo, color = b.slaby, fontSize = 12.sp)
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(NapisyPogody.stopnieC(obszar.temp), Modifier.alignByBaseline(), color = b.tekst, fontSize = 30.sp, fontWeight = FontWeight.Black)
                Text(obszar.opis, Modifier.alignByBaseline(), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
            Siatka2(
                listOf(
                    tl("app.feelsLike", "Odczuwalna") to NapisyPogody.stopnieC(obszar.odczuwalna),
                    tw("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви") to
                        NapisyPogody.liczba(obszar.wiatr, 0) + " / " + NapisyPogody.liczba(obszar.porywy, 0) + " km/h",
                    tw("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні") to NapisyPogody.liczba(obszar.opadDzis, 1) + " mm",
                    tw("app.wx.tomorrow", "Jutro", "Tomorrow", "Завтра") to NapisyPogody.stopnie(obszar.jutroMin, 0) + " / " + NapisyPogody.stopnie(obszar.jutroMax, 0),
                ),
            )
        }
    }
}

/**
 * Tabela etykieta → wartość z wyrównanymi kolumnami (Grid na iPhonie): kolumny obok siebie, wiersze tej samej wysokości
 * dzięki tej samej wysokości wiersza tekstu. [pary] w wierszach po [naWiersz] par.
 */
@Composable
private fun Siatka2(pary: List<Pair<String, String>>, naWiersz: Int = 1, odstep: Dp = 16.dp, etykieta: Int = 13) {
    val b = LocalBarwy.current
    val wiersz = 20.sp
    Row(horizontalArrangement = Arrangement.spacedBy(odstep)) {
        for (k in 0 until naWiersz) {
            val kolumna = pary.filterIndexed { i, _ -> i % naWiersz == k }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                kolumna.forEach { Text(it.first, color = b.slaby, fontSize = etykieta.sp, lineHeight = wiersz, maxLines = 1) }
            }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                kolumna.forEach { Text(it.second, color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold, lineHeight = wiersz, maxLines = 1) }
            }
        }
    }
}

/** Zakładki pod mapą: Prognoza 48 h, 14 dni, Prognozy, Pomiary na żywo, Źródła danych (kolejność jak na stronie). */
@Composable
fun ZakladkiPogody(m: Magazyn, szczegoly: SzczegolyPogody, szeroki: Boolean, modifier: Modifier = Modifier, czternascieDni: @Composable () -> Unit) {
    var wybrana by remember { mutableStateOf(m.zakladkaPogody) }
    val zakladki = listOf(
        "48h" to tw("app.wx.tab48", "Prognoza 48 h", "48-hour forecast", "Прогноз на 48 год"),
        "14" to tw("app.wx.tab14", "14 dni", "14 days", "14 днів"),
        "prognozy" to tw("app.wx.tabForecasts", "Prognozy", "Forecasts", "Прогнози"),
        "pomiary" to tw("app.wx.tabStations", "Pomiary na żywo", "Live measurements", "Вимірювання наживо"),
        "zrodla" to tw("app.wx.tabSources", "Źródła danych", "Data sources", "Джерела даних"),
    )
    // zapamiętana zakładka widoczna od razu: na wąskim ekranie pasek przesuwa się raz do wybranej (bez przewijania strony)
    val pasek = rememberScrollState()
    val polozenia = remember { mutableStateMapOf<String, Int>() }
    var przesuniety by remember { mutableStateOf(false) }
    LaunchedEffect(pasek.maxValue, polozenia[wybrana]) {
        val x = polozenia[wybrana] ?: return@LaunchedEffect
        if (!przesuniety && pasek.maxValue > 0) {
            przesuniety = true
            pasek.scrollTo(x.coerceIn(0, pasek.maxValue))
        }
    }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        KaruzelaPozioma(odstepElementow = 8.dp, przewiniecie = pasek) {
            zakladki.forEach { (id, nazwa) ->
                key(id) {
                    Box(Modifier.onGloballyPositioned { polozenia[id] = it.positionInParent().x.roundToInt() }) {
                        Pigulka(nazwa, wybrana == id, wysokosc = 38.dp, rozmiar = 14, poziomo = 14.dp) {
                            wybrana = id
                            m.zakladkaPogody = id
                        }
                    }
                }
            }
        }
        when (wybrana) {
            "14" -> czternascieDni()
            "prognozy" -> PrognozyKasi(m, szczegoly.teksty, szczegoly.nagrania, szeroki)
            "pomiary" -> PomiaryNaZywo(szczegoly.stacje, szeroki)
            "zrodla" -> ZrodlaDanych(szczegoly.zrodla)
            else -> Prognoza48h(szczegoly.godziny)
        }
    }
}

/** 48 godzin od bieżącej: kolumny z godziną, ikoną, temperaturą, opadem i wiatrem z porywami, podzielone na dni. */
@Composable
fun Prognoza48h(godziny: List<SzczegolyPogody.Godzina>) {
    val b = LocalBarwy.current
    if (godziny.isEmpty()) {
        Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        return
    }
    val dni = remember(godziny, Jezyk.biezacy) {
        val wynik = mutableListOf<Pair<String, MutableList<SzczegolyPogody.Godzina>>>()
        for (g in godziny) {
            val klucz = g.czas?.withZoneSameInstant(Daty.strefa)?.toLocalDate()?.atStartOfDay(Daty.strefa)?.let { NapisyPogody.dzien(it, "EEEEdMMM") } ?: ""
            if (wynik.lastOrNull()?.first == klucz) wynik.last().second += g else wynik += klucz to mutableListOf(g)
        }
        wynik
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // kropki pod godzinami (Karol 25.11: przy każdej karuzeli wskaźnik przewijania), jak prognoza godzinowa w 2.5
        KaruzelaPozioma(
            Modifier.fillMaxWidth().kartaPogody(b),
            odstepElementow = 18.dp, wewnatrz = 14.dp, odstep = 10.dp, dolnyOdstep = 10.dp, wygaszenie = b.karta,
        ) {
            dni.forEach { (dzien, lista) ->
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(dzien, color = b.tekst, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Top) {
                        lista.forEach { g -> key(g.id) { KolumnaGodziny(g) } }
                    }
                }
            }
        }
        Text(
            tw(
                "app.wx.legend48", "temperatura · opad (mm, % szans) · wiatr km/h, porywy „do”",
                "temperature · precipitation (mm, % chance) · wind km/h, gusts “up to”",
                "температура · опади (мм, % імовірності) · вітер км/год, пориви «до»",
            ),
            color = b.slaby, fontSize = 11.sp,
        )
    }
}

@Composable
private fun KolumnaGodziny(g: SzczegolyPogody.Godzina) {
    val b = LocalBarwy.current
    val noc = "night" in g.stan
    val opis = NapisyPogody.godzina(g.czas) + ", " + g.opis + ", " + NapisyPogody.stopnie(g.temp, 0)
    Column(
        Modifier.width(46.dp).clearAndSetSemantics { contentDescription = opis },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(NapisyPogody.godzina(g.czas), color = b.tekst, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        IkonaPogodyStrony(stanDzienny(g.stan).ifEmpty { "cloudy" }, noc, 28.dp)
        Text(NapisyPogody.stopnie(g.temp, 0), color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold)
        val mm = g.opadMm
        val szansa = g.szansaOpadu
        when {
            mm != null && mm > 0 -> Text(NapisyPogody.liczba(mm, 1), color = b.link, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            szansa != null && szansa > 0 -> Text("$szansa%", color = b.link, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            else -> Text(" ", fontSize = 11.sp)
        }
        Text(NapisyPogody.liczba(g.wiatr, 0), color = b.tekst, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        Text(
            g.porywy?.let { tw("app.wx.gustUpTo", "do {n}", "to {n}", "до {n}", "n" to NapisyPogody.liczba(it, 0)) } ?: " ",
            color = b.slaby, fontSize = 10.sp, maxLines = 1,
        )
    }
}

/** Pomiary na żywo ze stacji (baza pomiarów TVML): stacja TVML, IMGW i prywatne (położenie przybliżone). Tablet: po 2. */
@Composable
fun PomiaryNaZywo(stacje: List<SzczegolyPogody.Stacja>, szeroki: Boolean) {
    val b = LocalBarwy.current
    if (stacje.isEmpty()) {
        Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        return
    }
    val n = if (szeroki) 2 else 1
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        stacje.chunked(n).forEach { rzad ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                rzad.forEach { s -> key(s.kod) { KartaStacji(s, Modifier.weight(1f)) } }
                repeat(n - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
fun KartaStacji(stacja: SzczegolyPogody.Stacja, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    val rodzaj = when (stacja.rodzaj) {
        "tvml" -> tw("app.wx.kindTvml", "Stacja TVML", "TVML station", "Станція TVML")
        "imgw" -> "IMGW"
        else -> tw("app.wx.kindPrivate", "Stacja prywatna, położenie przybliżone", "Private station, approximate location", "Приватна станція, приблизне розташування")
    }
    Column(
        modifier.fillMaxWidth().kartaPogody(b).padding(14.dp).semantics(mergeDescendants = true) { },
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stacja.nazwa, color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text(rodzaj + if (stacja.miejsce.isEmpty()) "" else " · " + stacja.miejsce, color = b.slaby, fontSize = 12.sp)
            val min = stacja.minutTemu
            if (min != null && !stacja.brakDanych) {
                Text(
                    NapisyPogody.godzina(stacja.pomiar) + " · " + tw("app.wx.minAgo", "{n} min temu", "{n} min ago", "{n} хв тому", "n" to min.toString()),
                    color = b.slaby, fontSize = 12.sp,
                )
            }
        }
        if (stacja.brakDanych) {
            Text(NapisyPogody.brakDanych, color = b.slaby, fontSize = 14.sp)
        } else {
            Siatka2(
                listOf(
                    tw("app.wx.temperature", "Temperatura", "Temperature", "Температура") to NapisyPogody.stopnieC(stacja.temp),
                    tl("app.feelsLike", "Odczuwalna") to NapisyPogody.stopnieC(stacja.odczuwalna),
                    tl("app.humidity", "Wilgotność") to (stacja.wilgotnosc?.let { "${Math.round(it)}%" } ?: "–"),
                    tw("app.wx.dewPoint", "Punkt rosy", "Dew point", "Точка роси") to NapisyPogody.stopnieC(stacja.punktRosy),
                    tl("app.pressure", "Ciśnienie") to (stacja.cisnienie?.let { NapisyPogody.liczba(it, 1) + " hPa" } ?: "–"),
                    tw("app.wx.windGusts", "Wiatr / porywy", "Wind / gusts", "Вітер / пориви") to
                        NapisyPogody.liczba(stacja.wiatr, 0) + " / " + NapisyPogody.liczba(stacja.porywy, 0) + " km/h",
                    tw("app.wx.precipToday", "Opad dziś", "Precipitation today", "Опади сьогодні") to (stacja.opadDzien?.let { NapisyPogody.liczba(it, 1) + " mm" } ?: "–"),
                    "UV" to NapisyPogody.liczba(stacja.uv, 0),
                ),
                naWiersz = 2, odstep = 12.dp, etykieta = 12,
            )
        }
        if (stacja.podpis.isNotEmpty()) {
            Text(tw("app.wx.source", "Źródło: {s}", "Source: {s}", "Джерело: {s}", "s" to stacja.podpis), color = b.slaby, fontSize = 11.sp)
        }
    }
}

/** Prognozy Kasi: teksty (tylko gdy są) i nagrania, a na końcu archiwum według roku i miesiąca. */
@Composable
fun PrognozyKasi(m: Magazyn, teksty: List<SzczegolyPogody.TekstPrognozy>, nagrania: List<SzczegolyPogody.Nagranie>, szeroki: Boolean) {
    val b = LocalBarwy.current
    var archiwum by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        teksty.forEach { t -> key(t.id) { KartaTekstuPrognozy(t) } }
        if (nagrania.isNotEmpty()) {
            Text(
                tw("app.wx.videos", "Nagrania prognoz", "Forecast videos", "Відео прогнозів"),
                Modifier.padding(top = if (teksty.isEmpty()) 0.dp else 6.dp),
                color = b.tekst, fontSize = 18.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
            ListaNagran(m, nagrania, szeroki)
        }
        if (teksty.isEmpty() && nagrania.isEmpty()) {
            Text(tw("app.wx.noForecasts", "Brak prognoz.", "No forecasts.", "Прогнозів немає."), color = b.slaby, fontSize = 14.sp)
        }
        Row(
            Modifier.heightIn(min = 44.dp).clip(CircleShape).border(1.dp, b.ramka, CircleShape)
                .clickable(role = Role.Button) { archiwum = true }.padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(Ikony.kalendarz, null, tint = b.link, modifier = Modifier.size(18.dp))
            Text(tw("app.wx.archive", "Archiwum prognoz", "Forecast archive", "Архів прогнозів"), color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
    if (archiwum) ArchiwumPrognozArkusz(m) { archiwum = false }
}

@Composable
fun KartaTekstuPrognozy(tekst: SzczegolyPogody.TekstPrognozy) {
    val b = LocalBarwy.current
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(tekst.nazwaRodzaju.uppercase(Jezyk.locale), color = b.slaby, fontSize = 11.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.6.sp)
        if (tekst.tytul.isNotEmpty()) Text(tekst.tytul, color = b.tekst, fontSize = 18.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow)
        Text(
            poPolskuDlaCzytnika(tekst.tekst + if (!tekst.przetlumaczony && Jezyk.biezacy != "pl") " (" + NapisyPogody.poPolsku + ")" else ""),
            color = b.tekst, fontSize = 15.sp, lineHeight = 22.sp,
        )
        Text(listOf(tekst.autor, NapisyPogody.dzienIGodzina(tekst.opublikowano)).filter { it.isNotEmpty() }.joinToString(" · "), color = b.slaby, fontSize = 12.sp)
    }
}

/**
 * Nagrania prognoz: plik wideo (odtwarzacz w aplikacji, pełny ekran) albo YouTube (nasz odtwarzacz).
 * Najnowsze duże z obrazkiem, starsze jako małe podglądy w liście (Karol 10.12: „mogłyby być obrazki i mniejsze
 * jako podgląd”). Pliki mp4 nie mają miniatury z serwera, więc obrazek to klatka z filmu (MiniaturaNagrania). Jak na iOS.
 */
@Composable
fun ListaNagran(m: Magazyn, nagrania: List<SzczegolyPogody.Nagranie>, szeroki: Boolean) {
    val b = LocalBarwy.current
    var plik by remember { mutableStateOf<String?>(null) }
    val odtworz = { n: SzczegolyPogody.Nagranie -> n.youtube?.let { m.film = it } ?: run { plik = n.plik } }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        nagrania.firstOrNull()?.let { n ->
            key(n.id) {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { odtworz(n) }
                        .semantics(mergeDescendants = true) { contentDescription = tl("app.videoItem", "Film") + ": " + n.tytul },
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    MiniaturaNagrania(n, true, Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(12.dp)))
                    Text(etykietaDniaNagrania(n), color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Text(n.tytul, color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold, lineHeight = 20.sp)
                    if (n.notka.isNotEmpty()) Text(n.notka, color = b.slaby, fontSize = 13.sp, maxLines = 3, lineHeight = 18.sp)
                }
            }
        }
        val k = if (szeroki) 2 else 1
        nagrania.drop(1).chunked(k).forEach { rzad ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                rzad.forEach { n ->
                    key(n.id) {
                        Row(
                            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
                                .clickable(role = Role.Button) { odtworz(n) }.padding(8.dp)
                                .semantics(mergeDescendants = true) { contentDescription = tl("app.videoItem", "Film") + ": " + n.tytul },
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            MiniaturaNagrania(n, false, Modifier.size(128.dp, 72.dp).clip(RoundedCornerShape(10.dp)))
                            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(etykietaDniaNagrania(n), color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                Text(n.tytul, color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold, lineHeight = 18.sp, maxLines = 3, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                repeat(k - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
    plik?.let { OdtwarzaczPliku(it) { plik = null } }
}

private fun etykietaDniaNagrania(n: SzczegolyPogody.Nagranie): String {
    val d = NapisyPogody.dataDnia(n.data)?.toLocalDate()
    val dzis = java.time.LocalDate.now(Daty.strefa)
    return when (d) {
        dzis -> tw("app.wx.today", "Dzisiaj", "Today", "Сьогодні")
        dzis.minusDays(1) -> tw("app.wx.yesterday", "Wczoraj", "Yesterday", "Вчора")
        else -> NapisyPogody.dzien(NapisyPogody.dataDnia(n.data), "EEEEdMMMMyyyy")
    }
}

/** Klatka (3. s) i długość nagrania mp4, pamiętane w aplikacji; null = jeszcze nie ma albo błąd. */
private object KlatkiNagran {
    val klatki = android.util.LruCache<String, android.graphics.Bitmap>(12)
    val dlugosci = java.util.concurrent.ConcurrentHashMap<String, String>()

    suspend fun wczytaj(adres: String): Pair<android.graphics.Bitmap?, String?> = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        klatki.get(adres)?.let { k -> return@withContext k to dlugosci[adres] }
        val r = android.media.MediaMetadataRetriever()
        try {
            r.setDataSource(adres, HashMap())
            val ms = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            ms?.takeIf { it > 0 }?.let { val s = (it + 500) / 1000; dlugosci[adres] = "%d:%02d".format(s / 60, s % 60) }
            // klatka ze środka filmu (~40%), gdzie jest już prognoza, a nie wspólne niebo z początku
            val us = ms?.takeIf { it > 0 }?.let { it * 400 } ?: 3_000_000L
            val k = if (android.os.Build.VERSION.SDK_INT >= 27)
                r.getScaledFrameAtTime(us, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 640, 360)
            else r.getFrameAtTime(us, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            k?.let { klatki.put(adres, it) }
            k to dlugosci[adres]
        } catch (e: Exception) {
            null to null
        } finally {
            runCatching { r.release() }
        }
    }
}

/** Obrazek nagrania: miniatura z serwera (YouTube) albo klatka z pliku mp4, z długością filmu w rogu. */
@Composable
private fun MiniaturaNagrania(n: SzczegolyPogody.Nagranie, duza: Boolean, modifier: Modifier) {
    val dane by produceState<Pair<android.graphics.Bitmap?, String?>>(null to null, n.id) {
        if (n.miniatura == null) n.plik?.let { value = KlatkiNagran.wczytaj(it) }
    }
    Box(modifier.background(kolor(0x1c2840)).clearAndSetSemantics { }, contentAlignment = Alignment.Center) {
        val klatka = dane.first
        when {
            n.miniatura != null -> Obraz(n.miniatura, Modifier.matchParentSize())
            klatka != null -> androidx.compose.foundation.Image(
                klatka.asImageBitmap(), null, Modifier.matchParentSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            )
        }
        val r = if (duza) 44.dp else 30.dp
        Box(Modifier.size(r).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)), contentAlignment = Alignment.Center) {
            Icon(Ikony.odtworz, null, tint = Color.White, modifier = Modifier.size(if (duza) 18.dp else 12.dp))
        }
        dane.second?.let { d ->
            Text(
                d, Modifier.align(Alignment.BottomEnd).padding(6.dp).clip(RoundedCornerShape(5.dp)).background(Color.Black.copy(alpha = 0.65f))
                    .padding(horizontal = 6.dp, vertical = 2.dp),
                color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold,
            )
        }
    }
}

/**
 * Nagranie prognozy z pliku (mp4 na tvml.pl) na pełnym ekranie, z przyciskami odtwarzania systemu (VideoView
 * i MediaController) i przyciskiem zamknięcia, jak odtwarzacz systemu na iPhonie.
 * [poziomo]: od razu w poziomie, jak filmy z YouTube (TVML 2.10, „Tydzień w regionie”); po zamknięciu poprzednia orientacja.
 * TVML 2.10.1 (jak iOS 18309a7): kółko, dopóki film się wczytuje (wcześniej sam czarny ekran), a gdy pliku nie da się
 * odtworzyć — napis w odtwarzaczu zamiast przejścia do przeglądarki.
 */
@Composable
fun OdtwarzaczPliku(adres: String, poziomo: Boolean = false, zamknij: () -> Unit) {
    val aktywnosc = androidx.activity.compose.LocalActivity.current
    var laduje by remember(adres) { mutableStateOf(true) }
    var blad by remember(adres) { mutableStateOf(false) }
    androidx.compose.runtime.DisposableEffect(aktywnosc, poziomo) {
        val poprzednia = aktywnosc?.requestedOrientation
        if (poziomo) aktywnosc?.requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose { if (poziomo && aktywnosc != null && poprzednia != null) aktywnosc.requestedOrientation = poprzednia }
    }
    Dialog(onDismissRequest = zamknij, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            AndroidView(
                factory = { k ->
                    android.widget.VideoView(k).apply {
                        val sterowanie = android.widget.MediaController(k)
                        sterowanie.setAnchorView(this)
                        setMediaController(sterowanie)
                        setOnPreparedListener {
                            start()
                            laduje = false
                            sterowanie.show(3000)
                        }
                        setOnErrorListener { _, _, _ ->
                            blad = true
                            sterowanie.hide()
                            true
                        }
                        setVideoURI(android.net.Uri.parse(adres))
                    }
                },
                modifier = Modifier.align(Alignment.Center).fillMaxWidth(),
                onRelease = { it.stopPlayback() },
            )
            if (blad) {
                Text(
                    NapisyPogody.t(
                        "app.video.error", "Nie udało się wczytać filmu. Spróbuj ponownie później.",
                        "The video could not be loaded. Please try again later.",
                        "Не вдалося завантажити відео. Спробуйте пізніше.",
                    ),
                    Modifier.align(Alignment.Center).padding(32.dp),
                    color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
                )
            } else if (laduje) {
                androidx.compose.material3.CircularProgressIndicator(
                    Modifier.align(Alignment.Center).size(44.dp).clearAndSetSemantics { },
                    color = Color.White,
                )
            }
            Box(
                Modifier.padding(16.dp).size(44.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f))
                    .clickable(role = Role.Button, onClick = zamknij)
                    .semantics { contentDescription = tl("app.done", "Gotowe") },
                contentAlignment = Alignment.Center,
            ) { Icon(Ikony.zamknij, null, tint = Color.White, modifier = Modifier.size(18.dp)) }
        }
    }
}

/** Archiwum prognoz Kasi: filtr miesięcy (tylko z danymi) i treści wybranego miesiąca, w arkuszu od dołu. */
@Composable
fun ArchiwumPrognozArkusz(m: Magazyn, zamknij: () -> Unit) {
    val b = LocalBarwy.current
    val zakres = rememberCoroutineScope()
    var archiwum by remember { mutableStateOf<ArchiwumPrognoz?>(null) }
    var miesiace by remember { mutableStateOf<List<ArchiwumPrognoz.Miesiac>>(emptyList()) }
    var wybrany by remember { mutableStateOf<ArchiwumPrognoz.Miesiac?>(null) }
    var laduje by remember { mutableStateOf(true) }
    suspend fun wczytaj(mc: ArchiwumPrognoz.Miesiac) {
        wybrany = mc
        laduje = true
        archiwum = m.archiwumPrognoz(mc)
        laduje = false
    }
    LaunchedEffect(Unit) {
        val a = m.archiwumPrognoz(null)
        miesiace = a?.miesiace.orEmpty()
        val pierwszy = miesiace.firstOrNull()
        if (pierwszy != null) wczytaj(pierwszy) else { archiwum = a; laduje = false }
    }
    // film z YouTube otwiera się w odtwarzaczu aplikacji pod arkuszem, więc arkusz się zamyka
    LaunchedEffect(m.film) { if (m.film != null) zamknij() }
    Arkusz(tw("app.wx.archive", "Archiwum prognoz", "Forecast archive", "Архів прогнозів"), zamknij) {
        Column(Modifier.padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (miesiace.isNotEmpty()) {
                KaruzelaPozioma(odstepElementow = 8.dp) {
                    miesiace.forEach { mc ->
                        key(mc) {
                            Pigulka(nazwaMiesiaca(mc), wybrany == mc) { zakres.launch { wczytaj(mc) } }
                        }
                    }
                }
            }
            val a = archiwum
            when {
                laduje -> Box(Modifier.fillMaxWidth().heightIn(min = 160.dp), contentAlignment = Alignment.Center) { Postep() }
                a != null && !(a.teksty.isEmpty() && a.nagrania.isEmpty()) -> {
                    a.teksty.forEach { t -> key(t.id) { KartaTekstuPrognozy(t) } }
                    ListaNagran(m, a.nagrania, false)
                }
                else -> Text(
                    tw("app.wx.noForecastsMonth", "Brak prognoz w tym miesiącu.", "No forecasts this month.", "Цього місяця прогнозів немає."),
                    color = b.slaby, fontSize = 14.sp,
                )
            }
        }
    }
}

private fun nazwaMiesiaca(mc: ArchiwumPrognoz.Miesiac): String =
    NapisyPogody.dzien(LocalDate.of(mc.rok, mc.miesiac, 1).atStartOfDay(Daty.strefa), "MMMMyyyy")
        .replaceFirstChar { it.titlecase(Jezyk.locale) }

/** Źródła danych (jak na dole pogoda.tvml.pl), z podpisem © OpenStreetMap dla granic gmin. */
@Composable
fun ZrodlaDanych(zrodla: List<SzczegolyPogody.Zrodlo>) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    Column(Modifier.fillMaxWidth().kartaPogody(b).padding(horizontal = 14.dp)) {
        zrodla.forEachIndexed { i, z ->
            val adres = z.adres
            Row(
                Modifier.fillMaxWidth()
                    .then(if (adres != null) Modifier.clickable(role = Role.Button) { otworzStrone(kontekst, adres) } else Modifier)
                    .padding(vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(z.nazwa, color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    adres?.let { android.net.Uri.parse(it).host }?.let { Text(it, color = b.slaby, fontSize = 12.sp) }
                }
                if (adres != null) Text("↗", color = b.slaby, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
            if (i < zrodla.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
        }
    }
}

// endregion

// region TVML 2.7: pasek ostrzeżeń IMGW na Starcie

/**
 * Pasek nad pogodą na Starcie (API 1.14.0, docs/aplikacje-2-7-api.md; Karol 5.12.2026: „Wdrażaj”): najważniejsze aktywne
 * ostrzeżenie IMGW w kolorze stopnia (tło, bez pasków bocznych), „+n” przy kolejnych; stuknięcie otwiera pogodę na ostrzeżeniach.
 * Bez wyłącznika homeWarnings, bez danych albo po wygaśnięciu (`to` minęło) nic. 1:1 z PasekOstrzezen na iPhonie.
 */
@Composable
fun PasekOstrzezen(m: Magazyn) {
    val lista = m.szczegolyPogody?.ostrzezenia.orEmpty()
    if (!m.ostrzezeniaNaStarcie || lista.isEmpty()) return
    // co minutę: pasek znika, gdy ostrzeżenie wygaśnie (np. po powrocie z tła), bez czekania na odświeżenie
    val teraz by produceState(ZonedDateTime.now(Daty.strefa)) {
        while (true) {
            delay(60_000)
            value = ZonedDateTime.now(Daty.strefa)
        }
    }
    val aktywne = lista.filter { it.doKiedy?.isAfter(teraz) ?: true }
    val o = aktywne.firstOrNull() ?: return
    val wiecej = aktywne.size - 1
    // napisy ciemne na żółtym i pomarańczowym, białe na czerwonym (3. stopień)
    val napis = if (o.stopien >= 3) Color.White else kolor(0x1a1300)
    val tytul = if (wiecej > 0) tw("app.homeWarning.titleMany", "Ostrzeżenia IMGW", "IMGW warnings", "Попередження IMGW")
    else tw("app.homeWarning.title", "Ostrzeżenie IMGW", "IMGW warning", "Попередження IMGW")
    val stopien = tw("app.homeWarning.level", "Stopień {level}", "Level {level}", "Ступінь {level}", "level" to o.stopien.toString())
    // zdarzenie jest tylko po polsku (translated false): w en / uk z dopiskiem „po polsku”
    val zdarzenie = o.zdarzenie + if (!o.przetlumaczone && Jezyk.biezacy != "pl") " (" + NapisyPogody.poPolsku + ")" else ""
    val doKiedy = doKiedyOstrzezenia(o, teraz)
    val plus = if (wiecej > 0) tw("app.homeWarning.more", "+{n}", "+{n}", "+{n}", "n" to wiecej.toString()) else null
    val opis = listOfNotNull(tytul, stopien, zdarzenie, doKiedy.ifEmpty { null }, plus).joinToString(", ")
    val otworz = {
        m.przewinPogode = "ostrzezenia"
        m.pokaz(ZakladkaApp.Cel.Pogoda)
    }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(o.kolor)
            .clickable(role = Role.Button, onClick = otworz)
            // TalkBack: cały pasek jednym przyciskiem
            .clearAndSetSemantics {
                contentDescription = opis
                role = Role.Button
                onClick { otworz(); true }
            }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(Ikony.ostrzezenie, null, tint = napis, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text("$tytul · $stopien", color = napis, fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 0.4.sp)
            Text(if (doKiedy.isEmpty()) zdarzenie else "$zdarzenie · $doKiedy", color = napis, fontSize = 15.sp, fontWeight = FontWeight.Bold)
        }
        plus?.let {
            Box(
                Modifier.heightIn(min = 28.dp).border(1.5.dp, napis.copy(alpha = 0.55f), CircleShape).padding(horizontal = 9.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(it, color = napis, fontSize = 14.sp, fontWeight = FontWeight.ExtraBold)
            }
        }
        Icon(Ikony.dalej, null, tint = napis, modifier = Modifier.size(14.dp))
    }
}

/** „do 22:00”, a gdy koniec jest innego dnia „do 5.12, 22:00” (kontrakt 2.7, punkt 2); czas Leszna. */
private fun doKiedyOstrzezenia(o: SzczegolyPogody.Ostrzezenie, teraz: ZonedDateTime): String {
    val d = o.doKiedy?.withZoneSameInstant(Daty.strefa) ?: return ""
    val czas = if (d.toLocalDate() == teraz.withZoneSameInstant(Daty.strefa).toLocalDate()) NapisyPogody.godzina(d)
    else String.format(java.util.Locale.ROOT, "%d.%02d, ", d.dayOfMonth, d.monthValue) + NapisyPogody.godzina(d)
    return tw("app.homeWarning.until", "do {time}", "until {time}", "до {time}", "time" to czas)
}

// endregion
