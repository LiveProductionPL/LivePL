package pl.tvml

import android.content.Context
import android.net.Uri

/**
 * Jedna trasa dla wszystkich linków z serwera (TVML 2.4, Karol 28.11: „Tak, przekaż”): powiadomienie push, belka
 * motywu, baner, komunikat, kafelki, zakładka „Strona” i linki ze stron otwartych w aplikacji. Adres tvml.pl, który
 * aplikacja zna, otwiera ekran w aplikacji; nieznany adres tvml.pl otwiera się w oknie aplikacji ([Ekran.Www]),
 * a obce domeny w przeglądarce. Tak samo na iOS. Ścieżki ustala TVML Connect; do tego czasu te same co na stronie
 * (tvml.pl/lista/sport, /powiat/leszno, /wydarzenia…) i krótka postać tvml://artykul/123.
 */
sealed interface CelLinku {
    data object Start : CelLinku
    data class Artykul(val id: Int) : CelLinku
    data class Podstrona(val slug: String) : CelLinku
    /** Dział albo subportal (tvml.pl/lista/sport, tvml.pl/sport). */
    data class Kategoria(val slug: String) : CelLinku
    /** Film YouTube w odtwarzaczu aplikacji. */
    data class Film(val id: String) : CelLinku
    /** Sonda; null = trwająca. */
    data class Sonda(val id: String?) : CelLinku
    data object Wydarzenia : CelLinku
    /** Jedno wydarzenie (tvml.pl/wydarzenia?id=25, /api/v1/events/{id}). */
    data class Wydarzenie(val id: Int) : CelLinku
    /** Wszystkie wiadomości (/lista/aktualnosci) i najczęściej czytane (/lista/czytane). */
    data object Aktualnosci : CelLinku
    data object Czytane : CelLinku
    /** Wiadomości z gminy powiatu; null = lista gmin. */
    data class Gmina(val id: String?) : CelLinku
    /** Zakładka dolnego paska po id z panelu albo po celu (home, video, weather, more). */
    data class Zakladka(val id: String) : CelLinku
    data object Pogoda : CelLinku
    data object Wideo : CelLinku
    data object Ogloszenia : CelLinku
    data object Fotorelacje : CelLinku
    data object Szukaj : CelLinku
    data object Alert : CelLinku
    /** Strona aplikacji w Google Play (komunikat „Zaktualizuj”). */
    data object Sklep : CelLinku
    /** Adres tvml.pl, którego aplikacja nie zna: okno aplikacji z tą stroną. */
    data class StronaTvml(val adres: String) : CelLinku
    /** Inne domeny, poczta, telefon: przeglądarka albo aplikacja systemowa. */
    data class Zewnetrzny(val adres: Uri) : CelLinku
}

object Trasa {
    private val ID_FILMU = Regex("[A-Za-z0-9_-]{6,20}")
    private val JEZYKI = setOf("pl", "uk", "en")
    /** Zaplecze strony: nigdy w oknie aplikacji, zawsze w przeglądarce. */
    private val ZAPLECZE = setOf("admin", "backend", "panel", "data")

    private fun naszHost(h: String?): Boolean = h == null || h.isEmpty() || h == "tvml.pl" || h == "www.tvml.pl"

    /**
     * Cel adresu z serwera. [subportale]: nazwy subportali z config (sport, muzyka…), bo strona ma je pod tvml.pl/sport.
     * Pusty albo nieczytelny adres = null (nic się nie dzieje).
     */
    fun cel(adres: String, subportale: Set<String> = emptySet()): CelLinku? {
        val tekst = adres.trim()
        if (tekst.isEmpty()) return null
        if (tekst == "sklep") return CelLinku.Sklep
        val u = runCatching { Uri.parse(tekst) }.getOrNull() ?: return null
        val schemat = u.scheme?.lowercase()
        // tvml://artykul/123 = https://tvml.pl/artykul/123 (host to pierwszy człon ścieżki)
        val czlony: List<String>
        when {
            schemat == "tvml" -> czlony = listOfNotNull(u.host?.takeIf { it.isNotEmpty() }) + u.pathSegments
            schemat == null || schemat == "http" || schemat == "https" -> {
                val host = u.host?.lowercase()
                youtube(u)?.let { return CelLinku.Film(it) }
                if (!naszHost(host)) {
                    if (schemat == null) return null
                    // inne strony tvml.pl (np. subdomeny) w oknie aplikacji, obce w przeglądarce
                    return if (host!!.endsWith(".tvml.pl") && schemat == "https") CelLinku.StronaTvml(tekst) else CelLinku.Zewnetrzny(u)
                }
                czlony = u.pathSegments
            }
            else -> return CelLinku.Zewnetrzny(u)
        }
        // wersja strony w innym języku (/uk/…, /en/…): aplikacja ma własny wybór języka
        val c = if (czlony.firstOrNull() in JEZYKI) czlony.drop(1) else czlony
        val pierwszy = c.firstOrNull()?.lowercase()?.removeSuffix(".html").orEmpty()
        val drugi = c.getOrNull(1)?.takeIf { it.isNotEmpty() }
        val q = { k: String -> runCatching { u.getQueryParameter(k) }.getOrNull()?.trim()?.ifEmpty { null } }
        // ten sam adres jako https://tvml.pl/… (bez www, bez http, z adresu względnego i z tvml://) do okna aplikacji
        val www = "${Siec.BAZA}${czlony.joinToString("/") { Uri.encode(it) }}" +
            (u.encodedQuery?.let { "?$it" } ?: "") + (u.encodedFragment?.let { "#$it" } ?: "")
        val trzeci = c.getOrNull(2)?.takeIf { it.isNotEmpty() }
        // ścieżki z kontraktu TVML Connect (API 1.11.0, tvml-2-4-kontrakt-serwera.md) i starsze postaci z panelu (*.html)
        return when (pierwszy) {
            "", "index" -> when {
                u.fragment == "alert" -> CelLinku.Alert
                q("sonda") != null -> CelLinku.Sonda(q("sonda"))
                else -> CelLinku.Start
            }
            "artykul" -> (drugi?.takeWhile { it.isDigit() } ?: q("id"))?.toIntOrNull()?.let { CelLinku.Artykul(it) } ?: CelLinku.StronaTvml(www)
            "strona" -> (drugi ?: q("slug"))?.let { CelLinku.Podstrona(it) } ?: CelLinku.StronaTvml(www)
            "pogoda" -> CelLinku.Pogoda
            "wideo", "film" -> (drugi ?: q("v") ?: q("film"))?.takeIf { ID_FILMU.matches(it) }?.let { CelLinku.Film(it) } ?: CelLinku.Wideo
            "lista" -> when ((drugi ?: q("sekcja"))?.lowercase()) {
                // /lista/aktualnosci/{kategoria}: dział; samo /lista/aktualnosci: wszystkie wiadomości
                "aktualnosci" -> (trzeci ?: q("kategoria"))?.let { CelLinku.Kategoria(it.lowercase()) } ?: CelLinku.Aktualnosci
                "wideo" -> CelLinku.Wideo
                "fotorelacje" -> CelLinku.Fotorelacje
                "czytane" -> CelLinku.Czytane
                // kategoria ogłoszeń (lista.html?sekcja=ogloszenia&kategoria=dom) tylko na stronie
                "ogloszenia" -> if (q("kategoria") == null) CelLinku.Ogloszenia else CelLinku.StronaTvml(www)
                "gmina" -> CelLinku.Gmina(trzeci?.lowercase())
                null -> CelLinku.Aktualnosci
                else -> CelLinku.StronaTvml(www)
            }
            "wydarzenia" -> q("id")?.toIntOrNull()?.let { CelLinku.Wydarzenie(it) } ?: CelLinku.Wydarzenia
            "okreg", "powiat", "gminy" -> CelLinku.Gmina(drugi?.lowercase())
            "szukaj" -> CelLinku.Szukaj
            // krótkie postaci tvml://zakladka/video, tvml://sonda/12 (na zapas, poza kontraktem)
            "zakladka" -> drugi?.let { CelLinku.Zakladka(it) } ?: CelLinku.Start
            "sonda" -> CelLinku.Sonda(drugi ?: q("id"))
            "alert" -> CelLinku.Alert
            else -> when {
                pierwszy in subportale && c.size == 1 -> CelLinku.Kategoria(pierwszy)
                pierwszy in ZAPLECZE || pierwszy.endsWith(".php") -> CelLinku.Zewnetrzny(Uri.parse(www))
                else -> CelLinku.StronaTvml(www)
            }
        }
    }

    /** Id filmu z linku YouTube (watch?v=, youtu.be/, shorts/, embed/). Kanały i listy nie są filmem. */
    private fun youtube(u: Uri): String? {
        val h = u.host?.lowercase()?.removePrefix("www.")?.removePrefix("m.") ?: return null
        val id = when (h) {
            "youtu.be" -> u.pathSegments.firstOrNull()
            "youtube.com", "youtube-nocookie.com" -> when (u.pathSegments.firstOrNull()) {
                "watch" -> u.getQueryParameter("v")
                "shorts", "embed", "live" -> u.pathSegments.getOrNull(1)
                else -> null
            }
            else -> null
        }
        return id?.takeIf { ID_FILMU.matches(it) }
    }

    /** Czy przed otwarciem trzeba poczekać na config (zakładki, gminy, nazwy działów): push przy zimnym starcie. */
    fun potrzebujeKonfiguracji(c: CelLinku): Boolean = c !is CelLinku.Artykul && c !is CelLinku.Zewnetrzny && c !is CelLinku.Sklep

    /**
     * Otwiera [adres] z serwera w aplikacji albo poza nią. [adresApp]: wersja strony dla aplikacji (appUrl przy banerze
     * i kafelkach), gdy adres prowadzi do strony tvml.pl, której aplikacja nie zna.
     */
    fun otworz(m: Magazyn, kontekst: Context, adres: String, adresApp: String? = null) {
        val c = cel(adres, m.kategorieSubportali.keys) ?: return
        val app = adresApp?.takeIf { it.startsWith("https://tvml.pl/") }
        otworz(m, kontekst, if (c is CelLinku.StronaTvml && app != null) CelLinku.StronaTvml(app) else c, adres)
    }

    /**
     * Ekran celu [c]. Gdy panel ma zakładkę o tym celu (Pogoda, Wideo, subportal, strona), przełącza na nią, zamiast
     * otwierać ten sam ekran drugi raz. Wyłączona funkcja (config.features) nie otwiera ekranu w aplikacji.
     */
    fun otworz(m: Magazyn, kontekst: Context, c: CelLinku, adres: String) {
        when (c) {
            CelLinku.Start -> m.naStart()
            is CelLinku.Artykul -> m.otworzArtykul(c.id) { otworzStrone(kontekst, "${Siec.BAZA}artykul/${c.id}") }
            is CelLinku.Podstrona -> if (!m.pokazZakladke { it is ZakladkaApp.Cel.Strona && it.slug == c.slug }) m.otworz(Ekran.Strona(c.slug))
            is CelLinku.Kategoria -> m.otworzKategorie(c.slug)
            is CelLinku.Film -> if (m.funkcja(Funkcje.WIDEO)) m.film = c.id else otworzStrone(kontekst, "https://www.youtube.com/watch?v=${c.id}")
            is CelLinku.Sonda -> if (c.id != null && m.funkcja(Funkcje.SONDY)) m.otworz(Ekran.Sonda(c.id)) else m.naStart()
            CelLinku.Wydarzenia -> m.otworz(Ekran.Wydarzenia)
            is CelLinku.Wydarzenie -> m.otworzWydarzenie(c.id)
            CelLinku.Aktualnosci -> m.otworz(Ekran.Lista(tl("app.news", "Aktualności"), "articles", mapOf("limit" to "20")))
            CelLinku.Czytane -> m.otworz(Ekran.Lista(tl("app.mostRead", "Najczęściej czytane"), "articles/most-read", mapOf("limit" to "20")))
            is CelLinku.Gmina -> m.gminy.firstOrNull { it.id.equals(c.id, ignoreCase = true) }
                ?.let { m.otworz(Ekran.ZGminy(it)) } ?: m.otworz(Ekran.Gminy)
            is CelLinku.Zakladka -> m.pokazZakladke(c.id)
            CelLinku.Pogoda -> m.pokaz(ZakladkaApp.Cel.Pogoda)
            CelLinku.Wideo -> if (m.funkcja(Funkcje.WIDEO)) m.pokaz(ZakladkaApp.Cel.Wideo) else otworzStrone(kontekst, adres)
            CelLinku.Ogloszenia -> if (m.modul("classifieds")) m.otworz(Ekran.Ogloszenia) else m.otworz(Ekran.Www(adres))
            CelLinku.Fotorelacje -> m.otworz(Ekran.Lista(tl("app.photoReports", "Fotorelacje"), "articles", mapOf("photoReport" to "1", "limit" to "20")))
            CelLinku.Szukaj -> m.arkuszSzukaj = true
            CelLinku.Alert -> if (m.funkcja(Funkcje.ALERTY)) m.zglosZdarzenie(kontekst) else otworzStrone(kontekst, Siec.ALERT)
            CelLinku.Sklep -> AktualizacjaAplikacji.otworzSklep(kontekst)
            is CelLinku.StronaTvml -> if (!m.pokazZakladke { it is ZakladkaApp.Cel.Strona && it.slug == null && it.adres == c.adres }) m.otworz(Ekran.Www(c.adres))
            is CelLinku.Zewnetrzny -> {
                val s = c.adres.scheme?.lowercase()
                if (s == "https" || s == "http") otworzStrone(kontekst, c.adres.toString()) else otworzWSystemie(kontekst, c.adres)
            }
        }
    }
}

/**
 * Wersja aplikacji do minVersion w config (config.features, bloki, zakładki): „2.4” ≥ „2.4”, „2.10” > „2.9”.
 * Brak albo nieczytelna wersja minimalna = bez ograniczenia.
 */
object Wersja {
    val biezaca: String = BuildConfig.VERSION_NAME.substringBefore('-')
    /** Wersja karty nowości bez poprawek (2.7.2 → 2.7): poprawka nie pokazuje drugi raz tych samych nowości. */
    val nowosci: String = biezaca.split('.').take(2).joinToString(".")

    private fun czesci(v: String) = v.trim().removePrefix("v").split('.').map { it.takeWhile(Char::isDigit).toIntOrNull() ?: 0 }

    fun conajmniej(min: String?, wersja: String = biezaca): Boolean {
        if (min.isNullOrBlank() || min.none(Char::isDigit)) return true
        val a = czesci(wersja)
        val b = czesci(min)
        for (i in 0 until maxOf(a.size, b.size)) {
            val x = a.getOrElse(i) { 0 }
            val y = b.getOrElse(i) { 0 }
            if (x != y) return x > y
        }
        return true
    }

    /** minVersion jako tekst („2.4”) albo obiekt z platformami ({"android": "2.4", "ios": "2.5"}). */
    fun minimalna(v: Any?): String? = when (v) {
        is String -> v
        is Number -> v.toString()
        is org.json.JSONObject -> v.s("android").ifEmpty { null }
        else -> null
    }
}
