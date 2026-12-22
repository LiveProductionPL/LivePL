package eu.livepl.przegladarka

import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/**
 * Język LivePL na telefonie: polski albo angielski, według języka telefonu.
 * Na Androidzie 13 i nowszym język tej aplikacji można też wybrać osobno w Ustawieniach (res/xml/jezyki.xml).
 *
 * Teksty w kodzie są po polsku i przechodzą przez tr(), jak w LivePL na Windows: kluczem słownika jest
 * tekst po polsku, a {1}, {2} to wartości wstawiane przez kod. Słownik angielski jest w JezykEn.kt.
 * Telefon w innym języku niż polski dostaje angielski.
 */
object Jezyk {
    val angielski: Boolean get() = Locale.getDefault().language != "pl"

    /** „pl” albo „en”: na ten język tłumaczy też Tłumacz Google. */
    val kod: String get() = if (angielski) "en" else "pl"

    private class Wzor(val wyrazenie: Regex, val numery: List<Int>, val wynik: String) {
        /** Im więcej stałego tekstu, tym wzór dokładniejszy, więc sprawdzany wcześniej. */
        val waga = wyrazenie.pattern.length
    }

    private val miejsce = Regex("""\{(\d)\}""")
    private val slownik = HashMap<String, String>()
    private val wzory = ArrayList<Wzor>()
    private val pamiec = ConcurrentHashMap<String, String>()

    private val wczytany by lazy {
        for (linia in SLOWNIK_EN.lineSequence()) {
            if (linia.isBlank() || linia.startsWith("#")) continue
            val tab = linia.indexOf('\t')
            if (tab <= 0) continue
            val pl = linia.substring(0, tab).trim().replace("\\n", "\n")
            val en = linia.substring(tab + 1).trim().replace("\\n", "\n")
            if (!miejsce.containsMatchIn(pl)) {
                slownik[pl] = en
                continue
            }
            val numery = miejsce.findAll(pl).map { it.groupValues[1].toInt() }.toList()
            val wyrazenie = pl.split(miejsce).joinToString("(.+?)") { if (it.isEmpty()) "" else Regex.escape(it) }
            wzory += Wzor(Regex(wyrazenie, RegexOption.DOT_MATCHES_ALL), numery, en)
        }
        wzory.sortByDescending { it.waga }
        true
    }

    fun przetlumacz(pl: String): String {
        if (pl.isBlank() || !angielski) return pl
        pamiec[pl]?.let { return it }
        wczytany
        val wynik = znajdz(pl, 0) ?: pl
        if (pamiec.size > 500) pamiec.clear()
        pamiec[pl] = wynik
        return wynik
    }

    private fun znajdz(s: String, glebokosc: Int): String? {
        slownik[s]?.let { return it }
        if (glebokosc > 2) return null
        for (w in wzory) {
            val m = w.wyrazenie.matchEntire(s) ?: continue
            return miejsce.replace(w.wynik) { r ->
                val ktora = w.numery.indexOf(r.groupValues[1].toInt())
                if (ktora < 0) return@replace r.value
                val czesc = m.groupValues[ktora + 1]
                znajdz(czesc, glebokosc + 1) ?: czesc
            }
        }
        return null
    }
}

/** Tekst po polsku w języku telefonu (Jezyk.kt). */
fun tr(pl: String): String = Jezyk.przetlumacz(pl)
