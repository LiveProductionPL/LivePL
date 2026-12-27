@file:OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)

package pl.tvml

import android.content.Context
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.core.net.toUri
import coil3.compose.AsyncImage
import coil3.compose.rememberAsyncImagePainter
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit

// TVML 2.15: ekrany wersji na telewizor (TvActivity). Wymiary z projektu w Figmie (1920 × 1080 px) podzielone przez 2:
// telewizor 1080p ma 960 × 540 dp. Fokus pilota: biała ramka i lekkie powiększenie, jak w Google TV.

private val ZLOTO = Color(0xFFF0B03A)
private val CIEMNY_TEKST = Color(0xFF0B1830)
private val OPAD = Color(0xFF6FB4F0)
private val MARGINES = 48.dp

/** Element, w który ostatnio kliknięto pilotem: po zamknięciu nakładki fokus wraca właśnie tam. */
private val LocalOstatni = staticCompositionLocalOf<MutableState<FocusRequester?>> { mutableStateOf(null) }

/** Nakładki nad zakładkami (artykuł, film YouTube, odtwarzacz mp4, okno z kodem QR); Wstecz zamyka najwyższą. */
sealed interface WarstwaTv {
    data class Tekst(val artykul: Artykul) : WarstwaTv
    data class FilmYt(val film: Film) : WarstwaTv
    data class Plik(val adres: String, val tytul: String) : WarstwaTv
    data class Qr(val tytul: String, val podtytul: String, val adres: String, val opis: String) : WarstwaTv
}

private val ZAKLADKI = listOf("Start", "Filmy", "Wiadomości", "Pogoda")

@Composable
fun AplikacjaTv(d: DaneTv, zakoncz: () -> Unit) {
    val warstwy = remember { mutableStateListOf<WarstwaTv>() }
    val powroty = remember { mutableStateListOf<FocusRequester?>() }
    val ostatni = remember { mutableStateOf<FocusRequester?>(null) }
    var zakladka by rememberSaveable { mutableIntStateOf(0) }
    val zakladkiFr = remember { List(ZAKLADKI.size) { FocusRequester() } }
    val pierwszy = remember { FocusRequester() }
    var wBelce by remember { mutableStateOf(false) }
    val zakres = rememberCoroutineScope()

    val otworz: (WarstwaTv) -> Unit = { w ->
        powroty.add(ostatni.value)
        warstwy.add(w)
    }
    val zamknij: () -> Unit = {
        if (warstwy.isNotEmpty()) {
            warstwy.removeAt(warstwy.lastIndex)
            val fr = powroty.removeAt(powroty.lastIndex)
            zakres.launch {
                // po przerysowaniu: niższa nakładka musi już być najwyższą, żeby fokus mógł do niej wrócić
                delay(80)
                fr?.let { runCatching { it.requestFocus() } }
            }
        }
    }
    val doZakladki: (Int) -> Unit = { i ->
        zakladka = i
        zakres.launch {
            delay(40)
            runCatching { zakladkiFr[i].requestFocus() }
        }
    }

    BackHandler {
        when {
            warstwy.isNotEmpty() -> zamknij()
            !wBelce -> runCatching { zakladkiFr[zakladka].requestFocus() }
            zakladka != 0 -> doZakladki(0)
            else -> zakoncz()
        }
    }
    // pierwszy fokus: przycisk na górze Startu, a bez niego zakładka Start
    LaunchedEffect(d.laduje) {
        if (!d.laduje) {
            delay(150)
            if (runCatching { pierwszy.requestFocus() }.isFailure) runCatching { zakladkiFr[0].requestFocus() }
        }
    }

    CompositionLocalProvider(LocalOstatni provides ostatni) {
        Box(Modifier.fillMaxSize().background(LocalBarwy.current.tlo)) {
            Column(Modifier.fillMaxSize()) {
                BelkaTv(d, zakladka, zakladkiFr, onFokus = { zakladka = it }, wBelce = { wBelce = it })
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    when {
                        d.laduje && d.artykuly.isEmpty() -> KomunikatTv("Wczytywanie…", null) {}
                        d.blad -> KomunikatTv("Nie udało się pobrać danych z tvml.pl. Sprawdź połączenie z internetem.", "Spróbuj ponownie") {
                            zakres.launch { d.odswiez(wymus = true) }
                        }
                        else -> key(zakladka) {
                            when (zakladka) {
                                0 -> StartTv(d, otworz, doZakladki, pierwszy)
                                1 -> FilmyTv(d, otworz)
                                2 -> WiadomosciTv(d, otworz)
                                else -> PogodaTv(d, otworz)
                            }
                        }
                    }
                }
            }
            warstwy.forEachIndexed { i, w ->
                key(i, w) {
                    // fokus nie ucieka z najwyższej nakładki do tego, co pod nią, a do niższych nakładek nie wchodzi
                    // (inaczej niższa nakładka, np. film pod oknem z kodem QR, nie puszczała fokusu do okna)
                    val gorna = i == warstwy.lastIndex
                    Box(
                        Modifier.fillMaxSize().focusProperties {
                            if (gorna) onExit = { cancelFocusChange() } else onEnter = { cancelFocusChange() }
                        }.focusGroup(),
                    ) {
                        when (w) {
                            is WarstwaTv.Tekst -> ArtykulTv(w.artykul, d, otworz)
                            is WarstwaTv.FilmYt -> FilmTv(w.film, otworz)
                            is WarstwaTv.Plik -> OdtwarzaczTv(w.adres, w.tytul, zamknij)
                            is WarstwaTv.Qr -> OknoQrTv(w, zamknij)
                        }
                    }
                }
            }
        }
    }
}

// region Elementy wspólne

@Composable
private fun T(
    tekst: String, rozmiar: TextUnit, waga: FontWeight = FontWeight.Normal, kolor: Color = LocalBarwy.current.tekst,
    modifier: Modifier = Modifier, linie: Int = Int.MAX_VALUE, wiersz: TextUnit = TextUnit.Unspecified,
    odstep: TextUnit = TextUnit.Unspecified, kursywa: Boolean = false,
) {
    Text(
        tekst, modifier,
        style = TextStyle(
            fontFamily = KrojNaglowkow, fontSize = rozmiar, fontWeight = waga, color = kolor, lineHeight = wiersz,
            letterSpacing = odstep, fontStyle = if (kursywa) FontStyle.Italic else FontStyle.Normal,
        ),
        maxLines = linie, overflow = TextOverflow.Ellipsis,
    )
}

/**
 * Element do wybrania pilotem: biała ramka (rysuje [tresc] według stanu fokusu), powiększenie i przesunięcie nad sąsiadów.
 * OK na pilocie (DPAD_CENTER, Enter) to kliknięcie.
 */
@Composable
private fun Fokusowalny(
    onClick: () -> Unit, modifier: Modifier = Modifier, skala: Float = 1.1f,
    fr: FocusRequester = remember { FocusRequester() }, tresc: @Composable (Boolean) -> Unit,
) {
    val ostatni = LocalOstatni.current
    val zrodlo = remember { MutableInteractionSource() }
    val fokus by zrodlo.collectIsFocusedAsState()
    val s by animateFloatAsState(if (fokus) skala else 1f, tween(160), label = "fokus")
    Box(
        modifier.zIndex(if (fokus) 1f else 0f).graphicsLayer { scaleX = s; scaleY = s }
            .focusRequester(fr)
            .clickable(interactionSource = zrodlo, indication = null) { ostatni.value = fr; onClick() },
    ) { tresc(fokus) }
}

@Composable
private fun PrzyciskTv(etykieta: String, onClick: () -> Unit, modifier: Modifier = Modifier, odtworz: Boolean = false, fr: FocusRequester = remember { FocusRequester() }) {
    Fokusowalny(onClick, modifier, skala = 1.06f, fr = fr) { f ->
        Row(
            Modifier.background(if (f) Color.White else Color.White.copy(alpha = 0.14f), CircleShape).padding(horizontal = 22.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (odtworz) {
                IkonaOdtworz(if (f) CIEMNY_TEKST else Color.White, 15.dp)
                Spacer(Modifier.width(10.dp))
            }
            T(etykieta, 16.sp, FontWeight.Bold, if (f) CIEMNY_TEKST else Color.White)
        }
    }
}

@Composable
private fun IkonaOdtworz(kolor: Color, rozmiar: Dp) {
    Canvas(Modifier.size(rozmiar)) {
        val p = Path().apply {
            moveTo(size.width * 0.15f, 0f)
            lineTo(size.width, size.height / 2)
            lineTo(size.width * 0.15f, size.height)
            close()
        }
        drawPath(p, kolor)
    }
}

/** Obrazek z sieci; [zapas], gdy pierwszy adres nie istnieje (np. miniatura YouTube w wysokiej rozdzielczości). */
@Composable
private fun ObrazTv(adres: String?, modifier: Modifier, zapas: String? = null, skala: ContentScale = ContentScale.Crop) {
    val blad = zapas?.let { rememberAsyncImagePainter(it) }
    AsyncImage(adres, null, modifier, error = blad, contentScale = skala)
}

private fun miniaturaYt(id: String) = "https://i.ytimg.com/vi/$id/maxresdefault.jpg"

@Composable
private fun KartaTv(
    obraz: String?, tytul: String, podpis: String, onClick: () -> Unit, szer: Dp = 200.dp, nadpis: String? = null,
    linie: Int = 2, znaczek: String? = null, zapas: String? = null, odtworz: Boolean = false, fr: FocusRequester = remember { FocusRequester() },
) {
    val b = LocalBarwy.current
    val ksztalt = RoundedCornerShape(6.dp)
    Fokusowalny(onClick, Modifier.width(szer), fr = fr) { f ->
        Column {
            Box(
                Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(ksztalt).background(b.karta)
                    .then(if (f) Modifier.border(2.5.dp, Color.White, ksztalt) else Modifier),
            ) {
                ObrazTv(obraz, Modifier.fillMaxSize(), zapas)
                if (odtworz) {
                    Box(
                        Modifier.align(Alignment.BottomStart).padding(8.dp).size(26.dp).background(Color.Black.copy(alpha = 0.62f), CircleShape),
                        contentAlignment = Alignment.Center,
                    ) { IkonaOdtworz(Color.White, 10.dp) }
                }
                znaczek?.let {
                    T(
                        it.uppercase(), 10.sp, FontWeight.Bold, CIEMNY_TEKST,
                        Modifier.align(Alignment.TopStart).padding(8.dp).background(ZLOTO, RoundedCornerShape(3.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
                        odstep = 0.06.em,
                    )
                }
            }
            Spacer(Modifier.height(8.dp))
            nadpis?.takeIf { it.isNotBlank() }?.let {
                T(it.uppercase(), 11.sp, FontWeight.Bold, ZLOTO, odstep = 0.06.em, linie = 1)
                Spacer(Modifier.height(3.dp))
            }
            T(tytul, 14.sp, FontWeight.SemiBold, if (f) Color.White else b.tekst, linie = linie, wiersz = 19.sp)
            if (podpis.isNotEmpty()) {
                Spacer(Modifier.height(4.dp))
                T(podpis, 12.sp, kolor = b.slaby, linie = 1)
            }
        }
    }
}

/** Rząd kart z nagłówkiem; po powrocie do rzędu fokus wraca na ostatnio wybraną kartę. */
@Composable
private fun RzadTv(tytul: String, podtytul: String? = null, tresc: LazyListScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().padding(top = 16.dp)) {
        Row(Modifier.padding(horizontal = MARGINES), verticalAlignment = Alignment.Bottom) {
            T(tytul, 19.sp, FontWeight.Bold)
            podtytul?.let {
                Spacer(Modifier.width(10.dp))
                T(it, 14.sp, kolor = LocalBarwy.current.slaby, modifier = Modifier.padding(bottom = 2.dp))
            }
        }
        LazyRow(
            Modifier.fillMaxWidth().focusRestorer(),
            contentPadding = PaddingValues(horizontal = MARGINES, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(20.dp),
            verticalAlignment = Alignment.Top,
            content = tresc,
        )
    }
}

@Composable
private fun KomunikatTv(tekst: String, przycisk: String?, akcja: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(MARGINES), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        T(tekst, 20.sp, FontWeight.SemiBold, modifier = Modifier.widthIn(max = 560.dp))
        if (przycisk != null) {
            Spacer(Modifier.height(24.dp))
            val fr = remember { FocusRequester() }
            PrzyciskTv(przycisk, akcja, fr = fr)
            LaunchedEffect(Unit) { delay(100); runCatching { fr.requestFocus() } }
        }
    }
}

private fun otworzYouTube(k: Context, id: String): Boolean {
    val adres = "https://www.youtube.com/watch?v=$id".toUri()
    // najpierw aplikacja YouTube na telewizor, potem cokolwiek, co otwiera takie linki
    for (pakiet in listOf("com.google.android.youtube.tv", null)) {
        val i = Intent(Intent.ACTION_VIEW, adres).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (pakiet != null) i.setPackage(pakiet)
        if (runCatching { k.startActivity(i) }.isSuccess) return true
    }
    return false
}

/** TVML 2.17: film z plikiem na tvml.pl od razu w naszym odtwarzaczu; bez pliku — ekran filmu z „Odtwórz w YouTube”. */
private fun warstwaFilmu(f: Film): WarstwaTv = f.plik?.let { WarstwaTv.Plik(it, f.tytul) } ?: WarstwaTv.FilmYt(f)

private fun qrFilmu(f: Film) = WarstwaTv.Qr(
    "Obejrzyj na telefonie", f.tytul, "https://www.youtube.com/watch?v=${f.id}",
    "Zeskanuj kod aparatem w telefonie. Film otworzy się w aplikacji YouTube albo w przeglądarce.",
)

/** „Pogoda dla Leszna i powiatu leszczyńskiego: prognoza na poniedziałek, 21 grudnia 2026” → „Prognoza na poniedziałek, 21 grudnia 2026”. */
private fun tytulPrognozy(n: SzczegolyPogody.Nagranie): String =
    n.tytul.substringAfter(": ", n.tytul).trim().replaceFirstChar { it.uppercase() }.ifEmpty { "Prognoza pogody" }

private fun dataPrognozy(n: SzczegolyPogody.Nagranie): String =
    runCatching { Daty.dzienMiesiaca(LocalDate.parse(n.data.take(10))) }.getOrDefault("")

// endregion

// region Belka

@Composable
private fun BelkaTv(d: DaneTv, zakladka: Int, fr: List<FocusRequester>, onFokus: (Int) -> Unit, wBelce: (Boolean) -> Unit) {
    val b = LocalBarwy.current
    var teraz by remember { mutableStateOf(ZonedDateTime.now(Daty.strefa)) }
    LaunchedEffect(Unit) {
        while (true) {
            teraz = ZonedDateTime.now(Daty.strefa)
            delay((60 - teraz.second) * 1_000L + 200)
        }
    }
    Box(Modifier.fillMaxWidth().height(76.dp).padding(horizontal = MARGINES)) {
        Image(painterResource(R.drawable.logo_noc), "TVML", Modifier.align(Alignment.CenterStart).height(34.dp))
        Row(
            Modifier.align(Alignment.Center).onFocusChanged { wBelce(it.hasFocus) }.focusRestorer(fr[zakladka]),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            ZAKLADKI.forEachIndexed { i, nazwa ->
                val zrodlo = remember { MutableInteractionSource() }
                val f by zrodlo.collectIsFocusedAsState()
                val wybrana = i == zakladka
                Column(
                    Modifier.focusRequester(fr[i]).onFocusChanged { if (it.isFocused) onFokus(i) }
                        .clickable(interactionSource = zrodlo, indication = null) { onFokus(i) }
                        .background(if (f) Color.White else Color.Transparent, CircleShape)
                        .padding(horizontal = 18.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    T(nazwa, 17.sp, FontWeight.SemiBold, if (f) CIEMNY_TEKST else if (wybrana) Color.White else b.slaby)
                    Box(Modifier.padding(top = 4.dp).width(22.dp).height(3.dp).background(if (wybrana && !f) ZLOTO else Color.Transparent, CircleShape))
                }
            }
        }
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically) {
            d.pogoda?.let { p ->
                IkonaPogodyStrony(p.ikona, !p.dzien, 30.dp, opis = p.opis, temp = p.temperatura)
                Spacer(Modifier.width(8.dp))
                T(Pogoda.stopnie(p.temperatura), 17.sp, FontWeight.Bold, Color.White)
                T("  ·  ", 17.sp, kolor = b.slaby)
            }
            T("${teraz.hour}:${"%02d".format(teraz.minute)}", 17.sp, FontWeight.SemiBold, Color.White)
        }
    }
}

// endregion

// region Start

@Composable
private fun StartTv(d: DaneTv, otworz: (WarstwaTv) -> Unit, doZakladki: (Int) -> Unit, pierwszy: FocusRequester) {
    val tydzien = d.tydzien
    val naZywo = d.naZywo
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 48.dp)) {
        item("gora") {
            when {
                naZywo != null -> GoraNaZywo(naZywo, otworz, pierwszy)
                tydzien.isNotEmpty() -> GoraTygodnia(tydzien.first(), otworz, doZakladki, pierwszy)
                d.filmy.isNotEmpty() -> GoraFilmu(d.filmy.first(), otworz, pierwszy)
            }
        }
        if (naZywo != null && tydzien.isNotEmpty()) {
            item("tydzien") { RzadTv("Tydzień w regionie") { kartyTygodnia(tydzien, otworz) } }
        }
        val prognozy = d.prognozy
        if (prognozy.isNotEmpty()) {
            item("prognozy") { RzadTv("Prognoza pogody", "Kasia, meteorolog TVML") { kartyPrognoz(prognozy, otworz) } }
        }
        if (d.filmy.isNotEmpty()) {
            item("filmy") {
                RzadTv("Najnowsze filmy") {
                    items(d.filmy.take(15), key = { it.id }) { f ->
                        KartaTv(miniaturaYt(f.id), f.tytul, f.kiedy, { otworz(warstwaFilmu(f)) }, zapas = f.obraz, odtworz = true)
                    }
                }
            }
        }
        if (d.artykuly.isNotEmpty()) {
            item("wiadomosci") {
                RzadTv("Wiadomości") {
                    items(d.artykuly.take(15), key = { it.id }) { a -> KartaArtykulu(a, otworz) }
                }
            }
        }
        d.pogoda?.let { p -> item("pogoda") { RzadPogody(d, p, otworz, doZakladki) } }
    }
}

private fun LazyListScope.kartyTygodnia(lista: List<OdcinekTygodnia>, otworz: (WarstwaTv) -> Unit) {
    itemsIndexed(lista, key = { _, o -> o.id }) { i, o ->
        KartaTv(
            // rząd nazywa się „Tydzień w regionie”, a tytuł odcinka z serwera zawiera już daty: na karcie same daty
            o.plakat, o.daty.ifEmpty { o.tytulWJezyku }, "", { otworz(WarstwaTv.Plik(o.url, o.tytulWJezyku)) },
            znaczek = if (i == 0) "Najnowszy" else null, odtworz = true,
        )
    }
}

private fun LazyListScope.kartyPrognoz(lista: List<SzczegolyPogody.Nagranie>, otworz: (WarstwaTv) -> Unit) {
    items(lista, key = { it.id.ifEmpty { it.plik.orEmpty() } }) { n ->
        KartaTv(n.miniatura, tytulPrognozy(n), dataPrognozy(n), { n.plik?.let { otworz(WarstwaTv.Plik(it, tytulPrognozy(n))) } }, odtworz = true)
    }
}

@Composable
private fun KartaArtykulu(a: Artykul, otworz: (WarstwaTv) -> Unit, szer: Dp = 200.dp) {
    KartaTv(a.miniatura(640), a.tytul, a.kiedy, { otworz(WarstwaTv.Tekst(a)) }, szer = szer, nadpis = a.kategoria, linie = 3)
}

/** Górna część Startu: najnowszy „Tydzień w regionie” (Karol 22.12: „prognozy pogody mamy filmy tez i podsumowanie tygodnia - mozna to wyroznic”). */
@Composable
private fun GoraTygodnia(o: OdcinekTygodnia, otworz: (WarstwaTv) -> Unit, doZakladki: (Int) -> Unit, pierwszy: FocusRequester) {
    val b = LocalBarwy.current
    Row(Modifier.fillMaxWidth().height(300.dp).padding(start = MARGINES, end = MARGINES, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 32.dp)) {
            T("TYDZIEŃ W REGIONIE · NAJNOWSZY ODCINEK", 12.sp, FontWeight.Bold, b.link, odstep = 0.08.em)
            Spacer(Modifier.height(12.dp))
            T("Tydzień w regionie" + o.daty.takeIf { it.isNotEmpty() }?.let { "\n$it" }.orEmpty(), 30.sp, FontWeight.ExtraBold, Color.White, wiersz = 37.sp, linie = 3)
            Spacer(Modifier.height(12.dp))
            T("Najważniejsze sprawy tygodnia z Leszna i powiatu w jednym filmie.", 15.sp, kolor = b.slaby, wiersz = 22.sp)
            Spacer(Modifier.height(22.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PrzyciskTv("Odtwórz", { otworz(WarstwaTv.Plik(o.url, o.tytulWJezyku)) }, odtworz = true, fr = pierwszy)
                PrzyciskTv("Poprzednie odcinki", { doZakladki(1) })
            }
        }
        ObrazTv(o.plakat, Modifier.width(460.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp)).background(b.karta))
    }
}

@Composable
private fun GoraFilmu(f: Film, otworz: (WarstwaTv) -> Unit, pierwszy: FocusRequester) {
    val b = LocalBarwy.current
    Row(Modifier.fillMaxWidth().height(300.dp).padding(start = MARGINES, end = MARGINES, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).padding(end = 32.dp)) {
            T("NAJNOWSZY FILM", 12.sp, FontWeight.Bold, b.link, odstep = 0.08.em)
            Spacer(Modifier.height(12.dp))
            T(f.tytul, 28.sp, FontWeight.ExtraBold, Color.White, wiersz = 35.sp, linie = 4)
            Spacer(Modifier.height(10.dp))
            T(f.kiedy, 15.sp, kolor = b.slaby)
            Spacer(Modifier.height(22.dp))
            PrzyciskTv("Obejrzyj", { otworz(warstwaFilmu(f)) }, odtworz = true, fr = pierwszy)
        }
        ObrazTv(miniaturaYt(f.id), Modifier.width(460.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp)).background(b.karta), f.obraz)
    }
}

/**
 * Transmisja „Stream FB” trwa: telewizory nie odtwarzają Facebooka (Apple wyłączył Facebook Watch w 2022, na Androidzie
 * TV też nie ma aplikacji), więc kod QR prowadzi do transmisji w telefonie.
 */
@Composable
private fun GoraNaZywo(l: ProgramNaZywo, otworz: (WarstwaTv) -> Unit, pierwszy: FocusRequester) {
    val b = LocalBarwy.current
    val qr = remember(l.adres) { KodQr.obraz(l.adres) }
    Box(
        Modifier.fillMaxWidth().height(300.dp).padding(start = MARGINES, end = MARGINES, top = 6.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(Brush.horizontalGradient(listOf(Color(0xFF3A0E12), b.karta)))
            .border(1.dp, ProgramyNaZywo.CZERWIEN.copy(alpha = 0.5f), RoundedCornerShape(14.dp)),
    ) {
        Row(Modifier.fillMaxSize().padding(horizontal = 36.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).padding(end = 32.dp)) {
                Row(
                    Modifier.background(ProgramyNaZywo.CZERWIEN, RoundedCornerShape(4.dp)).padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(Modifier.size(8.dp).background(Color.White, CircleShape))
                    Spacer(Modifier.width(8.dp))
                    T("NA ŻYWO", 13.sp, FontWeight.ExtraBold, Color.White, odstep = 0.08.em)
                }
                Spacer(Modifier.height(14.dp))
                T(l.tytul.ifEmpty { "Transmisja TVML" }, 32.sp, FontWeight.ExtraBold, Color.White, wiersz = 39.sp, linie = 3)
                Spacer(Modifier.height(12.dp))
                T("Transmisja trwa teraz na Facebooku TVML. Zeskanuj kod telefonem, żeby oglądać.", 15.sp, kolor = b.slaby, wiersz = 22.sp)
                Spacer(Modifier.height(20.dp))
                PrzyciskTv("Na telefonie", {
                    otworz(WarstwaTv.Qr("Oglądaj na telefonie", l.tytul, l.adres, "Zeskanuj kod aparatem w telefonie. Transmisja otworzy się na Facebooku TVML."))
                }, fr = pierwszy)
            }
            if (qr != null) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.size(176.dp).background(Color.White, RoundedCornerShape(10.dp)).padding(10.dp)) {
                        Image(qr, "Kod QR transmisji", Modifier.fillMaxSize(), filterQuality = FilterQuality.None)
                    }
                    Spacer(Modifier.height(8.dp))
                    T("Facebook · TVML", 13.sp, kolor = b.slaby)
                }
            }
        }
    }
}

@Composable
private fun RzadPogody(d: DaneTv, p: Pogoda, otworz: (WarstwaTv) -> Unit, doZakladki: (Int) -> Unit) {
    val b = LocalBarwy.current
    val ostrzezenie = d.szczegoly?.ostrzezenia?.firstOrNull()
    val prognoza = d.prognozy.firstOrNull()
    RzadTv("Pogoda w Lesznie") {
        item("teraz") {
            KartaPogodyTv({ doZakladki(3) }, Modifier.width(250.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IkonaPogodyStrony(p.ikona, !p.dzien, 56.dp, opis = p.opis, temp = p.temperatura)
                    Spacer(Modifier.width(10.dp))
                    T(Pogoda.stopnie(p.temperatura), 38.sp, FontWeight.ExtraBold, Color.White)
                }
                Spacer(Modifier.height(8.dp))
                T(p.opis, 17.sp, FontWeight.Bold, linie = 1)
                Spacer(Modifier.height(4.dp))
                T(opisWarunkow(p), 13.sp, kolor = b.slaby, linie = 2, wiersz = 18.sp)
            }
        }
        if (prognoza != null) {
            item("kasia") {
                KartaTv(
                    prognoza.miniatura, "Prognoza Kasi · wideo", tytulPrognozy(prognoza).replaceFirstChar { it.lowercase() },
                    { prognoza.plik?.let { otworz(WarstwaTv.Plik(it, tytulPrognozy(prognoza))) } }, odtworz = true,
                )
            }
        }
        if (ostrzezenie != null) {
            item("imgw") { KartaOstrzezenia(ostrzezenie, Modifier.width(250.dp)) { doZakladki(3) } }
        }
        val godziny = godzinyTv(d, p).take(6)
        if (godziny.isNotEmpty()) {
            item("godziny") {
                KartaPogodyTv({ doZakladki(3) }) {
                    T("Najbliższe godziny", 15.sp, FontWeight.Bold)
                    Spacer(Modifier.height(10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) { godziny.forEach { KolumnaGodziny(it) } }
                }
            }
        }
    }
}

// endregion

// region Pogoda

private class GodzinaTv(val etykieta: String, val stan: String, val noc: Boolean, val temp: Double?, val opad: Int?)

private fun minuty(hhmm: String): Int? = hhmm.trim().split(':').takeIf { it.size >= 2 }?.let { (h, m) ->
    val a = h.toIntOrNull() ?: return null
    val b = m.take(2).toIntOrNull() ?: return null
    a * 60 + b
}

/** Najbliższe godziny: z weather/details (48 godzin), a bez niego z godzinowej prognozy weather. */
private fun godzinyTv(d: DaneTv, p: Pogoda): List<GodzinaTv> {
    val wschod = minuty(p.wschod) ?: (7 * 60 + 30)
    val zachod = minuty(p.zachod) ?: (16 * 60)
    fun noc(min: Int) = min < wschod || min >= zachod
    val teraz = ZonedDateTime.now(Daty.strefa).truncatedTo(ChronoUnit.HOURS)
    val szcz = d.szczegoly?.godziny.orEmpty().filter { it.czas != null && !it.czas.isBefore(teraz) }.take(8)
    if (szcz.isNotEmpty()) {
        return szcz.mapIndexed { i, g ->
            val c = g.czas!!
            GodzinaTv(if (i == 0) "Teraz" else "${c.hour}:00", g.stan, noc(c.hour * 60 + 30), g.temp, g.szansaOpadu)
        }
    }
    return p.godziny.take(8).mapIndexed { i, g ->
        val m = minuty(g.czas.substringAfter('T').take(5)) ?: 12 * 60
        GodzinaTv(if (i == 0) "Teraz" else "${m / 60}:00", g.ikona, noc(m + 30), g.temp, g.opad)
    }
}

private fun opisWarunkow(p: Pogoda): String = listOfNotNull(
    p.odczuwalna?.let { "Odczuwalna ${Pogoda.stopnie(it)}" },
    p.wiatr?.let { "wiatr ${Math.round(it)} km/h" },
).joinToString(" · ")

@Composable
private fun KolumnaGodziny(g: GodzinaTv) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.width(44.dp)) {
        T(g.etykieta, 13.sp, kolor = LocalBarwy.current.slaby, linie = 1)
        Spacer(Modifier.height(6.dp))
        IkonaPogodyStrony(g.stan.ifEmpty { "cloudy" }, g.noc, 32.dp, temp = g.temp)
        Spacer(Modifier.height(6.dp))
        T(Pogoda.stopnie(g.temp), 15.sp, FontWeight.Bold, Color.White, linie = 1)
        val o = g.opad ?: 0
        T(if (o > 0) "$o%" else " ", 12.sp, FontWeight.SemiBold, OPAD, linie = 1)
    }
}

@Composable
private fun KartaPogodyTv(onClick: () -> Unit, modifier: Modifier = Modifier, tresc: @Composable () -> Unit) {
    val b = LocalBarwy.current
    val ksztalt = RoundedCornerShape(12.dp)
    Fokusowalny(onClick, modifier, skala = 1.05f) { f ->
        Column(
            Modifier.height(168.dp).clip(ksztalt).background(b.karta).border(if (f) 2.5.dp else 1.dp, if (f) Color.White else b.ramka, ksztalt)
                .padding(horizontal = 18.dp, vertical = 16.dp),
        ) { tresc() }
    }
}

@Composable
private fun KartaOstrzezenia(o: SzczegolyPogody.Ostrzezenie, modifier: Modifier = Modifier, wRzedzie: Boolean = true, onClick: () -> Unit) {
    val ksztalt = RoundedCornerShape(12.dp)
    val napis = if (o.kolor.luminance() > 0.4f) CIEMNY_TEKST else Color.White
    Fokusowalny(onClick, modifier, skala = 1.05f) { f ->
        Column(
            // w rzędzie Startu ta sama wysokość co sąsiednie karty, w kolumnie Pogody tyle, ile treści
            Modifier.then(if (wRzedzie) Modifier.height(168.dp) else Modifier).fillMaxWidth().clip(ksztalt).background(o.kolor)
                .then(if (f) Modifier.border(2.5.dp, Color.White, ksztalt) else Modifier)
                .padding(horizontal = 18.dp, vertical = 16.dp),
        ) {
            T("⚠  IMGW · ${o.stopien}. stopień", 14.sp, FontWeight.Bold, napis)
            Spacer(Modifier.height(8.dp))
            T(o.zdarzenie, 22.sp, FontWeight.ExtraBold, napis, linie = 2, wiersz = 27.sp)
            Spacer(Modifier.height(6.dp))
            T(listOfNotNull(o.doKiedy?.let { "do " + kiedyDo(it) }, "Leszno i powiat leszczyński").joinToString(" · "), 13.sp, kolor = napis, linie = 2, wiersz = 18.sp)
        }
    }
}

private fun kiedyDo(t: ZonedDateTime): String {
    val dzis = LocalDate.now(Daty.strefa)
    val godz = "${t.hour}:${"%02d".format(t.minute)}"
    return when (t.toLocalDate()) {
        dzis -> godz
        dzis.plusDays(1) -> "jutra, $godz"
        else -> "${Daty.dzienMiesiaca(t.toLocalDate())}, $godz"
    }
}

@Composable
private fun PogodaTv(d: DaneTv, otworz: (WarstwaTv) -> Unit) {
    val b = LocalBarwy.current
    val p = d.pogoda
    if (p == null) {
        KomunikatTv("Pogoda jeszcze się wczytuje.", null) {}
        return
    }
    val prognoza = d.prognozy.firstOrNull()
    val ostrzezenia = d.szczegoly?.ostrzezenia.orEmpty()
    Row(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = MARGINES, end = MARGINES, top = 8.dp, bottom = 32.dp),
        horizontalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Fokusowalny({}, skala = 1.03f) { f ->
                val ksztalt = RoundedCornerShape(16.dp)
                Column(
                    Modifier.fillMaxWidth().clip(ksztalt).background(b.karta).border(if (f) 2.5.dp else 1.dp, if (f) Color.White else b.ramka, ksztalt)
                        .padding(22.dp),
                ) {
                    T("Leszno · teraz", 14.sp, FontWeight.Bold, b.link)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IkonaRuchoma(p.ikona, !p.dzien, 96.dp, opis = p.opis, temp = p.temperatura)
                        Spacer(Modifier.width(14.dp))
                        Column {
                            T(Pogoda.stopnie(p.temperatura), 52.sp, FontWeight.ExtraBold, Color.White)
                            T(p.opis, 20.sp, FontWeight.Bold)
                        }
                    }
                    T(
                        listOfNotNull(
                            opisWarunkow(p).ifEmpty { null },
                            p.wilgotnosc?.let { "wilgotność ${Math.round(it)}%" },
                        ).joinToString(" · "),
                        14.sp, kolor = b.slaby,
                    )
                    if (p.wschod.isNotEmpty() || p.zachod.isNotEmpty()) {
                        Spacer(Modifier.height(4.dp))
                        T("Wschód słońca ${p.wschod} · zachód ${p.zachod}", 14.sp, kolor = b.slaby)
                    }
                }
            }
            ostrzezenia.take(2).forEach { o -> KartaOstrzezenia(o, Modifier.fillMaxWidth(), wRzedzie = false) {} }
            if (prognoza != null) {
                Fokusowalny({ prognoza.plik?.let { otworz(WarstwaTv.Plik(it, tytulPrognozy(prognoza))) } }, skala = 1.03f) { f ->
                    val ksztalt = RoundedCornerShape(16.dp)
                    Row(
                        Modifier.fillMaxWidth().clip(ksztalt).background(b.karta).border(if (f) 2.5.dp else 1.dp, if (f) Color.White else b.ramka, ksztalt)
                            .padding(14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.width(176.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(8.dp))) {
                            ObrazTv(prognoza.miniatura, Modifier.fillMaxSize())
                            Box(
                                Modifier.align(Alignment.Center).size(40.dp).background(Color.Black.copy(alpha = 0.6f), CircleShape),
                                contentAlignment = Alignment.Center,
                            ) { IkonaOdtworz(Color.White, 15.dp) }
                        }
                        Spacer(Modifier.width(16.dp))
                        Column(Modifier.weight(1f)) {
                            T("PROGNOZA KASI · WIDEO", 11.sp, FontWeight.Bold, ZLOTO, odstep = 0.06.em)
                            Spacer(Modifier.height(4.dp))
                            T(tytulPrognozy(prognoza), 16.sp, FontWeight.Bold, Color.White, linie = 2, wiersz = 21.sp)
                            if (prognoza.notka.isNotBlank()) {
                                Spacer(Modifier.height(4.dp))
                                T(prognoza.notka, 13.sp, kolor = b.slaby, linie = 3, wiersz = 18.sp)
                            }
                        }
                    }
                }
            }
        }
        Column(Modifier.width(470.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val godziny = godzinyTv(d, p)
            if (godziny.isNotEmpty()) {
                KartaStala("Najbliższe godziny") {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { godziny.forEach { KolumnaGodziny(it) } }
                }
            }
            if (p.dni.isNotEmpty()) {
                KartaStala("Następne dni") {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        p.dni.take(7).forEach { dz ->
                            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.width(56.dp)) {
                                T(dz.nazwa, 13.sp, FontWeight.Bold, linie = 1)
                                Spacer(Modifier.height(6.dp))
                                IkonaPogodyStrony(dz.ikona.ifEmpty { "cloudy" }, false, 34.dp, opis = dz.opis, temp = dz.max)
                                Spacer(Modifier.height(6.dp))
                                T(dz.max?.let { "${Math.round(it)}°" } ?: "–", 15.sp, FontWeight.Bold, Color.White)
                                T(dz.min?.let { "${Math.round(it)}°" } ?: "", 13.sp, kolor = b.slaby)
                                T(if (dz.opad > 0) "${dz.opad}%" else " ", 12.sp, FontWeight.SemiBold, OPAD)
                            }
                        }
                    }
                }
            }
            T("Dane: TVML Meteo i IMGW-PIB. Więcej (mapa gmin, stacje) na tvml.pl/pogoda i w aplikacji na telefon.", 12.sp, kolor = b.slaby, wiersz = 17.sp)
        }
    }
}

@Composable
private fun KartaStala(tytul: String, tresc: @Composable () -> Unit) {
    val b = LocalBarwy.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(16.dp)).padding(18.dp)) {
        T(tytul, 15.sp, FontWeight.Bold)
        Spacer(Modifier.height(12.dp))
        tresc()
    }
}

// endregion

// region Filmy i Wiadomości

@Composable
private fun FilmyTv(d: DaneTv, otworz: (WarstwaTv) -> Unit) {
    val b = LocalBarwy.current
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 48.dp)) {
        if (d.tydzien.isNotEmpty()) item("tydzien") { RzadTv("Tydzień w regionie") { kartyTygodnia(d.tydzien, otworz) } }
        if (d.prognozy.isNotEmpty()) item("prognozy") { RzadTv("Prognozy pogody", "Kasia, meteorolog TVML") { kartyPrognoz(d.prognozy, otworz) } }
        if (d.filmy.isNotEmpty()) {
            item("naglowek") {
                Row(Modifier.padding(start = MARGINES, top = 16.dp), verticalAlignment = Alignment.Bottom) {
                    T("Filmy TVML", 19.sp, FontWeight.Bold)
                    Spacer(Modifier.width(10.dp))
                    T("w aplikacji YouTube", 14.sp, kolor = b.slaby, modifier = Modifier.padding(bottom = 2.dp))
                }
            }
            items(d.filmy.chunked(4), key = { r -> "f" + r.first().id }) { rzad ->
                Row(Modifier.padding(horizontal = MARGINES, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                    rzad.forEach { f -> KartaTv(miniaturaYt(f.id), f.tytul, f.kiedy, { otworz(warstwaFilmu(f)) }, szer = 198.dp, zapas = f.obraz, odtworz = true) }
                }
            }
        }
    }
}

@Composable
private fun WiadomosciTv(d: DaneTv, otworz: (WarstwaTv) -> Unit) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = 4.dp, bottom = 48.dp)) {
        items(d.artykuly.chunked(4), key = { r -> "a" + r.first().id }) { rzad ->
            Row(Modifier.padding(horizontal = MARGINES, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                rzad.forEach { a -> KartaArtykulu(a, otworz, szer = 198.dp) }
            }
        }
    }
}

// endregion

// region Film YouTube i okno QR

@Composable
private fun FilmTv(f: Film, otworz: (WarstwaTv) -> Unit) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val fr = remember { FocusRequester() }
    LaunchedEffect(f.id) { delay(80); runCatching { fr.requestFocus() } }
    Box(Modifier.fillMaxSize().background(b.tlo)) {
        ObrazTv(miniaturaYt(f.id), Modifier.fillMaxSize(), f.obraz)
        Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to b.tlo, 0.55f to b.tlo.copy(alpha = 0.75f), 1f to Color.Transparent)))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to b.tlo)))
        Column(Modifier.align(Alignment.BottomStart).padding(start = MARGINES, bottom = 56.dp).width(560.dp)) {
            T("FILM TVML", 13.sp, FontWeight.Bold, ZLOTO, odstep = 0.08.em)
            Spacer(Modifier.height(10.dp))
            T(f.tytul, 34.sp, FontWeight.ExtraBold, Color.White, linie = 4, wiersz = 42.sp)
            Spacer(Modifier.height(8.dp))
            T(f.kiedy, 15.sp, kolor = b.slaby)
            Spacer(Modifier.height(24.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PrzyciskTv("Odtwórz w YouTube", { if (!otworzYouTube(kontekst, f.id)) otworz(qrFilmu(f)) }, odtworz = true, fr = fr)
                PrzyciskTv("Na telefonie", { otworz(qrFilmu(f)) })
            }
            Spacer(Modifier.height(14.dp))
            T("Film otworzy się w aplikacji YouTube na telewizorze.", 13.sp, kolor = b.slaby)
        }
    }
}

@Composable
private fun OknoQrTv(w: WarstwaTv.Qr, zamknij: () -> Unit) {
    val b = LocalBarwy.current
    val qr = remember(w.adres) { KodQr.obraz(w.adres) }
    val fr = remember { FocusRequester() }
    LaunchedEffect(w) { delay(80); runCatching { fr.requestFocus() } }
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.72f)), contentAlignment = Alignment.Center) {
        Row(
            Modifier.width(640.dp).clip(RoundedCornerShape(16.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(16.dp)).padding(28.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(180.dp).background(Color.White, RoundedCornerShape(8.dp)).padding(10.dp)) {
                if (qr != null) Image(qr, "Kod QR", Modifier.fillMaxSize(), filterQuality = FilterQuality.None)
            }
            Spacer(Modifier.width(28.dp))
            Column(Modifier.weight(1f)) {
                T(w.tytul, 26.sp, FontWeight.ExtraBold, Color.White)
                if (w.podtytul.isNotBlank()) {
                    Spacer(Modifier.height(8.dp))
                    T(w.podtytul, 15.sp, kolor = b.slaby, linie = 2, wiersz = 21.sp)
                }
                Spacer(Modifier.height(12.dp))
                T(w.opis, 15.sp, wiersz = 22.sp)
                Spacer(Modifier.height(18.dp))
                PrzyciskTv("Zamknij", zamknij, fr = fr)
            }
        }
    }
}

// endregion

// region Artykuł

@Composable
private fun ArtykulTv(a0: Artykul, d: DaneTv, otworz: (WarstwaTv) -> Unit) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    var a by remember(a0.id) { mutableStateOf(a0) }
    var pelny by remember(a0.id) { mutableStateOf(false) }
    LaunchedEffect(a0.id) {
        d.artykul(a0.id)?.let { a = it }
        pelny = true
    }
    val bloki = remember(a, pelny) { blokiArtykulu(a) }
    val stan = rememberLazyListState()
    val czytnik = remember { FocusRequester() }
    val przycisk = remember { FocusRequester() }
    val zakres = rememberCoroutineScope()
    var wysokosc by remember { mutableIntStateOf(1000) }
    var czyta by remember { mutableStateOf(false) }
    LaunchedEffect(a0.id) { delay(80); runCatching { przycisk.requestFocus() } }
    val mowi = Lektor.mowi && Lektor.artykul == a.id

    Box(Modifier.fillMaxSize().background(b.tlo)) {
        LazyColumn(
            state = stan,
            modifier = Modifier.fillMaxSize().onSizeChanged { wysokosc = it.height }
                .onFocusChanged { czyta = it.isFocused }
                .focusRequester(czytnik).focusable()
                .onKeyEvent { e ->
                    if (e.type != KeyEventType.KeyDown) return@onKeyEvent false
                    when (e.key) {
                        Key.DirectionDown -> { zakres.launch { stan.animateScrollBy(wysokosc * 0.55f) }; true }
                        Key.DirectionUp -> {
                            if (stan.canScrollBackward) zakres.launch { stan.animateScrollBy(-wysokosc * 0.55f) }
                            else runCatching { przycisk.requestFocus() }
                            true
                        }
                        Key.DirectionLeft, Key.DirectionRight -> true
                        else -> false
                    }
                },
            contentPadding = PaddingValues(bottom = 96.dp),
        ) {
            item("naglowek") {
                Row(Modifier.fillMaxWidth().padding(start = MARGINES, end = MARGINES, top = 40.dp, bottom = 28.dp)) {
                    Column(Modifier.weight(1f).padding(end = 32.dp)) {
                        if (a.kategoria.isNotEmpty()) T(a.kategoria.uppercase(), 13.sp, FontWeight.Bold, ZLOTO, odstep = 0.08.em)
                        Spacer(Modifier.height(10.dp))
                        T(a.tytul, 32.sp, FontWeight.ExtraBold, Color.White, wiersz = 40.sp)
                        if (a.lead.isNotBlank()) {
                            Spacer(Modifier.height(12.dp))
                            T(a.lead, 18.sp, kolor = b.slaby, wiersz = 27.sp)
                        }
                        Spacer(Modifier.height(12.dp))
                        T(listOf(a.autor, a.kiedy).filter { it.isNotBlank() }.joinToString(" · "), 14.sp, kolor = b.slaby)
                        Spacer(Modifier.height(20.dp))
                        Row(Modifier.focusProperties { down = czytnik }, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            PrzyciskTv(if (mowi) "Zatrzymaj czytanie" else "Posłuchaj", {
                                Lektor.przelacz(kontekst, akapityDoCzytania(a, bloki), a.jezyk, a.tytul, a.id)
                            }, fr = przycisk)
                            PrzyciskTv("Na telefonie", {
                                otworz(WarstwaTv.Qr("Czytaj na telefonie", a.tytul, a.link, "Zeskanuj kod aparatem w telefonie. Artykuł otworzy się w aplikacji TVML albo na tvml.pl."))
                            })
                        }
                    }
                    if (a.obraz.isNotEmpty()) {
                        Column(Modifier.width(400.dp)) {
                            ObrazTv(a.miniatura(1280), Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp)).background(b.karta))
                            if (a.zrodloZdjecia.isNotBlank()) {
                                Spacer(Modifier.height(6.dp))
                                T("Fot. ${a.zrodloZdjecia.removePrefix("Fot. ").removePrefix("fot. ")}", 12.sp, kolor = b.slaby, linie = 1)
                            }
                        }
                    }
                }
            }
            items(bloki.size) { i -> BlokTv(bloki[i]) }
            if (pelny && bloki.isEmpty()) {
                item("brak") { T("Pełna treść tego artykułu jest na tvml.pl i w aplikacji na telefon.", 17.sp, kolor = b.slaby, modifier = Modifier.padding(horizontal = MARGINES)) }
            }
        }
        // podpowiedź pod przyciskami: tekst przewija się strzałkami
        if (!czyta && stan.canScrollForward) {
            Box(
                Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(120.dp)
                    .background(Brush.verticalGradient(listOf(Color.Transparent, b.tlo.copy(alpha = 0.94f), b.tlo))),
                contentAlignment = Alignment.BottomCenter,
            ) { T("Strzałka w dół: czytaj dalej", 14.sp, FontWeight.SemiBold, b.slaby, Modifier.padding(bottom = 18.dp)) }
        }
    }
}

/** Bloki z API (articles/{id}.blocks), a bez nich z HTML treści (Html.bloki), jak w telefonie. */
private fun blokiArtykulu(a: Artykul): List<BlokTresci> {
    if (a.bloki.isNotEmpty()) return a.bloki
    val html = a.tresc ?: return emptyList()
    return Html.bloki(html).map { b ->
        when (b) {
            is Html.Blok.Akapit -> BlokTresci.Akapit(AnnotatedString(b.tekst))
            is Html.Blok.Srodtytul -> BlokTresci.Srodtytul(b.tekst, 2)
            is Html.Blok.Obraz -> BlokTresci.Obraz(ObrazTresci(b.adres, null, null, "", ""))
            is Html.Blok.Film -> BlokTresci.Film(b.id)
        }
    }
}

private fun akapityDoCzytania(a: Artykul, bloki: List<BlokTresci>): List<String> =
    listOf(a.tytul, a.lead) + bloki.mapNotNull { b ->
        when (b) {
            is BlokTresci.Akapit -> b.tekst.text
            is BlokTresci.Srodtytul -> b.tekst
            is BlokTresci.Cytat -> b.tekst
            is BlokTresci.Lista -> b.pozycje.joinToString(". ") { it.text }
            else -> null
        }
    }.filter { it.isNotBlank() }

@Composable
private fun BlokTv(b: BlokTresci) {
    val barwy = LocalBarwy.current
    val szer = Modifier.padding(horizontal = MARGINES).widthIn(max = 780.dp)
    when (b) {
        is BlokTresci.Akapit -> Text(
            b.tekst, szer.padding(bottom = 18.dp),
            style = TextStyle(fontFamily = KrojNaglowkow, fontSize = 19.sp, lineHeight = 31.sp, color = barwy.tekst),
        )
        is BlokTresci.Srodtytul -> T(b.tekst, 24.sp, FontWeight.ExtraBold, Color.White, szer.padding(top = 10.dp, bottom = 12.dp), wiersz = 31.sp)
        is BlokTresci.Obraz -> ObrazBloku(b.obraz, szer)
        is BlokTresci.Galeria -> Column(szer) {
            b.obrazy.take(2).forEach { ObrazBloku(it, Modifier) }
            if (b.obrazy.size > 2) T("Więcej zdjęć (${b.obrazy.size}) na telefonie i na tvml.pl.", 14.sp, kolor = barwy.slaby, modifier = Modifier.padding(bottom = 18.dp))
        }
        is BlokTresci.Cytat -> Row(szer.padding(vertical = 8.dp).padding(bottom = 14.dp)) {
            Box(Modifier.width(4.dp).height(64.dp).background(ZLOTO, RoundedCornerShape(2.dp)))
            Spacer(Modifier.width(18.dp))
            Column {
                T("„${b.tekst.trim().trim('„', '”', '"')}”", 21.sp, FontWeight.SemiBold, Color.White, wiersz = 31.sp, kursywa = true)
                if (b.autor.isNotBlank()) T(b.autor, 15.sp, kolor = barwy.slaby, modifier = Modifier.padding(top = 6.dp))
            }
        }
        is BlokTresci.Lista -> Column(szer.padding(bottom = 18.dp)) {
            b.pozycje.forEachIndexed { i, p ->
                Row(Modifier.padding(bottom = 8.dp)) {
                    T(if (b.numerowana) "${i + 1}." else "•", 19.sp, FontWeight.Bold, ZLOTO, Modifier.width(28.dp))
                    Text(p, style = TextStyle(fontFamily = KrojNaglowkow, fontSize = 19.sp, lineHeight = 29.sp, color = barwy.tekst))
                }
            }
        }
        is BlokTresci.Film -> Column(szer.padding(bottom = 18.dp)) {
            Box(Modifier.width(480.dp).aspectRatio(16f / 9f).clip(RoundedCornerShape(10.dp)).background(barwy.karta)) {
                ObrazTv(miniaturaYt(b.id), Modifier.fillMaxSize(), "https://i.ytimg.com/vi/${b.id}/hqdefault.jpg")
                Box(Modifier.align(Alignment.Center).size(56.dp).background(Color.Black.copy(alpha = 0.6f), CircleShape), contentAlignment = Alignment.Center) {
                    IkonaOdtworz(Color.White, 20.dp)
                }
            }
            T("Film w artykule: obejrzysz go w aplikacji YouTube albo na telefonie (przycisk „Na telefonie” u góry).", 14.sp, kolor = barwy.slaby, modifier = Modifier.padding(top = 8.dp))
        }
        is BlokTresci.Tabela, is BlokTresci.Osadzenie, is BlokTresci.Fragment -> Box(
            szer.padding(bottom = 18.dp).fillMaxWidth().clip(RoundedCornerShape(10.dp)).border(1.dp, barwy.ramka, RoundedCornerShape(10.dp)).padding(16.dp),
        ) { T("Ta część artykułu (tabela albo treść z innej strony) jest na tvml.pl i w aplikacji na telefon.", 15.sp, kolor = barwy.slaby, kursywa = true) }
    }
}

@Composable
private fun ObrazBloku(o: ObrazTresci, modifier: Modifier) {
    val b = LocalBarwy.current
    Column(modifier.padding(bottom = 18.dp)) {
        ObrazTv(
            Siec.obraz(o.adres, 1280) ?: o.adres,
            Modifier.widthIn(max = 780.dp).fillMaxWidth().aspectRatio(o.proporcja ?: (16f / 9f)).clip(RoundedCornerShape(10.dp)).background(b.karta),
            zapas = o.adres, skala = ContentScale.Fit,
        )
        if (o.podpis.isNotBlank()) T(o.podpis, 13.sp, kolor = b.slaby, modifier = Modifier.padding(top = 6.dp), wiersz = 18.sp)
    }
}

// endregion
