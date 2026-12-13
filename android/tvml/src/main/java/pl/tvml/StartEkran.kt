package pl.tvml

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.runtime.key
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.unit.Dp
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/**
 * Start: kategorie i bloki w kolejności z panelu (karuzela, pogoda, wpisy, wideo, gminy, fotorelacje…).
 * Na tablecie (TVML 2.6) dwie kolumny jak tvml.pl na komputerze: szersza z karuzelą, wpisami i wideo, obok węższa
 * z pogodą, Alertem, sondą, najczęściej czytanymi, linkami i ogłoszeniami (kolejność z panelu w każdej). Tak samo na iPadzie.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StartEkran(m: Magazyn) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val zakres = rememberCoroutineScope()
    var kategoria by rememberSaveable { mutableStateOf<String?>(null) }
    val przewijanie = rememberScrollState()
    PullToRefreshBox(
        isRefreshing = m.laduje,
        onRefresh = { zakres.launch { m.odswiezTeraz(wymus = true); kategoria?.let { m.kategoria(it) } } },
        modifier = Modifier.fillMaxSize().background(b.tlo),
    ) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val szeroki = UkladTabletu.szeroki(maxWidth)
            val margines = UkladTabletu.margines(szeroki)
            // szerokość treści bez marginesów i prawej kolumny na tablecie
            val tresc = (maxWidth - margines * 2).coerceAtLeast(0.dp)
            val boczna = UkladTabletu.boczna(maxWidth)
            // Column, nie LazyColumn (TVML 2.6, jak VStack na iPhonie): bloki mają bardzo różne wysokości (karuzela, pogoda,
            // strona w bloku, listy), a leniwa lista rysuje je przy przewijaniu w górę od nowa, czasem z inną wysokością,
            // i ekran przeskakuje (Karol 4.12.2026 na iPadzie: „na samym dole jak zjadę to już na górę wrócić się nie da”).
            // Bloków jest kilkanaście, więc wszystkie zostają narysowane.
            Column(Modifier.fillMaxSize().verticalScroll(przewijanie).padding(margines), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                // TVML 2.7: „Dostępna nowa wersja” (tylko gdy w Google Play jest nowsza; zamknięcie do kolejnej wersji)
                PasekNowejWersji(m)
                // kropka na każdy ekran przewijania (Karol 25.11: przy każdej karuzeli wskaźnik)
                KaruzelaPozioma(odstepElementow = 8.dp) {
                    m.kategorie.forEach { k -> key(k.nazwa) {
                        val wybrana = kategoria == k.slug
                        Box(
                            Modifier.height(34.dp).clip(CircleShape)
                                .background(if (wybrana) m.motyw.akcent.w(ciemny) else b.karta)
                                .border(1.dp, if (wybrana) Color.Transparent else b.ramka, CircleShape)
                                .clickable(role = Role.Tab) {
                                    kategoria = k.slug
                                    k.slug?.let { s -> zakres.launch { m.kategoria(s) } }
                                }
                                .padding(horizontal = 14.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(k.nazwa, color = if (wybrana) m.motyw.napisNaAkcencie.w(ciemny) else b.tekst, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        }
                    } }
                }
                m.blad?.let { Text(it, color = b.slaby, fontSize = 14.sp) }
                // bez internetu: ostatnie wiadomości i pogoda z pamięci telefonu, z godziną (dawniej też z dniem), jak na iOS
                m.daneZPamieci?.let { kiedy -> NapisBezSieci(kiedy) }
                // przy pierwszym wczytaniu w miejscu karuzeli jej szkielet (blok hero), kółko tylko bez karuzeli w układzie Startu
                if (m.najnowsze.isEmpty() && m.laduje && kategoria == null && m.bloki.none { it.typ == "hero" }) Postep()
                val slug = kategoria
                if (slug != null) {
                    val lista = m.wKategorii[slug].orEmpty()
                    if (lista.isEmpty()) Postep()
                    lista.firstOrNull()?.let { a -> key("kat-$slug-${a.id}") { KartaArtykulu(a, if (szeroki) 400.dp else 260.dp) } }
                    // tablet: pozostałe wpisy w siatce po 2–3 na całą szerokość
                    SiatkaWpisow(lista.drop(1), if (szeroki) tresc else 0.dp)
                } else if (szeroki) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(margines), verticalAlignment = Alignment.Top) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                            CompositionLocalProvider(LocalSzerokoscKolumny provides (tresc - boczna - margines).coerceAtLeast(0.dp)) {
                                m.bloki.filter { it.typ !in UkladTabletu.blokiBoczne }.forEach { blok -> key(blok.id) { BlokStartuWidok(m, blok) } }
                            }
                        }
                        Column(Modifier.width(boczna), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                            CompositionLocalProvider(LocalSzerokoscKolumny provides boczna) {
                                m.bloki.filter { it.typ in UkladTabletu.blokiBoczne }.forEach { blok -> key(blok.id) { BlokStartuWidok(m, blok) } }
                            }
                        }
                    }
                } else {
                    m.bloki.forEach { blok -> key(blok.id) { BlokStartuWidok(m, blok) } }
                }
            }
        }
    }
}

/** Tytuł bloku Startu z panelu (chyba że redakcja go ukryła). */
@Composable
private fun TytulBloku(blok: BlokStartu) {
    if (!blok.ukryjTytul && blok.tytul.isNotEmpty()) Naglowek(blok.tytul)
}

/**
 * Jeden blok ekranu Start, tak jak ustawia go redakcja w panelu (Page builder). Tytuł i treść to osobne elementy
 * kolumny Startu (odstęp jak między blokami). Na tablecie w szerokiej kolumnie ([LocalSzerokoscKolumny] ≥ 600 dp)
 * większa karuzela, kafle i siatka wpisów.
 */
@Composable
private fun BlokStartuWidok(m: Magazyn, blok: BlokStartu) {
    val kolumna = LocalSzerokoscKolumny.current
    val duzy = kolumna >= 600.dp
    when (blok.typ) {
        "hero" -> if (m.najnowsze.isNotEmpty()) {
            Karuzela(m.najnowsze.take(if (blok.limit > 0) blok.limit else 5), if (duzy) 420.dp else 300.dp)
        } else if (m.laduje) SzkieletKaruzeli(if (duzy) 420.dp else 300.dp)
        "weather" -> {
            // TVML 2.7: ostrzeżenie IMGW nad pogodą (tylko gdy jest aktywne i włączone homeWarnings)
            PasekOstrzezen(m)
            KafelPogody(m)
        }
        "alert" -> {
            val kontekst = LocalContext.current
            Row(
                Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp)).background(kolor(0xc8102e))
                    // formularz w aplikacji przy config.alerts.native, inaczej jak dotąd tvml.pl/#alert
                    .clickable(role = Role.Button) { m.zglosZdarzenie(kontekst) },
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Ikony.alarm, null, tint = Color.White, modifier = Modifier.size(20.dp))
                Text("  " + tl("app.reportIncident", "Zgłoś zdarzenie (Alert TVML)"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            }
        }
        "video" -> {
            val filmy = m.filmy
            if (filmy.isNotEmpty()) {
                TytulBloku(blok)
                if (blok.limit == 1) {
                    KafelFilmu(filmy.first(), Modifier.fillMaxWidth())
                } else {
                    val pokazane = filmy.take(if (blok.limit > 0) blok.limit else 6)
                    KaruzelaPozioma(liczba = pokazane.size) {
                        pokazane.forEach { f -> key(f.id) { KafelFilmu(f, Modifier.width(if (duzy) 300.dp else 220.dp)) } }
                    }
                }
            }
        }
        // TVML 2.10: „Tydzień w regionie” (TydzienWRegionie.kt)
        "tydzien" -> BlokTygodnia(m, blok)
        "posts" -> {
            val limit = if (blok.limit > 0) blok.limit else 4
            val lista = if (blok.kategoria != null) m.wKategorii[blok.kategoria].orEmpty().take(limit)
            else {
                val karuzela = m.bloki.firstOrNull { it.typ == "hero" }?.let { if (it.limit > 0) it.limit else 5 } ?: 0
                m.najnowsze.drop(karuzela).take(limit)
            }
            if (lista.isNotEmpty()) {
                TytulBloku(blok)
                // tablet: wpisy w siatce po 2–3 w szerokiej kolumnie; telefon jeden pod drugim
                SiatkaWpisow(lista, kolumna)
            }
        }
        "mostread" -> {
            val lista = m.najczytniejsze.take(if (blok.limit > 0) blok.limit else 5)
            if (lista.isNotEmpty()) {
                TytulBloku(blok)
                Najczytniejsze(lista)
            }
        }
        "gallery" -> {
            LaunchedEffect(blok.id) { if (m.wKategorii["_fotorelacje"] == null) m.fotorelacje(blok.limit) }
            val lista = m.wKategorii["_fotorelacje"].orEmpty()
            if (lista.isNotEmpty()) {
                TytulBloku(blok)
                KaruzelaPozioma(liczba = lista.size) {
                    lista.forEach { a -> key(a.id) { KartaArtykulu(a, if (duzy) 250.dp else 200.dp, Modifier.width(if (duzy) 360.dp else 260.dp)) } }
                }
            }
        }
        "counties" -> if (m.gminy.isNotEmpty()) {
            TytulBloku(blok)
            KaruzelaPozioma(odstepElementow = 10.dp) {
                m.gminy.forEach { g -> key(g.id) { PigulkaGminy(g) } }
            }
        }
        // baner z panelu: karta bez nagłówka sekcji, cała klikalna (jak na iOS, bd428b3)
        "banner" -> blok.baner?.let { b -> BanerStartu(m, b) }
        // TVML 2.4 (API 1.11.0): podstrona tvml.pl w bloku i kafelki z linkami, tytuł w bloku (znika razem z nim)
        "web" -> blok.web?.let { w -> BlokStrony(m, blok, w) }
        "cards" -> blok.kafelki?.let { k -> BlokKafelkow(m, blok, k) }
        // ogłoszenia drobne (jak iOS): najnowsze, stuknięcie otwiera szczegóły, „Wszystkie ogłoszenia” ekran w aplikacji
        "classifieds" -> if (m.ogloszenia.isNotEmpty()) {
            if (!blok.ukryjTytul) Naglowek(blok.tytul.ifEmpty { tl("app.classifieds", "Ogłoszenia drobne") })
            BlokOgloszen(m, m.ogloszenia.take(if (blok.limit > 0) blok.limit else 4))
        }
        // TVML 2.5: linki z panelu (config.social), po 4 w rzędzie (w wąskiej kolumnie tabletu po 2); pusta lista = blok
        // znika razem z tytułem
        "social" -> if (m.linkiSpoleczne.isNotEmpty()) {
            TytulBloku(blok)
            Spolecznosc(m.linkiSpoleczne, if (kolumna > 0.dp && kolumna < 500.dp) 2 else 4)
        }
        // sonda tylko wtedy, gdy trwa, a w pozostałym czasie w tym miejscu kalendarz wydarzeń (/api/v1/spotlight)
        "poll" -> when (val s = m.spotlight[blok.id]) {
            // sondy wyłączone w panelu (config.features.polls albo modules.polls): bez sondy, kalendarz zostaje
            is Spotlight.ZSonda -> if (m.funkcja(Funkcje.SONDY)) {
                if (!blok.ukryjTytul) Naglowek(blok.tytul.ifEmpty { tl("app.poll", "Sonda") })
                key(s.sonda.id) { WidokSondy(m, s.sonda, blok) }
            }
            is Spotlight.ZKalendarzem -> {
                if (!blok.ukryjTytul) Naglowek(tl("app.events", "Kalendarz wydarzeń"))
                KalendarzWydarzen(m, s.kalendarz)
            }
            null -> {}
        }
        // przy bloku poll kalendarz jest w miejscu nieaktywnej sondy, więc osobnego bloku nie powtarzamy
        "events" -> if (m.wydarzenia.isNotEmpty() && m.bloki.none { it.typ == "poll" }) {
            if (!blok.ukryjTytul) Naglowek(blok.tytul.ifEmpty { tl("app.events", "Kalendarz wydarzeń") })
            ListaWydarzen(m, m.wydarzenia.take(if (blok.limit > 0) blok.limit else 5))
        }
    }
}

/**
 * Baner z panelu (blok „banner”, API 1.10.0): karta jak inne na Starcie (tło karty, ramka, rogi 16), u góry obraz
 * w proporcji imageRatio, pod nim tytuł, tekst i „{button} →” w kolorze akcentu motywu. Stuknięcie w całą kartę
 * otwiera adres tak samo jak górna belka motywu ([otworzAdresAplikacji]): podstronę albo artykuł w aplikacji, resztę
 * w przeglądarce. Tak samo na iOS.
 */
@Composable
fun BanerStartu(m: Magazyn, baner: BlokStartu.Baner) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val kontekst = LocalContext.current
    val ksztalt = RoundedCornerShape(16.dp)
    Column(
        Modifier.fillMaxWidth().clip(ksztalt).background(b.karta).border(1.dp, b.ramka, ksztalt)
            .clickable(role = Role.Button, onClickLabel = baner.przycisk.ifEmpty { null }) { Trasa.otworz(m, kontekst, baner.adres, baner.adresApp) }
            .semantics(mergeDescendants = true) { },
    ) {
        baner.obraz?.let { adres ->
            // zdjęcia z tvml.pl przez pośrednika WebP, jak miniatury artykułów
            val zrodlo = if (android.net.Uri.parse(adres).host?.endsWith("tvml.pl") == true) Siec.obraz(adres, 900) else adres
            Obraz(zrodlo, Modifier.fillMaxWidth().aspectRatio(baner.proporcja))
        }
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (baner.tytul.isNotEmpty()) {
                Text(baner.tytul, color = b.tekst, fontSize = 18.sp, lineHeight = 23.sp, fontWeight = FontWeight.Bold, fontFamily = KrojNaglowkow)
            }
            if (baner.tekst.isNotEmpty()) Text(baner.tekst, color = b.slaby, fontSize = 14.sp, lineHeight = 19.sp)
            if (baner.przycisk.isNotEmpty()) {
                Text(baner.przycisk + " →", color = m.motyw.akcent.w(ciemny), fontSize = 14.sp, fontWeight = FontWeight.Bold)
            }
        }
    }
}

/** „Bez internetu. Widzisz dane z 17:30.” (app.offlineData z config.i18n), a gdy dane nie są z dziś, z dniem. */
@Composable
fun NapisBezSieci(kiedy: Long) {
    val b = LocalBarwy.current
    val chwila = java.time.Instant.ofEpochMilli(kiedy).atZone(Daty.strefa)
    val dzis = chwila.toLocalDate() == java.time.LocalDate.now(Daty.strefa)
    val czas = java.time.format.DateTimeFormatter.ofPattern(if (dzis) "HH:mm" else "d MMMM, HH:mm", Jezyk.locale).format(chwila)
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Ikony.bezSieci, null, tint = b.slaby, modifier = Modifier.size(18.dp))
        Text(
            tl("app.offlineData", "Bez internetu. Widzisz dane z {time}.").replace("{time}", czas),
            color = b.slaby, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
        )
    }
}

@Composable
fun Najczytniejsze(lista: List<Artykul>) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).padding(horizontal = 14.dp)) {
        lista.forEachIndexed { i, a ->
            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { m.otworz(a) }.padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("${i + 1}", Modifier.width(30.dp), color = m.motyw.akcent.w(LocalCiemny.current), fontSize = 22.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow)
                Text(a.tytul, Modifier.weight(1f), color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
            if (i < lista.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
        }
    }
}

@Composable
fun PigulkaGminy(g: Gmina) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    Row(
        Modifier.height(44.dp).clip(CircleShape).background(b.karta).border(1.dp, b.ramka, CircleShape)
            .clickable(role = Role.Button) { m.otworz(Ekran.ZGminy(g)) }.padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        coil3.compose.AsyncImage(g.herb, null, Modifier.size(22.dp, 26.dp))
        Text(g.nazwa, color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
    }
}

/**
 * Linki społecznościowe (TVML 2.5: z config.social, inaczej wbudowane cztery): po 4 w rzędzie, mniej linków = mniej
 * kolumn, w niepełnym rzędzie przyciski tej samej szerokości co wyżej. Napis w 1 wierszu, przy długiej nazwie mniejszy
 * (do 80%, jak minimumScaleFactor na iOS). Na Starcie (blok „social”) i w „Więcej” (Obserwuj nas). W wąskiej kolumnie
 * Startu na tablecie po 2 w rzędzie ([maks]).
 */
@Composable
fun Spolecznosc(linki: List<LinkSpoleczny>, maks: Int = 4) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    val kolumny = linki.size.coerceIn(1, maks)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        linki.chunked(kolumny).forEach { rzad ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (l in rzad) {
                    Box(
                        Modifier.weight(1f).heightIn(min = 40.dp).clip(RoundedCornerShape(12.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(12.dp))
                            .clickable(role = Role.Button) { otworzStrone(kontekst, l.adres) }.padding(horizontal = 4.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        androidx.compose.foundation.text.BasicText(
                            l.nazwa,
                            style = androidx.compose.ui.text.TextStyle(color = b.tekst, fontSize = 13.sp, fontWeight = FontWeight.SemiBold),
                            maxLines = 1,
                            autoSize = androidx.compose.foundation.text.TextAutoSize.StepBased(minFontSize = 10.5.sp, maxFontSize = 13.sp, stepSize = 0.5.sp),
                        )
                    }
                }
                repeat(kolumny - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/**
 * Szkielet karuzeli przy pierwszym wczytaniu (Karol, 24.11: „czemu taki odstęp?”): karta w docelowym rozmiarze
 * (300 dp, rogi 18 dp) i kropki, łagodnie pulsujące; po wczytaniu karuzela wchodzi w to samo miejsce bez przeskoku.
 * Przy „Usuń animacje” bez pulsowania.
 */
@Composable
fun SzkieletKaruzeli(wysokosc: Dp = 300.dp) {
    val b = LocalBarwy.current
    val ruch = android.animation.ValueAnimator.areAnimatorsEnabled()
    val krycie = if (ruch) {
        rememberInfiniteTransition(label = "szkielet").animateFloat(
            initialValue = 0.55f, targetValue = 1f,
            animationSpec = infiniteRepeatable(tween<Float>(900), RepeatMode.Reverse),
            label = "krycie",
        ).value
    } else 0.8f
    val opis = tl("app.loading", "Wczytywanie")
    Column(
        Modifier.semantics { contentDescription = opis }.graphicsLayer { alpha = krycie },
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.fillMaxWidth().height(wysokosc).clip(RoundedCornerShape(18.dp)).background(b.ramka))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
            repeat(5) { i ->
                Box(Modifier.padding(horizontal = 3.dp).size(if (i == 0) 18.dp else 6.dp, 6.dp).clip(CircleShape).background(b.ramka))
            }
        }
    }
}

@Composable
fun Karuzela(artykuly: List<Artykul>, wysokosc: Dp = 300.dp) {
    val strony = rememberPagerState { artykuly.size }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        HorizontalPager(strony, pageSpacing = 12.dp, modifier = Modifier.fillMaxWidth().height(wysokosc)) { i ->
            KartaArtykulu(artykuly[i], wysokosc)
        }
        KropkiKaruzeli(artykuly.size, strony.currentPage)
    }
}

/** Kropki pod karuzelą: złota kreska 18×6 to miejsce, w którym jesteś, szare kropki 6×6 co 6 dp. Tak samo na iOS. */
@Composable
fun KropkiKaruzeli(liczba: Int, aktywna: Int, modifier: Modifier = Modifier) {
    val b = LocalBarwy.current
    Row(
        modifier.fillMaxWidth().clearAndSetSemantics { },
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
    ) {
        repeat(liczba) { i ->
            val wybrana = i == aktywna
            val szerokosc by animateDpAsState(if (wybrana) 18.dp else 6.dp, tween(200), label = "kropka")
            val barwa by animateColorAsState(if (wybrana) Barwy.zloto else b.ramka, tween(200), label = "barwa kropki")
            Box(Modifier.size(szerokosc, 6.dp).clip(CircleShape).background(barwa))
        }
    }
}

/**
 * Pozioma karuzela z kropkami pod spodem (Karol 25.11: „Jak jest karuzela musi być jakiś wskaźnik bo nikt nie wie,
 * że ma przesunąć palcem”). Kropka na każdy element ([liczba]: filmy, fotorelacje) albo, bez [liczba], na każdy ekran
 * przewijania (kategorie, gminy, prognoza godzinowa). Bieżąca kropka według postępu przewinięcia, więc na końcu
 * zawsze świeci ostatnia. Gdy wszystko mieści się na ekranie, kropek nie ma. Tak samo na iOS (KaruzelaPozioma).
 * [wewnatrz]: margines treści w karcie z ramką (prognoza godzinowa), [odstep]: od treści do kropek,
 * [dolnyOdstep]: pod kropkami.
 */
@Composable
fun KaruzelaPozioma(
    modifier: Modifier = Modifier,
    liczba: Int? = null,
    odstepElementow: Dp = 12.dp,
    wewnatrz: Dp = 0.dp,
    odstep: Dp = 8.dp,
    dolnyOdstep: Dp = 0.dp,
    przewiniecie: ScrollState = rememberScrollState(),
    /** kolor tła karty — miękkie wygaszenie przy prawej krawędzi, dopóki jest co przewijać (Karol 12.12: bez uciętej kolumny) */
    wygaszenie: Color? = null,
    tresc: @Composable RowScope.() -> Unit,
) {
    val zakres = przewiniecie.maxValue
    val ekran = przewiniecie.viewportSize
    val ile = if (zakres > 1 && ekran > 0) liczba ?: max(2, ceil((ekran + zakres).toFloat() / ekran).toInt()) else 0
    val kropki = ile > 1
    Column(modifier) {
        Box {
            Row(
                Modifier.fillMaxWidth().horizontalScroll(przewiniecie)
                    .padding(start = wewnatrz, top = wewnatrz, end = wewnatrz, bottom = if (kropki) 0.dp else wewnatrz),
                horizontalArrangement = Arrangement.spacedBy(odstepElementow),
            ) { tresc() }
            if (wygaszenie != null && przewiniecie.value < zakres) {
                Box(Modifier.matchParentSize()) { Box(Modifier.align(Alignment.CenterEnd).width(34.dp).fillMaxHeight().background(Brush.horizontalGradient(listOf(wygaszenie.copy(alpha = 0f), wygaszenie)))) }
            }
        }
        if (kropki) {
            val postep = (przewiniecie.value.toFloat() / zakres).coerceIn(0f, 1f)
            KropkiKaruzeli(ile, (postep * (ile - 1)).roundToInt(), Modifier.padding(top = odstep, bottom = dolnyOdstep))
        }
    }
}

/**
 * Kafel pogody na Start jak karta pogody tvml.pl w telefonie (.weather-card przy 375 px; Karol 24.11: „Popracuj nad tym
 * jeszcze … tu jest strasznie pusto”, „zrób taką do nowej wersji testową”): prawie kwadratowa karta ze sceną na całym
 * tle, u góry „POGODA W LESZNIE” i złote „więcej →”, duża ikona stanu obok temperatury i opisu, trzy kolumny na
 * środkach w/6, w/2, 5w/6 (wiatr, wilgotność, ciśnienie, a pod nimi dzień, ikona i temperatura) na ciemnych
 * poduszkach jak na stronie, na dole plakietka z medalem, datą, świętem albo przedrostkiem motywu i imieninami
 * w kolorach podłoża sceny ([PaletaBelki]). Ikony 1:1 ze strony ([IkonyPogodyStrony]). Tak samo na iOS.
 */
@Composable
fun KafelPogody(m: Magazyn) {
    val p = m.pogoda
    // scena ze strony: z harmonogramu motywów (theme.weatherScene) albo ogólna z panelu; stan i noc z /api/v1/weather
    val stan = p?.ikona?.ifEmpty { null } ?: "cloudy"
    val noc = m.nocSceny()
    val opcje = m.opcjeSceny(stan)
    val scena = m.scenaPogody(stan, m.chwila())
    val svg = m.scenaSvgTeraz(m.chwila())
    val teraz = m.chwila()
    // pasek daty motywu z panelu (API 1.8.3 theme.dateBar albo etap z harmonogramu); bez niego reguły jak na iPhonie
    val pasek = m.pasekDatyTeraz(teraz)
    val paleta = PaletaBelki.dla(scena, noc, svg != null, teraz, pasek, m.motyw.scena())
    // Rynek z ratuszem (Panorama Leszna albo 11 Listopada): na stronie zamiast poduszek pod kolumnami jest jeden
    // przyciemniony pas pod pomiarami i prognozą (weather-effects.js 4275–4284, hudScrim; Karol 25.11). Jak na iOS.
    val rynek = svg == null && (scena == ScenyStrony.PANORAMA || scena == "leszno-ratusz-11listopada")
    val data = dataKarty(m.dzisiaj, teraz.toLocalDate())
    // config.today z innego dnia (bez sieci po północy): bez wczorajszych imion i święta; w motywie imiona z dateBar.days[]
    val dzisiajAktualne = m.dzisiaj?.data.let { it == null || it == teraz.toLocalDate() }
    val imieniny = m.dzisiaj?.imieniny.orEmpty().takeIf { it.isNotEmpty() && dzisiajAktualne }
        ?.let { tl("app.nameDays", "Imieniny") + ": " + it.joinToString(", ") }
    val swieto = m.dzisiaj?.swieto?.takeIf { dzisiajAktualne }
    val (wyroznienie, imionaLinia) = PaletaBelki.linie(scena, svg != null, swieto, imieniny, teraz, pasek, m.dzisiaj?.data)
    val tytul = tl("app.weatherLeszno", "Pogoda w Lesznie")
    val styl = TextStyle(color = Color.White, shadow = cienKarty)
    val slaby = Color(0xFFCAD6EC)
    // poduszki dni jak na stronie od 10.12: rgba(6,12,26,0.52) w nocy, 0.58 w dzień (na Rynku z ratuszem wspólny pas)
    val poduszka = if (rynek) Color.Transparent else Color(0xFF060C1A).copy(alpha = if (noc) 0.52f else 0.58f)
    // osobny pasek „teraz” (wiatr / wilgotność / ciśnienie) nad dniami prognozy, jak na stronie (Karol 28.11)
    val poduszkaTeraz = if (rynek) Color.Transparent else Color(0xFF060C1A).copy(alpha = if (noc) 0.34f else 0.40f)
    // hudScrim strony: rgba(8,14,28) 0 → 0,44 (noc 0,34) przy 22 % → 0,48 (noc 0,38) przy 82 % → 0
    val pas = Color(0xFF080E1C)
    val pasStopnie = arrayOf(
        0f to pas.copy(alpha = 0f),
        0.22f to pas.copy(alpha = if (noc) 0.34f else 0.44f),
        0.82f to pas.copy(alpha = if (noc) 0.38f else 0.48f),
        1f to pas.copy(alpha = 0f),
    )
    val dni = p?.dni.orEmpty().drop(1).take(3)
    val kolumny = listOf(
        Triple(tl("app.wind", "Wiatr"), p?.wiatr?.let { String.format(Jezyk.locale, "%.1f km/h", it) } ?: "–", dni.getOrNull(0)),
        Triple(tl("app.humidity", "Wilgotność"), p?.wilgotnosc?.let { String.format(Jezyk.locale, "%.1f%%", it) } ?: "–", dni.getOrNull(1)),
        Triple(tl("app.pressure", "Ciśnienie"), p?.cisnienie?.let { String.format(Jezyk.locale, "%.1f hPa", it) } ?: "–", dni.getOrNull(2)),
    )
    BoxWithConstraints(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp))
            .clickable(role = Role.Button) { m.pokaz(ZakladkaApp.Cel.Pogoda) }
            .semantics(mergeDescendants = true) {
                contentDescription = listOfNotNull(
                    tytul + ": " + (p?.let { Pogoda.stopnie(it.temperatura) } ?: "") + ", " + p?.opis.orEmpty(), data, wyroznienie, imionaLinia,
                ).joinToString(". ")
            },
    ) {
        // proporcje karty strony w telefonie: ok. 1,05 : 1 razem z plakietką; przy dużym tekście rośnie razem z nim
        val wysokosc = maxWidth / 1.05f
        Box(Modifier.fillMaxWidth().heightIn(min = wysokosc)) {
            // scena prosto ze strony (tvml.pl/app-scena.php, tryb karty), pod nią wbudowana jako zapas (bez internetu,
            // przy błędzie i przy wczytywaniu); napisy, pas, belkę i noc dalej rysuje aplikacja. Jak na iOS.
            ScenaZZapasem(AdresSceny.dla(m, "karta"), Modifier.matchParentSize()) { stoi ->
                ScenaStrony(scena, stan, noc, opcje, p?.efekt, Modifier.fillMaxSize(), svg, kartaStartu = true, stoi = stoi)
            }
            // lekkie przyciemnienie pod nagłówkiem i temperaturą (scena zostaje widoczna jak na stronie)
            Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.22f), 0.32f to Color.Transparent)))
            Column(Modifier.fillMaxWidth().heightIn(min = wysokosc).padding(start = 14.dp, end = 14.dp, top = 12.dp, bottom = 10.dp).clearAndSetSemantics { }) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        tytul.uppercase(Jezyk.locale), Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                        style = styl.copy(fontSize = 11.5.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 0.6.sp),
                    )
                    Text(tl("app.weatherMore", "więcej") + " →", style = styl.copy(color = Barwy.zloto, fontSize = 11.sp, fontWeight = FontWeight.Bold))
                }
                Row(Modifier.fillMaxWidth().padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    IkonaPogodyStrony(stan, noc, 56.dp, opis = p?.opis, temp = p?.temperatura)
                    Column {
                        Text(p?.let { Pogoda.stopnie(it.temperatura) + "C" } ?: "–", style = styl.copy(fontSize = 38.sp, fontWeight = FontWeight.Black, lineHeight = 40.sp))
                        Text(p?.opis.orEmpty(), style = styl.copy(color = slaby, fontSize = 13.sp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Spacer(Modifier.weight(1f))
                // „teraz” na osobnym szerokim pasku, z odstępem od dni prognozy (Karol 28.11 / 10.12)
                Row(
                    Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(11.dp)).background(poduszkaTeraz).padding(vertical = 6.dp),
                ) {
                    kolumny.forEach { (etykieta, wartosc, _) ->
                        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(etykieta, style = styl.copy(color = slaby, fontSize = 10.sp), maxLines = 1)
                            Text(wartosc, style = styl.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold), maxLines = 1)
                        }
                    }
                }
                // trzy kolumny na środkach w/6, w/2, 5w/6 (justify-content: space-around na stronie)
                Row(
                    Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 8.dp).then(
                        if (rynek) Modifier.drawBehind {
                            // pas na całą szerokość karty, 14 dp ponad i pod kolumnami (jak na iOS)
                            val z = 14.dp.toPx()
                            drawRect(
                                Brush.verticalGradient(*pasStopnie, startY = -z, endY = size.height + z),
                                topLeft = Offset(-z, -z), size = Size(size.width + 2 * z, size.height + 2 * z),
                            )
                        } else Modifier,
                    ),
                ) {
                    kolumny.forEach { (_, _, dzien) ->
                        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                            Column(
                                Modifier.clip(RoundedCornerShape(11.dp)).background(poduszka).padding(horizontal = 8.dp, vertical = 6.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                            ) {
                                if (dzien != null) {
                                    Text(dzien.nazwa, style = styl.copy(color = slaby, fontSize = 11.5.sp), maxLines = 1)
                                    // prognoza na stronie: wariant dzienny ikony (bez nocy)
                                    IkonaPogodyStrony(dzien.ikona, false, 34.dp, Modifier.padding(vertical = 2.dp), opis = dzien.opis, temp = dzien.max)
                                    // większa temperatura na ciemnej kapsułce, jak na tvml.pl (Karol 10.12: „cyferki giną”)
                                    Text(
                                        Pogoda.stopnie(dzien.max) + "C",
                                        Modifier.clip(RoundedCornerShape(50)).background(Color(0xFF060C1A).copy(alpha = 0.72f)).padding(horizontal = 8.dp, vertical = 1.dp),
                                        style = styl.copy(fontSize = 17.sp, fontWeight = FontWeight.Black), maxLines = 1,
                                    )
                                }
                            }
                        }
                    }
                }
                // plakietka z datą w karcie (na stronie w motywie): rogi 14, ramka w kolorze akcentu motywu
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(paleta.tlo.copy(alpha = 0.94f))
                        .border(1.dp, paleta.akcent ?: Barwy.zloto, RoundedCornerShape(14.dp)).padding(horizontal = 10.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    MedalBelki(paleta)
                    Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(data, color = paleta.data, fontSize = 13.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        wyroznienie?.let { Text(it, color = paleta.data, fontSize = 12.sp, fontWeight = FontWeight.Bold, maxLines = 2, lineHeight = 15.sp) }
                        imionaLinia?.let { Text(it, color = paleta.drugaLinia, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, lineHeight = 15.sp) }
                    }
                }
            }
        }
    }
}

/** Cień napisów na grafice karty pogody (na iPhonie czarny 60 %, promień 4 pt). */
private val cienKarty = androidx.compose.ui.graphics.Shadow(Color.Black.copy(alpha = 0.6f), androidx.compose.ui.geometry.Offset.Zero, 10f)

/**
 * „Poniedziałek, 23 listopada”: data z config.today.label (po uk/en przetłumaczona przez serwer) bez roku,
 * z wielkiej litery; bez niej albo gdy config.today jest z innego dnia (bez sieci po północy) z kalendarza
 * telefonu w bieżącym języku.
 */
fun dataKarty(d: Dzisiaj?, dzien: java.time.LocalDate = java.time.LocalDate.now(Daty.strefa)): String {
    val aktualna = d?.data == null || d.data == dzien
    val z = if (aktualna) d?.etykieta.orEmpty().replace(Regex("""\s*\d{4}(\s*р\.)?\s*$"""), "") else ""
    val data = z.ifEmpty { Daty.dzienTygodniaIData(dzien) }
    return data.replaceFirstChar { it.titlecase(Jezyk.locale) }
}

/** Lista jednego działu (zakładka Sport, subportale z panelu). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ListaKategorii(m: Magazyn, slug: String, tytul: String) {
    val b = LocalBarwy.current
    val zakres = rememberCoroutineScope()
    val lista = m.wKategorii[slug].orEmpty()
    var laduje by remember { mutableStateOf(false) }
    LaunchedEffect(slug) { if (m.wKategorii[slug] == null) m.kategoria(slug) }
    PullToRefreshBox(isRefreshing = laduje, onRefresh = { zakres.launch { laduje = true; m.kategoria(slug); laduje = false } }, modifier = Modifier.fillMaxSize().background(b.tlo)) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val szeroki = UkladTabletu.szeroki(maxWidth)
            val margines = UkladTabletu.margines(szeroki)
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(margines), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                item(key = "tytul") { Naglowek(tytul, wielkosc = 26) }
                if (lista.isEmpty()) item(key = "laduje") { Postep() }
                lista.firstOrNull()?.let { a -> item(key = a.id) { KartaArtykulu(a, if (szeroki) 400.dp else 240.dp) } }
                // tablet: pozostałe wpisy w siatce po 2–3 na całą szerokość
                siatkaWpisow(lista.drop(1), if (szeroki) maxWidth - margines * 2 else 0.dp) { it.id }
            }
        }
    }
}

/**
 * Wiadomości z jednej gminy powiatu albo dowolna lista z API (fotorelacje, najczęściej czytane, zapisane).
 * [siatka]: na tablecie wpisy w siatce po 2–3 (gmina, TVML 2.6).
 */
@Composable
fun ListaArtykulow(
    tytul: String, herb: String? = null, pusta: String = tl("app.noResults", "Brak wiadomości."), siatka: Boolean = false,
    wczytaj: suspend () -> List<Artykul>,
) {
    val b = LocalBarwy.current
    var lista by remember { mutableStateOf<List<Artykul>?>(null) }
    LaunchedEffect(tytul) { lista = wczytaj() }
    BoxWithConstraints(Modifier.fillMaxSize().background(b.tlo)) {
    val szeroki = UkladTabletu.szeroki(maxWidth)
    val margines = UkladTabletu.margines(szeroki)
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(margines), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item(key = "wroc") { Wroc() }
        item(key = "tytul") {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (herb != null) coil3.compose.AsyncImage(herb, null, Modifier.size(30.dp, 36.dp))
                Naglowek(tytul, wielkosc = 26)
            }
        }
        val l = lista
        when {
            l == null -> item(key = "laduje") { Postep() }
            l.isEmpty() -> item(key = "pusta") { Text(pusta, color = b.slaby, fontSize = 15.sp, modifier = Modifier.padding(vertical = 24.dp)) }
            // gmina na tablecie: wpisy w siatce po 2–3 (jak ListaGminy na iPadzie)
            else -> siatkaWpisow(l, if (siatka && szeroki) maxWidth - margines * 2 else 0.dp) { it.id }
        }
    }
    }
}

/** Gminy powiatu (z Więcej): herby i nazwy z panelu. */
@Composable
fun ListaGmin(m: Magazyn) {
    val b = LocalBarwy.current
    LazyColumn(Modifier.fillMaxSize().background(b.tlo), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        item(key = "wroc") { Wroc() }
        item(key = "tytul") { Naglowek(tl("app.communes", "Gminy powiatu"), wielkosc = 26) }
        if (m.gminy.isEmpty()) item(key = "laduje") { Postep() }
        items(m.gminy, key = { it.id }) { g ->
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
                    .clickable(role = Role.Button) { m.otworz(Ekran.ZGminy(g)) }.padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                coil3.compose.AsyncImage(g.herb, null, Modifier.size(30.dp, 36.dp))
                Text(g.nazwa, Modifier.weight(1f), color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                Icon(Ikony.dalej, null, tint = b.slaby, modifier = Modifier.size(18.dp))
            }
        }
    }
}
