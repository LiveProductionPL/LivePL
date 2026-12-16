package pl.tvml.panel.start

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// Natywne działy „do sprawdzenia”: Komentarze, Kontakt, Wydarzenia, Ogłoszenia (Karol 16.12.2026: cały panel natywnie),
// jak SprawyDane.swift. Zapytania i uprawnienia te same co w panelu (serwer pilnuje ról).

internal class BladPanelu(val kod: Int, tresc: String, val dane: JSONObject? = null) : Exception(tresc)

internal object PanelApi {
    /** `adres` po https://tvml.pl/. Z `dane` idzie POST z JSON. */
    suspend fun zapytaj(adres: String, s: Sesja, dane: JSONObject? = null): JSONObject {
        val (kod, t) = surowe(adres, s, dane)
        val j = runCatching { JSONObject(t) }.getOrNull()
        // Pojedynczy wpis (post-detail) przychodzi bez pola „success”.
        if (kod !in 200..299 || j == null || !j.optBoolean("success", j.has("id")))
            throw BladPanelu(kod, j?.optString("message").orEmpty().ifEmpty { "Panel nie odpowiada. Spróbuj za chwilę." }, j)
        return j
    }

    /** Lista na najwyższym poziomie (autorzy, tagi). */
    suspend fun lista(adres: String, s: Sesja): JSONArray =
        surowe(adres, s, null).let { (kod, t) -> if (kod in 200..299) runCatching { JSONArray(t) }.getOrNull() else null } ?: JSONArray()

    private suspend fun surowe(adres: String, s: Sesja, dane: JSONObject?): Pair<Int, String> = withContext(Dispatchers.IO) {
        val c = URL("https://tvml.pl/$adres").openConnection() as HttpURLConnection
        c.connectTimeout = 15000
        c.readTimeout = 60000
        c.setRequestProperty("Accept", "application/json")
        c.setRequestProperty("X-TVML-Auth", s.token)
        c.setRequestProperty("X-TVML-User-ID", s.id)
        try {
            if (dane != null) {
                c.requestMethod = "POST"
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(dane.toString().toByteArray()) }
            }
            val kod = c.responseCode
            val t = (if (kod in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.readText().orEmpty()
            kod to t
        } finally { c.disconnect() }
    }

    fun opis(e: Exception) = if (e is BladPanelu) e.message.orEmpty() else "Brak połączenia. Sprawdź internet i spróbuj jeszcze raz."
}

internal enum class DzialSpraw(val v: String, val tytul: String, val adres: String, val klucz: String, val postem: Boolean) {
    KOMENTARZE("comments", "Komentarze", "tvml-db.php?action=admin-comments", "comments", false),
    KONTAKT("contact", "Kontakt", "tvml-db.php?action=contact-get-messages", "messages", true),
    WYDARZENIA("events", "Wydarzenia", "tvml-db.php?action=events-get", "events", true),
    OGLOSZENIA("classifieds", "Ogłoszenia", "tvml-portal.php?action=portal-classifieds-admin", "classifieds", false);

    companion object { fun z(v: String) = entries.firstOrNull { it.v == v } }
}

internal object Czas {
    private fun zamien(s: String, z: String, na: String) =
        runCatching { SimpleDateFormat(na, Locale("pl", "PL")).format(SimpleDateFormat(z, Locale.US).parse(s)!!) }.getOrDefault(s)

    fun ladnie(s: String) = zamien(s, "yyyy-MM-dd HH:mm:ss", "d MMM yyyy, HH:mm")
    fun dzien(s: String) = zamien(s, "yyyy-MM-dd", "EEE d MMM yyyy")
    fun sekundy(s: Long): String = SimpleDateFormat("d MMM yyyy, HH:mm", Locale("pl", "PL")).format(Date(s * 1000))
    fun dzis(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
}

internal class PoleSprawy(val nazwa: String, val wartosc: String, val link: String = "")

/** pytanie = co potwierdzić przed wykonaniem; null = od razu. */
internal class AkcjaSprawy(val nazwa: String, val adres: String, val dane: JSONObject, val grozna: Boolean = false, val pytanie: String? = null)

internal class Sprawa(val j: JSONObject, val dzial: DzialSpraw) {
    fun t(k: String) = if (j.isNull(k)) "" else j.optString(k).trim()

    val id = t("id")
    val status = t("status").ifEmpty { "pending" }
    val odLukasza = t("ai_external_id").isNotEmpty()
    private val koniec = t("event_end").take(10)
    val minione = dzial == DzialSpraw.WYDARZENIA && maxOf(t("event_date"), koniec) < Czas.dzis()
    val czeka = if (dzial == DzialSpraw.KONTAKT) status == "new" || status == "in_progress" else status == "pending"

    val tytul = when (dzial) {
        DzialSpraw.KOMENTARZE -> t("author_name")
        DzialSpraw.KONTAKT -> t("name")
        else -> t("title").ifEmpty { "Bez tytułu" }
    }
    val tresc = when (dzial) {
        DzialSpraw.KONTAKT -> t("message")
        DzialSpraw.WYDARZENIA -> t("description")
        else -> t("content")
    }
    val opis = when (dzial) {
        DzialSpraw.KOMENTARZE -> listOf(t("post_title"), Czas.ladnie(t("created_at")))
        DzialSpraw.KONTAKT -> listOf(kategorie[t("category")] ?: t("category"), Czas.ladnie(t("created_at")))
        DzialSpraw.WYDARZENIA -> {
            val g = if (t("all_day") == "1") "" else t("event_time").take(5)
            val od = t("event_date")
            listOf(Czas.dzien(od) + (if (g.isEmpty()) "" else ", $g") + (if (koniec > od) " – " + Czas.dzien(koniec) else ""), t("location"))
        }
        DzialSpraw.OGLOSZENIA -> listOf(t("category").replaceFirstChar { it.uppercase() }, t("price").let { if (it.isEmpty()) "" else "$it zł" },
            j.optLong("createdAt").let { if (it > 0) Czas.sekundy(it) else "" })
    }.filter { it.isNotBlank() }.joinToString(" · ")

    val obrazy: List<String> = when (dzial) {
        DzialSpraw.KOMENTARZE -> emptyList()
        DzialSpraw.KONTAKT -> listOf(t("attachment_path"))
        DzialSpraw.WYDARZENIA -> t("image_url").split(",")
        DzialSpraw.OGLOSZENIA -> j.optJSONArray("photos")?.let { p -> List(p.length()) { p.optString(it) } }.orEmpty()
    }.map { it.trim() }.filter { it.isNotEmpty() }.map(::adresObrazu)

    val stan: Pair<String, Color> = when {
        dzial == DzialSpraw.KONTAKT -> when (status) {
            "new" -> "Nowe" to Kolory.czerwony
            "in_progress" -> "W toku" to Kolory.zloty
            "replied" -> "Odpowiedziane" to Kolory.zielony
            else -> "Zamknięte" to Kolory.tekst2
        }
        status == "rejected" -> "Odrzucone" to Kolory.czerwony
        status == "approved" -> if (minione) "Minione" to Kolory.tekst2 else "Zatwierdzone" to Kolory.zielony
        else -> if (minione) "Minione, nie sprawdzone" to Kolory.tekst2 else "Do sprawdzenia" to Kolory.zloty
    }

    val pola: List<PoleSprawy> get() = when (dzial) {
        DzialSpraw.KOMENTARZE -> listOf(PoleSprawy("Artykuł", t("post_title"), "https://tvml.pl/?p=" + t("post_id")))
        DzialSpraw.KONTAKT -> listOf(PoleSprawy("E-mail", t("email"), "mailto:" + t("email")),
            PoleSprawy("Telefon", t("phone"), "tel:" + t("phone").filter { it.isDigit() || it == '+' }))
        DzialSpraw.WYDARZENIA -> listOf(PoleSprawy("Miejsce", t("location")), PoleSprawy("Gmina", t("gmina")),
            PoleSprawy("Organizator", t("organizer")), PoleSprawy("Bilety", t("tickets")), PoleSprawy("Źródło", t("source_url"), t("source_url")),
            PoleSprawy("Zdjęcie", t("image_source")), PoleSprawy("Przygotował", if (odLukasza) "Łukasz AI" else ""))
        DzialSpraw.OGLOSZENIA -> listOf(PoleSprawy("Kontakt", t("contact")))
    }.filter { it.wartosc.isNotEmpty() }

    val akcje: List<AkcjaSprawy> get() {
        fun d() = JSONObject().put("id", id.toIntOrNull() ?: id)
        fun usun(co: String, a: String, dane: JSONObject) =
            AkcjaSprawy("Usuń", a, dane, grozna = true, pytanie = "Usunąć $co na zawsze? Tego nie można cofnąć.")
        return when (dzial) {
            DzialSpraw.KOMENTARZE -> {
                val a = "tvml-db.php?action=admin-moderate-comment"
                listOfNotNull(
                    if (status != "approved") AkcjaSprawy("Zatwierdź", a, d().put("status", "approved")) else null,
                    if (status != "rejected") AkcjaSprawy("Odrzuć", a, d().put("status", "rejected")) else null,
                    usun("ten komentarz", a, d().put("status", "delete")))
            }
            DzialSpraw.KONTAKT -> listOf("new" to "Oznacz: nowe", "in_progress" to "Oznacz: w toku", "replied" to "Oznacz: odpowiedziane", "closed" to "Zamknij")
                .filter { it.first != status }
                .map { AkcjaSprawy(it.second, "tvml-db.php?action=contact-update-message", d().put("status", it.first)) } +
                usun("to zgłoszenie i jego zdjęcie", "tvml-db.php?action=contact-delete-message", d())
            DzialSpraw.WYDARZENIA -> {
                val a = "tvml-db.php?action=events-approve"
                // Serwer zatwierdza tylko tę wersję od Łukasza, którą widać na ekranie.
                val zgoda = d().put("status", "approved")
                if (odLukasza) zgoda.put("ai_hash", t("ai_hash").ifEmpty { null } ?: JSONObject.NULL)
                listOfNotNull(
                    if (status != "approved") AkcjaSprawy("Zatwierdź", a, zgoda) else null,
                    if (status != "rejected") AkcjaSprawy("Odrzuć", a, d().put("status", "rejected")) else null,
                    usun("to wydarzenie i jego zdjęcia", "tvml-db.php?action=events-delete", d()))
            }
            DzialSpraw.OGLOSZENIA -> {
                fun o(co: String) = JSONObject().put("id", id).put("subAction", co)
                listOf(if (status == "approved") AkcjaSprawy("Cofnij zatwierdzenie", dzial.adres, o("reject")) else AkcjaSprawy("Zatwierdź", dzial.adres, o("approve")),
                    usun("to ogłoszenie", dzial.adres, o("delete")))
            }
        }
    }

    companion object {
        private val kategorie = mapOf("tip" to "Temat / interwencja", "alert" to "Alert TVML", "ad" to "Reklama i marketing",
            "feedback" to "Opinia / uwagi", "general" to "Zapytanie ogólne")

        fun adresObrazu(a: String) = if (a.startsWith("http")) a else "https://tvml.pl/" + a.trimStart('/')
    }
}

internal class SprawyStan(val dzial: DzialSpraw, var naPoczatek: String? = null) {
    var lista by mutableStateOf<List<Sprawa>>(emptyList())
    var laduje by mutableStateOf(false)
    var wczytane by mutableStateOf(false)
    var blad by mutableStateOf("")
    var zajety by mutableStateOf(false)
    /** Otwarta pozycja; null = lista. */
    var otwarta by mutableStateOf<String?>(null)
    /** Formularz wydarzenia: "" = nowe, id = poprawki, null = zamknięty. */
    var formularz by mutableStateOf<String?>(null)
    private var numer = 0

    suspend fun wczytaj(s: Sesja) {
        val moj = ++numer
        laduje = true
        try {
            val j = PanelApi.zapytaj(dzial.adres, s, if (dzial.postem) JSONObject() else null)
            val l = withContext(Dispatchers.Default) {
                val a = j.optJSONArray(dzial.klucz)
                val w = if (a == null) emptyList() else List(a.length()) { Sprawa(a.getJSONObject(it), dzial) }.filter { it.id.isNotEmpty() }
                if (dzial == DzialSpraw.WYDARZENIA) w.filter { !it.minione } + w.filter { it.minione }.reversed() else w
            }
            if (moj != numer) return
            lista = l
            blad = ""
            naPoczatek?.let { n -> if (l.any { it.id == n }) otwarta = n }
            naPoczatek = null
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            if (moj == numer) blad = PanelApi.opis(e)
        } finally {
            if (moj == numer) { laduje = false; wczytane = true }
        }
    }

    /** true = zapisane; przy błędzie opis jest w `blad`. */
    suspend fun wyslij(adres: String, dane: JSONObject, s: Sesja): Boolean {
        if (zajety) return false
        zajety = true
        try {
            PanelApi.zapytaj(adres, s, dane)
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            if (e is BladPanelu && e.kod == 409) wczytaj(s) // Łukasz przysłał nowszą wersję: pokaż ją
            blad = PanelApi.opis(e)
            return false
        } finally { zajety = false }
        wczytaj(s)
        return true
    }
}
