package pl.tvml

import android.content.Context
import android.os.Build
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.Duration
import java.time.LocalDate
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * TVML 2.8: widżety pogody na ekranie głównym (Karol 12.12.2026: „wdrażamy wszędzie”; 1:1 z TVML 2.8 na iPhonie,
 * ios/WidzetPogody/WidzetDane.swift; projekt: Figma 0ySo08t1v0k4LcHXCXitIe). Wygląd w [WidzetWidoki.kt].
 * Dane z /api/v1/weather/details: teraz i 5 dni z map.areas (Leszno: stacja TVML, gminy: Meteo TVML), godziny
 * gminy z areas[].hourly48 (zapas: areas[].hourly, a bez nich hourly48 powiatu); ostrzeżenia IMGW dla powiatu.
 * TVML 2.13: także szczegóły pomiaru (odczuwalna, wiatr z kierunkiem, wilgotność, ciśnienie, opad dziś) do układu
 * „Ze szczegółami” — tylko te, które serwer podał (ciśnienie ma tylko Leszno).
 */
object WzJezyk {
    fun t(j: String, pl: String, en: String, uk: String): String = if (j == "uk") uk else if (j == "en") en else pl

    /** Jak w aplikacji: wybrany język (Więcej → Język) albo język telefonu (uk, en, a każdy inny to polski). */
    fun aplikacji(kontekst: Context): String {
        Jezyk.przygotujRaz(kontekst)
        return Jezyk.biezacy
    }
}

/** Leszno i 8 gmin z mapy pogody (TERYT jak w map.areas). [rodzaj]: 0 miasto na prawach powiatu, 1 gmina wiejska, 2 gmina miejsko-wiejska. */
data class WzMiejsceOpis(val terc: String, val nazwa: String, val rodzaj: Int) {
    fun podpis(j: String): String = when (rodzaj) {
        0 -> WzJezyk.t(j, "miasto na prawach powiatu", "city with county rights", "місто на правах повіту")
        2 -> WzJezyk.t(j, "gmina miejsko-wiejska", "urban-rural municipality", "місько-сільська гміна")
        else -> WzJezyk.t(j, "gmina wiejska", "rural municipality", "сільська гміна")
    }

    companion object {
        const val LESZNO = "3063011"
        /** TVML 2.14: „Moje położenie” (WidzetPolozenie.kt); też zastępcza nazwa, gdy telefon nie zna miejscowości */
        const val MOJE = "moje"
        val wszystkie = listOf(
            WzMiejsceOpis("3063011", "Leszno", 0),
            WzMiejsceOpis("3013012", "Krzemieniewo", 1),
            WzMiejsceOpis("3013022", "Lipno", 1),
            WzMiejsceOpis("3013033", "Osieczna", 2),
            WzMiejsceOpis("3013043", "Rydzyna", 2),
            WzMiejsceOpis("3013052", "Święciechowa", 1),
            WzMiejsceOpis("3013062", "Wijewo", 1),
            WzMiejsceOpis("3013072", "Włoszakowice", 1),
        )
    }
}

data class WzGodzina(
    val czas: ZonedDateTime,
    val temp: Double?,
    val stan: String,
    val szansa: Int,
    /** TVML 2.13: szczegóły godziny (zapas, gdy pomiar jest starszy) */
    val odczuwalna: Double? = null,
    val wiatr: Double? = null,
    /** skąd wieje, w stopniach (windDir) */
    val kierunek: Double? = null,
)

/** [data] „2026-12-12” */
data class WzDzien(val data: String, val stan: String, val min: Double?, val max: Double?, val szansa: Int, val wschod: String, val zachod: String)

data class WzOstrzezenie(val zdarzenie: String, val stopien: Int, val kolor: String, val od: ZonedDateTime?, val doKiedy: ZonedDateTime, val powiaty: List<String>) {
    fun stopienTekst(j: String): String = WzJezyk.t(j, "$stopien. st.", "level $stopien", "рівень $stopien")
    fun doTekst(j: String, teraz: ZonedDateTime): String = WzJezyk.t(j, "do", "until", "до") + " " + WzCzas.doKiedy(doKiedy, teraz)
}

/** Pogoda jednego miejsca, tak jak przyszła z serwera. */
data class WzPogoda(
    val terc: String,
    val nazwa: String,
    val powiat: String,
    val temp: Double?,
    val stan: String,
    val opis: String,
    val pomiar: ZonedDateTime?,
    val min: Double?,
    val max: Double?,
    val godziny: List<WzGodzina>,
    val dni: List<WzDzien>,
    val ostrzezenia: List<WzOstrzezenie>,
    val pobrano: ZonedDateTime,
    /** TVML 2.13: szczegóły pomiaru (tylko te, które serwer podał) */
    val odczuwalna: Double? = null,
    val wiatr: Double? = null,
    val porywy: Double? = null,
    /** „WNW” — skąd wieje */
    val kierunek: String? = null,
    val wilgotnosc: Double? = null,
    val cisnienie: Double? = null,
    val opadDzis: Double? = null,
    /** TVML 2.14: „Moje położenie” bez zgody albo bez położenia — Leszno z dopiskiem „Włącz lokalizację” */
    val bezPolozenia: Boolean = false,
    /** TVML 2.14: pogoda z położenia telefonu (strzałka przed nazwą) */
    val zPolozenia: Boolean = false,
) {
    /** Stan na daną chwilę: w pierwszych 45 minutach od pobrania pomiar, później prognoza na tę godzinę. */
    fun stan(chwila: ZonedDateTime, jezyk: String): WzStan {
        val biezacaGodzina = godziny.lastOrNull { !it.czas.isAfter(chwila) }
        val zPomiaru = Duration.between(pobrano, chwila).toMinutes() < 45 || biezacaGodzina == null
        val stanTeraz = if (zPomiaru) stan else biezacaGodzina?.stan ?: stan
        val tempTeraz = if (zPomiaru) temp else biezacaGodzina?.temp ?: temp
        val dzisiaj = dniOd(chwila)
        val wschod = dzisiaj.firstOrNull()?.wschod.orEmpty()
        val zachod = dzisiaj.firstOrNull()?.zachod.orEmpty()
        val m = chwila.hour * 60 + chwila.minute
        val noc = WzOpis.nocWymuszona(stanTeraz) ?: (m < (WzCzas.minuty(wschod) ?: 450) || m >= (WzCzas.minuty(zachod) ?: 960))
        var opisTeraz = WzOpis.nazwa(stanTeraz, jezyk)
        if (jezyk == "pl" && zPomiaru && opis.isNotEmpty()) {
            // stacja podaje np. „Mgła - Noc”; serwer czasem podaje opis innej pogody niż stan (17.12.2026: „sunny”
            // i „Pochmurno”), wtedy zostaje opis ze stanu, żeby tekst zgadzał się z ikoną (jak iOS dd57293)
            val zSerwera = opis.split(" - ").first()
            if (zSerwera !in WzOpis.nazwyPl || zSerwera == opisTeraz) opisTeraz = zSerwera
        }
        val kolejne = godziny.filter { it.czas.isAfter(chwila) }.take(8)
        val za12 = chwila.plusHours(12)
        val aktywne = ostrzezenia.filter { it.doKiedy.isAfter(chwila) && (it.od == null || !it.od.isAfter(za12)) }
            .sortedByDescending { it.stopien }
        var opadOd: String? = null
        if (WzOpis.zestaw(stanTeraz) !in WzOpis.opady) {
            godziny.firstOrNull { it.czas.isAfter(chwila) && it.czas.isBefore(za12) && WzOpis.zestaw(it.stan) in WzOpis.opady && it.szansa >= 40 }?.let { o ->
                val n = WzOpis.nazwa(o.stan, jezyk)
                val g = o.czas.withZoneSameInstant(Daty.strefa).hour
                opadOd = WzJezyk.t(jezyk, "$n od ok. $g:00", "$n from about $g:00", "$n приблизно з $g:00")
            }
        }
        val dzis = dzisiaj.firstOrNull()
        // szczegóły: z pomiaru, a później z prognozy na tę godzinę (wilgotność i ciśnienie tylko z pomiaru, przez 3 godziny)
        val swiezy = Duration.between(pobrano, chwila).toMinutes() < 180
        val dzienPobrania = pobrano.withZoneSameInstant(Daty.strefa).toLocalDate().toString()
        return WzStan(
            jezyk = jezyk, nazwa = if (nazwa == WzMiejsceOpis.MOJE) WzPunkt.nazwaZapasowa(jezyk) else nazwa, temp = tempTeraz, stan = stanTeraz, noc = noc, opis = opisTeraz,
            min = dzis?.min ?: min, max = dzis?.max ?: max, godziny = kolejne, dni = dzisiaj.take(7),
            ostrzezenie = aktywne.firstOrNull(), ileOstrzezen = aktywne.size, opadOd = opadOd,
            odczuwalna = if (zPomiaru) odczuwalna ?: biezacaGodzina?.odczuwalna else biezacaGodzina?.odczuwalna ?: odczuwalna,
            wiatr = if (zPomiaru) wiatr ?: biezacaGodzina?.wiatr else biezacaGodzina?.wiatr ?: wiatr,
            porywy = if (zPomiaru) porywy else null,
            // gminy nie mają windDirText: wtedy kierunek z prognozy na bieżącą godzinę
            kierunek = (if (zPomiaru) kierunek?.let { WzKierunek.stopnie(it) } else null) ?: biezacaGodzina?.kierunek,
            wilgotnosc = if (swiezy) wilgotnosc else null, cisnienie = if (swiezy) cisnienie else null,
            opadDzis = if (dzis?.data == dzienPobrania) opadDzis else null,
            wschod = WzCzas.krotko(wschod), zachod = WzCzas.krotko(zachod),
            dopisek = if (bezPolozenia) WzJezyk.t(jezyk, "Włącz lokalizację", "Turn on location", "Увімкніть геолокацію") else null,
            zPolozenia = zPolozenia,
        )
    }

    /** Dni od dnia podanej chwili (po północy wczorajszy dzień znika z listy). */
    private fun dniOd(chwila: ZonedDateTime): List<WzDzien> {
        val dzis = chwila.withZoneSameInstant(Daty.strefa).toLocalDate().toString()
        val od = dni.indexOfFirst { it.data >= dzis }.takeIf { it >= 0 } ?: 0
        return dni.drop(od)
    }

    companion object {
        /** Wszystkie miejsca z odpowiedzi /api/v1/weather/details (bez opakowania „data”). */
        fun wszystkie(j: JSONObject, teraz: ZonedDateTime = ZonedDateTime.now(Daty.strefa)): Map<String, WzPogoda> {
            val obszary = j.optJSONObject("map")?.optJSONArray("areas") ?: JSONArray()
            val godzinyPowiatu = godziny(j.optJSONArray("hourly48"))
            val ostrzezeniaWszystkie = ostrzezenia(j.optJSONArray("warnings"))
            val wynik = linkedMapOf<String, WzPogoda>()
            for (a in obiekty(obszary)) {
                val terc = a.optString("terc")
                if (terc.isEmpty() || a.optBoolean("noData", false)) continue
                // godziny gminy („hourly48” w obszarze), a gdy ich nie ma — powiatu
                val wlasne = godziny(a.optJSONArray("hourly48") ?: a.optJSONArray("hourly"))
                val g = wlasne.ifEmpty { godzinyPowiatu }
                val dzis = a.optJSONObject("today") ?: JSONObject()
                val dni = obiekty(a.optJSONArray("days")).take(7).map { d ->
                    WzDzien(
                        data = d.optString("date"), stan = tekst(d, "state"), min = liczba(d, "min"), max = liczba(d, "max"),
                        szansa = liczba(d, "precipChance")?.toInt() ?: 0, wschod = tekst(d, "sunrise"), zachod = tekst(d, "sunset"),
                    )
                }
                // Leszno: pomiar ze stacji bez stanu nieba — stan i opis z prognozy na bieżącą godzinę
                var stan = tekst(a, "state")
                var opis = tekst(a, "description")
                if (stan.isEmpty()) {
                    (g.lastOrNull { !it.czas.isAfter(teraz) } ?: g.firstOrNull())?.let {
                        stan = it.stan
                        opis = ""
                    }
                }
                val powiat = tekst(a, "county").ifEmpty { terc.take(4) }
                wynik[terc] = WzPogoda(
                    terc = terc, nazwa = tekst(a, "name").ifEmpty { terc }, powiat = powiat,
                    temp = liczba(a, "temperature") ?: liczba(a, "temp"), stan = stan, opis = opis, pomiar = WzCzas.iso(tekst(a, "observedAt")),
                    min = liczba(dzis, "min"), max = liczba(dzis, "max"), godziny = g, dni = dni,
                    ostrzezenia = ostrzezeniaWszystkie.filter { it.powiaty.isEmpty() || powiat in it.powiaty },
                    pobrano = teraz,
                    odczuwalna = liczba(a, "feelsLike"), wiatr = liczba(a, "windKmh"), porywy = liczba(a, "gustKmh"),
                    kierunek = tekst(a, "windDirText").ifEmpty { null }, wilgotnosc = liczba(a, "humidity"),
                    cisnienie = liczba(a, "pressure"), opadDzis = liczba(a, "precipTodayMm"),
                )
            }
            return wynik
        }

        /** Ostrzeżenia IMGW z „warnings” (także /weather/point, gdzie są już dla powiatu punktu). */
        fun ostrzezenia(a: JSONArray?): List<WzOstrzezenie> = obiekty(a).mapNotNull { w ->
            val doK = WzCzas.iso(w.optString("to")) ?: return@mapNotNull null
            WzOstrzezenie(
                zdarzenie = w.optString("event"), stopien = w.optInt("level", 1), kolor = w.optString("color", "#ffd84d").ifEmpty { "#ffd84d" },
                od = WzCzas.iso(w.optString("from")), doKiedy = doK,
                powiaty = w.optJSONArray("counties")?.let { a -> (0 until a.length()).map { a.optString(it) } }.orEmpty(),
            )
        }

        private fun obiekty(a: JSONArray?): List<JSONObject> = if (a == null) emptyList() else (0 until a.length()).mapNotNull { a.optJSONObject(it) }

        private fun godziny(a: JSONArray?): List<WzGodzina> = obiekty(a).mapNotNull { h ->
            val t = WzCzas.iso(h.optString("time")) ?: return@mapNotNull null
            WzGodzina(
                t, liczba(h, "temperature"), tekst(h, "state"), liczba(h, "precipChance")?.toInt() ?: 0,
                odczuwalna = liczba(h, "feelsLike"), wiatr = liczba(h, "windKmh"), kierunek = liczba(h, "windDir"),
            )
        }

        /** null w JSON (optString dałby „null”) */
        private fun tekst(o: JSONObject, k: String): String = if (o.isNull(k)) "" else o.optString(k)

        private fun liczba(o: JSONObject, k: String): Double? = if (o.isNull(k)) null else o.optDouble(k).takeUnless { it.isNaN() }
    }
}

/** To, co widżet pokazuje w danej chwili: „teraz” z pomiaru, a później z prognozy. */
data class WzStan(
    val jezyk: String,
    val nazwa: String,
    val temp: Double?,
    val stan: String,
    val noc: Boolean,
    val opis: String,
    val min: Double?,
    val max: Double?,
    val godziny: List<WzGodzina>,
    val dni: List<WzDzien>,
    val ostrzezenie: WzOstrzezenie?,
    val ileOstrzezen: Int,
    /** „Śnieg od ok. 10:00”: pierwszy opad w ciągu 12 godzin, gdy teraz nie pada */
    val opadOd: String?,
    /** TVML 2.13: szczegóły (odczuwalna, wiatr, wilgotność, ciśnienie, opad dziś, wschód i zachód słońca) */
    val odczuwalna: Double? = null,
    val wiatr: Double? = null,
    val porywy: Double? = null,
    /** skąd wieje, w stopniach */
    val kierunek: Double? = null,
    val wilgotnosc: Double? = null,
    val cisnienie: Double? = null,
    val opadDzis: Double? = null,
    /** „7:54” */
    val wschod: String = "",
    val zachod: String = "",
    /** TVML 2.14: „Włącz lokalizację” przy „Moim położeniu” bez zgody albo bez położenia */
    val dopisek: String? = null,
    /** TVML 2.14: pogoda z położenia telefonu (strzałka przed nazwą) */
    val zPolozenia: Boolean = false,
) {
    val tempTekst: String get() = WzLiczba.temp(temp, jezyk)
    val minMax: String get() = "${WzLiczba.temp(min, jezyk)} / ${WzLiczba.temp(max, jezyk)}"

    /** noc o danej godzinie według wschodu i zachodu dzisiejszego dnia (zapas: 7:30 i 16:00) */
    fun nocGodziny(d: ZonedDateTime, stanGodziny: String): Boolean {
        WzOpis.nocWymuszona(stanGodziny)?.let { return it }
        val c = d.withZoneSameInstant(Daty.strefa)
        val m = c.hour * 60 + c.minute
        return m < (WzCzas.minuty(dni.firstOrNull()?.wschod.orEmpty()) ?: 450) || m >= (WzCzas.minuty(dni.firstOrNull()?.zachod.orEmpty()) ?: 960)
    }

    /** Szczegóły do układu „Ze szczegółami”, w tej kolejności (tylko te, które serwer podał), jak na iPhonie. */
    fun szczegoly(ile: Int): List<WzSzczegol> {
        val l = mutableListOf<WzSzczegol>()
        odczuwalna?.let { l += WzSzczegol("odczuwalna", WzLiczba.stopnie(it), WzJezyk.t(jezyk, "Odczuwalna", "Feels like", "Відчувається")) }
        wiatr?.let { l += WzSzczegol("wiatr", WzLiczba.wiatr(it), WzJezyk.t(jezyk, "Wiatr", "Wind", "Вітер"), kierunek) }
        wilgotnosc?.let { l += WzSzczegol("wilgotnosc", WzLiczba.procent(it), WzJezyk.t(jezyk, "Wilgotność", "Humidity", "Вологість")) }
        cisnienie?.let { l += WzSzczegol("cisnienie", WzLiczba.cisnienie(it), WzJezyk.t(jezyk, "Ciśnienie", "Pressure", "Тиск")) }
        opadDzis?.let { l += WzSzczegol("opad", WzLiczba.mm(it, jezyk), WzJezyk.t(jezyk, "Opad dziś", "Rain today", "Опади сьогодні")) }
        if (wschod.isNotEmpty() && zachod.isNotEmpty()) {
            l += WzSzczegol("slonce", "$wschod–$zachod", WzJezyk.t(jezyk, "Wschód i zachód", "Sunrise and sunset", "Схід і захід"))
        }
        return l.take(ile)
    }
}

/** Jeden szczegół: [ikona] to nazwa ikony w [WzObrazki], [kierunek] — skąd wieje (strzałka pokazuje, dokąd). */
data class WzSzczegol(val ikona: String, val wartosc: String, val nazwa: String, val kierunek: Double? = null)

/** „WNW” z serwera → stopnie (strzałka zamiast liter, bo litery są angielskie). */
object WzKierunek {
    private val nazwy = listOf("N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW")
    fun stopnie(tekst: String): Double? = nazwy.indexOf(tekst.trim().uppercase()).takeIf { it >= 0 }?.let { it * 22.5 }
}

object WzCzas {
    fun iso(s: String?): ZonedDateTime? = if (s.isNullOrBlank() || s == "null") null else Daty.iso(s)

    fun godzina(d: ZonedDateTime): Int = d.withZoneSameInstant(Daty.strefa).hour

    /** „8:00”, a gdy nie dziś: „13.12, 8:00” */
    fun doKiedy(d: ZonedDateTime, teraz: ZonedDateTime): String {
        val w = d.withZoneSameInstant(Daty.strefa)
        val dzis = w.toLocalDate() == teraz.withZoneSameInstant(Daty.strefa).toLocalDate()
        return DateTimeFormatter.ofPattern(if (dzis) "H:mm" else "d.MM, H:mm").format(w)
    }

    /** „7:50” → minuty od północy */
    fun minuty(s: String): Int? {
        val p = s.split(':')
        if (p.size < 2) return null
        val h = p[0].trim().toIntOrNull() ?: return null
        val m = p[1].take(2).toIntOrNull() ?: return null
        return h * 60 + m
    }

    /** „07:54” → „7:54” */
    fun krotko(s: String): String = minuty(s)?.let { "${it / 60}:${String.format(Locale.US, "%02d", it % 60)}" } ?: s

    /** „Dziś”, „Pt”, „Sb” (prognoza dzienna w pasku) */
    fun dzienKrotki(data: String, indeks: Int, jezyk: String): String = dzienTygodnia(data, indeks, jezyk).substringBefore(' ')

    fun dzienTygodnia(data: String, indeks: Int, jezyk: String): String {
        if (indeks == 0) return WzJezyk.t(jezyk, "Dziś", "Today", "Сьогодні")
        val d = runCatching { LocalDate.parse(data) }.getOrNull() ?: return data
        // DayOfWeek: 1 poniedziałek … 7 niedziela → 0 niedziela jak na iPhonie
        val dt = d.dayOfWeek.value % 7
        val nazwy = when (jezyk) {
            "uk" -> listOf("Нд", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб")
            "en" -> listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")
            else -> listOf("Nd", "Pn", "Wt", "Śr", "Cz", "Pt", "Sb")
        }
        return "${nazwy[dt]} ${d.dayOfMonth}"
    }
}

object WzLiczba {
    /** „−0,7°”, „1,2°”, „−1°” (przecinek po polsku i ukraińsku, prawdziwy minus) */
    fun temp(v: Double?, jezyk: String, stopien: Boolean = true): String {
        v ?: return "–"
        var r = Math.round(v * 10) / 10.0
        if (kotlin.math.abs(r) < 0.05) r = 0.0
        val calk = r == Math.floor(r)
        var s = if (calk) String.format(Locale.US, "%.0f", r) else String.format(Locale.US, "%.1f", r)
        if (jezyk != "en") s = s.replace('.', ',')
        s = s.replace("-", "−")
        return s + if (stopien) "°" else ""
    }

    /** „−4°” — pełne stopnie (odczuwalna) */
    fun stopnie(v: Double?): String {
        v ?: return "–"
        val r = Math.round(v).toInt()
        return (if (r < 0) "−" else "") + "${kotlin.math.abs(r)}°"
    }

    fun wiatr(v: Double?): String = v?.let { "${Math.round(it)} km/h" } ?: "–"
    fun procent(v: Double?): String = v?.let { "${Math.round(it)}%" } ?: "–"
    fun cisnienie(v: Double?): String = v?.let { "${Math.round(it)} hPa" } ?: "–"

    /** „0,4 mm” */
    fun mm(v: Double?, jezyk: String): String = v?.let { temp(it, jezyk, stopien = false) + " mm" } ?: "–"
}

object WzOpis {
    val opady = setOf("drizzle", "rain-light", "rain", "rain-heavy", "freezing-rain", "snow", "sleet", "hail", "storm")
    private val stany = setOf(
        "clear", "mostly-clear", "partly-cloudy", "overcast", "fog", "drizzle", "rain-light", "rain", "rain-heavy",
        "freezing-rain", "snow", "sleet", "hail", "storm", "wind", "heat", "frost",
    )

    /** Stan z API (snowy, cloudy-night…) → stan zestawu ikon (snow, overcast…) */
    fun zestaw(stan: String): String {
        val k = stan.trim().lowercase()
        IkonyPogodyStrony.alias(k)?.let { return it.first }
        return if (k in stany) k else "overcast"
    }

    /** Polskie nazwy wszystkich stanów: opis z serwera spoza tej listy jest brany wprost (np. „Zamglenia”). */
    val nazwyPl: Set<String> by lazy { (stany + "overcast").map { nazwa(it, "pl") }.toSet() }

    fun nocWymuszona(stan: String): Boolean? = IkonyPogodyStrony.alias(stan.trim().lowercase())?.second

    fun nazwa(stan: String, j: String): String = when (zestaw(stan)) {
        "clear" -> WzJezyk.t(j, "Bezchmurnie", "Clear", "Ясно")
        "mostly-clear" -> WzJezyk.t(j, "Przeważnie pogodnie", "Mostly clear", "Переважно ясно")
        "partly-cloudy" -> WzJezyk.t(j, "Częściowe zachmurzenie", "Partly cloudy", "Мінлива хмарність")
        "fog" -> WzJezyk.t(j, "Mgła", "Fog", "Туман")
        "drizzle" -> WzJezyk.t(j, "Mżawka", "Drizzle", "Мряка")
        "rain-light" -> WzJezyk.t(j, "Słaby deszcz", "Light rain", "Невеликий дощ")
        "rain" -> WzJezyk.t(j, "Deszcz", "Rain", "Дощ")
        "rain-heavy" -> WzJezyk.t(j, "Ulewa", "Heavy rain", "Злива")
        "freezing-rain" -> WzJezyk.t(j, "Marznący deszcz", "Freezing rain", "Крижаний дощ")
        "snow" -> WzJezyk.t(j, "Śnieg", "Snow", "Сніг")
        "sleet" -> WzJezyk.t(j, "Deszcz ze śniegiem", "Sleet", "Дощ зі снігом")
        "hail" -> WzJezyk.t(j, "Grad", "Hail", "Град")
        "storm" -> WzJezyk.t(j, "Burza", "Thunderstorm", "Гроза")
        "wind" -> WzJezyk.t(j, "Wietrznie", "Windy", "Вітряно")
        "heat" -> WzJezyk.t(j, "Upał", "Heat", "Спека")
        "frost" -> WzJezyk.t(j, "Mróz", "Frost", "Мороз")
        else -> WzJezyk.t(j, "Pochmurno", "Cloudy", "Хмарно")
    }
}

/**
 * Pobieranie i pamięć: jedna odpowiedź serwera ma wszystkie miejsca, więc kolejne widżety biorą ją z pamięci
 * (plik w filesDir, żeby system go nie wyczyścił). Miejsce każdego widżetu w ustawieniach „tvml”.
 */
object WzMagazyn {
    private const val ADRES = "https://tvml.pl/"
    private const val PLIK = "widzet-pogoda.json"
    /** świeże dane wystarczają na 10 minut (kilka widżetów naraz pyta tylko raz) */
    private const val WAZNOSC_MIN = 10L

    @Volatile private var wPamieci: Pair<Long, Map<String, WzPogoda>>? = null

    private fun plik(k: Context) = File(k.filesDir, PLIK)

    fun kluczMiejsca(idWidzetu: Int) = "widzet-miejsce-$idWidzetu"

    fun miejsce(k: Context, idWidzetu: Int): String =
        k.getSharedPreferences("tvml", Context.MODE_PRIVATE).getString(kluczMiejsca(idWidzetu), null)
            ?.takeIf { t -> t == WzMiejsceOpis.MOJE || WzMiejsceOpis.wszystkie.any { it.terc == t } } ?: WzMiejsceOpis.LESZNO

    fun ustawMiejsce(k: Context, idWidzetu: Int, terc: String) {
        k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit().putString(kluczMiejsca(idWidzetu), terc).apply()
    }

    fun usunMiejsca(k: Context, id: IntArray) {
        val e = k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit()
        id.forEach { e.remove(kluczMiejsca(it)) }
        e.apply()
    }

    /**
     * Zapis odpowiedzi serwera (tylko to, czego widżet potrzebuje: obszary bez geometrii, godziny, ostrzeżenia).
     * Wołane przez widżet po pobraniu i przez aplikację, gdy sama pobierze pogodę.
     */
    fun zapamietaj(k: Context, j: JSONObject) {
        val maly = JSONObject()
        j.optJSONObject("map")?.optJSONArray("areas")?.let { maly.put("map", JSONObject().put("areas", it)) }
        j.optJSONArray("hourly48")?.let { maly.put("hourly48", it) }
        j.optJSONArray("warnings")?.let { maly.put("warnings", it) }
        val teraz = System.currentTimeMillis()
        maly.put("pobrano", teraz)
        runCatching {
            val p = plik(k)
            val tmp = File(p.parentFile, "$PLIK.tmp")
            tmp.writeText(maly.toString())
            tmp.renameTo(p)
        }
        wPamieci = null
    }

    /** Wszystkie miejsca z pamięci telefonu (z czasem pobrania) albo pusto. */
    fun zPamieci(k: Context): Pair<Long, Map<String, WzPogoda>> {
        wPamieci?.let { return it }
        val p = plik(k)
        if (!p.exists()) return 0L to emptyMap()
        val wynik = runCatching {
            val j = JSONObject(p.readText())
            val kiedy = j.optLong("pobrano", p.lastModified())
            val chwila = java.time.Instant.ofEpochMilli(kiedy).atZone(Daty.strefa)
            kiedy to WzPogoda.wszystkie(j, chwila)
        }.getOrDefault(0L to emptyMap())
        wPamieci = wynik
        return wynik
    }

    /** Pogoda miejsca: z pamięci, gdy świeża, inaczej z serwera; bez sieci ostatnia zapamiętana (może być starsza). */
    suspend fun pogoda(k: Context, terc: String): WzPogoda? {
        // TVML 2.14: „Moje położenie” — pogoda punktu z /weather/point (WidzetPolozenie.kt)
        if (terc == WzMiejsceOpis.MOJE) return WzPunkt.pogoda(k)
        val (kiedy, pamiec) = zPamieci(k)
        val swieza = System.currentTimeMillis() - kiedy < WAZNOSC_MIN * 60_000
        if (swieza) pamiec[terc]?.let { return it }
        pobierz()?.let { j ->
            zapamietaj(k, j)
            val nowe = zPamieci(k).second
            (nowe[terc] ?: nowe[WzMiejsceOpis.LESZNO])?.let { return it }
        }
        return pamiec[terc] ?: pamiec[WzMiejsceOpis.LESZNO]
    }

    /** /api/v1/weather/details (zapas: tvml-app.php?route=) z platform=android i wersją, jak widżet na iPhonie. */
    suspend fun pobierz(): JSONObject? = withContext(Dispatchers.IO) {
        val wersja = Wersja.biezaca
        val agent = "TVML-Widzet/$wersja (Android ${Build.VERSION.RELEASE})"
        for (sciezka in listOf("api/v1/weather/details?", "tvml-app.php?route=weather/details&")) {
            val j = runCatching {
                val p = URL("$ADRES${sciezka}platform=android&version=$wersja").openConnection() as HttpURLConnection
                try {
                    p.connectTimeout = 15_000
                    p.readTimeout = 15_000
                    p.setRequestProperty("User-Agent", agent)
                    p.setRequestProperty("Accept", "application/json")
                    if (p.responseCode != 200) null else JSONObject(p.inputStream.bufferedReader().use { it.readText() })
                } finally {
                    p.disconnect()
                }
            }.getOrNull() ?: continue
            val tresc = j.optJSONObject("data") ?: j
            if ((tresc.optJSONObject("map")?.optJSONArray("areas")?.length() ?: 0) > 0) return@withContext tresc
        }
        null
    }
}

/** Przykład do podglądu (galeria widżetów, karta w aplikacji bez danych), jak na makiecie z Figmy. */
object WzPrzyklad {
    fun stan(jezyk: String, ostrzezenie: Boolean = true): WzStan {
        val teraz = ZonedDateTime.now(Daty.strefa)
        val pelna = teraz.withMinute(0).withSecond(0).withNano(0)
        val stany = listOf("cloudy", "cloudy", "snowy", "cloudy", "snowy", "snowy", "cloudy", "cloudy")
        val temps = listOf(-0.7, -0.6, -0.5, -0.1, 0.2, 0.1, -0.4, -0.9)
        val szanse = listOf(0, 0, 0, 25, 75, 60, 20, 0)
        val godziny = (0 until 8).map { i -> WzGodzina(pelna.plusHours(i + 1L), temps[i], stany[i], szanse[i]) }
        val dni = listOf(
            listOf(100, -1.0, 1.2, "snowy"), listOf(100, -2.3, 0.1, "snowy"), listOf(67, -3.3, -0.4, "snowy"),
            listOf(67, -4.9, 2.1, "freezing-rain"), listOf(33, 1.5, 4.2, "foggy"), listOf(10, 0.8, 3.9, "cloudy"), listOf(0, -1.6, 2.4, "sunny"),
        ).mapIndexed { i, d ->
            WzDzien(teraz.toLocalDate().plusDays(i.toLong()).toString(), d[3] as String, d[1] as Double, d[2] as Double, d[0] as Int, "7:51", "15:42")
        }
        val o = WzOstrzezenie("Oblodzenie", 1, "#ffd84d", teraz.minusHours(1), teraz.plusHours(3), listOf("3063", "3013"))
        return WzStan(
            jezyk = jezyk, nazwa = "Leszno", temp = -0.7, stan = "cloudy", noc = false, opis = WzOpis.nazwa("cloudy", jezyk),
            min = -1.0, max = 1.2, godziny = godziny, dni = dni, ostrzezenie = if (ostrzezenie) o else null, ileOstrzezen = if (ostrzezenie) 1 else 0,
            opadOd = WzJezyk.t(jezyk, "Śnieg od ok. 10:00", "Snow from about 10:00", "Сніг приблизно з 10:00"),
            odczuwalna = -4.2, wiatr = 14.0, porywy = 27.0, kierunek = 270.0, wilgotnosc = 92.0, cisnienie = 1016.0, opadDzis = 0.4,
            wschod = "7:51", zachod = "15:42",
        )
    }
}
