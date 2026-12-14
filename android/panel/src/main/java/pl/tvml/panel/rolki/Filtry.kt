// Natywne Studio Rolek (Android) — filtry kolorów i przejścia w podglądzie, jak w edytorze panelu (panel-studio-rolek.js:
// FILTRY i efektPrz) i na iPhonie (Filtry.swift). Filtr = łańcuch funkcji CSS złożony w jedną macierz koloru.
package pl.tvml.panel.rolki

import androidx.compose.ui.graphics.ColorMatrix
import kotlin.math.cos
import kotlin.math.sin

object Filtry {
    class Filtr(val id: String, val nazwa: String, val css: List<Pair<String, Double>>)

    val filtry = listOf(
        Filtr("brak", "Oryginał", emptyList()),
        Filtr("cieply", "Ciepły", listOf("sepia" to 0.15, "saturate" to 1.1)),
        Filtr("zimny", "Zimny", listOf("hue" to -12.0, "saturate" to 0.95, "brightness" to 1.03)),
        Filtr("czb", "Czarno-biały", listOf("grayscale" to 1.0, "contrast" to 1.12)),
        Filtr("kontrast", "Mocny", listOf("contrast" to 1.16, "saturate" to 1.22)),
        Filtr("kino", "Kino", listOf("contrast" to 1.08, "saturate" to 0.86, "sepia" to 0.06)),
        Filtr("retro", "Retro", listOf("sepia" to 0.35, "contrast" to 0.95, "saturate" to 1.05)),
        Filtr("noc", "Noc", listOf("brightness" to 0.93, "saturate" to 0.72, "hue" to 12.0)),
        Filtr("jasny", "Jasny", listOf("brightness" to 1.1, "saturate" to 1.05)),
        Filtr("zywy", "Żywy", listOf("saturate" to 1.5, "contrast" to 1.05)),
        Filtr("pastel", "Pastel", listOf("saturate" to 0.75, "brightness" to 1.08, "contrast" to 0.92)),
        Filtr("zloty", "Złota godzina", listOf("sepia" to 0.3, "saturate" to 1.3, "hue" to -8.0, "brightness" to 1.04)),
        Filtr("zimowy", "Zimowy", listOf("hue" to -20.0, "saturate" to 0.85, "brightness" to 1.06)),
        Filtr("sepia", "Sepia", listOf("sepia" to 0.85)),
        Filtr("wyblakly", "Wyblakły", listOf("contrast" to 0.85, "saturate" to 0.7, "brightness" to 1.06)),
        Filtr("mroczny", "Mroczny", listOf("brightness" to 0.85, "contrast" to 1.2, "saturate" to 0.8)),
        Filtr("dramat", "Dramat", listOf("contrast" to 1.3, "saturate" to 1.15, "brightness" to 0.95)),
        Filtr("noir", "Noir", listOf("grayscale" to 1.0, "contrast" to 1.45, "brightness" to 0.92)),
        Filtr("teal", "Kino turkus", listOf("saturate" to 1.1, "hue" to -6.0, "contrast" to 1.08)),
    )

    val przejscia = listOf(
        "brak" to "Cięcie", "przenikanie" to "Przenikanie", "przesun" to "Przesunięcie", "wygladz" to "Płynnie w bok",
        "zoom" to "Zoom", "blysk" to "Błysk", "kolo" to "Koło", "piksele" to "Piksele", "rozmycie" to "Rozmycie",
        "ciemnosc" to "Przez czerń", "rozplyw" to "Rozpływ", "zaslona_l" to "Zasłona w bok", "zaslona_g" to "Zasłona w górę",
        "wjazd_p" to "Wjazd z prawej", "wjazd_g" to "Wjazd z góry", "kolo_zam" to "Koło do środka", "skos" to "Po skosie",
        "radar" to "Radar", "sciskanie" to "Ściśnięcie", "paski" to "Paski", "okno" to "Okno", "drzwi" to "Drzwi",
    )

    fun nazwaFiltra(id: String) = filtry.firstOrNull { it.id == id }?.nazwa ?: id
    fun nazwaPrzejscia(id: String) = przejscia.firstOrNull { it.first == id }?.second ?: id

    /** Wiersze R, G, B: [r, g, b, przesunięcie 0…1]. */
    private fun krok(f: String, a: Double): Array<DoubleArray> = when (f) {
        "grayscale" -> { val b = 1 - a; arrayOf(
            doubleArrayOf(0.2126 + 0.7874 * b, 0.7152 - 0.7152 * b, 0.0722 - 0.0722 * b, 0.0),
            doubleArrayOf(0.2126 - 0.2126 * b, 0.7152 + 0.2848 * b, 0.0722 - 0.0722 * b, 0.0),
            doubleArrayOf(0.2126 - 0.2126 * b, 0.7152 - 0.7152 * b, 0.0722 + 0.9278 * b, 0.0)) }
        "sepia" -> { val b = 1 - a; arrayOf(
            doubleArrayOf(0.393 + 0.607 * b, 0.769 - 0.769 * b, 0.189 - 0.189 * b, 0.0),
            doubleArrayOf(0.349 - 0.349 * b, 0.686 + 0.314 * b, 0.168 - 0.168 * b, 0.0),
            doubleArrayOf(0.272 - 0.272 * b, 0.534 - 0.534 * b, 0.131 + 0.869 * b, 0.0)) }
        "saturate" -> arrayOf(
            doubleArrayOf(0.213 + 0.787 * a, 0.715 - 0.715 * a, 0.072 - 0.072 * a, 0.0),
            doubleArrayOf(0.213 - 0.213 * a, 0.715 + 0.285 * a, 0.072 - 0.072 * a, 0.0),
            doubleArrayOf(0.213 - 0.213 * a, 0.715 - 0.715 * a, 0.072 + 0.928 * a, 0.0))
        "hue" -> { val r = Math.toRadians(a); val c = cos(r); val s = sin(r); arrayOf(
            doubleArrayOf(0.213 + c * 0.787 - s * 0.213, 0.715 - c * 0.715 - s * 0.715, 0.072 - c * 0.072 + s * 0.928, 0.0),
            doubleArrayOf(0.213 - c * 0.213 + s * 0.143, 0.715 + c * 0.285 + s * 0.140, 0.072 - c * 0.072 - s * 0.283, 0.0),
            doubleArrayOf(0.213 - c * 0.213 - s * 0.787, 0.715 - c * 0.715 + s * 0.715, 0.072 + c * 0.928 + s * 0.072, 0.0)) }
        "brightness" -> arrayOf(doubleArrayOf(a, 0.0, 0.0, 0.0), doubleArrayOf(0.0, a, 0.0, 0.0), doubleArrayOf(0.0, 0.0, a, 0.0))
        "contrast" -> { val p = 0.5 - 0.5 * a; arrayOf(doubleArrayOf(a, 0.0, 0.0, p), doubleArrayOf(0.0, a, 0.0, p), doubleArrayOf(0.0, 0.0, a, p)) }
        else -> arrayOf(doubleArrayOf(1.0, 0.0, 0.0, 0.0), doubleArrayOf(0.0, 1.0, 0.0, 0.0), doubleArrayOf(0.0, 0.0, 1.0, 0.0))
    }

    /** Najpierw m1, potem m2. */
    private fun zloz(m2: Array<DoubleArray>, m1: Array<DoubleArray>) = Array(3) { r ->
        DoubleArray(4) { c -> if (c < 3) (0..2).sumOf { m2[r][it] * m1[it][c] } else m2[r][3] + (0..2).sumOf { m2[r][it] * m1[it][3] } }
    }

    /** Macierz 4×5 w formacie Androida (przesunięcie w 0…255), null = bez filtra. */
    fun tablica(id: String): FloatArray? {
        val f = filtry.firstOrNull { it.id == id } ?: return null
        if (f.css.isEmpty()) return null
        var m = krok("", 0.0)
        f.css.forEach { (n, v) -> m = zloz(krok(n, v), m) }
        return floatArrayOf(
            m[0][0].toFloat(), m[0][1].toFloat(), m[0][2].toFloat(), 0f, (m[0][3] * 255).toFloat(),
            m[1][0].toFloat(), m[1][1].toFloat(), m[1][2].toFloat(), 0f, (m[1][3] * 255).toFloat(),
            m[2][0].toFloat(), m[2][1].toFloat(), m[2][2].toFloat(), 0f, (m[2][3] * 255).toFloat(),
            0f, 0f, 0f, 1f, 0f,
        )
    }

    fun macierzCompose(id: String): ColorMatrix? = tablica(id)?.let { ColorMatrix(it) }
}
