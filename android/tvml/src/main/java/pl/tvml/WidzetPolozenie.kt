package pl.tvml

import android.content.Context
import android.location.Address
import android.location.Geocoder
import android.os.Build
import androidx.glance.appwidget.updateAll
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.util.Locale
import kotlin.coroutines.resume

/** Zapisany punkt „Moje położenie”: współrzędne już zaokrąglone do 0,05°, nazwa z geokodera telefonu (w języku [jezyk]). */
data class WzPunktZapisany(val lat: Double, val lon: Double, val nazwa: String?, val jezyk: String, val kiedy: Long)

/**
 * TVML 2.14: „Moje położenie” w widżecie pogody (Karol 18.12.2026: „jak ktos jedzie np. do wroclawia to pokazuje mu
 * wroclawska temp”; plan zatwierdzony: „Tak, rób tak”). Uzgodnione 1:1 z TVML iOS:
 * - pogoda z GET /api/v1/weather/point z położeniem w nagłówku X-TVML-Polozenie: „51.10,17.05” (TVML Connect, PR 497
 *   w Panel-TVML, docs/aplikacje-2-14-pogoda-punkt.md: log serwera zapisuje adres z zapytaniem, a nagłówków nie, więc
 *   położenie nigdzie się nie zapisuje); Meteo TVML, w 8 gminach z mapy dane TVML i terc, ostrzeżenia IMGW powiatu,
 *   w którym leży punkt, poza Polską pusta lista;
 * - telefon wysyła tylko współrzędne zaokrąglone do 0,05° (ok. 5 km), nazwę miejsca bierze z geokodera telefonu,
 *   a gdy jej nie ma: „Moje położenie” / „My location” / „Моє місцезнаходження”;
 * - bez zgody albo bez położenia: Leszno z dopiskiem „Włącz lokalizację”.
 * Tylko przybliżona lokalizacja „podczas używania aplikacji”, bez dostępu w tle (ACCESS_BACKGROUND_LOCATION wymaga
 * w Google Play deklaracji z filmem): położenie odświeża się, gdy TVML jest na ekranie — przy otwarciu aplikacji
 * i po stuknięciu w widżet (otwiera aplikację). Sama pogoda dla zapisanego punktu odświeża się w tle jak dotąd.
 */
object WzPunkt {
    private const val ADRES = "https://tvml.pl/"
    private const val PLIK = "widzet-punkt.json"
    private const val KLUCZ = "widzet-punkt"
    /** świeża pogoda punktu wystarcza na 10 minut, jak pogoda 8 miejsc */
    private const val WAZNOSC_MIN = 10L
    /** położenie najwyżej co 5 minut (każde otwarcie aplikacji) */
    private const val ODSTEP_MS = 5 * 60_000L

    @Volatile private var ostatniaProba = 0L

    /** 0,05° (ok. 5,5 km na szerokości, 3,5 km na długości w Polsce), jak na iPhonie */
    fun zaokraglij(v: Double): Double = Math.round(v * 20) / 20.0

    fun nazwaZapasowa(j: String) = WzJezyk.t(j, "Moje położenie", "My location", "Моє місцезнаходження")

    fun zapisany(k: Context): WzPunktZapisany? {
        val s = k.getSharedPreferences("tvml", Context.MODE_PRIVATE).getString(KLUCZ, null) ?: return null
        return runCatching {
            val j = JSONObject(s)
            WzPunktZapisany(
                j.getDouble("lat"), j.getDouble("lon"), j.optString("nazwa").takeIf { !j.isNull("nazwa") && it.isNotBlank() },
                j.optString("jezyk", "pl"), j.optLong("kiedy"),
            )
        }.getOrNull()
    }

    private fun zapisz(k: Context, p: WzPunktZapisany) {
        val j = JSONObject().put("lat", p.lat).put("lon", p.lon).put("nazwa", p.nazwa ?: JSONObject.NULL).put("jezyk", p.jezyk).put("kiedy", p.kiedy)
        k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit().putString(KLUCZ, j.toString()).apply()
    }

    /** Przy każdym otwarciu aplikacji (MainActivity.onResume): położenie, gdy jakiś widżet ma „Moje położenie”. */
    fun poOtwarciu(k: Context) {
        val a = k.applicationContext
        zakresWidzetow.launch(Dispatchers.IO) {
            if (Lokalizator.maZgode(a) && WidzetyPogody.uzywaPolozenia(a)) runCatching { odswiez(a) }
        }
    }

    /**
     * Bieżące położenie (aplikacja na ekranie), zaokrąglone i zapisane; przy nowym punkcie także nazwa miejsca, pogoda
     * i przerysowanie widżetów. [wymus] — bez odstępu 5 minut (wybór „Moje położenie” w ustawieniach widżetu).
     */
    suspend fun odswiez(k: Context, wymus: Boolean = false): Boolean {
        if (!Lokalizator.maZgode(k)) return false
        val teraz = System.currentTimeMillis()
        if (!wymus && teraz - ostatniaProba < ODSTEP_MS) return false
        ostatniaProba = teraz
        val l = Lokalizator.pobierz(k) ?: return false
        val lat = zaokraglij(l.latitude)
        val lon = zaokraglij(l.longitude)
        val jezyk = WzJezyk.aplikacji(k)
        val stary = zapisany(k)
        val ten = stary != null && stary.lat == lat && stary.lon == lon
        // nazwa z geokodera telefonu (dokładne położenie zostaje w telefonie i w usłudze systemu), tylko przy nowym punkcie
        val nazwa = if (ten && stary?.nazwa != null && stary.jezyk == jezyk) stary.nazwa
        else nazwaMiejsca(k, l.latitude, l.longitude, jezyk) ?: stary?.nazwa?.takeIf { ten }
        zapisz(k, WzPunktZapisany(lat, lon, nazwa, jezyk, teraz))
        if (!ten) plik(k).delete()
        pogoda(k)
        WzZmiany.zglos()
        runCatching { WidzetPogody().updateAll(k) }
        return true
    }

    /**
     * Pogoda „Mojego położenia” dla widżetu, ustawień i wygaszacza. Bez zgody albo bez położenia: Leszno z dopiskiem
     * „Włącz lokalizację”. W 8 gminach z mapy (serwer podał terc): dane TVML tego miejsca, jak przy wyborze z listy.
     */
    suspend fun pogoda(k: Context): WzPogoda? {
        val p = zapisany(k)
        if (p == null || !Lokalizator.maZgode(k)) return WzMagazyn.pogoda(k, WzMiejsceOpis.LESZNO)?.copy(bezPolozenia = true)
        val (kiedy, zapisana) = zPliku(k, p)
        val swieza = System.currentTimeMillis() - kiedy < WAZNOSC_MIN * 60_000
        var tresc = if (swieza) zapisana else null
        var pobrano = kiedy
        if (tresc == null) {
            val teraz = System.currentTimeMillis()
            // area.noData (model nie odpowiedział): nie zapisujemy, zostaje ostatnia dobra pogoda punktu
            pobierz(p.lat, p.lon)?.takeIf { zOdpowiedzi(it, Instant.ofEpochMilli(teraz).atZone(Daty.strefa)) != null }?.let {
                pobrano = teraz
                zapiszPlik(k, p, it, pobrano)
                tresc = it
            }
        }
        // bez sieci: ostatnia pogoda tego punktu (może być starsza); bez niej Leszno, żeby widżet nie był pusty
        val j = tresc ?: zapisana ?: return WzMagazyn.pogoda(k, WzMiejsceOpis.LESZNO)
        val w = zOdpowiedzi(j, Instant.ofEpochMilli(pobrano).atZone(Daty.strefa)) ?: return WzMagazyn.pogoda(k, WzMiejsceOpis.LESZNO)
        // terc na górze odpowiedzi (null poza 8 gminami), zapasowo terc samego obszaru
        val d = j.optJSONObject("data") ?: j
        val gornyTerc = if (d.isNull("terc")) "" else d.optString("terc")
        val gmina = listOf(gornyTerc, w.terc).firstOrNull { t -> WzMiejsceOpis.wszystkie.any { it.terc == t } }
        val wynik = gmina?.let { WzMagazyn.pogoda(k, it) } ?: w
        return wynik.copy(nazwa = p.nazwa ?: WzMiejsceOpis.MOJE, zPolozenia = true)
    }

    /**
     * Odpowiedź /weather/point (specyfikacja TVML iOS dla TVML Connect, 18.12.2026): {version, generatedAt, terc|null,
     * area — ten sam kształt co element map.areas z /weather/details, warnings — tylko powiat punktu}, w „data” albo
     * bez opakowania. Zapasowo całe miejsce wprost w odpowiedzi.
     */
    fun zOdpowiedzi(j: JSONObject, pobrano: java.time.ZonedDateTime): WzPogoda? {
        val d = j.optJSONObject("data") ?: j
        val obszar = d.optJSONObject("area") ?: d.optJSONObject("place") ?: d
        val kopia = JSONObject(obszar.toString())
        val terc = if (kopia.isNull("terc")) "" else kopia.optString("terc")
        if (terc.isEmpty()) kopia.put("terc", WzMiejsceOpis.MOJE)
        val opak = JSONObject().put("map", JSONObject().put("areas", JSONArray().put(kopia)))
        if (!kopia.has("hourly48") && !kopia.has("hourly")) d.optJSONArray("hourly48")?.let { opak.put("hourly48", it) }
        val w = WzPogoda.wszystkie(opak, pobrano)[kopia.optString("terc")] ?: return null
        // ostrzeżenia serwer już wybrał dla powiatu punktu (poza Polską pusta lista)
        return w.copy(ostrzezenia = WzPogoda.ostrzezenia(d.optJSONArray("warnings") ?: kopia.optJSONArray("warnings")))
    }

    private fun plik(k: Context) = File(k.filesDir, PLIK)

    /** Pogoda punktu z pliku (z czasem pobrania), tylko gdy dotyczy tych samych współrzędnych. */
    private fun zPliku(k: Context, p: WzPunktZapisany): Pair<Long, JSONObject?> = runCatching {
        val j = JSONObject(plik(k).readText())
        if (j.getDouble("lat") != p.lat || j.getDouble("lon") != p.lon) 0L to null
        else j.optLong("pobrano") to j.optJSONObject("odpowiedz")
    }.getOrDefault(0L to null)

    private fun zapiszPlik(k: Context, p: WzPunktZapisany, j: JSONObject, kiedy: Long) {
        runCatching {
            val w = JSONObject().put("lat", p.lat).put("lon", p.lon).put("pobrano", kiedy).put("odpowiedz", j)
            val tmp = File(k.filesDir, "$PLIK.tmp")
            tmp.writeText(w.toString())
            tmp.renameTo(plik(k))
        }
    }

    /**
     * /api/v1/weather/point (zapas: tvml-app.php?route=) z platform=android i wersją; zaokrąglone współrzędne tylko
     * w nagłówku X-TVML-Polozenie (nie w adresie, który trafia do logu serwera). Odpowiedź ma Vary: X-TVML-Polozenie
     * i Cache-Control: private — bez pamięci podręcznej po adresie (useCaches = false, własny plik po współrzędnych).
     */
    private suspend fun pobierz(lat: Double, lon: Double): JSONObject? = withContext(Dispatchers.IO) {
        val wersja = Wersja.biezaca
        val agent = "TVML-Widzet/$wersja (Android ${Build.VERSION.RELEASE})"
        val polozenie = String.format(Locale.US, "%.2f,%.2f", lat, lon)
        for (sciezka in listOf("api/v1/weather/point?", "tvml-app.php?route=weather/point&")) {
            val j = runCatching {
                val p = URL("$ADRES${sciezka}platform=android&version=$wersja").openConnection() as HttpURLConnection
                try {
                    p.connectTimeout = 15_000
                    p.readTimeout = 15_000
                    p.useCaches = false
                    p.setRequestProperty("User-Agent", agent)
                    p.setRequestProperty("Accept", "application/json")
                    p.setRequestProperty("X-TVML-Polozenie", polozenie)
                    if (p.responseCode != 200) null else JSONObject(p.inputStream.bufferedReader().use { it.readText() })
                } finally {
                    p.disconnect()
                }
            }.getOrNull() ?: continue
            val d = j.optJSONObject("data") ?: j
            val o = d.optJSONObject("area") ?: d.optJSONObject("place") ?: d
            if (o.has("temperature") || o.has("temp") || o.has("days") || o.has("hourly48")) return@withContext j
        }
        null
    }

    /** Miejscowość z geokodera telefonu w języku aplikacji („Wrocław”); null, gdy telefon jej nie zna. */
    private suspend fun nazwaMiejsca(k: Context, lat: Double, lon: Double, jezyk: String): String? {
        if (!Geocoder.isPresent()) return null
        val loc = when (jezyk) {
            "uk" -> Locale.forLanguageTag("uk-UA")
            "en" -> Locale.forLanguageTag("en-GB")
            else -> Locale.forLanguageTag("pl-PL")
        }
        val g = Geocoder(k, loc)
        val adresy: List<Address>? = withTimeoutOrNull<List<Address>?>(8_000) {
            if (Build.VERSION.SDK_INT >= 33) {
                suspendCancellableCoroutine<List<Address>?> { c ->
                    g.getFromLocation(lat, lon, 1, object : Geocoder.GeocodeListener {
                        override fun onGeocode(addresses: MutableList<Address>) {
                            if (c.isActive) c.resume(addresses)
                        }

                        override fun onError(errorMessage: String?) {
                            if (c.isActive) c.resume(null)
                        }
                    })
                }
            } else {
                withContext(Dispatchers.IO) {
                    @Suppress("DEPRECATION")
                    runCatching<List<Address>?> { g.getFromLocation(lat, lon, 1) }.getOrNull()
                }
            }
        }
        val a = adresy?.firstOrNull() ?: return null
        return (a.locality ?: a.subLocality)?.trim()?.takeIf { it.isNotEmpty() }
    }
}
