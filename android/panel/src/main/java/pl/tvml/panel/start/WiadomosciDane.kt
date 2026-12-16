package pl.tvml.panel.start

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject

// „Wiadomości” (Karol 16.12.2026): rozmowy w redakcji, każdy z każdym, cała redakcja i asystenci AI, jak Wiadomosci.swift.
// Serwer: tvml-db.php?action=wiadomosci (backend/lib/wiadomosci.php). Każdy widzi tylko swoje rozmowy.

/** Tylko wersja debug (PodgladActivity): przykładowa lista i rozmowa bez serwera. */
internal var podgladRozmow: JSONObject? = null
internal var podgladRozmowy: JSONObject? = null

private const val ADRES = "tvml-db.php?action=wiadomosci"

private fun JSONArray?.obiekty(): List<JSONObject> = if (this == null) emptyList() else List(length()) { optJSONObject(it) ?: JSONObject() }

internal class RozmowaSkrot(j: JSONObject) {
    val z = j.optInt("z")
    val nazwa: String = j.optString("nazwa")
    val asystent = j.optBoolean("asystent")
    val ostatnia: String = j.optString("ostatnia")
    val kiedy: String = if (j.isNull("kiedy")) "" else j.optString("kiedy")
    val nowe = j.optInt("nowe")
}

internal class OsobaRedakcji(val id: Int, val nazwa: String, val asystent: Boolean)

internal class Wiadomosc(j: JSONObject) {
    val id = j.optInt("id")
    val moja = j.optBoolean("moja")
    val kto: String = j.optString("kto")
    val tresc: String = j.optString("tresc")
    val kiedy: String = j.optString("kiedy")
    val godzina get() = kiedy.drop(11).take(5)
    val dzien get() = dzienWiadomosci(kiedy)
}

internal fun dzienWiadomosci(k: String): String {
    val d = k.take(10).split("-")
    return if (d.size != 3) "" else if (k.startsWith(Czas.dzis())) "Dzisiaj" else "${d[2]}.${d[1]}.${d[0]}"
}

internal fun krotkiCzas(k: String) = if (k.startsWith(Czas.dzis())) k.drop(11).take(5) else dzienWiadomosci(k).take(5)

internal class WiadomosciStan {
    var rozmowy by mutableStateOf<List<RozmowaSkrot>>(emptyList())
    var osoby by mutableStateOf<List<OsobaRedakcji>>(emptyList())
    var nowe by mutableIntStateOf(0)
    var blad by mutableStateOf("")
    var wczytane by mutableStateOf(false)
    /** Otwarta rozmowa: 0 = cała redakcja, null = lista. */
    var otwarta by mutableStateOf<Int?>(null)
    var wybor by mutableStateOf(false)
    var ustawienia by mutableStateOf(false)
    val szkice = HashMap<Int, String>()

    fun wyczysc() {
        rozmowy = emptyList(); osoby = emptyList(); nowe = 0; blad = ""; wczytane = false
        szkice.clear()
        zamknij()
    }

    fun zamknij() { otwarta = null; wybor = false; ustawienia = false }

    fun nazwa(z: Int) = if (z == 0) "Cała redakcja" else rozmowy.firstOrNull { it.z == z }?.nazwa ?: osoby.firstOrNull { it.id == z }?.nazwa ?: "Rozmowa"

    suspend fun odswiez(s: Sesja) {
        try {
            val j = podgladRozmow ?: PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "rozmowy"))
            rozmowy = j.optJSONArray("rozmowy").obiekty().map(::RozmowaSkrot)
            osoby = j.optJSONArray("osoby").obiekty().map { OsobaRedakcji(it.optInt("id"), it.optString("nazwa"), it.optBoolean("asystent")) }
            nowe = j.optInt("nowe")
            blad = ""
            wczytane = true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) }
    }
}

internal class RozmowaStan(val z: Int, private val w: WiadomosciStan) {
    var lista by mutableStateOf<List<Wiadomosc>>(emptyList())
    var wiecej by mutableStateOf(false)
    var widziana by mutableIntStateOf(0)
    var mozna by mutableStateOf(true)
    var asystent by mutableStateOf(false)
    var blad by mutableStateOf("")
    var wysyla by mutableStateOf(false)
    var gotowe by mutableStateOf(false)

    private fun dolacz(nowe: List<Wiadomosc>) {
        val sa = lista.map { it.id }.toSet()
        val d = nowe.filter { it.id !in sa }
        if (d.isNotEmpty()) lista = (lista + d).sortedBy { it.id }
    }

    /** Najpierw cała pierwsza strona, potem tylko nowsze. */
    suspend fun odswiez(s: Sesja) {
        val calosc = !gotowe
        val d = JSONObject().put("op", "rozmowa").put("z", z)
        if (!calosc) d.put("po", lista.lastOrNull()?.id ?: 0)
        try {
            val j = podgladRozmowy ?: PanelApi.zapytaj(ADRES, s, d)
            val nowe = j.optJSONArray("wiadomosci").obiekty().map(::Wiadomosc)
            if (calosc) { lista = nowe; wiecej = j.optBoolean("wiecej") } else dolacz(nowe)
            widziana = j.optInt("widziana")
            mozna = j.optBoolean("mozna", true)
            asystent = j.optBoolean("asystent")
            w.nowe = j.optInt("nowe")
            blad = ""
            gotowe = true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { if (!gotowe) blad = PanelApi.opis(e) }
    }

    suspend fun starsze(s: Sesja) {
        val p = lista.firstOrNull()?.id ?: return
        try {
            val j = PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "rozmowa").put("z", z).put("przed", p))
            dolacz(j.optJSONArray("wiadomosci").obiekty().map(::Wiadomosc))
            wiecej = j.optBoolean("wiecej")
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) }
    }

    suspend fun wyslij(t: String, s: Sesja): Boolean {
        if (wysyla) return false
        wysyla = true
        try {
            val j = PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "wyslij").put("do", z).put("tresc", t))
            j.optJSONObject("wiadomosc")?.let { dolacz(listOf(Wiadomosc(it))) }
            blad = ""
            return true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e); return false } finally { wysyla = false }
    }

    suspend fun usun(x: Wiadomosc, s: Sesja) {
        try {
            PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "usun").put("id", x.id))
            lista = lista.filter { it.id != x.id }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) }
    }
}
