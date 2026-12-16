package pl.tvml

import android.animation.ValueAnimator
import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.TextUnitType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.core.content.edit
import kotlin.math.roundToInt

/**
 * Wygląd i dostępność według WCAG 2.1 w jednym miejscu (Karol 16.12.2026: „Też problem z więcej, wygląd i wielkości liter
 * przypomnę że miała być opcja wcag 2.1”, „Zrób to porządnie”). Tak samo jak Dostepnosc.swift na iPhonie (ios-tvml-29,
 * 7b4288a). Ustawienia działają w całej aplikacji:
 * - rozmiar tekstu od 95% do 235% albo jak w telefonie (WCAG 1.4.4: powiększenie do 200% bez utraty treści),
 * - wysoki kontrast (WCAG 1.4.3 i 1.4.6), także po „Kontraście kolorów” w ustawieniach Androida 14,
 * - pogrubiony tekst, podkreślone linki (WCAG 1.4.1), większe odstępy w tekście (WCAG 1.4.12),
 * - bez animacji (WCAG 2.2.2 i 2.3.3): pasek NAJNOWSZE, płatki śniegu i sceny pogody stoją, jak przy „Usuń animacje”.
 * Dawny „Rozmiar tekstu” (Mały, Średni, Duży, tylko w artykułach) przechodzi na rozmiar całej aplikacji.
 */
object Dostepnosc {
    /** stopień tekstu „jak w telefonie” (bez własnego rozmiaru) */
    const val JAK_W_TELEFONIE = -1

    /** wielkość zwykłego tekstu na kolejnych stopniach suwaka (na iPhonie medium…accessibility3) */
    val procenty = listOf(95, 100, 110, 125, 135, 165, 195, 235)

    private var ustawienia: SharedPreferences? = null

    var stopien by mutableIntStateOf(JAK_W_TELEFONIE)
        private set
    var kontrast by mutableStateOf(false)
        private set
    var pogrubienie by mutableStateOf(false)
        private set
    var podkreslLinki by mutableStateOf(false)
        private set
    var odstepy by mutableStateOf(false)
        private set
    var bezAnimacji by mutableStateOf(false)
        private set
    /** „Kontrast kolorów” średni albo wysoki w ustawieniach Androida 14 i nowszego. */
    var kontrastSystemu by mutableStateOf(false)
        private set
    /**
     * „Pogrubiony tekst” w ustawieniach Androida 12+ (Configuration.fontWeightAdjustment): Compose sam dodaje wtedy
     * grubość każdemu napisowi, więc aplikacja nie pogrubia drugi raz (poprawka iOS 16.12: zwykły tekst robił się
     * czarny jak nagłówek).
     */
    var pogrubienieSystemu by mutableStateOf(false)
        private set

    val wysokiKontrast: Boolean get() = kontrast || kontrastSystemu
    /** Linki w tekście podkreślone (WCAG 1.4.1), zawsze przy wysokim kontraście. */
    val linkiPodkreslone: Boolean get() = podkreslLinki || wysokiKontrast
    /** Animacje: ani „Bez animacji” w aplikacji, ani „Usuń animacje” w telefonie (zamiast samego areAnimatorsEnabled). */
    val ruch: Boolean get() = !bezAnimacji && ValueAnimator.areAnimatorsEnabled()
    /** Rozmiar tekstu z aplikacji (0,95–2,35); null = jak w telefonie. */
    val skala: Float? get() = procenty.getOrNull(stopien)?.let { it / 100f }

    fun przygotuj(k: Context) {
        val u = k.getSharedPreferences("tvml", Context.MODE_PRIVATE)
        ustawienia = u
        // dawny „Rozmiar tekstu” z Więcej działał tylko w artykułach (0 mały, 1 średni, 2 duży): mały → 95%, duży → 110%,
        // średni → jak w telefonie
        if (!u.contains("tekst") && u.contains("rozmiar")) {
            val dawny = u.getInt("rozmiar", 1)
            u.edit {
                if (dawny != 1) putInt("tekst", if (dawny == 0) 0 else 2)
                remove("rozmiar")
            }
        }
        stopien = u.getInt("tekst", JAK_W_TELEFONIE).takeIf { it in procenty.indices } ?: JAK_W_TELEFONIE
        kontrast = u.getBoolean("kontrast", false)
        pogrubienie = u.getBoolean("pogrubienie", false)
        podkreslLinki = u.getBoolean("linki", false)
        odstepy = u.getBoolean("odstepy", false)
        bezAnimacji = u.getBoolean("bez-animacji", false)
        sprawdzSystem(k)
    }

    /** Kontrast z ustawień telefonu; przy starcie i po każdym powrocie do aplikacji. */
    fun sprawdzSystem(k: Context) {
        kontrastSystemu = if (Build.VERSION.SDK_INT >= 34) kontrastTelefonu(k) >= 0.5f else false
        pogrubienieSystemu = if (Build.VERSION.SDK_INT >= 31) pogrubienieTelefonu(k) > 0 else false
    }

    @RequiresApi(31)
    private fun pogrubienieTelefonu(k: Context): Int = k.resources.configuration.fontWeightAdjustment

    /** -1…1: 0 zwykły, 0,5 średni, 1 wysoki (Ustawienia → Ułatwienia dostępu → Kontrast kolorów). */
    @RequiresApi(34)
    private fun kontrastTelefonu(k: Context): Float =
        runCatching { k.getSystemService(UiModeManager::class.java)?.contrast }.getOrNull() ?: 0f

    fun ustawStopien(s: Int) {
        stopien = if (s in procenty.indices) s else JAK_W_TELEFONIE
        ustawienia?.edit { if (stopien == JAK_W_TELEFONIE) remove("tekst") else putInt("tekst", stopien) }
    }

    fun ustawKontrast(t: Boolean) { kontrast = t; zapisz("kontrast", t) }
    fun ustawPogrubienie(t: Boolean) { pogrubienie = t; zapisz("pogrubienie", t) }
    fun ustawPodkreslLinki(t: Boolean) { podkreslLinki = t; zapisz("linki", t) }
    fun ustawOdstepy(t: Boolean) { odstepy = t; zapisz("odstepy", t) }
    fun ustawBezAnimacji(t: Boolean) { bezAnimacji = t; zapisz("bez-animacji", t) }

    private fun zapisz(klucz: String, t: Boolean) {
        ustawienia?.edit { putBoolean(klucz, t) }
    }

    fun przywrocDomyslne() {
        ustawStopien(JAK_W_TELEFONIE)
        ustawKontrast(false)
        ustawPogrubienie(false)
        ustawPodkreslLinki(false)
        ustawOdstepy(false)
        ustawBezAnimacji(false)
    }

    /**
     * Do zrzutów (jak -tvml-tekst 6 -tvml-kontrast YES na iPhonie): --ei tekst 0–7, --ez kontrast|pogrubienie|linki|odstepy|bezAnimacji true.
     * pm clear przed każdym zrzutem i tak czyści ustawienia.
     */
    fun zArgumentow(i: Intent) {
        if (i.hasExtra("tekst")) ustawStopien(i.getIntExtra("tekst", JAK_W_TELEFONIE))
        if (i.getBooleanExtra("kontrast", false)) ustawKontrast(true)
        if (i.getBooleanExtra("pogrubienie", false)) ustawPogrubienie(true)
        if (i.getBooleanExtra("linki", false)) ustawPodkreslLinki(true)
        if (i.getBooleanExtra("odstepy", false)) ustawOdstepy(true)
        if (i.getBooleanExtra("bezAnimacji", false)) ustawBezAnimacji(true)
    }

    /** „125%” albo „Jak w telefonie”. */
    fun opisRozmiaru(s: Int = stopien): String =
        procenty.getOrNull(s)?.let { "$it%" } ?: NapisyPogody.t("app.a11y.systemSize", "Jak w telefonie", "As on the phone", "Як у телефоні")

    // ---------- pogrubienie ----------

    /** Grubość napisu przy „Pogrubionym tekście”: zwykła o stopień, nagłówki Open Sans o 150 (najwyżej 800), jak na iPhonie. */
    fun grubsza(w: FontWeight, naglowek: Boolean): FontWeight {
        if (naglowek) return FontWeight(minOf(w.weight + 150, 800))
        return when {
            w.weight < 400 -> FontWeight.Normal
            w.weight < 500 -> FontWeight.SemiBold
            w.weight < 700 -> FontWeight.Bold
            w.weight < 800 -> FontWeight.ExtraBold
            else -> FontWeight.Black
        }
    }

    /**
     * Pogrubienie robione przez aplikację: włączone w aplikacji, a Android sam nie pogrubia (przy „Pogrubionym tekście”
     * w ustawieniach telefonu robi to Compose dla wszystkich napisów, także nagłówków).
     */
    val pogrubienieWlasne: Boolean get() = pogrubienie && !pogrubienieSystemu

    /** Grubość dla Text (Tekst.kt): bez zmian, póki aplikacja sama nie pogrubia. */
    fun waga(w: FontWeight?, rodzina: FontFamily?, zeStylu: FontWeight?, rodzinaStylu: FontFamily?): FontWeight? {
        if (!pogrubienieWlasne) return w
        return grubsza(w ?: zeStylu ?: FontWeight.Normal, (rodzina ?: rodzinaStylu) == KrojNaglowkow)
    }

    /** Pogrubione fragmenty akapitu (<b>) też o stopień grubsze, żeby dalej odróżniały się od reszty. */
    fun grubszeFragmenty(t: AnnotatedString): AnnotatedString {
        val grube = t.spanStyles.filter { it.item.fontWeight != null }
        if (grube.isEmpty()) return t
        return buildAnnotatedString {
            append(t)
            grube.forEach { r -> r.item.fontWeight?.let { addStyle(SpanStyle(fontWeight = grubsza(it, false)), r.start, r.end) } }
        }
    }

    // ---------- odstępy w tekście (WCAG 1.4.12) ----------

    /** Interlinia akapitu: zwykle [zwykla] × wielkość, z większymi odstępami o 0,4 wielkości więcej. */
    fun interlinia(wielkosc: Float, zwykla: Float = 1.5f): TextUnit = (wielkosc * (zwykla + if (odstepy) 0.4f else 0f)).sp

    /** Odstęp liter 0,04 em przy większych odstępach. */
    val litery: TextUnit get() = if (odstepy) 0.04.em else TextUnit.Unspecified

    /** Odstęp między blokami treści: 14 dp, z większymi odstępami 1,4 × wielkość tekstu. */
    @Composable
    fun odstepBlokow(wielkosc: Float): Dp = if (odstepy) with(LocalDensity.current) { (wielkosc * 1.4f).sp.toDp() } else 14.dp

    /** Podkreślone linki i większe odstępy w stronach HTML w aplikacji (podstrony, tabele, osadzenia). */
    fun css(): String = buildString {
        if (linkiPodkreslone) append("a { text-decoration: underline; text-underline-offset: .15em; }\n")
        if (odstepy) append("body { line-height: 1.9 !important; letter-spacing: .04em; word-spacing: .16em; }\np, li { margin-bottom: 1.4em !important; }\n")
    }
}

/**
 * Gęstość z rozmiarem tekstu wybranym w aplikacji: zwykły tekst (do 18 sp) rośnie dokładnie o wybrany procent, a większe
 * napisy (tytuły, nagłówki) wolniej, tak jak duże style na iPhonie i nieliniowe skalowanie w Androidzie 14. Przy 235%
 * tytuł 28 sp ma ok. 60 dp, jak Title 1 przy AX3. Wymiary w dp bez zmian.
 */
@Immutable
class GestoscTekstu(override val density: Float, override val fontScale: Float) : Density {
    private val nachylenie = if (fontScale > 1f) 1f + (fontScale - 1f) * 0.6f else fontScale

    override fun TextUnit.toDp(): Dp {
        check(type == TextUnitType.Sp) { "Only Sp can convert to Px" }
        val v = value
        return Dp(if (fontScale <= 1f || v <= PROG) v * fontScale else PROG * fontScale + (v - PROG) * nachylenie)
    }

    override fun Dp.toSp(): TextUnit {
        val v = value
        return (if (fontScale <= 1f || v <= PROG * fontScale) v / fontScale else PROG + (v - PROG * fontScale) / nachylenie).sp
    }

    override fun equals(other: Any?) = other is GestoscTekstu && other.density == density && other.fontScale == fontScale
    override fun hashCode() = 31 * density.hashCode() + fontScale.hashCode()

    private companion object {
        const val PROG = 18f
    }
}

/**
 * Gęstość całej aplikacji (z rozmiarem tekstu z Wygląd i dostępność). Okna (arkusze, dialogi) mają własną gęstość
 * z ustawień telefonu, więc ich treść podaje ją jeszcze raz: [ZTekstemAplikacji].
 */
val LocalGestoscTekstu = staticCompositionLocalOf<Density?> { null }

/** Treść okna (arkusz, dialog) z rozmiarem tekstu aplikacji, a nie tylko telefonu. */
@Composable
fun ZTekstemAplikacji(tresc: @Composable () -> Unit) {
    val g = LocalGestoscTekstu.current
    if (g == null) tresc() else CompositionLocalProvider(LocalDensity provides g, content = tresc)
}

/**
 * Napisy, które rosną najwyżej do [maks] (pasek zakładek i nagłówek z paskiem NAJNOWSZE), jak pasek kart na iPhonie:
 * przy 195% i 235% „Pogoda” i „Więcej” nie mieściły się w zakładkach. Treść ekranów rośnie dalej do 235%.
 */
@Composable
fun ZTekstemNajwyzej(maks: Float, tresc: @Composable () -> Unit) {
    val g = LocalDensity.current
    if (g.fontScale <= maks) tresc()
    else CompositionLocalProvider(LocalDensity provides GestoscTekstu(g.density, maks), content = tresc)
}

// ---------- ekran „Rozmiar tekstu i czytelność” ----------

private val tytulEkranu get() = NapisyPogody.t("app.a11y.title", "Wygląd i dostępność", "Appearance and accessibility", "Вигляд і доступність")
private val podpowiedzRozmiaru
    get() = NapisyPogody.t(
        "app.a11y.sizeHint",
        "Tekst zmienia się w całej aplikacji, także w artykułach, od 95% do 235%.",
        "Text changes across the whole app, including articles, from 95% to 235%.",
        "Текст змінюється в усьому застосунку, зокрема в статтях, від 95% до 235%.",
    )
private val napisPogrubienia get() = NapisyPogody.t("app.a11y.bold", "Pogrubiony tekst", "Bold text", "Жирний текст")
private val napisOdstepow get() = NapisyPogody.t("app.a11y.spacing", "Większe odstępy w tekście", "More space in text", "Більші відступи в тексті")

/** Więcej → Wygląd i dostępność → Rozmiar tekstu i czytelność (DostepnoscWidok na iPhonie). */
@Composable
fun DostepnoscEkran(m: Magazyn) {
    val b = LocalBarwy.current
    Column(
        Modifier.fillMaxSize().background(b.tlo).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 28.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Wroc()
        Naglowek(tytulEkranu, wielkosc = 26)

        Sekcja(tl("app.mode", "Tryb")) {
            Segmenty(
                listOf("auto" to tl("app.themeAuto", "Jak w telefonie"), "dzien" to tl("app.themeLight", "Dzień"), "noc" to tl("app.themeDark", "Noc")),
                m.wyglad,
            ) { m.ustawWyglad(it) }
        }

        Sekcja(tl("app.textSize", "Rozmiar tekstu"), stopka = podpowiedzRozmiaru) {
            SuwakRozmiaru()
            Kreska()
            PodgladTekstu()
        }

        Sekcja(
            NapisyPogody.t("app.a11y.section", "Czytelność (WCAG 2.1)", "Readability (WCAG 2.1)", "Читабельність (WCAG 2.1)"),
            // na iPhonie app.a11y.footer z VoiceOver i ustawieniami iPhone'a, więc tu własny klucz
            stopka = NapisyPogody.t(
                "app.a11y.footerAndroid",
                "Aplikacja działa też z TalkBack i z ustawieniami Androida: „Rozmiar czcionki”, „Pogrubiony tekst”, „Kontrast kolorów” i „Usuń animacje”.",
                "The app also works with TalkBack and the Android settings Font size, Bold text, Colour contrast and Remove animations.",
                "Застосунок також працює з TalkBack і налаштуваннями Android: «Розмір шрифту», «Жирний шрифт», «Контраст кольорів» і «Вимкнути анімацію».",
            ),
        ) {
            WierszPrzelacznika(
                NapisyPogody.t("app.a11y.contrast", "Wysoki kontrast", "High contrast", "Високий контраст"),
                NapisyPogody.t("app.a11y.contrastHint", "Mocniejsze kolory tekstu i wyraźniejsze ramki.", "Stronger text colours and clearer borders.", "Насиченіші кольори тексту й чіткіші рамки."),
                Dostepnosc.kontrast, Ikony.kontrast,
            ) { Dostepnosc.ustawKontrast(it) }
            Kreska()
            WierszPrzelacznika(
                napisPogrubienia,
                NapisyPogody.t("app.a11y.boldHint", "Grubsze litery w całej aplikacji.", "Heavier letters across the whole app.", "Товщі літери в усьому застосунку."),
                Dostepnosc.pogrubienie, Ikony.pogrubienie,
            ) { Dostepnosc.ustawPogrubienie(it) }
            Kreska()
            WierszPrzelacznika(
                NapisyPogody.t("app.a11y.links", "Podkreślone linki", "Underlined links", "Підкреслені посилання"),
                NapisyPogody.t("app.a11y.linksHint", "Linki rozpoznasz nie tylko po kolorze.", "Links stand out not only by colour.", "Посилання видно не лише за кольором."),
                Dostepnosc.podkreslLinki, Ikony.podkreslenie,
            ) { Dostepnosc.ustawPodkreslLinki(it) }
            Kreska()
            WierszPrzelacznika(
                napisOdstepow,
                NapisyPogody.t("app.a11y.spacingHint", "Więcej miejsca między wierszami, słowami i akapitami.", "More space between lines, words and paragraphs.", "Більше місця між рядками, словами й абзацами."),
                Dostepnosc.odstepy, Ikony.odstepy,
            ) { Dostepnosc.ustawOdstepy(it) }
            Kreska()
            WierszPrzelacznika(
                NapisyPogody.t("app.a11y.motion", "Bez animacji", "No animations", "Без анімацій"),
                NapisyPogody.t(
                    "app.a11y.motionHint", "Pasek NAJNOWSZE, płatki śniegu i sceny pogody zatrzymują się.",
                    "The LATEST ticker, snowflakes and weather scenes stop moving.", "Стрічка НАЙНОВІШЕ, сніжинки й погодні сцени зупиняються.",
                ),
                Dostepnosc.bezAnimacji, Ikony.bezRuchu,
            ) { Dostepnosc.ustawBezAnimacji(it) }
        }

        Sekcja(null) {
            Text(
                NapisyPogody.t("app.a11y.reset", "Przywróć domyślne", "Restore defaults", "Відновити типові"),
                Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .clickable(role = Role.Button) {
                        m.ustawWyglad("auto")
                        Dostepnosc.przywrocDomyslne()
                    }
                    .padding(horizontal = 14.dp, vertical = 14.dp),
                color = b.link, fontSize = 16.sp, fontWeight = FontWeight.SemiBold,
            )
        }
    }
}

/**
 * Pod „Aa” w artykule (PanelTekstu na iPhonie): rozmiar tekstu całej aplikacji i dwie najczęstsze opcje czytelności,
 * a pod nimi, gdzie są pozostałe.
 */
@Composable
fun PanelTekstu(zamknij: () -> Unit) {
    Arkusz(tl("app.textSize", "Rozmiar tekstu"), zamknij) {
        Sekcja(null, stopka = podpowiedzRozmiaru) { SuwakRozmiaru() }
        Sekcja(
            null,
            stopka = NapisyPogody.t(
                "app.a11y.moreInMore", "Pozostałe ustawienia: Więcej → Wygląd i dostępność.",
                "More settings: More → Appearance and accessibility.", "Інші налаштування: Більше → Вигляд і доступність.",
            ),
        ) {
            WierszPrzelacznika(napisPogrubienia, null, Dostepnosc.pogrubienie) { Dostepnosc.ustawPogrubienie(it) }
            Kreska()
            WierszPrzelacznika(napisOdstepow, null, Dostepnosc.odstepy) { Dostepnosc.ustawOdstepy(it) }
        }
    }
}

/** Rozmiar tekstu: „Jak w ustawieniach telefonu” albo suwak w ośmiu stopniach z mniejszą i większą literą po bokach. */
@Composable
fun SuwakRozmiaru() {
    val b = LocalBarwy.current
    val s = Dostepnosc.stopien
    val wlasny = s in Dostepnosc.procenty.indices
    Column(Modifier.fillMaxWidth()) {
        WierszPrzelacznika(
            NapisyPogody.t("app.a11y.systemSizeToggle", "Jak w ustawieniach telefonu", "Same as phone settings", "Як у налаштуваннях телефону"),
            null, !wlasny,
        ) { Dostepnosc.ustawStopien(if (it) Dostepnosc.JAK_W_TELEFONIE else 1) }
        if (wlasny) {
            // litery po bokach w stałej wielkości (jak na iPhonie), niezależnie od wybranego rozmiaru
            val gestosc = LocalDensity.current
            val mala = with(gestosc) { 14.dp.toSp() }
            val duza = with(gestosc) { 24.dp.toSp() }
            Row(
                Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, top = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("A", Modifier.clearAndSetSemantics { }, color = b.slaby, fontSize = mala, fontWeight = FontWeight.SemiBold)
                val opis = Dostepnosc.opisRozmiaru(s)
                Slider(
                    value = s.toFloat(),
                    onValueChange = { Dostepnosc.ustawStopien(it.roundToInt()) },
                    modifier = Modifier.weight(1f).semantics {
                        contentDescription = tl("app.textSize", "Rozmiar tekstu")
                        stateDescription = opis
                    },
                    valueRange = 0f..(Dostepnosc.procenty.size - 1).toFloat(),
                    steps = Dostepnosc.procenty.size - 2,
                    colors = SliderDefaults.colors(
                        thumbColor = b.zloty, activeTrackColor = b.zloty, inactiveTrackColor = b.ramka,
                        activeTickColor = b.karta, inactiveTickColor = b.karta,
                    ),
                )
                Text("A", Modifier.clearAndSetSemantics { }, color = b.slaby, fontSize = duza, fontWeight = FontWeight.SemiBold)
            }
            Text(
                Dostepnosc.opisRozmiaru(s),
                Modifier.fillMaxWidth().padding(bottom = 10.dp).clearAndSetSemantics { },
                color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center,
            )
        }
    }
}

/** Podgląd: nagłówek, akapit i link w obecnych ustawieniach. */
@Composable
private fun PodgladTekstu() {
    val b = LocalBarwy.current
    val akapit = buildAnnotatedString {
        append(
            NapisyPogody.t(
                "app.a11y.previewBody",
                "Wiadomości z Leszna i regionu czytasz w wybranym rozmiarze. Link wygląda tak: ",
                "You read news from Leszno and the region in the size you choose. A link looks like this: ",
                "Новини з Лешна та регіону ви читаєте у вибраному розмірі. Посилання виглядає так: ",
            ),
        )
        withStyle(SpanStyle(color = b.link, textDecoration = if (Dostepnosc.linkiPodkreslone) TextDecoration.Underline else null)) { append("tvml.pl") }
    }
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp).semantics(mergeDescendants = true) { },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            NapisyPogody.t("app.a11y.preview", "Podgląd", "Preview", "Попередній перегляд").uppercase(Jezyk.locale),
            color = b.slaby, fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.sp,
        )
        Text(
            NapisyPogody.t("app.a11y.previewTitle", "Tak wygląda tekst w aplikacji", "This is how text looks in the app", "Так виглядає текст у застосунку"),
            color = b.tekst, fontSize = 20.sp, lineHeight = 25.sp, fontWeight = FontWeight.ExtraBold, fontFamily = KrojNaglowkow,
        )
        Text(akapit, color = b.tekst, fontSize = 17.sp, lineHeight = Dostepnosc.interlinia(17f), letterSpacing = Dostepnosc.litery)
    }
}

/** Sekcja ustawień: tytuł małymi wersalikami, karta w kolorach aplikacji (nie systemowa szara) i stopka. */
@Composable
private fun Sekcja(tytul: String?, stopka: String? = null, tresc: @Composable ColumnScope.() -> Unit) {
    val b = LocalBarwy.current
    val ksztalt = RoundedCornerShape(14.dp)
    Column(Modifier.fillMaxWidth().padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (tytul != null) {
            Text(
                tytul.uppercase(Jezyk.locale), Modifier.padding(horizontal = 4.dp).semantics { heading() },
                color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.6.sp,
            )
        }
        Column(Modifier.fillMaxWidth().clip(ksztalt).background(b.karta).border(1.dp, b.ramka, ksztalt), content = tresc)
        if (stopka != null) Text(stopka, Modifier.padding(horizontal = 4.dp), color = b.slaby, fontSize = 13.sp, lineHeight = 18.sp)
    }
}

@Composable
private fun Kreska() {
    val b = LocalBarwy.current
    Box(Modifier.fillMaxWidth().padding(start = 14.dp).height(1.dp).background(b.ramka))
}

/** Tryb jak przełącznik segmentowy: trzy pigułki, wybrana w kolorze akcentu. */
@Composable
private fun Segmenty(opcje: List<Pair<String, String>>, wybrana: String, wybierz: (String) -> Unit) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    Row(Modifier.fillMaxWidth().padding(10.dp).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        opcje.forEach { (klucz, nazwa) ->
            val tak = klucz == wybrana
            Box(
                Modifier.weight(1f).heightIn(min = 44.dp).clip(CircleShape)
                    .background(if (tak) m.motyw.akcent.w(ciemny) else b.tlo)
                    .border(1.dp, if (tak) Color.Transparent else b.ramka, CircleShape)
                    .selectable(selected = tak, role = Role.RadioButton) { wybierz(klucz) }
                    .padding(horizontal = 6.dp, vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    nazwa, color = if (tak) m.motyw.napisNaAkcencie.w(ciemny) else b.tekst,
                    fontSize = 13.sp, lineHeight = 17.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
                )
            }
        }
    }
}

/** Wiersz z przełącznikiem: cały wiersz to jeden przełącznik dla TalkBack; ikona w złocie i jednozdaniowy opis. */
@Composable
private fun WierszPrzelacznika(tytul: String, opis: String?, wlaczony: Boolean, ikona: ImageVector? = null, zmien: (Boolean) -> Unit) {
    val b = LocalBarwy.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp)
            .toggleable(value = wlaczony, role = Role.Switch, onValueChange = zmien)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (ikona != null) Icon(ikona, null, tint = b.zloty, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(tytul, color = b.tekst, fontSize = 16.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold)
            if (opis != null) Text(opis, color = b.slaby, fontSize = 13.sp, lineHeight = 17.sp)
        }
        Spacer(Modifier.size(2.dp))
        Switch(
            checked = wlaczony,
            onCheckedChange = null,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White, checkedTrackColor = b.zloty, checkedBorderColor = b.zloty,
                uncheckedThumbColor = b.slaby, uncheckedTrackColor = b.tlo, uncheckedBorderColor = b.ramka,
            ),
        )
    }
}
