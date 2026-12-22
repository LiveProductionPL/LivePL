package pl.tvml

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/**
 * TVML 2.15: dane wersji na telewizor (TvActivity). Te same trasy API co w telefonie (Magazyn), ale tylko to, co
 * pokazuje telewizor: wiadomości, filmy, pogoda ze szczegółami (ostrzeżenia IMGW, prognozy Kasi), „Tydzień
 * w regionie” i program na żywo. Bez powiadomień, widżetów i układu Startu z panelu.
 */
class DaneTv(private val zakres: CoroutineScope) {
    var artykuly by mutableStateOf<List<Artykul>>(emptyList())
    var filmy by mutableStateOf<List<Film>>(emptyList())
    var pogoda by mutableStateOf<Pogoda?>(null)
    var szczegoly by mutableStateOf<SzczegolyPogody?>(null)
    var tydzien by mutableStateOf<List<OdcinekTygodnia>>(emptyList())
    /** Program „Stream FB” nadawany teraz; null = karty „Na żywo” nie ma (serwer zwraca go tylko w trakcie). */
    var naZywo by mutableStateOf<ProgramNaZywo?>(null)
    /** Pierwsze pobieranie trwa (bez niczego na ekranie). */
    var laduje by mutableStateOf(true)
    /** Nic nie przyszło (brak internetu i pustej pamięci). */
    var blad by mutableStateOf(false)

    /** Prognozy pogody Kasi jako pliki mp4 (grają w aplikacji); nagrania z YouTube pomijamy. */
    val prognozy: List<SzczegolyPogody.Nagranie> get() = szczegoly?.nagrania.orEmpty().filter { it.plik != null }

    private var ostatnio = 0L

    suspend fun odswiez(wymus: Boolean = false) {
        if (!wymus && System.currentTimeMillis() - ostatnio < 120_000) return
        coroutineScope {
            val k = async { Siec.v1Obiekt("config") }
            val a = async { Siec.v1Obiekt("articles", mapOf("limit" to "30")) }
            val f = async { Siec.v1Obiekt("videos", mapOf("limit" to "30")) }
            val p = async { Siec.v1Obiekt("weather") }
            val s = async { Siec.v1Obiekt("weather/details") }
            val t = async { Siec.v1Obiekt("week", mapOf("limit" to "12")) }
            val l = async { runCatching { ProgramyNaZywo.pobierz() }.getOrNull() }
            k.await()?.let { konf ->
                Jezyk.zKonfiguracji(konf)
                // ikony pogody z serwera, jak na stronie i w telefonie (jeden zestaw WeatherIcons)
                IkonyZSerwera.zKonfiguracji(konf.optJSONObject("weatherIcons"), Funkcje.z(konf.optJSONObject("features")).wlaczona(Funkcje.IKONY_POGODY), zakres)
            }
            a.await()?.let { artykuly = Artykul.widoczne(it.lista("items")) }
            f.await()?.let { j -> filmy = j.lista("items").map(::Film).filter { it.id.isNotEmpty() } }
            p.await()?.let { if (it.ma("current")) pogoda = Pogoda(it) }
            s.await()?.let { j -> SzczegolyPogody.z(j)?.let { szczegoly = it } }
            t.await()?.let { j -> tydzien = j.lista("odcinki").mapNotNull(OdcinekTygodnia::z) }
            naZywo = l.await()
        }
        laduje = false
        blad = artykuly.isEmpty() && filmy.isEmpty() && pogoda == null
        if (!blad) ostatnio = System.currentTimeMillis()
    }

    /** Sama transmisja (co minutę, jak pasek w telefonie): karta pojawia się i znika bez odświeżania reszty. */
    suspend fun sprawdzNaZywo() {
        naZywo = runCatching { ProgramyNaZywo.pobierz() }.getOrNull()
    }

    suspend fun artykul(id: Int): Artykul? =
        Siec.v1Obiekt("articles/$id")?.takeIf { it.ma("id") }?.let { Artykul(it) }
}
