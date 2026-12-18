package pl.tvml.panel.start

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Dane natywnego startu (jak DaneStartu.swift). Sesja i lista narzędzi przychodzą z panelu (most „panelSesja”),
 * liczby z tych samych zapytań co Pulpit: tvml-db.php?action=todo, get-analytics i tvml-portal.php?action=weather.
 * Na telefonie zapisujemy tylko wybrane skróty.
 */
data class WidokPanelu(val v: String, val g: String, val n: String, val l: Int)

data class Sesja(val token: String, val imie: String, val id: String, val widoki: List<WidokPanelu>) {
    val pierwszeImie get() = imie.split(" ").firstOrNull().orEmpty()
    val inicjaly get() = imie.split(" ").filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1).uppercase() }.ifEmpty { "TV" }
    fun widoki(g: String) = widoki.filter { it.g == g }
    fun licznik(g: String) = widoki(g).sumOf { it.l }
    fun widok(v: String) = widoki.firstOrNull { it.v == v }

    companion object {
        fun z(json: String): Sesja? = runCatching {
            val o = JSONObject(json)
            val w = o.optJSONArray("widoki") ?: JSONArray()
            Sesja(o.optString("token"), o.optString("imie"), o.optString("id"), List(w.length()) { i ->
                val x = w.getJSONObject(i)
                WidokPanelu(x.optString("v"), x.optString("g"), x.optString("n"), x.optInt("l"))
            })
        }.getOrNull()?.takeIf { it.token.isNotEmpty() }
    }
}

data class Zadanie(val tytul: String, val opis: String, val go: JSONObject) {
    val widok get() = go.optString("view")
}
data class SekcjaTodo(val id: String, val tytul: String, val ile: Int, val zadania: List<Zadanie>)
/** Dzwonek (Karol 18.12.2026): nowe wiadomości od jednej osoby albo w „Całej redakcji” (z = 0). */
data class NoweOd(val z: Int, val kto: String, val ile: Int)
data class Pogoda(val temp: Double, val opis: String, val ikona: String, val max: Double?)

class StartStan(private val kontekst: Context) {
    var sesja by mutableStateOf<Sesja?>(null)
    var otwarty by mutableStateOf<String?>(null)
    /** Natywna lista artykułów zamiast zakładki panelu; zostaje otwarta pod edytorem. */
    var artykuly by mutableStateOf(false)
    internal var artykulyStan = ArtykulyStan()
    /** Natywny edytor (Edytor.kt); zamyka się dopiero po pytaniu o niezapisane zmiany. */
    internal var edytor by mutableStateOf<EdytorStan?>(null)
    internal var edytorPytaj by mutableStateOf(false)
    /** Nowa wersja, „Co nowego”, wyłączniki funkcji i zgłoszenia (StanAplikacji.kt). */
    val aplikacja = StanAplikacji(kontekst)
    /** Ustawia PanelActivity: aktualizacja z Google Play i „Zgłoś problem” ze zrzutem tego, co widać. */
    var zaktualizuj: () -> Unit = { }
    var zglosProblem: () -> Unit = { aplikacja.zglos(null) }

    fun edytuj(id: Int) {
        if (!aplikacja.wolno("editor")) {
            if (id == 0) otworz("editor", "Edytor") else otworzGo(JSONObject().put("view", "editor").put("postId", id).put("web", true), "Artykuł")
            return
        }
        edytorPytaj = false
        edytor = EdytorStan(id)
    }
    /** Przejście gdzie indziej (pasek na dole, Wstecz): true = można iść dalej. */
    fun zostawEdytor(): Boolean {
        val e = edytor ?: return true
        if (e.zmienione) { edytorPytaj = true; return false }
        edytor = null
        return true
    }
    /** Natywne Komentarze, Kontakt, Wydarzenia, Ogłoszenia (Sprawy.kt); null = zamknięte. */
    internal var sprawy by mutableStateOf<SprawyStan?>(null)

    internal val wiadomosci = WiadomosciStan()
    /** Natywne Wiadomości (Wiadomosci.kt). */
    internal var wiadomosciOtwarte by mutableStateOf(false)
    /** Aplikacja jest na ekranie (ustawia PanelActivity). */
    var widoczny by mutableStateOf(true)
    /** Natywny ekran naprawdę widać: nie w tle, nie pod blokadą i nie pod narzędziem panelu. */
    val czynne get() = widoczny && otwarty == null && !aplikacja.zaslon

    /** Wiadomości, z powiadomienia od razu rozmowa; false = wyłączone w panelu albo edytor pyta o niezapisane zmiany. */
    fun pokazWiadomosci(z: Int? = null): Boolean {
        if (!aplikacja.wolno("wiadomosci") || !zostawEdytor()) return false
        artykuly = false; sprawy = null
        wiadomosci.zamknij()
        wiadomosci.otwarta = z
        wiadomosciOtwarte = true
        return true
    }

    /** Otwiera dział natywnie; false = nie ma go jeszcze natywnie i otwiera się w panelu. */
    fun otworzNatywnie(v: String, pozycja: String? = null): Boolean {
        if (!aplikacja.wolno(v)) return false
        if (v == "wiadomosci") { pokazWiadomosci(); return true }
        wiadomosciOtwarte = false
        if (v == "articles") { sprawy = null; artykuly = true; return true }
        if (v == "editor") { edytuj(pozycja?.toIntOrNull() ?: 0); return true }
        val d = DzialSpraw.z(v) ?: return false
        artykuly = false
        sprawy = SprawyStan(d, pozycja)
        return true
    }
    fun zamknijNatywne() { artykuly = false; sprawy = null; edytor = null; wiadomosciOtwarte = false; wiadomosci.zamknij() }
    var todo by mutableStateOf<List<SekcjaTodo>>(emptyList())
    var todoRazem by mutableIntStateOf(0)
    /** Dzwonek: pole „dzwonek” z tej samej odpowiedzi action=todo — nowe wiadomości i nieprzeczytane „Uwagi dla redakcji”. */
    var dzWiadomosci by mutableStateOf<List<NoweOd>>(emptyList())
    var dzUwagi by mutableIntStateOf(0)
    var dzUwagiWazne by mutableIntStateOf(0)
    /** Nowe wiadomości do dzwonka: z Wiadomości, gdy już wczytane (licznik idzie za czytaniem), inaczej z action=todo. */
    val noweOd: List<NoweOd> get() = if (wiadomosci.wczytane) wiadomosci.rozmowy.filter { it.nowe > 0 }.map { NoweOd(it.z, it.nazwa, it.nowe) }.sortedByDescending { it.ile }
        else dzWiadomosci
    /** Liczba w dzwonku i na karcie „Powiadomienia”: zadania + nowe wiadomości + nieprzeczytane uwagi. */
    val dzwonek: Int get() = todoRazem + noweOd.sumOf { it.ile } + dzUwagi
    /** Napis przy „Cofnij” po „Sprawdzone wszystkie”; pusty = nie ma czego cofać. */
    var schowane by mutableStateOf("")
    var bladTodo by mutableStateOf("")
    /** Kategoria, która właśnie się zapisuje („cofnij” = cofanie). */
    var zapisTodo by mutableStateOf("")
    var pogoda by mutableStateOf<Pogoda?>(null)
    var odslonyDzis by mutableStateOf<Int?>(null)
    var odslonyWczoraj by mutableStateOf<Int?>(null)
    var wykres by mutableStateOf<List<Int>>(emptyList())
    val skroty = mutableStateListOf<String>()
    private var ostatnio = 0L

    /** Ustawia PanelActivity: otwiera narzędzie / pozycję „Do zrobienia” w panelu. */
    var otworz: (String, String) -> Unit = { _, _ -> }
    var otworzGo: (JSONObject, String) -> Unit = { _, _ -> }
    /** Rolka z „Ostatnie” od razu w natywnym edytorze. */
    var otworzRolke: (String) -> Unit = { }
    /** Rośnie po zamknięciu edytora: „Ostatnie” wczytują się od nowa. */
    var rolkiWersja by mutableIntStateOf(0)

    private val prefs get() = kontekst.getSharedPreferences("start", Context.MODE_PRIVATE)
    private val klucz get() = "skroty_" + (sesja?.id ?: "")

    fun wczytajSkroty() {
        val s = sesja ?: return
        val zap = prefs.getString(klucz, null)?.split(",")?.filter { it.isNotBlank() } ?: Katalog.domyslneSkroty
        skroty.clear()
        skroty.addAll(zap.filter { s.widok(it) != null })
    }

    fun przelaczSkrot(v: String) {
        if (!skroty.remove(v)) skroty.add(v)
        prefs.edit().putString(klucz, skroty.joinToString(",")).apply()
    }

    fun przesunSkrot(v: String, o: Int) {
        val i = skroty.indexOf(v)
        val j = i + o
        if (i < 0 || j !in skroty.indices) return
        skroty.removeAt(i)
        skroty.add(j, v)
        prefs.edit().putString(klucz, skroty.joinToString(",")).apply()
    }

    val naTeraz: Pair<SekcjaTodo, Zadanie>? get() = todo.firstNotNullOfOrNull { s -> s.zadania.firstOrNull()?.let { s to it } }

    suspend fun odswiez(wymus: Boolean = false) {
        val s = sesja ?: return
        val teraz = System.currentTimeMillis()
        if (!wymus && teraz - ostatnio < 60_000) return
        ostatnio = teraz
        coroutineScope {
            val a = async { pobierz("https://tvml.pl/tvml-db.php?action=todo&scope=mine" + if (wymus) "&fresh=1" else "", s) }
            val b = async { pobierz("https://tvml.pl/tvml-portal.php?action=weather", null) }
            val c = async { if (s.widok("analytics") != null) pobierz("https://tvml.pl/tvml-db.php?action=get-analytics&period=30d", s) else null }
            a.await()?.let { if (zapisTodo.isEmpty()) czytajTodo(it) }
            b.await()?.let { czytajPogode(it) }
            c.await()?.let { czytajOdslony(it) }
        }
    }

    /** „Sprawdzone wszystkie”: chowa całą kategorię z mojej listy. Niczego nie akceptuje ani nie publikuje; null = „Cofnij”. */
    suspend fun sprawdzone(sekcja: SekcjaTodo?) {
        val s = sesja ?: return
        if (zapisTodo.isNotEmpty()) return
        zapisTodo = sekcja?.id ?: "cofnij"
        try {
            val co = JSONObject().put("op", if (sekcja != null) "sprawdzone" else "cofnij")
            if (sekcja != null) co.put("sekcja", sekcja.id)
            val j = pobierz("https://tvml.pl/tvml-db.php?action=todo", s, co)
            if (j == null) {
                bladTodo = "Nie udało się zapisać. Sprawdź internet i spróbuj jeszcze raz."
                return
            }
            bladTodo = ""
            schowane = if (sekcja != null) "Schowane: ${sekcja.tytul} (${j.optInt("ile", sekcja.ile)})" else ""
            czytajTodo(j)
        } finally { zapisTodo = "" }
    }

    private fun czytajTodo(j: JSONObject) {
        val sek = j.optJSONArray("sections") ?: JSONArray()
        val lista = List(sek.length()) { i ->
            val d = sek.getJSONObject(i)
            val el = d.optJSONArray("items") ?: JSONArray()
            val zad = List(el.length()) { k ->
                val z = el.getJSONObject(k)
                Zadanie(z.optString("title"), z.optString("meta"), z.optJSONObject("go") ?: JSONObject())
            }
            SekcjaTodo(d.optString("id"), d.optString("title"), d.optInt("count", zad.size), zad)
        }.filter { it.ile > 0 }
        todo = lista
        todoRazem = j.optInt("total", lista.sumOf { it.ile })
        j.optJSONObject("dzwonek")?.let { d ->
            val w = d.optJSONArray("wiadomosci") ?: JSONArray()
            dzWiadomosci = List(w.length()) { i -> w.getJSONObject(i).let { NoweOd(it.optInt("z"), it.optString("kto"), it.optInt("ile")) } }.filter { it.ile > 0 }
            dzUwagi = d.optInt("uwagi")
            dzUwagiWazne = d.optInt("uwagiWazne")
        }
    }

    private fun czytajPogode(j: JSONObject) {
        if (!j.has("temperature") && !j.has("temp")) return
        val t = if (j.has("temperature")) j.optDouble("temperature") else j.optDouble("temp")
        val p = j.optJSONArray("forecast")?.optJSONObject(0)
        pogoda = Pogoda(t, j.optString("description").substringBefore(" - "), j.optString("icon"),
            p?.takeIf { it.has("temp") }?.optDouble("temp"))
    }

    private fun czytajOdslony(j: JSONObject) {
        val ch = j.optJSONArray("chart") ?: return
        if (ch.length() == 0) return
        val w = List(ch.length()) { ch.getJSONObject(it).optInt("pageviews") }
        wykres = w.takeLast(7)
        odslonyDzis = w.last()
        odslonyWczoraj = w.getOrNull(w.size - 2)
    }

    private suspend fun pobierz(adres: String, s: Sesja?, wyslij: JSONObject? = null): JSONObject? = withContext(Dispatchers.IO) {
        runCatching {
            val c = URL(adres).openConnection() as HttpURLConnection
            c.connectTimeout = 15000
            c.readTimeout = 20000
            c.setRequestProperty("Accept", "application/json")
            if (s != null) {
                c.setRequestProperty("X-TVML-Auth", s.token)
                c.setRequestProperty("X-TVML-User-ID", s.id)
            }
            try {
                if (wyslij != null) {
                    c.requestMethod = "POST"
                    c.doOutput = true
                    c.setRequestProperty("Content-Type", "application/json")
                    c.outputStream.use { it.write(wyslij.toString().toByteArray()) }
                }
                if (c.responseCode !in 200..299) return@runCatching null
                val o = JSONObject(c.inputStream.bufferedReader().readText())
                if (o.has("success") && !o.optBoolean("success")) null else o
            } finally { c.disconnect() }
        }.getOrNull()
    }

    companion object {
        /** Most panel → aplikacja (wstrzykiwany po każdym załadowaniu strony tvml.pl). */
        const val MOST = """
(function(){
  if (window.__panelTVMLMost || !/(^|\.)tvml\.pl$/.test(location.hostname) || !window.PanelTVMLNatywnie) return;
  window.__panelTVMLMost = 1;
  var ost = '';
  function zbierz(){
    var t = '', s = {};
    try { t = localStorage.getItem('tvml_auth_token') || ''; s = JSON.parse(localStorage.getItem('tvml_session') || '{}') || {}; } catch (e) {}
    var w = [];
    document.querySelectorAll('.sidebar-nav .nav-group[data-group]').forEach(function(g){
      g.querySelectorAll('.nav-item[data-view]').forEach(function(b){
        if (b.classList.contains('nav-dostosuj') || b.dataset.view === 'dashboard') return;
        var ok = window.PanelNav ? PanelNav.widoczna(b) : b.style.display !== 'none';
        if (!ok) return;
        w.push({ v: b.dataset.view, g: g.dataset.group, n: window.PanelNav ? PanelNav.nazwa(b) : (b.getAttribute('title') || b.dataset.view), l: +b.dataset.licz || 0 });
      });
    });
    if (t && !w.length) return;
    var j = JSON.stringify({ token: t, imie: String(s.displayName || s.login || ''), id: String(s.userId || ''), widoki: w });
    if (j !== ost) { ost = j; PanelTVMLNatywnie.panelSesja(j); }
  }
  setInterval(zbierz, 1500);
  zbierz();
})();
"""
    }
}
