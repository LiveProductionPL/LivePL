package pl.tvml

import android.animation.ValueAnimator
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.util.Xml
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import org.json.JSONObject
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * TVML 2.9: ruchome ikony pogody jak na tvml.pl (Karol 12.12: „w Teraz … też muszą być animowane ikony”): promienie się
 * obracają, księżyc się kołysze, gwiazdki migają, chmury płyną, krople i płatki spadają. Rysunek i animacje z pliku ikon
 * z serwera (config.weatherIcons, format 1, [IkonyZSerwera]): SVG w uzgodnionym podzbiorze (ścieżki M L C Q Z, transform
 * liczbami, kolory #hex, gradienty objectBoundingBox, cień feDropShadow) i animacje jako dane (keyframes, combos, timings).
 * Port IkonyPogodySerwer.swift z iPhone'a 1:1 (parser, animacja i rysowanie). Bez zestawu z serwera, przy „Usuń animacje”
 * i dla rysunku spoza podzbioru zostaje nieruchoma ikona ([IkonaPogodyStrony]).
 */

// region rysunek (drzewo SVG)

internal sealed class FarbaIkony {
    object Brak : FarbaIkony()
    class Kolor(val argb: Int) : FarbaIkony()
    class Odnosnik(val id: String) : FarbaIkony()
}

/** Gradient w ramce kształtu (objectBoundingBox): liniowy (ax, ay) → (bx, by), promieniowy środek (ax, ay) i promień bx. */
internal class GradientIkony(val promieniowy: Boolean, val ax: Float, val ay: Float, val bx: Float, val by: Float, val kolory: IntArray, val pozycje: FloatArray)

internal class CienIkony(val dx: Float, val dy: Float, val sigma: Float, val kolor: Int, val krycie: Float)

internal class StylIkony(
    // SVG: domyślne wypełnienie czarne, obrys brak; korzeń ikon ma fill="none"
    var wypelnienie: FarbaIkony = FarbaIkony.Kolor(0xff000000.toInt()),
    var obrys: FarbaIkony = FarbaIkony.Brak,
    var grubosc: Float = 1f,
    var koniec: Paint.Cap = Paint.Cap.BUTT,
    var laczenie: Paint.Join = Paint.Join.MITER,
) {
    fun kopia() = StylIkony(wypelnienie, obrys, grubosc, koniec, laczenie)
}

internal class WezelIkony(
    /** null = grupa (svg, g) */
    val ksztalt: android.graphics.Path?,
    val dzieci: List<WezelIkony>,
    /** transform z atrybutu (null = bez) */
    val macierz: Matrix?,
    val krycie: Float,
    val styl: StylIkony,
    val cien: String?,
    val klasa: String?,
) {
    /** ramka kształtu bez obrysu i bez własnego transform (objectBoundingBox, transform-box: fill-box); null = pusta grupa */
    val ramka: RectF? = if (ksztalt != null) RectF().also { ksztalt.computeBounds(it, true) } else {
        var u: RectF? = null
        for (d in dzieci) {
            val r = d.ramka?.let { RectF(it) } ?: continue
            d.macierz?.mapRect(r)
            if (u == null) u = r else u.union(r)
        }
        u
    }

    // farby liczone raz (gradient w ramce kształtu, w układzie kształtu: ruch dokłada się przez płótno)
    private var farby: Pair<Paint?, Paint?>? = null
    private var sylwetki: Pair<Paint?, Paint?>? = null
    private var sylwetkiDla: CienIkony? = null

    fun farby(r: RysunekIkony): Pair<Paint?, Paint?> = farby ?: (farba(styl.wypelnienie, r, false) to farba(styl.obrys, r, true)).also { farby = it }

    /** Farby do cienia: kolor cienia z przezroczystością źródła (SourceAlpha jak w feDropShadow), rozmyte. */
    fun sylwetki(r: RysunekIkony, c: CienIkony): Pair<Paint?, Paint?> {
        if (sylwetkiDla === c) sylwetki?.let { return it }
        val (w, o) = farby(r)
        fun s(p: Paint?) = p?.let {
            Paint(it).apply {
                colorFilter = PorterDuffColorFilter(c.kolor or (0xff shl 24), PorterDuff.Mode.SRC_IN)
                // rozmycie w układzie ikony (64 × 64); bez sprzętowego rozmycia przed Androidem 9 ostry cień
                if (Build.VERSION.SDK_INT >= 28 && c.sigma > 0.5f) maskFilter = BlurMaskFilter((c.sigma - 0.5f) / 0.57735f, BlurMaskFilter.Blur.NORMAL)
            }
        }
        return (s(w) to s(o)).also { sylwetki = it; sylwetkiDla = c }
    }

    private fun farba(f: FarbaIkony, r: RysunekIkony, obrys: Boolean): Paint? {
        if (obrys && styl.grubosc <= 0f) return null
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        if (obrys) {
            p.style = Paint.Style.STROKE
            p.strokeWidth = styl.grubosc
            p.strokeCap = styl.koniec
            p.strokeJoin = styl.laczenie
        } else {
            p.style = Paint.Style.FILL
        }
        when (f) {
            FarbaIkony.Brak -> return null
            is FarbaIkony.Kolor -> p.color = f.argb
            is FarbaIkony.Odnosnik -> {
                val g = r.gradienty[f.id] ?: return null
                val k = ramka ?: return null
                fun x(v: Float) = k.left + v * k.width()
                fun y(v: Float) = k.top + v * k.height()
                p.shader = if (g.promieniowy) {
                    RadialGradient(x(g.ax), y(g.ay), max(g.bx * (k.width() + k.height()) / 2f, 0.01f), g.kolory, g.pozycje, Shader.TileMode.CLAMP)
                } else {
                    LinearGradient(x(g.ax), y(g.ay), x(g.bx), y(g.by), g.kolory, g.pozycje, Shader.TileMode.CLAMP)
                }
            }
        }
        return p
    }
}

internal class RysunekIkony(val korzen: WezelIkony, val gradienty: Map<String, GradientIkony>, val cienie: Map<String, CienIkony>)

/** Parser uzgodnionego podzbioru SVG. Element albo wartość spoza podzbioru = błąd całego rysunku (wtedy ikona nieruchoma). */
internal object ParserIkonySVG {
    private class Blad : Exception()
    private class Poziom(val element: String, val styl: StylIkony, val atrybuty: Map<String, String>) {
        val dzieci = mutableListOf<WezelIkony>()
    }

    fun rysunek(svg: String): RysunekIkony? = try { parsuj(svg) } catch (_: Exception) { null }

    private fun blad(): Nothing = throw Blad()

    private fun parsuj(svg: String): RysunekIkony? {
        val x = Xml.newPullParser()
        x.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, false)
        x.setInput(StringReader(svg))
        val stos = ArrayList<Poziom>()
        var korzen: WezelIkony? = null
        val gradienty = HashMap<String, GradientIkony>()
        val cienie = HashMap<String, CienIkony>()
        val stopyK = ArrayList<Int>()
        val stopyP = ArrayList<Float>()
        while (true) {
            when (x.next()) {
                XmlPullParser.END_DOCUMENT -> break
                XmlPullParser.START_TAG -> {
                    val e = x.name
                    val a = HashMap<String, String>()
                    for (i in 0 until x.attributeCount) a[x.getAttributeName(i)] = x.getAttributeValue(i)
                    val rodzic = stos.lastOrNull()?.styl ?: StylIkony()
                    var styl = rodzic
                    when (e) {
                        "svg", "g" -> styl = dziedzicz(rodzic, a)
                        "path", "circle", "ellipse", "rect" -> {
                            styl = dziedzicz(rodzic, a)
                            val p = ksztalt(e, a)
                            val w = WezelIkony(p, emptyList(), przeksztalcenie(a["transform"]), liczba(a["opacity"]) ?: 1f, styl, odnosnik(a["filter"]), a["class"])
                            stos.lastOrNull()?.dzieci?.add(w) ?: blad()
                        }
                        "linearGradient", "radialGradient" -> { stopyK.clear(); stopyP.clear() }
                        "stop" -> {
                            val o = liczba(a["offset"]) ?: 0f
                            stopyK += kolor(a["stop-color"] ?: "#000000", liczba(a["stop-opacity"]) ?: 1f) ?: blad()
                            stopyP += min(max(o, stopyP.lastOrNull() ?: 0f), 1f)
                        }
                        "feDropShadow" -> {
                            val f = stos.lastOrNull()
                            val id = f?.atrybuty?.get("id")
                            if (f == null || f.element != "filter" || id == null) blad()
                            val kol = kolor(a["flood-color"] ?: "#000000", 1f) ?: blad()
                            cienie[id] = CienIkony(liczba(a["dx"]) ?: 2f, liczba(a["dy"]) ?: 2f, liczba(a["stdDeviation"]) ?: 2f, kol, liczba(a["flood-opacity"]) ?: 1f)
                        }
                        "defs", "title", "filter" -> {}
                        // element spoza uzgodnionego podzbioru
                        else -> blad()
                    }
                    stos += Poziom(e, styl, a)
                }
                XmlPullParser.END_TAG -> {
                    val p = stos.removeLastOrNull() ?: blad()
                    when (p.element) {
                        "svg", "g" -> {
                            val w = WezelIkony(
                                null, p.dzieci.toList(), przeksztalcenie(p.atrybuty["transform"]), liczba(p.atrybuty["opacity"]) ?: 1f, p.styl,
                                odnosnik(p.atrybuty["filter"]), if (p.element == "svg") null else p.atrybuty["class"],
                            )
                            if (stos.isEmpty()) korzen = w else stos.last().dzieci += w
                        }
                        "linearGradient", "radialGradient" -> {
                            val id = p.atrybuty["id"] ?: blad()
                            if (stopyK.isEmpty()) blad()
                            // uzgodnione: zawsze objectBoundingBox (liczby 0–1)
                            p.atrybuty["gradientUnits"]?.let { if (it != "objectBoundingBox") blad() }
                            fun l(k: String, d: Float) = liczba(p.atrybuty[k]) ?: d
                            val r = p.element == "radialGradient"
                            gradienty[id] = GradientIkony(
                                r, if (r) l("cx", 0.5f) else l("x1", 0f), if (r) l("cy", 0.5f) else l("y1", 0f),
                                if (r) l("r", 0.5f) else l("x2", 1f), if (r) 0f else l("y2", 0f),
                                // Android chce co najmniej dwóch kolorów
                                if (stopyK.size == 1) intArrayOf(stopyK[0], stopyK[0]) else stopyK.toIntArray(),
                                if (stopyP.size == 1) floatArrayOf(0f, 1f) else stopyP.toFloatArray(),
                            )
                        }
                    }
                }
            }
        }
        return korzen?.let { RysunekIkony(it, gradienty, cienie) }
    }

    private fun dziedzicz(s: StylIkony, a: Map<String, String>): StylIkony {
        val n = s.kopia()
        a["fill"]?.let { n.wypelnienie = farba(it) ?: blad() }
        a["stroke"]?.let { n.obrys = farba(it) ?: blad() }
        liczba(a["stroke-width"])?.let { n.grubosc = it }
        when (a["stroke-linecap"]) { "round" -> n.koniec = Paint.Cap.ROUND; "square" -> n.koniec = Paint.Cap.SQUARE; "butt" -> n.koniec = Paint.Cap.BUTT }
        when (a["stroke-linejoin"]) { "round" -> n.laczenie = Paint.Join.ROUND; "bevel" -> n.laczenie = Paint.Join.BEVEL; "miter" -> n.laczenie = Paint.Join.MITER }
        return n
    }

    fun liczba(s: String?): Float? {
        var t = s?.trim() ?: return null
        if (t.isEmpty()) return null
        var procent = false
        if (t.endsWith("%")) { t = t.dropLast(1); procent = true }
        val v = t.toDoubleOrNull() ?: return null
        return (if (procent) v / 100 else v).toFloat()
    }

    private fun odnosnik(s: String?): String? = s?.trim()?.takeIf { it.startsWith("url(#") && it.endsWith(")") }?.substring(5)?.dropLast(1)

    private fun farba(s: String): FarbaIkony? {
        val t = s.trim()
        if (t == "none") return FarbaIkony.Brak
        odnosnik(t)?.let { return FarbaIkony.Odnosnik(it) }
        return kolor(t, 1f)?.let { FarbaIkony.Kolor(it) }
    }

    fun kolor(s: String, krycie: Float): Int? {
        var h = s.trim().lowercase()
        if (h == "white") h = "#ffffff" else if (h == "black") h = "#000000"
        if (!h.startsWith("#")) return null
        h = h.drop(1)
        if (h.length == 3 || h.length == 4) h = h.map { "$it$it" }.joinToString("")
        if (h.length != 6 && h.length != 8) return null
        val v = h.toLongOrNull(16) ?: return null
        val a = if (h.length == 8) (v and 0xff) / 255.0 else 1.0
        val rgb = if (h.length == 8) v shr 8 else v
        val alfa = (a * krycie * 255).roundToInt().coerceIn(0, 255)
        return (alfa shl 24) or (rgb and 0xffffff).toInt()
    }

    /** translate(x [y]), rotate(a [cx cy]), scale(x [y]), matrix(a b c d e f); same liczby, bez jednostek. null = bez. */
    private fun przeksztalcenie(s: String?): Matrix? {
        val t = s?.trim().orEmpty()
        if (t.isEmpty()) return null
        val wynik = Matrix()
        var reszta = t
        while (true) {
            val otw = reszta.indexOf('(')
            val zam = reszta.indexOf(')')
            if (otw < 0 || zam < otw) break
            val nazwa = reszta.substring(0, otw).trim(' ', ',', '\t', '\n')
            val l = reszta.substring(otw + 1, zam).split(' ', ',').filter { it.isNotBlank() }.map { it.toFloatOrNull() ?: blad() }
            val m = Matrix()
            when {
                nazwa == "translate" && l.size == 1 -> m.setTranslate(l[0], 0f)
                nazwa == "translate" && l.size == 2 -> m.setTranslate(l[0], l[1])
                nazwa == "scale" && l.size == 1 -> m.setScale(l[0], l[0])
                nazwa == "scale" && l.size == 2 -> m.setScale(l[0], l[1])
                nazwa == "rotate" && l.size == 1 -> m.setRotate(l[0])
                nazwa == "rotate" && l.size == 3 -> m.setRotate(l[0], l[1], l[2])
                nazwa == "matrix" && l.size == 6 -> m.setValues(floatArrayOf(l[0], l[2], l[4], l[1], l[3], l[5], 0f, 0f, 1f))
                else -> blad()
            }
            // transform="A B": najpierw B, potem A
            wynik.preConcat(m)
            reszta = reszta.substring(zam + 1)
        }
        if (reszta.isNotBlank()) blad()
        return wynik
    }

    private fun ksztalt(e: String, a: Map<String, String>): android.graphics.Path {
        fun l(k: String) = liczba(a[k]) ?: 0f
        val p = android.graphics.Path()
        when (e) {
            "circle" -> if (l("r") > 0) p.addCircle(l("cx"), l("cy"), l("r"), android.graphics.Path.Direction.CW)
            "ellipse" -> p.addOval(RectF(l("cx") - l("rx"), l("cy") - l("ry"), l("cx") + l("rx"), l("cy") + l("ry")), android.graphics.Path.Direction.CW)
            "rect" -> {
                val r = RectF(l("x"), l("y"), l("x") + l("width"), l("y") + l("height"))
                val rx = liczba(a["rx"]) ?: liczba(a["ry"]) ?: 0f
                val ry = liczba(a["ry"]) ?: rx
                if (rx > 0 || ry > 0) p.addRoundRect(r, min(rx, r.width() / 2), min(ry, r.height() / 2), android.graphics.Path.Direction.CW)
                else p.addRect(r, android.graphics.Path.Direction.CW)
            }
            "path" -> return sciezka(a["d"].orEmpty())
        }
        return p
    }

    /** d: tylko bezwzględne M L C Q Z (uzgodnione z serwerem); po M kolejne pary to L. */
    private fun sciezka(d: String): android.graphics.Path {
        val p = android.graphics.Path()
        val liczby = ArrayList<Float>()
        var komenda: Char? = null
        var otwarta = false
        fun wykonaj() {
            val k = komenda ?: run { if (liczby.isNotEmpty()) blad(); return }
            val n = when (k) {
                'M', 'L' -> 2
                'C' -> 6
                'Q' -> 4
                'Z' -> { if (liczby.isNotEmpty()) blad(); return }
                else -> blad()
            }
            if (liczby.isEmpty() || liczby.size % n != 0) blad()
            var i = 0
            var biezaca = k
            while (i < liczby.size) {
                val v = liczby
                when (biezaca) {
                    'M' -> { p.moveTo(v[i], v[i + 1]); otwarta = true; biezaca = 'L' }
                    'L' -> { if (!otwarta) blad(); p.lineTo(v[i], v[i + 1]) }
                    'C' -> { if (!otwarta) blad(); p.cubicTo(v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]) }
                    'Q' -> { if (!otwarta) blad(); p.quadTo(v[i], v[i + 1], v[i + 2], v[i + 3]) }
                    else -> blad()
                }
                i += n
            }
        }
        val bufor = StringBuilder()
        fun zamknijLiczbe() {
            if (bufor.isEmpty()) return
            liczby += bufor.toString().toFloatOrNull() ?: blad()
            bufor.setLength(0)
        }
        for (z in d) {
            when {
                z == 'M' || z == 'L' || z == 'C' || z == 'Q' || z == 'Z' -> {
                    zamknijLiczbe()
                    wykonaj()
                    liczby.clear()
                    komenda = z
                    if (z == 'Z') { p.close(); otwarta = false }
                }
                z == ' ' || z == ',' || z == '\n' || z == '\t' || z == '\r' -> zamknijLiczbe()
                z == '-' || z == '+' -> {
                    // „1-2” to dwie liczby, „1e-2” jedna
                    val o = bufor.lastOrNull()
                    if (o != null && o != 'e' && o != 'E') zamknijLiczbe()
                    bufor.append(z)
                }
                z.isDigit() || z == '.' || z == 'e' || z == 'E' -> bufor.append(z)
                // inne komendy (A, H, V, S, T, małe litery) są poza uzgodnionym podzbiorem
                else -> blad()
            }
        }
        zamknijLiczbe()
        wykonaj()
        return p
    }
}

// endregion

// region animacja z danych (combos + keyframes)

internal class AnimacjaIkony private constructor(
    private val krycieO: DoubleArray, private val krycieW: DoubleArray,
    /** klatki ruchu: tx, ty, obrót, sx, sy */
    private val ruchO: DoubleArray, private val ruchW: Array<DoubleArray>,
    private val czas: Double, private val opoznienie: Double, private val kierunek: String, private val krzywa: DoubleArray,
    private val poczX: Double, private val poczY: Double,
    /** transform-box: view-box (cały obrazek 64×64) zamiast ramki elementu */
    private val wPolu: Boolean,
) {
    companion object {
        private val POLE = RectF(0f, 0f, 64f, 64f)

        fun z(c: JSONObject, klatki: List<JSONObject>, krzywe: Map<String, DoubleArray>): AnimacjaIkony? {
            val czas = c.d("duration") ?: 0.0
            if (czas <= 0) return null
            val o = c.optJSONArray("originXY")
            val k = mutableListOf<Pair<Double, Double>>()
            val r = mutableListOf<Pair<Double, DoubleArray>>()
            for (f in klatki) {
                val off = f.d("offset") ?: continue
                f.d("opacity")?.let { k += off to it }
                // transform to jedna właściwość CSS: klatka z którymkolwiek składnikiem ustala wszystkie (brak = bez zmiany)
                if (f.has("rotate") || f.has("translate") || f.has("scale")) {
                    val m = doubleArrayOf(0.0, 0.0, f.d("rotate") ?: 0.0, 1.0, 1.0)
                    f.optJSONArray("translate")?.takeIf { it.length() == 2 }?.let { m[0] = it.optDouble(0, 0.0); m[1] = it.optDouble(1, 0.0) }
                    f.optJSONArray("scale")?.takeIf { it.length() == 2 }?.let { m[3] = it.optDouble(0, 1.0); m[4] = it.optDouble(1, 1.0) }
                    r += off to m
                }
            }
            // brak klatki 0 albo 1: wartość wyjściowa elementu
            if (k.isNotEmpty()) {
                if (k.first().first > 0) k.add(0, 0.0 to 1.0)
                if (k.last().first < 1) k += 1.0 to 1.0
            }
            if (r.isNotEmpty()) {
                if (r.first().first > 0) r.add(0, 0.0 to doubleArrayOf(0.0, 0.0, 0.0, 1.0, 1.0))
                if (r.last().first < 1) r += 1.0 to doubleArrayOf(0.0, 0.0, 0.0, 1.0, 1.0)
            }
            k.sortBy { it.first }
            r.sortBy { it.first }
            return AnimacjaIkony(
                k.map { it.first }.toDoubleArray(), k.map { it.second }.toDoubleArray(),
                r.map { it.first }.toDoubleArray(), r.map { it.second }.toTypedArray(),
                czas, c.d("delay") ?: 0.0, c.s("direction"), krzywe[c.s("timing")] ?: doubleArrayOf(0.0, 0.0, 1.0, 1.0),
                o?.optDouble(0, 0.5) ?: 0.5, o?.optDouble(1, 0.5) ?: 0.5, c.s("box") == "view-box",
            )
        }

        /** cubic-bezier(x1, y1, x2, y2): y dla danego x (bisekcja, wystarczy do animacji). */
        fun bezier(x: Double, k: DoubleArray): Double {
            if (k.size != 4 || (k[0] == 0.0 && k[1] == 0.0 && k[2] == 1.0 && k[3] == 1.0)) return x
            fun b(t: Double, p1: Double, p2: Double): Double {
                val m = 1 - t
                return 3 * m * m * t * p1 + 3 * m * t * t * p2 + t * t * t
            }
            var lo = 0.0
            var hi = 1.0
            var t = x
            repeat(24) {
                t = (lo + hi) / 2
                if (b(t, k[0], k[2]) < x) lo = t else hi = t
            }
            return b(t, k[1], k[3])
        }
    }

    /** Ustawia [m] na przekształcenie w chwili [t] (sekundy) dla elementu o ramce [ramka]; zwraca krycie. */
    fun stan(t: Double, ramka: RectF?, m: Matrix): Float {
        m.reset()
        val lokalny = t - opoznienie
        if (lokalny < 0) return 1f
        val cykl = lokalny / czas
        val nr = floor(cykl).toLong()
        var p = cykl - floor(cykl)
        when (kierunek) {
            "reverse" -> p = 1 - p
            "alternate" -> if (nr % 2 == 1L) p = 1 - p
            "alternate-reverse" -> if (nr % 2 == 0L) p = 1 - p
        }
        var o = 1.0
        odcinek(krycieO, p)?.let { (i, u) -> o = krycieW[i] + (krycieW[i + 1] - krycieW[i]) * u }
        val (i, u) = odcinek(ruchO, p) ?: return o.toFloat()
        val a = ruchW[i]
        val b = ruchW[i + 1]
        fun w(n: Int) = (a[n] + (b[n] - a[n]) * u).toFloat()
        val pole = if (wPolu || ramka == null) POLE else ramka
        val sx = pole.left + poczX.toFloat() * pole.width()
        val sy = pole.top + poczY.toFloat() * pole.height()
        // CSS: translate(…) rotate(…) scale(…) wokół transform-origin
        m.setTranslate(-sx, -sy)
        m.postScale(w(3), w(4))
        m.postRotate(w(2))
        m.postTranslate(w(0), w(1))
        m.postTranslate(sx, sy)
        return o.toFloat()
    }

    /** Odcinek między klatkami i postęp w nim po krzywej czasu (timing działa na każdy odcinek osobno, jak w CSS). */
    private fun odcinek(off: DoubleArray, p: Double): Pair<Int, Double>? {
        if (off.size < 2) return null
        var i = 0
        while (i < off.size - 2 && p > off[i + 1]) i++
        val d = off[i + 1] - off[i]
        val u = if (d > 0) ((p - off[i]) / d).coerceIn(0.0, 1.0) else 1.0
        return i to bezier(u, krzywa)
    }
}

// endregion

// region rysowanie

internal object RysowanieIkony {
    private val robocza = Matrix()

    /** Ikona w kwadracie [rozmiar] px (viewBox 64 × 64); [czas] null = stan wyjściowy bez ruchu. */
    fun rysuj(c: Canvas, r: RysunekIkony, an: Map<String, AnimacjaIkony>, czas: Double?, rozmiar: Float) {
        val zapis = c.save()
        val s = rozmiar / 64f
        c.scale(s, s)
        // warstwy (krycie, cień) tylko w obrębie ikony
        c.clipRect(-6f, -6f, 70f, 70f)
        wezel(c, r.korzen, r, an, czas, null)
        c.restoreToCount(zapis)
    }

    /** [sylwetka]: cień rodzica (rysowanie cienia: kształty w kolorze cienia, bez własnych cieni). */
    private fun wezel(c: Canvas, w: WezelIkony, r: RysunekIkony, an: Map<String, AnimacjaIkony>, czas: Double?, sylwetka: CienIkony?) {
        var krycie = w.krycie
        val zapis = c.save()
        w.macierz?.let { c.concat(it) }
        if (czas != null && w.klasa != null) {
            an[w.klasa]?.let { a ->
                krycie *= a.stan(czas, w.ramka, robocza)
                c.concat(robocza)
            }
        }
        if (krycie <= 0.001f) { c.restoreToCount(zapis); return }
        val cien = if (sylwetka == null) w.cien?.let { r.cienie[it] } else null
        if (cien != null) {
            // feDropShadow całej grupy: sylwetka z przezroczystością źródła, przesunięta i rozmyta, pod treścią
            c.saveLayerAlpha(null, (cien.krycie * krycie * 255).roundToInt().coerceIn(0, 255))
            c.translate(cien.dx, cien.dy)
            tresc(c, w, r, an, czas, cien)
            c.restore()
        }
        if (krycie < 0.999f) c.saveLayerAlpha(null, (krycie * 255).roundToInt().coerceIn(0, 255))
        tresc(c, w, r, an, czas, sylwetka)
        c.restoreToCount(zapis)
    }

    private fun tresc(c: Canvas, w: WezelIkony, r: RysunekIkony, an: Map<String, AnimacjaIkony>, czas: Double?, sylwetka: CienIkony?) {
        val p = w.ksztalt
        if (p == null) {
            for (d in w.dzieci) wezel(c, d, r, an, czas, sylwetka)
            return
        }
        val (wyp, obr) = if (sylwetka != null) w.sylwetki(r, sylwetka) else w.farby(r)
        wyp?.let { c.drawPath(p, it) }
        obr?.let { c.drawPath(p, it) }
    }
}

/**
 * Ikona pogody, która się rusza jak na stronie (TVML 2.9: najbliższe godziny na Teraz i dymki gmin na mapie).
 * [klucz], [noc], [opis] i [temp] jak w [IkonaPogodyStrony]. Bez rysunku z serwera albo przy „Usuń animacje” — nieruchoma.
 */
@Composable
fun IkonaRuchoma(klucz: String, noc: Boolean, rozmiar: Dp, modifier: Modifier = Modifier, opis: String? = null, temp: Double? = null) {
    val pokolenie = IkonyZSerwera.pokolenie
    val (stan, wariantNocny) = remember(klucz, noc, opis, temp, pokolenie) { IkonyPogodyStrony.stan(klucz, noc, opis, temp) }
    val rysunek = remember(stan, wariantNocny, pokolenie) { IkonyZSerwera.rysunek(stan, wariantNocny) }
    if (rysunek == null || !ValueAnimator.areAnimatorsEnabled()) {
        IkonaPogodyStrony(klucz, noc, rozmiar, modifier, opis, temp)
        return
    }
    val czas = czasAnimacji()
    Canvas(modifier.size(rozmiar).clearAndSetSemantics { }) {
        // czas czytany przy rysowaniu: co klatkę tylko rysowanie, bez ponownego składania widoku
        val t = czas.value
        drawIntoCanvas { RysowanieIkony.rysuj(it.nativeCanvas, rysunek, IkonyZSerwera.animacje, t, size.minDimension) }
    }
}

// endregion
