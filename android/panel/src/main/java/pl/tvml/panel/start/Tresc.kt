package pl.tvml.panel.start

// Treść artykułu (HTML) dla natywnego edytora, jak Tresc.swift. Zasada: czego redaktor nie ruszył, wraca co do znaku.
// Akapity, nagłówki i proste listy są do pisania; reszta (zdjęcia, filmy, tabele, osadzone posty, nietypowy HTML)
// zostaje jako stały blok, który można tylko przesunąć albo usunąć. Bez Androida, żeby dało się to testować (TrescTest).

/** Kawałek tekstu z otwartymi znacznikami, np. ["<a href=…>", "<strong>"], od zewnętrznego. */
internal data class Kawalek(val t: String, val g: List<String>)

/** `o` = znaczniki otwierające: "<p>", "<h2>", "<ul><li>", "" (tekst bez akapitu). `raw` = oryginalny zapis. */
internal class Akapit(val o: String, val k: List<Kawalek>, var raw: String = "") {
    val lista get() = o.startsWith("<ul", true) || o.startsWith("<ol", true)
    fun kopia(o: String = this.o, k: List<Kawalek> = this.k) = Akapit(o, k)
}

internal sealed class Blok {
    /** stare = akapity z wczytania, potrzebne do oddania nietkniętych bez zmian. */
    class Tekst(val stare: List<Akapit>, var nowe: List<Akapit> = stare) : Blok()
    class Staly(var raw: String, val widoczny: Boolean) : Blok()
}

internal object Tresc {
    private val BLOKI = ("p h1 h2 h3 h4 h5 h6 div section article blockquote ul ol li figure figcaption table thead tbody tr td th hr " +
        "iframe pre video audio form header footer aside main nav dl dt dd center").split(" ").toSet()
    private val W_TEKSCIE = "a b strong i em u s del ins span small sub sup mark code font cite q abbr time".split(" ").toSet()
    private val PUSTE = "br img hr input wbr source track col embed area link meta".split(" ").toSet()
    private val ENCJE = mapOf("amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'", "nbsp" to "\u00a0", "ndash" to "–", "mdash" to "—",
        "hellip" to "…", "bdquo" to "„", "rdquo" to "”", "ldquo" to "“", "lsquo" to "‘", "rsquo" to "’", "sbquo" to "‚", "laquo" to "«", "raquo" to "»",
        "oacute" to "ó", "Oacute" to "Ó", "bull" to "•", "middot" to "·", "deg" to "°", "copy" to "©", "reg" to "®", "trade" to "™", "euro" to "€",
        "sect" to "§", "times" to "×", "shy" to "\u00ad", "eacute" to "é", "ouml" to "ö", "uuml" to "ü", "auml" to "ä", "szlig" to "ß")
    /** Łamanie wiersza wewnątrz akapitu (<br>). */
    const val BR = '\u2028'

    private enum class R { TEKST, OTW, ZAM, PUSTY, INNY }
    private class Z(val r: R, val n: String, val a: Int, val b: Int)
    private class Niepoprawny : Exception()

    private fun litera(c: Char) = c in 'a'..'z' || c in 'A'..'Z'
    private fun bialy(c: Char) = c == ' ' || c == '\n' || c == '\t' || c == '\r'
    private fun pusty(s: String) = s.all(::bialy)

    private fun zetony(h: String): List<Z>? {
        val o = ArrayList<Z>()
        val n = h.length
        var i = 0
        var t = 0
        fun tekst(k: Int) { if (k > t) o += Z(R.TEKST, "", t, k) }
        while (i < n) {
            if (h[i] != '<') { i++; continue }
            if (h.startsWith("<!--", i)) {
                val k = h.indexOf("-->", i)
                if (k < 0) return null
                tekst(i); o += Z(R.INNY, "", i, k + 3); i = k + 3; t = i
                continue
            }
            val zam = i + 1 < n && h[i + 1] == '/'
            val j = i + if (zam) 2 else 1
            if (j >= n || !litera(h[j])) { i++; continue }
            var m = j
            while (m < n && (litera(h[m]) || h[m] in '0'..'9')) m++
            val nazwa = h.substring(j, m).lowercase()
            var cudz = '\u0000'
            while (m < n && (cudz != '\u0000' || h[m] != '>')) {
                if (cudz != '\u0000') { if (h[m] == cudz) cudz = '\u0000' } else if (h[m] == '"' || h[m] == '\'') cudz = h[m]
                m++
            }
            if (m >= n) return null
            m++
            tekst(i)
            if (!zam && (nazwa == "script" || nazwa == "style")) {
                val k = h.indexOf("</$nazwa>", m, ignoreCase = true)
                if (k < 0) return null
                m = k + nazwa.length + 3
                o += Z(R.INNY, nazwa, i, m)
            } else o += Z(if (zam) R.ZAM else if (nazwa in PUSTE) R.PUSTY else R.OTW, nazwa, i, m)
            i = m; t = m
        }
        tekst(n)
        return o
    }

    private fun odkoduj(s: String): String? {
        val o = StringBuilder()
        var i = 0
        while (i < s.length) {
            if (s[i] != '&') { o.append(s[i++]); continue }
            val k = s.indexOf(';', i)
            val e = if (k > i && k - i <= 10) s.substring(i + 1, k) else ""
            if (e.isEmpty() || !e.removePrefix("#").let { x -> x.isNotEmpty() && x.all { litera(it) || it in '0'..'9' } }) { o.append('&'); i++; continue }
            if (e[0] == '#') {
                val x = if (e.startsWith("#x", true)) e.drop(2).toIntOrNull(16) else e.drop(1).toIntOrNull()
                if (x == null || x < 32 || x > 0x10FFFF || x in 0xD800..0xDFFF) return null
                o.appendCodePoint(x)
            } else o.append(ENCJE[e] ?: return null) // nieznana encja: lepiej nie ruszać całego akapitu
            i = k + 1
        }
        return o.toString()
    }

    private fun zakoduj(s: String) = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\u00a0", "&nbsp;").replace(BR.toString(), "<br>")

    fun nazwa(tag: String) = tag.drop(1).takeWhile { litera(it) || it in '0'..'9' }.lowercase()

    private fun dodaj(o: MutableList<Kawalek>, t: String, g: List<String>) {
        val l = o.lastOrNull()
        if (l != null && l.g == g) o[o.lastIndex] = Kawalek(l.t + t, l.g) else o += Kawalek(t, g.toList())
    }

    private fun kawalki(h: String, z: List<Z>, a: Int, b: Int): List<Kawalek>? {
        val o = ArrayList<Kawalek>()
        val stos = ArrayList<String>()
        var spacja = true
        for (i in a until b) {
            val t = z[i]
            val raw = h.substring(t.a, t.b)
            when {
                t.r == R.TEKST -> {
                    val s = StringBuilder()
                    for (c in raw) if (bialy(c)) { if (!spacja) s.append(' '); spacja = true } else { s.append(c); spacja = false }
                    val d = odkoduj(s.toString()) ?: return null
                    if (BR in d || '\n' in d) return null
                    if (d.isNotEmpty()) dodaj(o, d, stos)
                }
                t.r == R.PUSTY && t.n == "br" -> { dodaj(o, BR.toString(), stos); spacja = true }
                t.r == R.OTW && t.n in W_TEKSCIE -> stos += raw
                t.r == R.ZAM && stos.isNotEmpty() && nazwa(stos.last()) == t.n -> stos.removeAt(stos.lastIndex)
                else -> return null
            }
        }
        if (stos.isNotEmpty()) return null
        o.lastOrNull()?.let { if (it.t.endsWith(' ')) { o.removeAt(o.lastIndex); if (it.t.length > 1) o += Kawalek(it.t.dropLast(1), it.g) } }
        return o
    }

    private fun wnetrze(k: List<Kawalek>): String {
        val s = StringBuilder()
        var st = emptyList<String>()
        for (x in k) {
            var w = 0
            while (w < st.size && w < x.g.size && st[w] == x.g[w]) w++
            for (i in st.lastIndex downTo w) s.append("</").append(nazwa(st[i])).append('>')
            for (i in w until x.g.size) s.append(x.g[i])
            st = x.g
            s.append(zakoduj(x.t))
        }
        for (i in st.lastIndex downTo 0) s.append("</").append(nazwa(st[i])).append('>')
        return s.toString()
    }

    /** Początek ostatniego znacznika w `o` ("<ul><li>" → miejsce "<li>"). */
    private fun ostatni(o: String) = o.lastIndexOf("<li", ignoreCase = true).coerceAtLeast(0)

    private fun zamkniecie(o: String): String = when {
        o.isEmpty() -> ""
        ostatni(o) > 0 -> "</li></" + nazwa(o) + ">"
        else -> "</" + nazwa(o) + ">"
    }

    fun kanon(a: Akapit) = a.o + wnetrze(a.k) + zamkniecie(a.o)

    fun rozloz(h: String): List<Blok> {
        if (pusty(h)) return if (h.isEmpty()) emptyList() else listOf(Blok.Staly(h, false))
        val calosc = listOf(Blok.Staly(h, true))
        val z = zetony(h) ?: return calosc
        val o = ArrayList<Blok>()
        val ostatnie = HashMap<Blok.Tekst, MutableList<Akapit>>()
        fun akapit(a: Akapit) {
            val l = o.lastOrNull()
            if (l is Blok.Tekst) ostatnie.getValue(l).add(a)
            else { val lista = arrayListOf(a); val b = Blok.Tekst(lista); ostatnie[b] = lista; o += b }
        }
        fun doklej(s: String) {
            when (val l = o.lastOrNull()) {
                is Blok.Tekst -> l.stare.last().raw += s
                is Blok.Staly -> l.raw += s
                null -> o += Blok.Staly(s, false)
            }
        }
        fun para(i: Int): Int {
            var g = 0
            for (j in i until z.size) {
                if (z[j].n != z[i].n) continue
                if (z[j].r == R.OTW) g++ else if (z[j].r == R.ZAM && --g == 0) return j
            }
            return -1
        }
        fun lista(i: Int, k: Int, otw: String): List<Akapit>? {
            val w = ArrayList<Akapit>()
            var j = i + 1
            while (j < k) {
                val t = z[j]
                if (t.r == R.TEKST && pusty(h.substring(t.a, t.b))) { j++; continue }
                if (t.r != R.OTW || t.n != "li") return null
                val e = para(j)
                if (e < 0 || e > k) return null
                w += Akapit(otw + h.substring(t.a, t.b), kawalki(h, z, j + 1, e) ?: return null)
                j = e + 1
            }
            return w.ifEmpty { null }
        }
        fun luzne(i: Int, j: Int) {
            val raw = h.substring(z[i].a, z[j - 1].b)
            if (pusty(raw)) { doklej(raw); return }
            // stare wpisy: pusty wiersz dzieli akapity
            val grupy = ArrayList<String>()
            var od = 0
            for (m in Regex("\n[ \t\r]*\n[ \t\r\n]*").findAll(raw)) { grupy += raw.substring(od, m.range.last + 1); od = m.range.last + 1 }
            if (od < raw.length) grupy += raw.substring(od)
            val w = grupy.map { g -> zetony(g)?.let { kawalki(g, it, 0, it.size) } }
            if (w.any { it == null }) { o += Blok.Staly(raw, true); return }
            grupy.forEachIndexed { q, g -> if (w[q]!!.isEmpty()) doklej(g) else akapit(Akapit("", w[q]!!, g)) }
        }
        fun idz(a: Int, b: Int): Boolean {
            var i = a
            while (i < b) {
                val t = z[i]
                if (t.r == R.INNY) { o += Blok.Staly(h.substring(t.a, t.b), t.n == "script"); i++; continue }
                if (t.n !in BLOKI) {
                    var j = i
                    while (j < b && z[j].r != R.INNY && z[j].n !in BLOKI) j++
                    luzne(i, j)
                    i = j
                    continue
                }
                if (t.r == R.ZAM) return false
                if (t.r == R.PUSTY) { o += Blok.Staly(h.substring(t.a, t.b), true); i++; continue }
                val k = para(i)
                if (k < 0 || k >= b) return false
                val raw = h.substring(t.a, z[k].b)
                val otw = h.substring(t.a, t.b)
                val osadzony = t.n == "blockquote" && Regex("class\\s*=", RegexOption.IGNORE_CASE).containsMatchIn(otw)
                if (!osadzony && (t.n == "p" || t.n == "div" || t.n == "blockquote" || (t.n.length == 2 && t.n[0] == 'h' && t.n[1].isDigit()))) {
                    val w = kawalki(h, z, i + 1, k)
                    if (w != null) { akapit(Akapit(otw, w, raw)); i = k + 1; continue }
                }
                if (t.n == "ul" || t.n == "ol") {
                    val l = lista(i, k, otw)
                    if (l != null) { l.first().raw = raw; l.forEach(::akapit); i = k + 1; continue }
                }
                if (!osadzony && t.n in setOf("div", "section", "article", "blockquote") &&
                    Regex("<(p|h[1-6]|ul|ol|div)\\b", RegexOption.IGNORE_CASE).containsMatchIn(raw.substring(otw.length)) &&
                    !Regex("<(iframe|script|style|object|embed|video|form)\\b", RegexOption.IGNORE_CASE).containsMatchIn(raw)) {
                    o += Blok.Staly(otw, false)
                    if (!idz(i + 1, k)) return false
                    o += Blok.Staly(h.substring(z[k].a, z[k].b), false)
                    i = k + 1
                    continue
                }
                o += Blok.Staly(raw, true)
                i = k + 1
            }
            return true
        }
        if (!idz(0, z.size)) return calosc
        // Bezpiecznik: gdyby cokolwiek się nie zgadzało, całość zostaje nietknięta.
        return if (zloz(o) == h) o else calosc
    }

    private class Jednostka(val lista: String, var k: String, var raw: String, val pusta: Boolean)

    private fun jednostki(ak: List<Akapit>): List<Jednostka> {
        val o = ArrayList<Jednostka>()
        for (a in ak) {
            val lista = if (a.lista) a.o.substring(0, ostatni(a.o)) else ""
            val l = o.lastOrNull()
            if (l != null && lista.isNotEmpty() && l.lista == lista) {
                l.k = l.k.dropLast(5) + a.o.substring(lista.length) + wnetrze(a.k) + "</li></" + nazwa(lista) + ">"
                l.raw += a.raw
            } else o += Jednostka(lista, kanon(a), a.raw, a.k.isEmpty())
        }
        return o
    }

    private fun zlozTekst(b: Blok.Tekst): String {
        val s = jednostki(b.stare)
        val n = jednostki(b.nowe)
        if (s.map { it.k } == n.map { it.k }) return b.stare.joinToString("") { it.raw }
        val zapas = HashMap<String, ArrayDeque<String>>()
        s.forEach { zapas.getOrPut(it.k) { ArrayDeque() }.add(it.raw) }
        return n.joinToString("") { x ->
            zapas[x.k]?.removeFirstOrNull() ?: when {
                x.pusta -> ""
                Regex("^<(p|h[1-6]|ul|ol|div|blockquote)\\b", RegexOption.IGNORE_CASE).containsMatchIn(x.k) -> x.k + "\n"
                else -> "<p>" + x.k + "</p>\n"
            }
        }
    }

    fun zloz(b: List<Blok>) = b.joinToString("") { if (it is Blok.Tekst) zlozTekst(it) else (it as Blok.Staly).raw }

    // ─── Stałe bloki: opis, zdjęcie, opis zdjęcia (alt) ─────────────────────

    private val IMG = Regex("<img\\b(?:\"[^\"]*\"|'[^']*'|[^'\">])*>", RegexOption.IGNORE_CASE)

    private fun atrybut(tag: String, n: String): String {
        val m = Regex("\\s$n\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", RegexOption.IGNORE_CASE).find(tag) ?: return ""
        return (m.groups[1] ?: m.groups[2])?.value.orEmpty().let { odkoduj(it) ?: it }
    }

    fun zdjecia(raw: String) = IMG.findAll(raw).map { atrybut(it.value, "src") }.filter { it.isNotEmpty() }.toList()
    fun opisZdjecia(raw: String) = IMG.find(raw)?.let { atrybut(it.value, "alt") }.orEmpty()

    fun zOpisem(raw: String, opis: String): String {
        val m = IMG.find(raw) ?: return raw
        val czysty = zakoduj(opis.replace(BR, ' ').replace('\n', ' ')).replace("\"", "&quot;")
        val bez = m.value.replace(Regex("\\salt\\s*=\\s*(?:\"[^\"]*\"|'[^']*')", RegexOption.IGNORE_CASE), "")
        return raw.replaceRange(m.range, bez.substring(0, 4) + " alt=\"" + czysty + "\"" + bez.substring(4))
    }

    fun opisStalego(raw: String): String {
        val tekst = (odkoduj(raw.replace(Regex("<[^>]*>"), " ")) ?: "").replace(Regex("\\s+"), " ").trim()
        val typ = when {
            Regex("youtu\\.?be|<video|vimeo|dailymotion", RegexOption.IGNORE_CASE).containsMatchIn(raw) -> "Film"
            raw.contains("twitter", true) || raw.contains("instagram", true) || raw.contains("facebook", true) || raw.contains("tiktok", true) -> "Osadzony post"
            raw.contains("<iframe", true) -> "Osadzona strona"
            raw.contains("<table", true) -> "Tabela"
            raw.startsWith("<hr", true) -> "Linia"
            raw.startsWith("<script", true) -> "Kod osadzenia"
            zdjecia(raw).size > 1 -> "Galeria, zdjęć: ${zdjecia(raw).size}"
            zdjecia(raw).size == 1 -> "Zdjęcie"
            else -> "Fragment do edycji w panelu"
        }
        return if (tekst.isEmpty()) typ else "$typ: " + tekst.take(160)
    }

    fun htmlZdjecia(adres: String) = "<figure><img src=\"" + adres.replace("&", "&amp;").replace("\"", "&quot;") + "\" alt=\"\"></figure>\n"

    /** Znacznik linku z adresu wpisanego przez redaktora; null = to nie jest adres. */
    fun link(adres: String): String? {
        var a = adres.trim()
        if (a.isEmpty() || a.any { it.isWhitespace() || it == '<' || it == '>' }) return null
        if (!Regex("^(https?://|mailto:|tel:|/)", RegexOption.IGNORE_CASE).containsMatchIn(a)) {
            if (':' in a || '.' !in a) return null
            a = if ('@' in a) "mailto:$a" else "https://$a"
        }
        return "<a href=\"" + a.replace("&", "&amp;").replace("\"", "&quot;") + "\">"
    }

    fun adresLinku(tag: String) = atrybut(tag, "href")
}
