package pl.tvml.panel.start

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// Natywny edytor artykułu (Karol 16.12.2026), jak EdytorModel.swift. Zapis tą samą drogą co edytor panelu:
// post-detail (odczyt), editorial-lock (kto edytuje), publish (zapis z base_version). Wymogi, akceptację i role sprawdza serwer.

/** nowe = wstawione teraz w treść; jeśli redaktor je potem usunie, nie przypinamy go do artykułu. */
internal class ZdjecieArtykulu(val nazwa: String, val adres: String, val nowe: Boolean = false)

internal class Wymog(val id: String, val nazwa: String, val opis: String)

internal class WersjaArtykulu(val id: Int, val kto: String, val kiedy: String, val rodzaj: String)

/** Przykładowy artykuł do zrzutów (PodgladActivity, tylko debug). */
internal var podgladEdytora: JSONObject? = null

internal class EdytorStan(var id: Int) {
    var tytul by mutableStateOf("")
    /** Numer wczytania: widok buduje treść od nowa, gdy się zmieni. */
    var wczytanie by mutableStateOf(0)
    var bloki: List<Blok> = emptyList()
    /** Daje aktualny HTML z widoku. */
    var html: () -> String = { "" }
    var status by mutableStateOf("draft")
    var statusNaSerwerze by mutableStateOf("draft")
        private set
    var kategoria by mutableStateOf("")
    var tagi by mutableStateOf<List<String>>(emptyList())
    var autor by mutableStateOf("")
    var autorNazwa by mutableStateOf("")
    var zrodloZdjecia by mutableStateOf("")
    var glowne by mutableStateOf("")
    private var zdjecia: List<ZdjecieArtykulu> = emptyList()
    private var seo: Int? = null
    var adres by mutableStateOf("")

    var kategorie by mutableStateOf<List<Pair<String, String>>>(emptyList())
    var autorzy by mutableStateOf<List<Pair<String, String>>>(emptyList())
    var mozePublikowac by mutableStateOf(false)
    var kierownik by mutableStateOf(false)
    var administrator by mutableStateOf(false)

    var gotowe by mutableStateOf(false)
    var zajety by mutableStateOf(false)
    var zmienione by mutableStateOf(false)
    var blad by mutableStateOf("")
    var komunikat by mutableStateOf("")

    /** Kto inny edytuje ten tekst; pusty = nikt. */
    var edytujeInny by mutableStateOf("")
    var przejete by mutableStateOf(false)
    private var moja = false
    private var wersja: Int? = null

    var konflikt by mutableStateOf("")
    var wymogi by mutableStateOf<List<Wymog>>(emptyList())
    var moznaPominac by mutableStateOf(false)

    // Pierwsza publikacja: powiadomienie wychodzi domyślnie, jak w edytorze panelu.
    var push by mutableStateOf(true)
    var pilne by mutableStateOf(false)
    var bezSocial by mutableStateOf(false)

    /** Kopia niezapisanej pracy z tego telefonu. */
    var kopia by mutableStateOf<JSONObject?>(null)
    private var ostatniaKopia = ""

    val tylkoPodglad get() = edytujeInny.isNotEmpty()
    val pierwszaPublikacja get() = status == "publish" && statusNaSerwerze != "publish"
    val moznaZapisac get() = gotowe && !zajety && !tylkoPodglad && tytul.isNotBlank()

    suspend fun wczytaj(k: Context, s: Sesja) {
        blad = ""
        try {
            if (id > 0) {
                // Najpierw numer wersji, potem treść: cudzy zapis w międzyczasie wyjdzie przy zapisie jako konflikt.
                if (podgladEdytora == null && wersja == null) zajmij(s, "acquire")
                wypelnij(podgladEdytora ?: PanelApi.zapytaj("tvml-db.php?action=post-detail&id=$id", s))
            } else { ustawTresc(""); }
            gotowe = true
            if (podgladEdytora != null) return
            kopia = withContext(Dispatchers.IO) { runCatching { JSONObject(plik(k, s).readText()) }.getOrNull() }
                ?.takeIf { it.optString("html") != html() || it.optString("tytul") != tytul }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e); return }
        // Listy do wyboru: ich brak nie przeszkadza w pisaniu.
        pomin { PanelApi.zapytaj("tvml-db.php?action=editorial-review-me", s).let { mozePublikowac = it.optBoolean("canPublish"); kierownik = it.optBoolean("isManager"); administrator = it.optBoolean("isAdmin") } }
        pomin { kategorie = drzewo(PanelApi.zapytaj("tvml-db.php?action=editor-categories", s).optJSONArray("categories") ?: JSONArray()) }
        pomin { autorzy = PanelApi.lista("tvml-db.php?action=authors", s).let { a -> List(a.length()) { a.getJSONObject(it).let { x -> x.optString("login") to x.optString("displayName") } } } }
    }

    private suspend fun pomin(co: suspend () -> Unit) { try { co() } catch (e: CancellationException) { throw e } catch (_: Exception) {} }

    private fun tekst(j: JSONObject, k: String) = if (j.isNull(k)) "" else j.optString(k)

    private fun wypelnij(j: JSONObject) {
        tytul = tekst(j, "title")
        statusNaSerwerze = tekst(j, "status").ifEmpty { "draft" }.let { if (it == "ready") "pending" else it }
        status = statusNaSerwerze
        kategoria = j.optJSONArray("categories")?.optString(0).orEmpty()
        tagi = tekst(j, "tags").split(",").map { it.trim() }.filter { it.isNotEmpty() }
        autor = tekst(j, "author")
        autorNazwa = tekst(j, "authorDisplayName")
        zrodloZdjecia = tekst(j, "image_source")
        seo = if (j.isNull("seo_score")) null else j.optInt("seo_score")
        glowne = tekst(j, "featured_image")
        adres = tekst(j, "link")
        val w = j.optJSONArray("content_images") ?: JSONArray()
        zdjecia = List(w.length()) { ZdjecieArtykulu("img-$it", w.optString(it)) }
        ustawTresc(tekst(j, "content"))
    }

    fun ustawTresc(h: String) {
        bloki = Tresc.rozloz(h)
        html = { Tresc.zloz(bloki) }
        wczytanie++
    }

    private fun drzewo(a: JSONArray): List<Pair<String, String>> {
        val w = List(a.length()) { a.getJSONObject(it) }.sortedBy { norm(it.optString("name")) }
        val znane = w.map { it.optInt("id") }.toSet()
        val o = ArrayList<Pair<String, String>>()
        fun idz(rodzic: Int, g: Int) {
            if (g > 5) return
            w.filter { val p = it.optInt("parent"); if (g == 0) p == 0 || p !in znane else p == rodzic }
                .forEach { o += it.optString("name") to "— ".repeat(g) + it.optString("name"); idz(it.optInt("id"), g + 1) }
        }
        idz(0, 0)
        return o
    }

    // ─── Kto edytuje ────────────────────────────────────────────────────────

    suspend fun blokada(s: Sesja, tryb: String) {
        if (id > 0) pomin { zajmij(s, tryb) }
    }

    private suspend fun zajmij(s: Sesja, tryb: String) {
        val j = PanelApi.zapytaj("tvml-db.php?action=editorial-lock", s, JSONObject().put("post_id", id).put("mode", tryb))
        val l = j.optJSONObject("lock") ?: return
        // Numeru wersji nie podbijamy przy odświeżaniu: zapis ma wykryć cudze zmiany.
        if (wersja == null && j.has("version")) wersja = j.optInt("version")
        val stan = l.optString("state")
        przejete = stan == "other" && moja
        if (stan != "other" || tryb != "heartbeat") moja = stan == "mine"
        edytujeInny = if (stan == "other") l.optString("holder").ifEmpty { "Inna osoba" } else ""
    }

    suspend fun odswiezBlokade(s: Sesja) = blokada(s, if (tylkoPodglad) "acquire" else "heartbeat")

    suspend fun przejmij(s: Sesja) {
        blokada(s, "takeover")
        if (tylkoPodglad) blad = "Nie udało się przejąć edycji." else przejete = false
    }

    suspend fun zwolnij(s: Sesja) { if (moja) blokada(s, "release"); moja = false }

    // ─── Zapis ──────────────────────────────────────────────────────────────

    /** true = zapisane na serwerze. */
    suspend fun zapisz(k: Context, s: Sesja, nadpisz: Boolean = false, adnotacja: String = "", rodo: Boolean = false, rodzaj: String = "manual"): Boolean {
        if (!moznaZapisac) return false
        zajety = true
        blad = ""
        komunikat = ""
        val tresc = html()
        val nowaPublikacja = pierwszaPublikacja
        val zapisywany = status
        val zapisywanyTytul = tytul
        try {
            val obrazy = JSONArray()
            val wszystkie = (if (glowne.isEmpty()) emptyList() else listOf(ZdjecieArtykulu("featured", glowne))) + zdjecia.filter { it.adres != glowne && (!it.nowe || it.adres in tresc) }
            wszystkie.forEachIndexed { i, z ->
                obrazy.put(JSONObject().put("id", JSONObject.NULL).put("name", z.nazwa).put("dataUrl", JSONObject.NULL).put("url", z.adres).put("featured", i == 0))
            }
            val d = JSONObject().put("title", tytul.trim()).put("content", tresc).put("category", kategoria).put("tags", tagi.joinToString(", "))
                .put("image_source", zrodloZdjecia).put("status", status).put("post_id", if (id > 0) id else JSONObject.NULL)
                .put("images", obrazy).put("author", autor).put("seo_score", seo ?: JSONObject.NULL).put("save_kind", rodzaj)
            wersja?.let { d.put("base_version", it) }
            if (nadpisz) d.put("force_overwrite", true)
            if (adnotacja.isNotBlank()) d.put("rules_override_note", adnotacja.trim())
            if (rodo) d.put("rodo_checks", JSONArray(listOf("nazwiska", "tablice", "nieletni", "adresy")))
            if (nowaPublikacja) {
                d.put("push_notify", push).put("push_urgent", push && pilne)
                if (bezSocial) d.put("social_skip", true)
            }
            val j = PanelApi.zapytaj("tvml-db.php?action=publish", s, d)
            val bylo = id
            val plikPrzed = plik(k, s)
            id = j.optInt("post_id", id)
            if (j.has("version")) wersja = j.optInt("version")
            statusNaSerwerze = zapisywany
            adres = tekst(j, "link")
            withContext(Dispatchers.IO) { plikPrzed.delete() }
            ostatniaKopia = ""
            // W czasie wysyłania można było pisać dalej.
            zmienione = html() != tresc || tytul != zapisywanyTytul
            val wiadomosc = j.optJSONObject("push")
            komunikat = when {
                !nowaPublikacja -> "Zapisano"
                wiadomosc?.optBoolean("queued") == true -> "Opublikowano. Powiadomienie wyjdzie za około 2 minuty."
                else -> "Opublikowano"
            }
            if (bylo == 0) blokada(s, "acquire")
            return true
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            val j = (e as? BladPanelu)?.dane
            val c = j?.optJSONObject("conflict")
            val w = j?.optJSONArray("rules_failed")
            when {
                c != null -> konflikt = "${c.optString("by")}, ${Czas.ladnie(c.optString("at"))}"
                w != null -> {
                    wymogi = List(w.length()) { w.getJSONObject(it).let { x -> Wymog(x.optString("id"), x.optString("label"), x.optString("detail")) } }
                    moznaPominac = j.optBoolean("can_override")
                }
                else -> blad = PanelApi.opis(e)
            }
            return false
        } finally { zajety = false }
    }

    suspend fun wgraj(k: Context, s: Sesja, u: Uri): String? {
        blad = ""
        try {
            val d = withContext(Dispatchers.IO) { runCatching { jpeg(k, u) }.getOrNull() } ?: throw BladPanelu(0, "Nie udało się wczytać zdjęcia.")
            val j = PanelApi.zapytaj("tvml-db.php?action=media-upload", s, JSONObject().put("dataUrl", d).put("name", "artykul.jpg").put("folder", "galeria"))
            return j.optJSONObject("media")?.optString("url")?.takeIf { it.isNotEmpty() } ?: throw BladPanelu(0, "Nie udało się wgrać zdjęcia.")
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e); return null }
    }

    fun dodajZdjecie(a: String) { zdjecia = zdjecia + ZdjecieArtykulu("img-${zdjecia.size}", a, nowe = true); zmienione = true }

    suspend fun podpowiedzi(s: Sesja, q: String): List<String> = try {
        val a = PanelApi.lista("tvml-db.php?action=tags-list&q=" + Uri.encode(q), s)
        List(a.length()) { a.getJSONObject(it).optString("name") }.filter { n -> tagi.none { it.equals(n, true) } }.take(8)
    } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() }

    // ─── Historia wersji ────────────────────────────────────────────────────

    suspend fun wersje(s: Sesja): List<WersjaArtykulu> {
        val a = PanelApi.zapytaj("tvml-db.php?action=editorial-revisions&post_id=$id", s).optJSONArray("revisions") ?: return emptyList()
        val nazwy = mapOf("manual" to "zapis", "publish" to "publikacja", "restore" to "przywrócenie", "autosave" to "autozapis", "import" to "import AI")
        return List(a.length()) { a.getJSONObject(it).let { x -> WersjaArtykulu(x.optInt("id"), x.optString("user"), Czas.ladnie(x.optString("at")), nazwy[x.optString("kind")] ?: "zapis") } }
    }

    /** Stara wersja trafia do edytora; na stronę dopiero po „Zapisz”. */
    suspend fun przywroc(s: Sesja, w: WersjaArtykulu) {
        try {
            val r = PanelApi.zapytaj("tvml-db.php?action=editorial-revision&id=${w.id}", s).optJSONObject("revision") ?: return
            tytul = tekst(r, "title")
            ustawTresc(tekst(r, "content"))
            zmienione = true
            komunikat = "Wczytano wersję: ${w.kiedy}. Zapisz, żeby ją przywrócić."
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) }
    }

    // ─── Kopia na telefonie (telefon rozładowany, aplikacja zamknięta) ──────

    private fun plik(k: Context, s: Sesja) = File(File(k.filesDir, "edytor").apply { mkdirs() }, "${s.id.filter { it.isLetterOrDigit() }}-$id.json")

    suspend fun zapiszKopie(k: Context, s: Sesja) {
        if (!gotowe || !zmienione || kopia != null || podgladEdytora != null) return
        val j = JSONObject().put("tytul", tytul).put("html", html()).toString()
        if (j == ostatniaKopia) return
        ostatniaKopia = j
        val p = plik(k, s)
        withContext(Dispatchers.IO) { runCatching { p.writeText(j) } }
    }

    fun uzyjKopii() {
        val j = kopia ?: return
        tytul = j.optString("tytul")
        ustawTresc(j.optString("html"))
        zmienione = true
        kopia = null
    }

    suspend fun usunKopie(k: Context, s: Sesja) {
        kopia = null
        ostatniaKopia = ""
        val p = plik(k, s)
        withContext(Dispatchers.IO) { p.delete() }
    }
}
