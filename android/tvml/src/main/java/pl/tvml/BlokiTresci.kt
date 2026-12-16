package pl.tvml

import android.annotation.SuppressLint
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.intl.LocaleList
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.roundToInt

/**
 * TVML 2.5 (API 1.12.0): treść artykułu i podstrony w blokach (pole blocks obok contentHtml / html).
 * Każdy blok ma type i html. Nieznany typ i raw rysują się z html w małym oknie bez JavaScriptu, więc nic nie ginie.
 * Włącza je features.articleBlocks (od 2.5); bez wyłącznika albo bez bloków zostaje dotychczasowy contentHtml.
 * Tak samo jak BlokiTresci.swift na iPhonie (gałąź ios-tvml-25, 77925a3 i 30fc47f).
 */
sealed interface BlokTresci {
    data class Akapit(val tekst: AnnotatedString) : BlokTresci
    data class Srodtytul(val tekst: String, val poziom: Int) : BlokTresci
    data class Obraz(val obraz: ObrazTresci) : BlokTresci
    data class Film(val id: String) : BlokTresci
    data class Cytat(val tekst: String, val autor: String) : BlokTresci
    data class Lista(val numerowana: Boolean, val pozycje: List<AnnotatedString>) : BlokTresci
    data class Tabela(val wiersze: List<List<String>>, val naglowek: Boolean, val html: String) : BlokTresci
    data class Galeria(val obrazy: List<ObrazTresci>) : BlokTresci
    data class Osadzenie(val adres: String, val html: String, val dostawca: String) : BlokTresci
    /** raw, nieznany typ i blok bez wymaganych pól: gotowy fragment HTML z serwera */
    data class Fragment(val html: String) : BlokTresci

    companion object {
        private val ID_FILMU = Regex("^[A-Za-z0-9_-]{6,20}$")

        /**
         * Do zrzutów (tylko wersja debug, --ez blokiTestowe true): bloki, których w prawdziwych artykułach jeszcze nie ma,
         * a które rysuje zapas z html: kreska (raw), nieznany typ i tabela na 5 kolumn.
         */
        val przykladyZapasu: List<BlokTresci>
            get() {
                val wiersze = listOf(
                    listOf("Lp.", "Drużyna", "Mecze", "Punkty", "Bilans"),
                    listOf("1.", "FOGO Unia Leszno", "14", "24", "+112"),
                    listOf("2.", "Motor Lublin", "14", "22", "+86"),
                )
                val html = "<figure><table><thead><tr>" + wiersze[0].joinToString("") { "<th>$it</th>" } + "</tr></thead><tbody>" +
                    wiersze.drop(1).joinToString("") { w -> "<tr>" + w.joinToString("") { "<td>$it</td>" } + "</tr>" } + "</tbody></table></figure>"
                return listOf(
                    JSONObject().put("type", "raw").put("html", "<hr>"),
                    JSONObject().put("type", "nowyTyp").put("html", "<p>Blok, którego ta wersja nie zna: <b>pogrubienie</b> i <a href=\"https://tvml.pl/strona/o-nas\">link do „O nas”</a>.</p>"),
                    JSONObject().put("type", "table").put("header", true).put("html", html)
                        .put("rows", JSONArray(wiersze.map { JSONArray(it) })),
                ).mapNotNull(::z)
            }

        /** TVML 2.12: zdjęcia z treści do przeglądarki (PrzegladZdjec.kt): obrazy i galerie po kolei, w dużej wersji. */
        fun zdjecia(bloki: List<BlokTresci>): List<ZdjeciePelne> = bloki.flatMap { blok ->
            when (blok) {
                is BlokTresci.Obraz -> listOf(blok.obraz)
                is BlokTresci.Galeria -> blok.obrazy
                else -> emptyList()
            }
        }.map { o -> ZdjeciePelne(ZdjeciePelne.id(o.adres), o.zrodlo(2000), o.podpis, o.opis) }

        /** Bloki z odpowiedzi API; puste akapity pomijane, blok bez wymaganych pól idzie z html. */
        fun zApi(t: JSONArray?): List<BlokTresci> = t?.obiekty()?.mapNotNull(::z) ?: emptyList()

        fun z(j: JSONObject): BlokTresci? {
            val html = j.s("html")
            val zapas = if (html.isBlank()) null else Fragment(html)
            return when (j.s("type")) {
                "paragraph" -> TekstHtml.atrybuty(html).takeIf { it.isNotEmpty() }?.let { BlokTresci.Akapit(it) }
                "heading" -> Html.tekst(j.s("text").ifEmpty { html }).takeIf { it.isNotEmpty() }?.let { Srodtytul(it, j.i("level").coerceIn(2, 4)) }
                "image" -> ObrazTresci.z(j)?.let { BlokTresci.Obraz(it) } ?: zapas
                "video" -> j.s("id").takeIf { j.s("provider") == "youtube" && ID_FILMU.matches(it) }?.let { BlokTresci.Film(it) } ?: zapas
                "quote" -> {
                    val t = Html.encje(j.s("text")).trim()
                    if (t.isEmpty()) zapas else Cytat(t, Html.encje(j.s("author")).trim())
                }
                "list" -> {
                    val surowe = j.optJSONArray("items")?.let { a -> (0 until a.length()).mapNotNull { a.opt(it) as? String } }.orEmpty()
                    val pozycje = surowe.map { TekstHtml.bezZnacznikaListy(TekstHtml.atrybuty(it)) }.filter { it.isNotEmpty() }
                    if (pozycje.isEmpty()) zapas else Lista(j.b("ordered"), pozycje)
                }
                "table" -> {
                    val r = j.optJSONArray("rows")
                    val wiersze = (0 until (r?.length() ?: 0)).mapNotNull { r?.optJSONArray(it) }.map { w ->
                        (0 until w.length()).map { k ->
                            when (val v = w.opt(k)) {
                                is String -> Html.encje(v).trim()
                                is Number -> v.toString()
                                else -> ""
                            }
                        }
                    }.filter { it.isNotEmpty() }
                    if (wiersze.isEmpty()) zapas else Tabela(wiersze, j.b("header"), html)
                }
                "gallery" -> j.lista("images").mapNotNull(ObrazTresci::z).ifEmpty { null }?.let { BlokTresci.Galeria(it) } ?: zapas
                "embed" -> {
                    val u = j.s("url").trim()
                    val p = Uri.parse(u)
                    val s = p.scheme?.lowercase()
                    if ((s == "https" || s == "http") && !p.host.isNullOrEmpty()) Osadzenie(u, html, j.s("provider").lowercase()) else zapas
                }
                // raw (np. <hr>) i każdy typ, którego ta wersja nie zna
                else -> zapas
            }
        }
    }
}

/** Obraz w treści: width/height (prawie zawsze z tvml.pl) rezerwują miejsce przed pobraniem. */
data class ObrazTresci(val adres: String, val szerokosc: Double?, val wysokosc: Double?, val podpis: String, val alt: String) {
    /** szerokość / wysokość; null, gdy serwer nie zna wymiarów */
    val proporcja: Float?
        get() = if (szerokosc != null && wysokosc != null && szerokosc > 0 && wysokosc > 0) (szerokosc / wysokosc).toFloat() else null

    /** Opis dla TalkBack; nazwa pliku (np. „387542…_n.jpg”) to nie opis. */
    val opis: String get() = if (PLIK.containsMatchIn(alt)) "" else alt

    /** Zdjęcia z tvml.pl przez pośrednika WebP (jak miniatury artykułów), obce bez zmian. */
    fun zrodlo(szer: Int): String? = if (naszaDomena(Uri.parse(adres).host)) Siec.obraz(adres, szer) else adres

    companion object {
        private val PLIK = Regex("""\.(jpe?g|png|gif|webp|avif)$""", RegexOption.IGNORE_CASE)

        fun z(j: JSONObject): ObrazTresci? {
            val adres = TekstHtml.pelnyAdres(j.s("url")) ?: return null
            val s = Uri.parse(adres).scheme?.lowercase()
            if (s != "https" && s != "http") return null
            return ObrazTresci(adres, j.d("width"), j.d("height"), Html.tekst(j.s("caption")), Html.tekst(j.s("alt")))
        }
    }
}

/** Akapit z kontraktu: tylko <b>, <i>, <a href>, <br> (także <strong>, <em>), tekst z encjami. */
object TekstHtml {
    /** Znacznik z adresem linku w AnnotatedString (kolor linku dochodzi przy rysowaniu, bo zależy od dnia i nocy). */
    const val LINK = "url"

    private val znacznik = Regex("""<(/?)([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>""")
    private val href = Regex("""href\s*=\s*(?:"([^"]*)"|'([^']*)')""", RegexOption.IGNORE_CASE)
    private val odstepy = Regex("""\s+""")

    private class Kawalek(var tekst: String, val grube: Boolean, val pochyle: Boolean, val link: String?)

    fun atrybuty(html: String): AnnotatedString {
        val kawalki = mutableListOf<Kawalek>()
        var grube = 0
        var pochyle = 0
        val linki = mutableListOf<String?>()
        fun ostatni(): Char? = kawalki.lastOrNull { it.tekst.isNotEmpty() }?.tekst?.last()
        fun dodaj(surowy: String) {
            var t = Html.encje(surowy.replace(odstepy, " "))
            if (t.startsWith(" ") && ostatni().let { it == ' ' || it == '\n' }) t = t.substring(1)
            if (t.isEmpty()) return
            kawalki += Kawalek(t, grube > 0, pochyle > 0, linki.lastOrNull { it != null })
        }
        var od = 0
        for (m in znacznik.findAll(html)) {
            if (m.range.first > od) dodaj(html.substring(od, m.range.first))
            od = m.range.last + 1
            val zamyka = m.groupValues[1] == "/"
            when (m.groupValues[2].lowercase()) {
                "b", "strong" -> grube = maxOf(0, grube + if (zamyka) -1 else 1)
                "i", "em" -> pochyle = maxOf(0, pochyle + if (zamyka) -1 else 1)
                "br" -> if (!zamyka) {
                    // spacje przed nowym wierszem znikają, jak na iOS
                    while (kawalki.isNotEmpty() && kawalki.last().tekst.endsWith(' ')) {
                        kawalki.last().tekst = kawalki.last().tekst.trimEnd(' ')
                        if (kawalki.last().tekst.isEmpty()) kawalki.removeAt(kawalki.lastIndex)
                    }
                    kawalki += Kawalek("\n", false, false, null)
                }
                "a" -> {
                    if (!zamyka) linki.add(adres(m.groupValues[3]))
                    else if (linki.isNotEmpty()) linki.removeAt(linki.lastIndex)
                }
            }
        }
        if (od < html.length) dodaj(html.substring(od))
        val wynik = buildAnnotatedString {
            for (k in kawalki) {
                val start = length
                append(k.tekst)
                if (k.grube || k.pochyle) {
                    addStyle(SpanStyle(fontWeight = if (k.grube) FontWeight.Bold else null, fontStyle = if (k.pochyle) FontStyle.Italic else null), start, length)
                }
                k.link?.let { addStringAnnotation(LINK, it, start, length) }
            }
        }
        return przytnij(wynik)
    }

    /** Edytor wpisuje czasem „- ” na początku punktu listy; aplikacja rysuje własny punktor. */
    fun bezZnacznikaListy(a: AnnotatedString): AnnotatedString {
        for (z in listOf("- ", "– ", "— ", "• ")) {
            if (a.text.startsWith(z)) return przytnij(a.subSequence(z.length, a.length))
        }
        return przytnij(a)
    }

    /** Adres z href: pełne https (serwer zamienia względne), mailto: i tel:; inne pomijane. */
    private fun adres(atrybuty: String): String? {
        val m = href.find(atrybuty) ?: return null
        val surowy = Html.encje(m.groupValues[1].ifEmpty { m.groupValues[2] }).trim()
        val u = pelnyAdres(surowy) ?: return null
        return when (Uri.parse(u).scheme?.lowercase()) {
            "https", "http", "mailto", "tel" -> u
            else -> null
        }
    }

    /** Adres względny (/uploads/…, //host/…) jako pełny wobec https://tvml.pl/. */
    fun pelnyAdres(surowy: String): String? {
        val s = surowy.trim()
        if (s.isEmpty()) return null
        if (Uri.parse(s).scheme != null) return s
        return when {
            s.startsWith("//") -> "https:$s"
            else -> Siec.BAZA + s.trimStart('/')
        }
    }

    private fun przytnij(a: AnnotatedString): AnnotatedString {
        val t = a.text
        val p = t.indexOfFirst { !it.isWhitespace() }
        if (p < 0) return AnnotatedString("")
        val k = t.indexOfLast { !it.isWhitespace() }
        return if (p == 0 && k == t.lastIndex) a else a.subSequence(p, k + 1)
    }
}

/**
 * Linki z [TekstHtml.LINK] jako klikalne (przez LocalUriHandler, czyli Trasę) w kolorze linku; po polsku dla TalkBack.
 * [podkresl]: „Podkreślone linki” albo wysoki kontrast (WCAG 1.4.1, Dostepnosc.kt).
 */
private fun zLinkami(t: AnnotatedString, kolor: Color, polski: Boolean, podkresl: Boolean): AnnotatedString = buildAnnotatedString {
    append(t)
    for (l in t.getStringAnnotations(TekstHtml.LINK, 0, t.length)) {
        val styl = SpanStyle(color = kolor, textDecoration = if (podkresl) TextDecoration.Underline else null)
        addLink(LinkAnnotation.Url(l.item, TextLinkStyles(styl)), l.start, l.end)
    }
    if (polski) addStyle(SpanStyle(localeList = LocaleList("pl-PL")), 0, length)
}

private fun poPolsku(t: String, polski: Boolean): AnnotatedString =
    if (polski) AnnotatedString(t, SpanStyle(localeList = LocaleList("pl-PL"))) else AnnotatedString(t)

/**
 * Bloki treści natywnie: akapity z pogrubieniem, kursywą i linkami (przez Trasę, mailto/tel do systemu), śródtytuły
 * h2–h4, obrazy z podpisem, filmy z YouTube, cytaty, listy, tabele do 4 kolumn, galerie i osadzenia.
 * [wielkosc] tekstu jak dotąd (artykuł 16/18/21, przycisk „Aa”); [pogrubPierwszy]: pierwszy akapit półgruby (artykuł);
 * [polski]: tekst po polsku przy innym języku aplikacji (TalkBack czyta go polskim głosem).
 */
@Composable
fun BlokiTresciWidok(bloki: List<BlokTresci>, wielkosc: Float, pogrubPierwszy: Boolean = false, polski: Boolean = false) {
    val m = LocalMagazyn.current
    val kontekst = LocalContext.current
    val obsluga = remember(m, kontekst) {
        object : UriHandler {
            override fun openUri(uri: String) = Trasa.otworz(m, kontekst, uri)
        }
    }
    CompositionLocalProvider(LocalUriHandler provides obsluga) {
        Column(verticalArrangement = Arrangement.spacedBy(Dostepnosc.odstepBlokow(wielkosc))) {
            bloki.forEachIndexed { i, b ->
                key(i) { Blok(b, wielkosc, pierwszy = i == 0 && pogrubPierwszy, polski) }
            }
        }
    }
}

@Composable
private fun Blok(blok: BlokTresci, wielkosc: Float, pierwszy: Boolean, polski: Boolean) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val podkresl = Dostepnosc.linkiPodkreslone
    when (blok) {
        is BlokTresci.Akapit -> Text(
            remember(blok.tekst, b.link, polski, podkresl) { zLinkami(blok.tekst, b.link, polski, podkresl) },
            color = b.tekst, fontSize = wielkosc.sp, lineHeight = Dostepnosc.interlinia(wielkosc), letterSpacing = Dostepnosc.litery,
            fontWeight = if (pierwszy) FontWeight.SemiBold else FontWeight.Normal,
        )
        // h2 +6, h3 +4, h4 +2 względem tekstu (dotąd każdy śródtytuł +4)
        is BlokTresci.Srodtytul -> {
            val r = wielkosc + 10 - 2 * blok.poziom
            Text(
                poPolsku(blok.tekst, polski), Modifier.padding(top = 4.dp).semantics { heading() },
                color = b.tekst, fontSize = r.sp, lineHeight = (r * 1.25f).sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
        }
        is BlokTresci.Obraz -> ObrazTresciWidok(blok.obraz)
        is BlokTresci.Film -> Box(
            Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(14.dp))
                .clickable(role = Role.Button, onClickLabel = tl("app.playVideo", "Odtwórz film")) { m.film = blok.id },
            contentAlignment = Alignment.Center,
        ) {
            Obraz("https://i.ytimg.com/vi/${blok.id}/hqdefault.jpg", Modifier.matchParentSize())
            Box(Modifier.size(60.dp).clip(CircleShape).background(Barwy.zloto), contentAlignment = Alignment.Center) {
                Icon(Ikony.odtworz, tl("app.playVideo", "Odtwórz film"), tint = kolor(0x1d1400), modifier = Modifier.size(28.dp))
            }
        }
        // złota kreska z lewej, tekst o 1 mniejszy, autor „— autor” o 3 mniejszy, półgruby, słabszy kolor
        is BlokTresci.Cytat -> Column(
            Modifier.fillMaxWidth()
                .drawBehind { drawRect(b.zloty, size = Size(3.dp.toPx(), size.height)) }
                .padding(start = 14.dp, top = 4.dp, bottom = 4.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                poPolsku(blok.tekst, polski), color = b.tekst, fontSize = (wielkosc - 1).sp, lineHeight = Dostepnosc.interlinia(wielkosc - 1, 1.45f),
                letterSpacing = Dostepnosc.litery, fontWeight = FontWeight.Medium,
            )
            if (blok.autor.isNotEmpty()) {
                val autor = if (blok.autor.startsWith("—") || blok.autor.startsWith("–")) blok.autor else "— " + blok.autor
                Text(poPolsku(autor, polski), color = b.slaby, fontSize = (wielkosc - 3).sp, fontWeight = FontWeight.SemiBold)
            }
        }
        is BlokTresci.Lista -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            blok.pozycje.forEachIndexed { n, p ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        if (blok.numerowana) "${n + 1}." else "•", Modifier.alignByBaseline(),
                        color = b.zloty, fontSize = wielkosc.sp, fontWeight = FontWeight.Bold,
                    )
                    Text(
                        remember(p, b.link, polski, podkresl) { zLinkami(p, b.link, polski, podkresl) }, Modifier.weight(1f).alignByBaseline(),
                        color = b.tekst, fontSize = wielkosc.sp, lineHeight = Dostepnosc.interlinia(wielkosc, 1.45f), letterSpacing = Dostepnosc.litery,
                    )
                }
            }
        }
        is BlokTresci.Tabela -> if ((blok.wiersze.maxOfOrNull { it.size } ?: 0) <= 4) TabelaTresci(blok.wiersze, blok.naglowek, wielkosc)
        else FragmentHtml(blok.html, wielkosc)
        is BlokTresci.Galeria -> GaleriaTresci(blok.obrazy)
        is BlokTresci.Osadzenie -> OsadzenieTresci(blok, wielkosc)
        is BlokTresci.Fragment -> FragmentHtml(blok.html, wielkosc)
    }
}

/**
 * Obraz na całą szerokość w proporcji z width/height (bez wymiarów wysokość 220), rogi 14, pod nim podpis.
 * TVML 2.12: w artykule stuknięcie otwiera przeglądarkę zdjęć (PrzegladZdjec.kt).
 */
@Composable
private fun ObrazTresciWidok(o: ObrazTresci) {
    val b = LocalBarwy.current
    val otworz = LocalOtworzZdjecie.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val ksztalt = Modifier.fillMaxWidth().let { mod -> o.proporcja?.let { mod.aspectRatio(it) } ?: mod.height(220.dp) }
        Box(
            ksztalt.clip(RoundedCornerShape(14.dp)).let { mod ->
                when {
                    otworz != null -> mod.powiekszaZdjecie(otworz, ZdjeciePelne.id(o.adres), o.opis)
                    o.opis.isEmpty() -> mod.clearAndSetSemantics { }
                    else -> mod.semantics { contentDescription = o.opis }
                }
            },
        ) { Obraz(o.zrodlo(1200), Modifier.matchParentSize()) }
        if (o.podpis.isNotEmpty()) Text(o.podpis, color = b.slaby, fontSize = 12.sp)
    }
}

/**
 * Tabela natywnie (do 4 kolumn): nagłówek pogrubiony na tle koloru ramki, wiersze w paski na całą wysokość wiersza,
 * ramka i rogi 10. Szerokość kolumny według treści: gdy wszystko mieści się w jednym wierszu, proporcjonalnie do niej;
 * inaczej każda kolumna ma co najmniej najdłuższe słowo, a reszta miejsca idzie według tego, ile kolumnie brakuje do
 * jednego wiersza (krótka kolumna „1.” nie zabiera miejsca). Tak samo jak TabelaTresci na iOS (30fc47f).
 */
@Composable
private fun TabelaTresci(wiersze: List<List<String>>, naglowek: Boolean, wielkosc: Float) {
    val b = LocalBarwy.current
    val rozmiar = maxOf(wielkosc - 3, 13f)
    val kolumny = wiersze.maxOf { it.size }
    val skala = LocalDensity.current.fontScale
    val ksztalt = RoundedCornerShape(10.dp)
    BoxWithConstraints(Modifier.fillMaxWidth().clip(ksztalt).border(1.dp, b.ramka, ksztalt)) {
        val dostepna = maxWidth.value
        val szerokosci = remember(wiersze, dostepna, rozmiar, skala) {
            val znak = rozmiar * 0.6f * skala
            val odstep = 16f
            val najmniej = FloatArray(kolumny)
            val naturalnie = FloatArray(kolumny)
            for (c in 0 until kolumny) {
                val komorki = wiersze.mapNotNull { it.getOrNull(c) }
                val slowo = komorki.flatMap { it.split(Regex("""\s+""")) }.maxOfOrNull { it.length }?.coerceAtLeast(1) ?: 1
                val wiersz = komorki.flatMap { it.split('\n') }.maxOfOrNull { it.length }?.coerceAtLeast(1) ?: 1
                najmniej[c] = slowo * znak + odstep
                naturalnie[c] = maxOf(wiersz, slowo) * znak + odstep
            }
            val sumaN = naturalnie.sum()
            val sumaM = najmniej.sum()
            when {
                sumaN <= dostepna -> naturalnie.map { it * dostepna / sumaN }
                sumaM >= dostepna -> najmniej.map { it * dostepna / sumaM }
                else -> {
                    val potrzeby = (0 until kolumny).map { naturalnie[it] - najmniej[it] }
                    val sumaP = maxOf(potrzeby.sum(), 1f)
                    (0 until kolumny).map { najmniej[it] + (dostepna - sumaM) * potrzeby[it] / sumaP }
                }
            }
        }
        Column {
            wiersze.forEachIndexed { r, wiersz ->
                val tlo = when {
                    r == 0 && naglowek -> b.ramka
                    r % 2 == 1 -> Color.Transparent
                    else -> b.tlo.copy(alpha = 0.6f)
                }
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
                    for (c in 0 until kolumny) {
                        Box(Modifier.width(szerokosci[c].dp).fillMaxHeight().background(tlo).padding(horizontal = 8.dp, vertical = 7.dp)) {
                            Text(
                                wiersz.getOrElse(c) { "" }, color = b.tekst, fontSize = rozmiar.sp, lineHeight = (rozmiar * 1.35f).sp,
                                fontWeight = if (r == 0 && naglowek) FontWeight.Bold else FontWeight.Normal,
                            )
                        }
                    }
                }
            }
        }
    }
}

/** Galeria: jeden obraz jak zwykły obraz, kilka w poziomym pasku wysokości 240 z numerem „1/5” w rogu. */
@Composable
private fun GaleriaTresci(obrazy: List<ObrazTresci>) {
    if (obrazy.size == 1) {
        ObrazTresciWidok(obrazy[0])
        return
    }
    val otworz = LocalOtworzZdjecie.current
    LazyRow(Modifier.fillMaxWidth().height(240.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        itemsIndexed(obrazy) { i, o ->
            val numer = "${i + 1}/${obrazy.size}"
            Box(
                Modifier.size((240 * (o.proporcja ?: 1.5f).coerceIn(0.6f, 1.8f)).dp, 240.dp).clip(RoundedCornerShape(14.dp))
                    // TVML 2.12: w artykule stuknięcie otwiera przeglądarkę na tym zdjęciu (przycisk o tej samej nazwie)
                    .let { mod ->
                        if (otworz != null) mod.powiekszaZdjecie(otworz, ZdjeciePelne.id(o.adres), o.opis.ifEmpty { numer })
                        else mod.clearAndSetSemantics { contentDescription = o.opis.ifEmpty { numer } }
                    },
            ) {
                Obraz(o.zrodlo(800), Modifier.matchParentSize())
                Text(
                    numer,
                    Modifier.align(Alignment.BottomEnd).padding(8.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold,
                )
            }
        }
    }
}

/**
 * Osadzenie z WordPressa. Z tvml.pl przychodzi w html sam link, więc karta: ikona w złotym kwadracie, nazwa, adres
 * i „Zobacz na tvml.pl” (dostawca tvml) albo „Otwórz w przeglądarce”; stuknięcie przez Trasę (tvml.pl w aplikacji,
 * obce w przeglądarce). Prawdziwe osadzenie (iframe, blockquote, script) innego dostawcy nad kartą w małym oknie z JavaScriptem.
 */
@Composable
private fun OsadzenieTresci(o: BlokTresci.Osadzenie, wielkosc: Float) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val prawdziwe = o.dostawca != "tvml" && Regex("""<(iframe|blockquote|script)\b""", RegexOption.IGNORE_CASE).containsMatchIn(o.html)
    val u = Uri.parse(o.adres)
    val (nazwa, ikona) = when (o.dostawca) {
        "tvml" -> "TVML.PL" to Ikony.wiadomosci
        "facebook" -> "Facebook" to Ikony.fKolo
        "instagram" -> "Instagram" to Ikony.aparat
        "x" -> "X" to Ikony.xKolo
        "tiktok" -> "TikTok" to Ikony.muzyka
        "spotify" -> "Spotify" to Ikony.muzyka
        "vimeo" -> "Vimeo" to Ikony.wideo
        else -> (u.host?.removePrefix("www.") ?: "Link") to Ikony.link
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (prawdziwe) FragmentHtml(o.html, wielkosc, js = true)
        val ksztalt = RoundedCornerShape(14.dp)
        Row(
            Modifier.fillMaxWidth().clip(ksztalt).background(b.tlo).border(1.dp, b.ramka, ksztalt)
                .clickable(role = Role.Button) { Trasa.otworz(m, kontekst, o.adres) }
                .padding(12.dp).semantics(mergeDescendants = true) { },
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(b.zloty.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                Icon(ikona, null, tint = b.zloty, modifier = Modifier.size(20.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(nazwa, color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                Text(u.host.orEmpty() + u.path.orEmpty(), color = b.slaby, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    if (o.dostawca == "tvml") tl("app.seeOnWebsite", "Zobacz na tvml.pl") else otworzWPrzegladarce(),
                    color = b.link, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                )
            }
            Icon(Ikony.dalej, null, tint = b.slaby, modifier = Modifier.size(16.dp))
        }
    }
}

/**
 * „Otwórz w przeglądarce” (na iOS „Otwórz w Safari”, app.openInSafari). Klucza app.openInBrowser nie ma jeszcze
 * w config.i18n, więc bez niego tekst wbudowany w trzech językach (wersje en i uk 1:1 z polską).
 */
private fun otworzWPrzegladarce(): String = tl("app.openInBrowser", "").ifEmpty {
    when (Jezyk.biezacy) {
        "uk" -> "Відкрити в браузері"
        "en" -> "Open in browser"
        else -> "Otwórz w przeglądarce"
    }
}

private fun css(c: Color): String = String.format(Locale.ROOT, "#%06x", c.toArgb() and 0xffffff)

/**
 * Fragment HTML (raw, nieznany typ, tabela szersza niż 4 kolumny, osadzenie) w małym oknie o wysokości treści (pomiar
 * po wczytaniu i po 0,5 / 1,5 / 3 s, bo obrazy i osadzenia dochodzą później), w kolorach i wielkości tekstu aplikacji.
 * Bez JavaScriptu (osadzenia [js] z nim), bez ciasteczek innych stron; stuknięty link idzie do Trasy, nie do tego okna.
 */
@SuppressLint("SetJavaScriptEnabled")
@Composable
fun FragmentHtml(html: String, wielkosc: Float, js: Boolean = false) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val skala = LocalDensity.current.fontScale
    // TVML 2.12: podkreślone linki i większe odstępy z Wygląd i dostępność (kolory kontrastu idą w [b])
    val dodatki = Dostepnosc.css()
    val strona = remember(html, b, wielkosc, dodatki) { stronaFragmentu(html, b, wielkosc, dodatki) }
    var wysokosc by remember(strona) { mutableIntStateOf(24) }
    // klient okna powstaje raz, więc pomiar i linki przez aktualny stan (nowa treść = nowa wysokość)
    val aktualnaWysokosc by rememberUpdatedState<(Int) -> Unit>({ h -> wysokosc = h })
    val link by rememberUpdatedState<(Uri) -> Unit>({ u -> Trasa.otworz(m, kontekst, u.toString()) })
    AndroidView(
        factory = { ctx ->
            WebView(ctx).apply {
                setBackgroundColor(android.graphics.Color.TRANSPARENT)
                isVerticalScrollBarEnabled = false
                settings.javaScriptEnabled = js
                settings.domStorageEnabled = false
                settings.javaScriptCanOpenWindowsAutomatically = false
                settings.setSupportMultipleWindows(false)
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                settings.userAgentString = settings.userAgentString + " " + Siec.agent
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, false)
                webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest): Boolean {
                        if (!r.isForMainFrame) return false
                        link(r.url)
                        return true
                    }

                    override fun onPageFinished(v: WebView, url: String?) {
                        for (opoznienie in listOf(0L, 500L, 1500L, 3000L)) {
                            v.postDelayed({
                                // contentHeight w pikselach CSS (viewport = szerokość urządzenia, więc w dp)
                                val h = v.contentHeight
                                if (h > 0) aktualnaWysokosc(h.coerceIn(20, 4000))
                            }, opoznienie)
                        }
                    }
                }
            }
        },
        update = { w ->
            w.settings.textZoom = (skala * 100).roundToInt()
            if (w.tag != strona) {
                w.tag = strona
                w.loadDataWithBaseURL(Siec.BAZA, strona, "text/html", "utf-8", null)
            }
        },
        onRelease = { it.destroy() },
        modifier = Modifier.fillMaxWidth().height(wysokosc.dp),
    )
}

private fun stronaFragmentu(tresc: String, b: Barwy, wielkosc: Float, dodatki: String): String = """<!doctype html><html lang="pl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
html { -webkit-text-size-adjust: 100%; }
body { margin: 0; padding: 0; font-family: sans-serif; font-size: ${wielkosc.roundToInt()}px; line-height: 1.5; color: ${css(b.tekst)}; background: transparent; overflow-wrap: anywhere; }
body > :first-child { margin-top: 0; } body > :last-child { margin-bottom: 0; }
p { margin: 0 0 .8em; }
a { color: ${css(b.link)}; }
img, iframe, video { max-width: 100%; height: auto; border-radius: 8px; }
figure { margin: 0; }
table { display: block; max-width: 100%; overflow-x: auto; border-collapse: collapse; font-size: .85em; }
td, th { border: 1px solid ${css(b.ramka)}; padding: 6px 8px; text-align: left; vertical-align: top; white-space: nowrap; }
blockquote { margin: 0; padding-left: 12px; border-left: 3px solid ${css(b.ramka)}; color: ${css(b.slaby)}; }
hr { border: 0; border-top: 1px solid ${css(b.ramka)}; margin: .6em 0; }
ul, ol { padding-left: 1.3em; margin: 0; }
$dodatki</style></head><body>$tresc</body></html>"""
