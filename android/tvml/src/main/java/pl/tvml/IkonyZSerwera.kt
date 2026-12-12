package pl.tvml

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.caverock.androidsvg.SVG
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * Ikony pogody z serwera (config.weatherIcons, format 1, TVML 2.4; Karol 29.11: nowe ikony w aplikacji bez nowej
 * wersji w sklepie). Plik ikony-pogody.json powstaje przy każdym wdrożeniu strony z jej weather-icons.js:
 * icons[stan].day|night to SVG jako tekst (kolory w atrybutach, bez CSS), api[klucz] = {state, night} to ALIASES
 * strony 1:1. Rysuje je androidsvg, tak jak ikony wbudowane (bez filtra feDropShadow). TVML 2.9: ten sam plik daje też
 * ruchome ikony ([IkonaRuchoma]): rysunki z uzgodnionego podzbioru SVG i animacje (keyframes, combos, timings).
 * Bez pola, przy innym formacie, wyłączniku features.weatherIconsRemote, błędzie pobrania, złym SVG albo brakującym
 * stanie zostają ikony wbudowane ([IkonyPogodyStrony]). Plik idzie przez pamięć [Siec] (ETag, ?v=), także bez internetu.
 */
object IkonyZSerwera {
    const val FORMAT = 1

    private class Zestaw(
        val wersja: String, val ikony: Map<String, String>, val aliasy: Map<String, Pair<String, Boolean?>>,
        val rysunki: Map<String, RysunekIkony>, val animacje: Map<String, AnimacjaIkony>,
    )

    @Volatile private var zestaw: Zestaw? = null
    @Volatile private var wczytywana: String? = null

    /** Rośnie po każdej zmianie zestawu, żeby ikony na ekranie narysowały się od nowa. */
    var pokolenie by mutableIntStateOf(0)
        private set

    val wersja: String? get() = zestaw?.wersja

    /** SVG stanu z serwera albo null (wtedy wbudowany). */
    fun svg(stan: String, noc: Boolean): String? = zestaw?.ikony?.get(klucz(stan, noc))

    /** Stan zestawu i wymuszona pora dla klucza z /api/v1/weather (api[klucz]) albo null (wtedy tabela wbudowana). */
    fun alias(klucz: String): Pair<String, Boolean?>? = zestaw?.aliasy?.get(klucz)

    /** TVML 2.9: rysunek do ruchomej ikony (stan już rozwiązany, jak w [IkonyPogodyStrony.stan]) albo null. */
    internal fun rysunek(stan: String, noc: Boolean): RysunekIkony? = zestaw?.rysunki?.get(klucz(stan, noc))

    /** TVML 2.9: animacje według klas elementu (combos), wspólne dla wszystkich rysunków zestawu. */
    internal val animacje: Map<String, AnimacjaIkony> get() = zestaw?.animacje ?: emptyMap()

    private fun klucz(stan: String, noc: Boolean) = "$stan|" + if (noc) "n" else "d"

    /** Z config: nowa wersja pobiera się w tle; brak pola, inny format albo wyłącznik = wbudowane ikony. */
    fun zKonfiguracji(j: JSONObject?, wlaczone: Boolean, zakres: CoroutineScope) {
        val wersja = j?.s("version")?.trim().orEmpty()
        val adres = j?.s("url")?.trim().orEmpty()
        val dobry = wlaczone && j != null && j.i("format") == FORMAT && wersja.isNotEmpty() && adres.startsWith("https://tvml.pl/")
        if (!dobry) {
            if (zestaw != null) {
                zestaw = null
                pokolenie++
            }
            return
        }
        if (zestaw?.wersja == wersja || wczytywana == wersja) return
        wczytywana = wersja
        zakres.launch {
            val nowy = runCatching { wczytaj(adres, wersja) }.getOrNull()
            if (wczytywana == wersja) wczytywana = null
            if (nowy != null) {
                zestaw = nowy
                pokolenie++
            }
            if (BuildConfig.DEBUG) android.util.Log.d("TVML-Ikony", if (nowy != null) "z serwera $wersja: ${nowy.ikony.size} ikon, ${nowy.rysunki.size} ruchomych, ${nowy.animacje.size} animacji" else "wbudowane (błąd $adres)")
        }
    }

    private suspend fun wczytaj(adres: String, wersja: String): Zestaw? {
        val j = Siec.json(adres) as? JSONObject ?: return null
        if (j.i("format") != FORMAT) return null
        return withContext(Dispatchers.Default) {
            val ikony = mutableMapOf<String, String>()
            val ic = j.o("icons")
            for (stan in ic.keys()) {
                val o = ic.optJSONObject(stan) ?: continue
                for ((pole, noc) in listOf("day" to false, "night" to true)) {
                    val svg = o.s(pole).trim()
                    // tylko SVG, które androidsvg potrafi przeczytać; reszta stanów z ikon wbudowanych
                    if (svg.startsWith("<svg") && svg.length < 200_000 && runCatching { SVG.getFromString(svg) }.isSuccess) {
                        ikony[klucz(stan, noc)] = svg
                    }
                }
            }
            if (ikony.isEmpty()) return@withContext null
            val api = j.o("api")
            val aliasy = mutableMapOf<String, Pair<String, Boolean?>>()
            for (k in api.keys()) {
                val o = api.optJSONObject(k) ?: continue
                val stan = o.s("state").trim().ifEmpty { null } ?: continue
                aliasy[k.lowercase()] = stan to (if (o.ma("night")) o.optBoolean("night") else null)
            }
            // TVML 2.9: rysunki i animacje do ruchomych ikon; rysunek spoza podzbioru = ta ikona bez ruchu
            val rysunki = mutableMapOf<String, RysunekIkony>()
            for ((k, svg) in ikony) ParserIkonySVG.rysunek(svg)?.let { rysunki[k] = it }
            val krzywe = mutableMapOf<String, DoubleArray>()
            val tm = j.o("timings")
            for (k in tm.keys()) tm.optJSONArray(k)?.takeIf { it.length() == 4 }?.let { a -> krzywe[k] = DoubleArray(4) { a.optDouble(it, 0.0) } }
            val klatki = j.o("keyframes")
            val animacje = mutableMapOf<String, AnimacjaIkony>()
            val cb = j.o("combos")
            for (klasy in cb.keys()) {
                val c = cb.optJSONObject(klasy) ?: continue
                val lista = klatki.optJSONArray(c.s("name"))?.obiekty() ?: continue
                AnimacjaIkony.z(c, lista, krzywe)?.let { animacje[klasy] = it }
            }
            Zestaw(wersja, ikony, aliasy, rysunki, animacje)
        }
    }
}
