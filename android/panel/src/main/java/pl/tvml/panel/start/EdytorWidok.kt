package pl.tvml.panel.start

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Typeface
import android.text.Editable
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.TextPaint
import android.text.TextWatcher
import android.text.style.MetricAffectingSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import coil3.load

// Pisanie: zwykłe pola Androida, bo tylko one trzymają pogrubienia i linki przy wpisywaniu, poprawianiu i dyktowaniu.
// Ciąg akapitów = jedno pole; między polami stoją stałe bloki (zdjęcia, filmy, tabele).

private const val TEKST = 0xFFF5F5F7.toInt()
private const val TEKST2 = 0xFF8E8E93.toInt()
private const val ZLOTY = 0xFFD4AF37.toInt()
private const val KARTA = 0xFF1C1C1E.toInt()

/** Znacznik w tekście (<strong>, <a …>); nr = kolejność zagnieżdżenia. */
internal class Znacznik(val tag: String, val nr: Int) : MetricAffectingSpan() {
    private val n = Tresc.nazwa(tag)
    override fun updateMeasureState(p: TextPaint) = styl(p)
    override fun updateDrawState(p: TextPaint) {
        styl(p)
        if (n == "a") { p.color = ZLOTY; p.isUnderlineText = true }
        if (n == "u" || n == "ins") p.isUnderlineText = true
        if (n == "s" || n == "del") p.isStrikeThruText = true
    }
    @SuppressLint("WrongConstant") // BOLD i ITALIC wolno łączyć (BOLD_ITALIC)
    private fun styl(p: TextPaint) {
        val st = p.typeface?.style ?: 0
        if (n == "strong" || n == "b") p.typeface = Typeface.create(p.typeface, st or Typeface.BOLD)
        if (n == "em" || n == "i" || n == "cite") p.typeface = Typeface.create(p.typeface, st or Typeface.ITALIC)
    }
}

/** Rodzaj akapitu: "<p>", "<h2>", "<ul><li>"… */
internal class RodzajAkapitu(val o: String) : MetricAffectingSpan() {
    private val n = Tresc.nazwa(o)
    override fun updateMeasureState(p: TextPaint) = styl(p)
    override fun updateDrawState(p: TextPaint) { styl(p); if (n == "blockquote") p.color = TEKST2 }
    private fun styl(p: TextPaint) {
        if (n.length == 2 && n[0] == 'h') {
            p.textSize *= when (n[1]) { '1' -> 1.45f; '2' -> 1.3f; else -> 1.15f }
            p.typeface = Typeface.create(p.typeface, Typeface.BOLD)
        }
    }
}

/** Nowy wiersz w środku akapitu (<br>), w odróżnieniu od końca akapitu. */
private class NowyWiersz

private val PUNKT = Regex("^(•|\\d{1,3}\\.)\u00a0")
/** To, co zostaje po skasowaniu połowy punktu. */
private val RESZTKA = Regex("^(•|\\d{1,3}\\.|\u00a0)")

@SuppressLint("ViewConstructor")
internal class PoleTresci(k: Context, val blok: Blok.Tekst, private val widok: WidokEdytora) : EditText(k) {
    // EditText woła onSelectionChanged jeszcze w swoim konstruktorze, zanim pola tej klasy istnieją.
    private val rodzic: WidokEdytora? = widok
    private var sam = false
    private var nr = 1000

    init {
        background = null
        setTextColor(TEKST)
        setLinkTextColor(ZLOTY)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
        setLineSpacing(0f, 1.25f)
        gravity = Gravity.TOP or Gravity.START
        setPadding(0, widok.dp(6), 0, widok.dp(6))
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
        pokaz(blok.nowe)
        addTextChangedListener(object : TextWatcher {
            private var enter = -1
            private var skasowano = -1
            override fun beforeTextChanged(t: CharSequence, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(t: CharSequence, a: Int, przed: Int, po: Int) {
                if (sam) return
                enter = if (po == przed + 1 && t[a + po - 1] == '\n') a + po - 1 else -1
                skasowano = if (po < przed) a + po else -1
            }
            override fun afterTextChanged(e: Editable) {
                if (sam) return
                val x = enter
                enter = -1
                if (x >= 0) post { poEnterze(x) }
                val y = skasowano
                skasowano = -1
                if (y >= 0) post { poKasowaniu(y) }
                widok.zmiana()
            }
        })
        setOnFocusChangeListener { _, f -> if (f) widok.aktywne = this }
    }

    override fun onSelectionChanged(a: Int, b: Int) { super.onSelectionChanged(a, b); rodzic?.kursor() }

    /** Wklejanie bez obcego formatowania (z Worda czy strony). */
    override fun onTextContextMenuItem(id: Int) = super.onTextContextMenuItem(if (id == android.R.id.paste) android.R.id.pasteAsPlainText else id)

    private fun tekst(l: List<Akapit>): SpannableStringBuilder {
        val b = SpannableStringBuilder()
        // Dopiero na gotowy tekst: znacznik „włącznie” z końcem rozciągałby się na wszystko, co dopisujemy po nim.
        val znaczniki = ArrayList<() -> Unit>()
        var numer = 0
        l.forEachIndexed { i, a ->
            val od = b.length
            if (a.lista) {
                numer = if (i > 0 && l[i - 1].lista) numer + 1 else 1
                b.append(if (a.o.startsWith("<ol", true)) "$numer.\u00a0" else "•\u00a0")
            }
            for (x in a.k) {
                val p = b.length
                b.append(x.t.replace(Tresc.BR, '\n'))
                x.t.forEachIndexed { q, c -> if (c == Tresc.BR) b.setSpan(NowyWiersz(), p + q, p + q + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) }
                val kon = b.length
                if (kon > p) x.g.forEachIndexed { q, g -> znaczniki += { b.setSpan(Znacznik(g, q), p, kon, if (Tresc.nazwa(g) == "a") Spanned.SPAN_EXCLUSIVE_EXCLUSIVE else Spanned.SPAN_EXCLUSIVE_INCLUSIVE) } }
            }
            if (i < l.lastIndex) b.append('\n')
            // początek „włącznie”, żeby litera dopisana przed nagłówkiem należała do nagłówka, a nie do akapitu nad nim
            if (b.length > od) b.setSpan(RodzajAkapitu(a.o), od, b.length, if (i < l.lastIndex) Spanned.SPAN_INCLUSIVE_EXCLUSIVE else Spanned.SPAN_INCLUSIVE_INCLUSIVE)
        }
        znaczniki.forEach { it() }
        return b
    }

    private fun pokaz(l: List<Akapit>, kursor: Int = -1) {
        sam = true
        setText(tekst(l))
        if (kursor >= 0) setSelection(kursor.coerceIn(0, length()))
        sam = false
    }

    /** Zakresy akapitów; nowy wiersz <br> nie kończy akapitu. */
    private fun zakresy(e: Spanned): List<IntRange> {
        val o = ArrayList<IntRange>()
        var od = 0
        for (i in 0 until e.length) if (e[i] == '\n' && e.getSpans(i, i + 1, NowyWiersz::class.java).none { e.getSpanStart(it) == i }) { o += od until i; od = i + 1 }
        o += od until e.length
        return o
    }

    private fun rodzaj(e: Spanned, a: Int, b: Int) = e.getSpans(a, minOf(b + 1, e.length), RodzajAkapitu::class.java)
        .filter { e.getSpanStart(it) <= a && e.getSpanEnd(it) > a }.maxByOrNull { e.getSpanStart(it) }?.o ?: "<p>"

    private fun lista(o: String) = o.startsWith("<ul", true) || o.startsWith("<ol", true)

    fun odczytaj(): List<Akapit> {
        val e = text
        return zakresy(e).map { z ->
            val a = z.first
            val b = z.last + 1
            var o = rodzaj(e, a, b)
            var p = a
            // Punkt na początku znaczy coś tylko w liście: „1. maja” w zwykłym akapicie to tekst.
            if (lista(o)) {
                val t = e.subSequence(a, b)
                val m = PUNKT.find(t)
                if (m == null) o = "<p>"
                p = a + (m ?: RESZTKA.find(t))?.value.orEmpty().length
            }
            val k = ArrayList<Kawalek>()
            while (p < b) {
                val n = e.nextSpanTransition(p, b, Any::class.java)
                val g = e.getSpans(p, n, Znacznik::class.java).filter { e.getSpanStart(it) <= p && e.getSpanEnd(it) >= n && e.getSpanEnd(it) > e.getSpanStart(it) }
                    .sortedBy { it.nr }.map { it.tag }.distinctBy { Tresc.nazwa(it).let { x -> if (x == "span") it.toString() else x } }
                val t = StringBuilder()
                for (i in p until n) t.append(if (e[i] == '\n') Tresc.BR else e[i])
                val l = k.lastOrNull()
                if (l != null && l.g == g) k[k.lastIndex] = Kawalek(l.t + t, g) else k += Kawalek(t.toString(), g)
                p = n
            }
            // spacje na końcu akapitu nie mają znaczenia w HTML
            k.lastOrNull()?.let { l -> val t = l.t.trimEnd(' '); if (t != l.t) { k.removeAt(k.lastIndex); if (t.isNotEmpty()) k += Kawalek(t, l.g) } }
            Akapit(o, k)
        }
    }

    private fun numerAkapitu(poz: Int) = zakresy(text).indexOfFirst { poz <= it.last + 1 }.coerceAtLeast(0)

    /** Lista dostaje kolejny punkt, pusty punkt kończy listę, po nagłówku zaczyna się zwykły akapit. */
    private fun poEnterze(x: Int) {
        if (x >= length() || text[x] != '\n') return
        val i = numerAkapitu(x)
        val l = odczytaj().toMutableList()
        if (i + 1 > l.lastIndex) return
        val ten = l[i]
        when {
            ten.lista && ten.k.isEmpty() -> { l.removeAt(i + 1); l[i] = Akapit("<p>", emptyList()); zmien(l, i) }
            ten.lista -> { l[i + 1] = Akapit(ten.o, l[i + 1].k); zmien(l, i + 1) }
            Regex("^<h[1-6]", RegexOption.IGNORE_CASE).containsMatchIn(ten.o) && l[i + 1].k.isEmpty() -> { l[i + 1] = Akapit("<p>", emptyList()); zmien(l, i + 1) }
        }
    }

    /** Skasowany punkt listy: wiersz staje się zwykłym akapitem. */
    private fun poKasowaniu(x: Int) {
        if (x > length()) return
        val i = numerAkapitu(x)
        val z = zakresy(text)[i]
        if (z.isEmpty()) return
        val o = rodzaj(text, z.first, z.last + 1)
        if (lista(o) && !PUNKT.containsMatchIn(text.subSequence(z.first, z.last + 1))) { zmien(odczytaj(), i); return }
        // złączone dwa różne akapity: cały dostaje wygląd pierwszego
        val rozne = text.getSpans(z.first, z.last + 1, RodzajAkapitu::class.java).any { it.o != o && text.getSpanStart(it) in z && text.getSpanEnd(it) > text.getSpanStart(it) }
        if (rozne) pokaz(odczytaj(), selectionStart)
    }

    /** Nowa zawartość z kursorem na początku akapitu `i` (za punktem listy). */
    private fun zmien(l: List<Akapit>, i: Int, przesun: Int = 0) {
        pokaz(l)
        val z = zakresy(text).getOrNull(i) ?: return
        val p = PUNKT.find(text.subSequence(z.first, z.last + 1))?.value?.length ?: 0
        setSelection((z.first + p + przesun).coerceIn(z.first, z.last + 1))
        // pusty akapit nie ma na czym trzymać rodzaju; dostanie go przy pierwszej literze jako <p>
        widok.zmiana()
    }

    /** false = w pustym wierszu nie ma czego zmienić. */
    fun ustawRodzaj(o: String): Boolean {
        val a = numerAkapitu(selectionStart)
        val b = numerAkapitu(selectionEnd)
        val z = zakresy(text)[a]
        val przed = PUNKT.find(text.subSequence(z.first, z.last + 1))?.value?.length ?: 0
        val l = odczytaj().toMutableList()
        val juz = (a..b).all { Tresc.nazwa(l[it].o) == Tresc.nazwa(o) }
        for (i in a..b) l[i] = Akapit(if (juz) "<p>" else o, l[i].k)
        val kursor = (selectionStart - z.first - przed).coerceAtLeast(0)
        if (l[a].k.isEmpty() && !l[a].lista && !juz) return false
        zmien(l, a, kursor)
        return true
    }

    private fun zaznaczone(): IntRange? {
        val a = minOf(selectionStart, selectionEnd)
        val b = maxOf(selectionStart, selectionEnd)
        return if (a < 0 || a == b) null else a until b
    }

    private fun usunZnaczniki(a: Int, b: Int, nazwy: Set<String>) {
        val e = text
        for (x in e.getSpans(a, b, Znacznik::class.java)) {
            if (Tresc.nazwa(x.tag) !in nazwy) continue
            val od = e.getSpanStart(x)
            val do_ = e.getSpanEnd(x)
            e.removeSpan(x)
            if (od < a) e.setSpan(Znacznik(x.tag, x.nr), od, a, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            if (do_ > b) e.setSpan(Znacznik(x.tag, x.nr), b, do_, Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
        }
    }

    /** false = najpierw trzeba zaznaczyć tekst. */
    fun przelacz(tag: String, nazwy: Set<String>): Boolean {
        val z = zaznaczone() ?: return false
        val a = z.first
        val b = z.last + 1
        val ma = (a until b).all { i -> text[i] == '\n' || text.getSpans(i, i + 1, Znacznik::class.java).any { Tresc.nazwa(it.tag) in nazwy && text.getSpanStart(it) <= i && text.getSpanEnd(it) > i } }
        usunZnaczniki(a, b, nazwy)
        if (!ma) text.setSpan(Znacznik(tag, nr++), a, b, if ("a" in nazwy) Spanned.SPAN_EXCLUSIVE_EXCLUSIVE else Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
        widok.zmiana()
        return true
    }

    /** Link pod kursorem albo w zaznaczeniu. */
    fun link(): Znacznik? = text.getSpans(selectionStart.coerceAtLeast(0), selectionEnd.coerceAtLeast(0), Znacznik::class.java).firstOrNull { Tresc.nazwa(it.tag) == "a" }

    /** tag = null usuwa link. */
    fun ustawLink(tag: String?) {
        val stary = link()
        val z = zaznaczone()
        val a = stary?.let { text.getSpanStart(it) } ?: z?.first ?: return
        val b = stary?.let { text.getSpanEnd(it) } ?: (z!!.last + 1)
        usunZnaczniki(a, b, setOf("a"))
        if (tag != null) text.setSpan(Znacznik(tag, -1), a, b, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE) // link na zewnątrz pogrubień
        widok.zmiana()
    }

    /** Akapity do kursora i po nim, żeby wstawić między nie zdjęcie. */
    fun podziel(): Pair<List<Akapit>, List<Akapit>> {
        val l = odczytaj()
        val i = if (selectionStart < 0) l.lastIndex else numerAkapitu(selectionStart)
        return l.take(i + 1) to l.drop(i + 1)
    }
}

/** Cała treść artykułu: przewijana kolumna pól i stałych bloków. */
@SuppressLint("ViewConstructor")
internal class WidokEdytora(k: Context, private val stan: EdytorStan, private val naKursor: () -> Unit, private val naBlok: (Blok.Staly) -> Unit) : ScrollView(k) {
    var aktywne: PoleTresci? = null
    private val kolumna = LinearLayout(k).apply { orientation = LinearLayout.VERTICAL }
    private var pokazane = -1
    private var ostatnioTylkoPodglad: Boolean? = null
    private val tytul = EditText(k)
    private var buduje = false

    fun dp(x: Int) = (x * resources.displayMetrics.density).toInt()

    init {
        isFillViewport = true
        kolumna.setPadding(dp(16), dp(8), dp(16), dp(48))
        addView(kolumna, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
        tytul.apply {
            background = null
            setTextColor(TEKST)
            setHintTextColor(TEKST2)
            hint = "Tytuł"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, dp(6), 0, dp(10))
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
            setHorizontallyScrolling(false)
            maxLines = 8
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(t: CharSequence, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(t: CharSequence, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(e: Editable) { if (!buduje) { stan.tytul = e.toString().replace('\n', ' '); stan.zmienione = true } }
            })
        }
    }

    fun odswiez() {
        if (pokazane != stan.wczytanie) { pokazane = stan.wczytanie; ostatnioTylkoPodglad = null; zbuduj() }
        if (ostatnioTylkoPodglad != stan.tylkoPodglad) {
            ostatnioTylkoPodglad = stan.tylkoPodglad
            tytul.isEnabled = !stan.tylkoPodglad
            for (i in 0 until kolumna.childCount) (kolumna.getChildAt(i) as? PoleTresci)?.isEnabled = !stan.tylkoPodglad
        }
    }

    private fun zbuduj() {
        buduje = true
        aktywne = null
        kolumna.removeAllViews()
        tytul.setText(stan.tytul)
        kolumna.addView(tytul, szerokie())
        val b = stan.bloki.toMutableList()
        // Zawsze jest gdzie pisać: na końcu pole z pustym akapitem.
        if (b.lastOrNull { it !is Blok.Staly || it.widoczny } !is Blok.Tekst) b += Blok.Tekst(emptyList(), listOf(Akapit("<p>", emptyList())))
        stan.bloki = b
        b.forEach { x ->
            if (x is Blok.Tekst) kolumna.addView(PoleTresci(context, x, this).apply { if (b.size == 1) { hint = "Treść artykułu"; setHintTextColor(TEKST2) } }, szerokie())
            else if (x is Blok.Staly && x.widoczny) kolumna.addView(staly(x), szerokie().apply { topMargin = dp(8); bottomMargin = dp(8) })
        }
        stan.html = { odczytaj(); Tresc.zloz(stan.bloki) }
        buduje = false
    }

    private fun szerokie() = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)

    private fun staly(x: Blok.Staly): View = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        background = android.graphics.drawable.GradientDrawable().apply { setColor(KARTA); cornerRadius = dp(14).toFloat() }
        clipToOutline = true
        Tresc.zdjecia(x.raw).firstOrNull()?.let { a ->
            addView(ImageView(context).apply {
                scaleType = ImageView.ScaleType.CENTER_CROP
                contentDescription = Tresc.opisZdjecia(x.raw).ifEmpty { "Zdjęcie w artykule" }
                load(Sprawa.adresObrazu(a))
            }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(190)))
        }
        addView(TextView(context).apply {
            text = Tresc.opisStalego(x.raw) + "\nStuknij, żeby przesunąć albo usunąć"
            setTextColor(TEKST2)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setPadding(dp(14), dp(12), dp(14), dp(12))
        }, szerokie())
        isClickable = true
        setOnClickListener { if (!stan.tylkoPodglad) naBlok(x) }
    }

    private fun odczytaj() {
        for (i in 0 until kolumna.childCount) (kolumna.getChildAt(i) as? PoleTresci)?.let { it.blok.nowe = it.odczytaj() }
    }

    fun zmiana() { if (!buduje) stan.zmienione = true; naKursor() }
    fun kursor() { if (!buduje) naKursor() }

    private fun przebuduj(b: List<Blok>) {
        val y = scrollY
        stan.bloki = b
        stan.zmienione = true
        zbuduj()
        post { scrollTo(0, y) }
    }

    fun wstawZdjecie(adres: String) {
        odczytaj()
        val b = stan.bloki.toMutableList()
        val nowy = Blok.Staly(Tresc.htmlZdjecia(adres), true)
        val p = aktywne
        val i = if (p == null) -1 else b.indexOf(p.blok)
        if (p == null || i < 0) b += nowy else {
            val (przed, po) = p.podziel()
            b.removeAt(i)
            // obie połowy znają oryginał, więc nietknięte akapity wrócą bez zmian
            b.addAll(i, listOfNotNull(Blok.Tekst(p.blok.stare, przed), nowy, if (po.isEmpty()) null else Blok.Tekst(p.blok.stare, po)))
        }
        przebuduj(b)
    }

    fun usun(x: Blok.Staly) { odczytaj(); przebuduj(stan.bloki - x) }

    /** Przesuwa blok o jeden akapit albo o jeden stały blok. */
    fun przesun(x: Blok.Staly, wGore: Boolean) {
        odczytaj()
        val b = stan.bloki.toMutableList()
        val i = b.indexOf(x)
        // niewidocznych znaczników (np. <div>) nie przeskakujemy, żeby nie zmienić układu strony
        val sasiad = b.getOrNull(if (wGore) i - 1 else i + 1) ?: return
        when {
            sasiad is Blok.Staly && sasiad.widoczny -> { b[b.indexOf(sasiad)] = x; b[i] = sasiad }
            sasiad is Blok.Tekst -> {
                val l = sasiad.nowe
                val przed = if (wGore) l.dropLast(1) else l.take(1)
                val po = if (wGore) l.takeLast(1) else l.drop(1)
                val s = minOf(i, b.indexOf(sasiad))
                b.removeAt(s); b.removeAt(s)
                b.addAll(s, listOfNotNull(if (przed.isEmpty()) null else Blok.Tekst(sasiad.stare, przed), x, if (po.isEmpty()) null else Blok.Tekst(sasiad.stare, po)))
            }
            else -> return
        }
        przebuduj(polacz(b))
    }

    /** Sąsiednie pola tekstu z powrotem w jedno. */
    private fun polacz(b: List<Blok>): List<Blok> {
        val o = ArrayList<Blok>()
        for (x in b) {
            val l = o.lastOrNull()
            if (x is Blok.Tekst && l is Blok.Tekst) {
                val stare = if (l.stare === x.stare) l.stare else l.stare + x.stare
                o[o.lastIndex] = Blok.Tekst(stare, l.nowe + x.nowe)
            } else o += x
        }
        return o
    }

    fun opisZdjecia(x: Blok.Staly, opis: String) { x.raw = Tresc.zOpisem(x.raw, opis); odczytaj(); przebuduj(stan.bloki) }
}
