// Natywne Studio Rolek (Android) — model rolki taki sam jak w panelu (backend/lib/rolki.php, tvml_rolki_projekt)
// i jak na iPhonie (ios/PanelTVML/Rolki/RolkaModel.swift). Serwer i tak poprawia każdy zapis.
package pl.tvml.panel.rolki

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

data class Klip(
    val m: String,
    val od: Double,
    val koniec: Double,
    val tempo: Double = 1.0,
    val glos: Double = 1.0,
    val filtr: String = "brak",
    val kadr: String = "wypelnij",
    val ruch: String = "brak",
    val przejscie: String = "brak",
    val lustro: Boolean = false,
    val klucz: String = UUID.randomUUID().toString(),
) {
    val dlugosc: Double get() = (koniec - od) / max(0.25, tempo)

    fun json(): JSONObject = JSONObject().put("m", m).put("od", od).put("do", koniec).put("tempo", tempo).put("glos", glos)
        .put("filtr", filtr).put("kadr", kadr).put("ruch", ruch).put("przejscie", przejscie).put("lustro", lustro)

    companion object {
        fun z(j: JSONObject): Klip {
            val od = j.optDouble("od", 0.0)
            return Klip(j.optString("m"), od, j.optDouble("do", od + 4), j.optDouble("tempo", 1.0), j.optDouble("glos", 1.0),
                j.optString("filtr", "brak"), j.optString("kadr", "wypelnij"), j.optString("ruch", "brak"),
                j.optString("przejscie", "brak"), j.optBoolean("lustro", false))
        }
    }
}

data class Napis(
    val t: String,
    val od: Double,
    val koniec: Double,
    val styl: String = "napis",
    val anim: String = "pop",
    val wyj: String = "auto",
    val poz: String = "dol",
    val kolor: String = "#ffffff",
    val rozmiar: Double = 1.0,
    val klucz: String = UUID.randomUUID().toString(),
) {
    fun json(): JSONObject = JSONObject().put("t", t).put("od", od).put("do", koniec).put("styl", styl).put("anim", anim).put("wyj", wyj)
        .put("poz", poz).put("kolor", kolor).put("rozmiar", rozmiar)

    companion object {
        fun z(j: JSONObject): Napis {
            val od = j.optDouble("od", 0.0)
            return Napis(j.optString("t"), od, j.optDouble("do", od + 3), j.optString("styl", "napis"), j.optString("anim", "pop"), j.optString("wyj", "auto"),
                j.optString("poz", "dol"), j.optString("kolor", "#ffffff"), j.optDouble("rozmiar", 1.0))
        }
    }
}

data class Muzyka(val m: String = "", val glos: Double = 0.35, val od: Double = 0.0, val wycisz: Boolean = true)

data class Projekt(
    val format: String = "9x16",
    val szablon: String = "tvml",
    val logo: Boolean = true,
    val ramka: String = "brak",
    val klipy: List<Klip> = emptyList(),
    val napisy: List<Napis> = emptyList(),
    val muzyka: Muzyka = Muzyka(),
    val intro: JSONObject = JSONObject().put("on", false).put("tytul", "").put("pod", ""),
    val koniecOn: Boolean = true,
    val koniecTekst: String = "Więcej na tvml.pl",
) {
    /** Proporcje gotowego filmu (szerokość / wysokość). */
    val proporcje: Float get() = when (format) { "4x5" -> 1080f / 1350f; "1x1" -> 1f; "16x9" -> 1920f / 1080f; else -> 1080f / 1920f }

    /** Przejście między klipem i-1 a i (jak serwer: 0,5 s, najwyżej 40% krótszego klipu). */
    fun przejscieDl(i: Int): Double {
        if (i <= 0 || i >= klipy.size || klipy[i - 1].przejscie == "brak") return 0.0
        return max(0.1, min(0.5, 0.4 * min(klipy[i - 1].dlugosc, klipy[i].dlugosc)))
    }

    val poczatki: List<Double>
        get() {
            val s = ArrayList<Double>(klipy.size)
            var t = 0.0
            for (i in klipy.indices) {
                if (i > 0) t += klipy[i - 1].dlugosc - przejscieDl(i)
                s.add(t)
            }
            return s
        }

    val calosc: Double get() = if (klipy.isEmpty()) 0.0 else poczatki.last() + klipy.last().dlugosc

    fun widoczne(i: Int): Double = if (i + 1 < klipy.size) klipy[i].dlugosc - przejscieDl(i + 1) else klipy[i].dlugosc

    fun klipW(t: Double): Int? {
        val p = poczatki
        var w: Int? = null
        for (i in klipy.indices) if (p[i] <= t + 1e-6) w = i
        return w
    }

    fun json(): JSONObject = JSONObject().put("format", format).put("szablon", szablon).put("logo", logo).put("ramka", ramka)
        .put("klipy", JSONArray().apply { klipy.forEach { put(it.json()) } })
        .put("napisy", JSONArray().apply { napisy.forEach { put(it.json()) } })
        .put("muzyka", JSONObject().put("m", muzyka.m).put("glos", muzyka.glos).put("od", muzyka.od).put("wycisz", muzyka.wycisz))
        .put("intro", intro)
        .put("koniec", JSONObject().put("on", koniecOn).put("tekst", koniecTekst))

    companion object {
        fun z(j: JSONObject?): Projekt {
            if (j == null) return Projekt()
            val kl = j.optJSONArray("klipy") ?: JSONArray()
            val na = j.optJSONArray("napisy") ?: JSONArray()
            val mu = j.optJSONObject("muzyka") ?: JSONObject()
            val ko = j.optJSONObject("koniec") ?: JSONObject()
            return Projekt(
                j.optString("format", "9x16"), j.optString("szablon", "tvml"), j.optBoolean("logo", true), j.optString("ramka", "brak"),
                (0 until kl.length()).mapNotNull { kl.optJSONObject(it)?.let(Klip::z) },
                (0 until na.length()).mapNotNull { na.optJSONObject(it)?.let(Napis::z) },
                Muzyka(mu.optString("m", ""), mu.optDouble("glos", 0.35), mu.optDouble("od", 0.0), mu.optBoolean("wycisz", true)),
                j.optJSONObject("intro") ?: JSONObject().put("on", false).put("tytul", "").put("pod", ""),
                ko.optBoolean("on", true), ko.optString("tekst", "Więcej na tvml.pl"),
            )
        }
    }
}

data class Media(val id: String, val typ: String, val nazwa: String, val gotowy: Boolean, val dlugosc: Double, val src: String) {
    val url: String? get() = if (src.isEmpty()) null else if (src.startsWith("http")) src else "https://tvml.pl/" + src.trimStart('/')

    companion object {
        fun z(j: JSONObject) = Media(j.optString("id"), j.optString("typ", "wideo"), j.optString("nazwa"), j.optBoolean("gotowy"),
            j.optDouble("dlugosc", 0.0), j.optString("src"))
    }
}

data class StanRenderu(val stan: String, val postep: Int, val komunikat: String)

/** Listy wartości (jak tvml_rolki_slowniki()). */
object Slowniki {
    val filtr = listOf("brak", "cieply", "zimny", "czb", "kontrast", "kino", "retro", "noc", "jasny", "zywy", "pastel", "zloty", "zimowy", "sepia", "wyblakly", "mroczny", "dramat", "noir", "teal")
    val przejscie = listOf("brak", "przenikanie", "przesun", "wygladz", "zoom", "blysk", "kolo", "piksele", "rozmycie", "ciemnosc",
        "rozplyw", "zaslona_l", "zaslona_g", "wjazd_p", "wjazd_g", "kolo_zam", "skos", "radar", "sciskanie", "paski", "okno", "drzwi")
    val styl = listOf("napis", "tabliczka", "tytul", "neon", "kinowy", "pilne", "cytat", "cien", "kontur", "zolty", "bialy_pasek", "czarny_pasek", "podpis", "wielki", "retro", "belka")
    val anim = listOf("zanik", "wjazd", "pop", "odbicie", "maszyna", "slowa", "brak")
    val poz = listOf("gora", "srodek", "dol")
    val wyj = listOf("auto", "zanik", "zmniejsz", "powieksz", "rozmycie", "brak")
    val nazwyWyj = mapOf("auto" to "Krótki zanik", "zanik" to "Powolny zanik", "zmniejsz" to "Zmniejszenie",
        "powieksz" to "Powiększenie", "rozmycie" to "Rozmycie", "brak" to "Cięcie")
    val format = listOf("9x16", "4x5", "1x1", "16x9")

    private val znane = mapOf(
        "brak" to "Brak", "cieply" to "Ciepły", "zimny" to "Zimny", "czb" to "Czarno-biały", "jasny" to "Jasny", "zywy" to "Żywy",
        "zloty" to "Złoty", "zimowy" to "Zimowy", "wyblakly" to "Wyblakły", "przesun" to "Przesuń", "wygladz" to "Wygładź",
        "blysk" to "Błysk", "kolo" to "Koło", "ciemnosc" to "Ciemność", "rozplyw" to "Rozpływ", "zaslona_l" to "Zasłona w lewo",
        "zaslona_g" to "Zasłona w górę", "wjazd_p" to "Wjazd z prawej", "wjazd_g" to "Wjazd z góry", "kolo_zam" to "Koło zamykane",
        "sciskanie" to "Ściskanie", "bialy_pasek" to "Biały pasek", "czarny_pasek" to "Czarny pasek", "zolty" to "Żółty",
        "cien" to "Cień", "belka" to "Belka (kto i funkcja)", "gora" to "Góra", "srodek" to "Środek", "dol" to "Dół", "slowa" to "Słowa", "maszyna" to "Maszyna do pisania",
    )

    fun nazwa(s: String): String = znane[s] ?: s.replace('_', ' ').replaceFirstChar { it.uppercase() }
}
