package pl.tvml

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableFloatState
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImagePainter
import coil3.compose.rememberAsyncImagePainter
import kotlinx.coroutines.launch
import kotlin.math.abs

/**
 * Zdjęcie w przeglądarce: [id] adres zdjęcia (to samo zdjęcie w artykule i w treści pokazuje się raz), [adres] duża wersja
 * (2000 px przez img-webp-v2.php), [podpis] (źródło zdjęcia albo podpis z bloku), [opis] dla TalkBack (alt).
 */
data class ZdjeciePelne(val id: String, val adres: String?, val podpis: String, val opis: String) {
    companion object {
        fun bezPowtorzen(lista: List<ZdjeciePelne>): List<ZdjeciePelne> = lista.distinctBy { it.id }

        /** Id zdjęcia: pełny adres (to samo zdjęcie jako /uploads/… i https://tvml.pl/uploads/… liczy się raz). */
        fun id(adres: String): String = TekstHtml.pelnyAdres(adres) ?: adres

        /** Id zdjęcia artykułu (nad tytułem). */
        fun idGlownego(a: Artykul): String = id(a.obraz.ifEmpty { "glowne" })

        /**
         * Wszystkie zdjęcia artykułu po kolei, każde raz: zdjęcie artykułu, potem obrazy i galerie z bloków treści
         * ([bloki], TVML 2.5) albo obrazy z contentHtml ([html]), w dużej wersji (2000 px).
         */
        fun artykulu(a: Artykul, bloki: List<BlokTresci>?, html: List<Html.Blok>?): List<ZdjeciePelne> {
            val lista = mutableListOf<ZdjeciePelne>()
            a.miniatura(1200)?.let { maly ->
                lista += ZdjeciePelne(idGlownego(a), Siec.obraz(id(a.obraz), 2000).takeIf { a.obraz.isNotEmpty() } ?: maly, a.zrodloZdjecia, "")
            }
            if (bloki != null) lista += BlokTresci.zdjecia(bloki)
            else html?.filterIsInstance<Html.Blok.Obraz>()?.forEach { o ->
                val u = id(o.adres)
                lista += ZdjeciePelne(u, Siec.obraz(u, 2000), "", "")
            }
            return bezPowtorzen(lista)
        }
    }
}

/**
 * Otwarta przeglądarka: [wybrane] to id stukniętego zdjęcia, [artykul] artykuł, z którego są zdjęcia.
 * Listę [zdjecia] artykuł podmienia, gdy się zmieni (doszła pełna treść albo tłumaczenie). Przeglądarka zostaje wtedy
 * na oglądanym zdjęciu, a jeśli jeszcze żadnego nie pokazała (pusta lista), staje na stukniętym, nie na pierwszym
 * (jak iOS 2.12: raz otworzyło się „1 / 7” zamiast „3 / 7”).
 */
class Przeglad(val wybrane: String, zdjecia: List<ZdjeciePelne>, val artykul: Int? = null) {
    var zdjecia by mutableStateOf(zdjecia)
}

/** Co robi stuknięcie w zdjęcie: artykuł otwiera przeglądarkę na zdjęciu o tym id; poza artykułem null (zdjęcie bez akcji). */
val LocalOtworzZdjecie = staticCompositionLocalOf<((String) -> Unit)?> { null }

/**
 * Zdjęcie jako przycisk: nazwa [opis] albo „Zdjęcie” i podpowiedź „Otwiera zdjęcie na pełnym ekranie” (TalkBack);
 * to, co jest na zdjęciu (np. licznik „1/5” galerii), TalkBack pomija. Przycisk przed clearAndSetSemantics, bo ono
 * czyści wszystko, co stoi za nim.
 */
fun Modifier.powiekszaZdjecie(otworz: ((String) -> Unit)?, id: String, opis: String = ""): Modifier =
    if (otworz == null) this
    else this
        .clickable(
            role = Role.Button,
            onClickLabel = NapisyPogody.t("app.photo.enlarge", "Otwiera zdjęcie na pełnym ekranie", "Opens the photo full screen", "Відкриває фото на весь екран"),
        ) { otworz(id) }
        .clearAndSetSemantics { contentDescription = opis.ifEmpty { napisZdjecie() } }

private fun napisZdjecie() = NapisyPogody.t("app.photo.photo", "Zdjęcie", "Photo", "Фото")

/**
 * Przeglądarka zdjęć na pełnym ekranie (Karol 16.12.2026: „Po kliknięciu na zdjęcie może jakiś slider i duże zdjęcie?”),
 * tak jak PrzegladZdjec.swift na iPhonie (ios-tvml-29, 7b4288a):
 * - wszystkie zdjęcia artykułu po kolei (zdjęcie artykułu, potem obrazy i galerie z treści), od stukniętego,
 * - przesuwanie w bok, a strzałki na dole jako druga droga bez gestu (WCAG 2.5.1), na końcach przygaszone,
 * - powiększanie dwoma palcami do 4×, podwójne stuknięcie 2,5× w miejscu stuknięcia albo powrót do 1×,
 * - przeciągnięcie w pionie (bez powiększenia) zamyka: 140 dp albo szybkość 1000 dp/s; zdjęcie jedzie za palcem i blednie,
 * - jedno stuknięcie chowa i pokazuje paski: licznik „2 / 6” i X u góry, podpis (do 5 wierszy) i strzałki na dole,
 * - w żałobie zdjęcia w szarości, bez animacji przy „Bez animacji” albo „Usuń animacje”,
 * - TalkBack czyta „{opis}. Zdjęcie 2 z 6”, a przycisk Wstecz zamyka przeglądarkę.
 */
@Composable
fun PrzegladZdjecWidok(p: Przeglad, zamknij: () -> Unit) {
    val zdjecia = p.zdjecia
    // lista jeszcze nie doszła: czarne tło, kółko i X; strony powstaną dopiero z listą, więc od razu na stukniętym
    if (zdjecia.isEmpty()) {
        CzekanieNaZdjecia(zamknij)
        return
    }
    val ruch = Dostepnosc.ruch
    val zakres = rememberCoroutineScope()
    val strony = rememberPagerState(initialPage = zdjecia.indexOfFirst { it.id == p.wybrane }.coerceAtLeast(0)) { p.zdjecia.size }
    // id oglądanego zdjęcia: przy nowej liście przeglądarka zostaje na nim (a zanim cokolwiek pokazała, na stukniętym)
    var ogladane by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(zdjecia) {
        val i = zdjecia.indexOfFirst { it.id == (ogladane ?: p.wybrane) }
        if (i >= 0 && i != strony.currentPage) strony.scrollToPage(i)
        snapshotFlow { strony.settledPage }.collect { s -> zdjecia.getOrNull(s)?.let { ogladane = it.id } }
    }
    var paski by remember { mutableStateOf(true) }
    var powiekszone by remember { mutableStateOf(false) }
    val pionowo = remember { mutableFloatStateOf(0f) }
    val wejscie = remember { Animatable(if (ruch) 0f else 1f) }
    LaunchedEffect(Unit) { if (wejscie.value < 1f) wejscie.animateTo(1f, tween(180)) }
    BackHandler(onBack = zamknij)
    val prog = with(LocalDensity.current) { 140.dp.toPx() }

    fun przejdz(i: Int) {
        if (i !in zdjecia.indices) return
        zakres.launch { if (ruch) strony.animateScrollToPage(i) else strony.scrollToPage(i) }
    }

    BoxWithConstraints(
        Modifier.fillMaxSize()
            .graphicsLayer { alpha = wejscie.value }
            // tło blednie razem z przeciąganym zdjęciem
            .drawBehind { drawRect(Color.Black.copy(alpha = (1f - abs(pionowo.floatValue) / (prog * 4f)).coerceIn(0.3f, 1f))) },
    ) {
        val wysokosc = constraints.maxHeight.toFloat()
        HorizontalPager(
            state = strony,
            modifier = Modifier.fillMaxSize(),
            userScrollEnabled = !powiekszone,
            key = { zdjecia[it].id },
        ) { i ->
            val z = zdjecia[i]
            val numer = NapisyPogody.t("app.photo.count", "Zdjęcie {n} z {z}", "Photo {n} of {z}", "Фото {n} з {z}", "n" to "${i + 1}", "z" to "${zdjecia.size}")
            StronaZdjecia(
                z, z.opis.ifEmpty { napisZdjecie() } + ". " + numer,
                aktywna = i == strony.currentPage, ruch = ruch, pionowo = pionowo, wysokosc = wysokosc,
                stuk = { paski = !paski },
                powiekszenie = { if (i == strony.currentPage) powiekszone = it },
                zamknij = zamknij,
            )
        }

        val widac = paski && pionowo.floatValue == 0f
        // u góry: licznik i zamknięcie
        AnimatedVisibility(
            widac, Modifier.align(Alignment.TopCenter),
            enter = if (ruch) fadeIn() else EnterTransition.None, exit = if (ruch) fadeOut() else ExitTransition.None,
        ) {
            Row(
                Modifier.fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.55f), Color.Transparent)))
                    .statusBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                // licznik tylko dla oka: TalkBack czyta numer przy samym zdjęciu
                if (zdjecia.size > 1) Text(
                    "${strony.currentPage + 1} / ${zdjecia.size}",
                    Modifier.clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)).padding(horizontal = 12.dp, vertical = 6.dp)
                        .clearAndSetSemantics { },
                    color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold,
                )
                Spacer(Modifier.weight(1f))
                PrzyciskPrzegladu(Ikony.zamknij, tl("app.close", "Zamknij"), akcja = zamknij)
            }
        }
        // na dole: podpis i strzałki
        val podpis = zdjecia.getOrNull(strony.currentPage)?.podpis.orEmpty()
        if (podpis.isNotEmpty() || zdjecia.size > 1) AnimatedVisibility(
            widac, Modifier.align(Alignment.BottomCenter),
            enter = if (ruch) fadeIn() else EnterTransition.None, exit = if (ruch) fadeOut() else ExitTransition.None,
        ) {
            Column(
                Modifier.fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f))))
                    .navigationBarsPadding().padding(start = 16.dp, end = 16.dp, top = 32.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (podpis.isNotEmpty()) Text(
                    podpis, color = Color.White, fontSize = 14.sp, lineHeight = 19.sp, maxLines = 5, overflow = TextOverflow.Ellipsis,
                )
                if (zdjecia.size > 1) Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    PrzyciskPrzegladu(
                        Ikony.wstecz, NapisyPogody.t("app.photo.previous", "Poprzednie zdjęcie", "Previous photo", "Попереднє фото"),
                        aktywny = strony.currentPage > 0,
                    ) { przejdz(strony.currentPage - 1) }
                    Spacer(Modifier.weight(1f))
                    PrzyciskPrzegladu(
                        Ikony.dalej, NapisyPogody.t("app.photo.next", "Następne zdjęcie", "Next photo", "Наступне фото"),
                        aktywny = strony.currentPage < zdjecia.lastIndex,
                    ) { przejdz(strony.currentPage + 1) }
                }
            }
        }
    }
}

/** Okrągły przycisk 44 dp na ciemnym tle (X i strzałki); nieaktywny przygaszony do 35%. */
/** Przeglądarka bez zdjęć (lista jeszcze nie doszła): czarne tło, kółko ładowania i X; Wstecz też zamyka. */
@Composable
private fun CzekanieNaZdjecia(zamknij: () -> Unit) {
    BackHandler(onBack = zamknij)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        CircularProgressIndicator(Modifier.size(36.dp).align(Alignment.Center), color = Color.White.copy(alpha = 0.85f))
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp)) {
            Spacer(Modifier.weight(1f))
            PrzyciskPrzegladu(Ikony.zamknij, tl("app.close", "Zamknij"), akcja = zamknij)
        }
    }
}

@Composable
private fun PrzyciskPrzegladu(ikona: ImageVector, opis: String, aktywny: Boolean = true, akcja: () -> Unit) {
    Box(
        Modifier.size(44.dp).alpha(if (aktywny) 1f else 0.35f).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f))
            .clickable(enabled = aktywny, role = Role.Button, onClick = akcja)
            .semantics { contentDescription = opis },
        contentAlignment = Alignment.Center,
    ) { Icon(ikona, null, tint = Color.White, modifier = Modifier.size(22.dp)) }
}

/** Jedna strona: zdjęcie dopasowane do ekranu, powiększanie, przesuwanie powiększonego i przeciąganie w pionie do zamknięcia. */
@Composable
private fun StronaZdjecia(
    z: ZdjeciePelne,
    opis: String,
    aktywna: Boolean,
    ruch: Boolean,
    pionowo: MutableFloatState,
    wysokosc: Float,
    stuk: () -> Unit,
    powiekszenie: (Boolean) -> Unit,
    zamknij: () -> Unit,
) {
    val m = LocalMagazyn.current
    val zakres = rememberCoroutineScope()
    var skala by remember { mutableFloatStateOf(1f) }
    var przes by remember { mutableStateOf(Offset.Zero) }
    val aktualnyStuk by rememberUpdatedState(stuk)
    val aktualneZamkniecie by rememberUpdatedState(zamknij)
    val aktualnaAktywna by rememberUpdatedState(aktywna)
    // poza ekranem zdjęcie wraca do 1×
    LaunchedEffect(aktywna) {
        if (!aktywna) {
            skala = 1f
            przes = Offset.Zero
        }
    }
    val powiekszona = skala > 1.01f
    LaunchedEffect(powiekszona, aktywna) { if (aktywna) powiekszenie(powiekszona) }
    val gestosc = LocalDensity.current
    val prog = with(gestosc) { 140.dp.toPx() }
    val progPredkosci = with(gestosc) { 1000.dp.toPx() }
    var szer by remember { mutableFloatStateOf(1f) }
    var wys by remember { mutableFloatStateOf(1f) }

    // powiększone zdjęcie nie wyjeżdża poza ekran
    fun ustaw(s: Float, o: Offset) {
        val mx = szer * (s - 1f) / 2f
        val my = wys * (s - 1f) / 2f
        skala = s
        przes = Offset(o.x.coerceIn(-mx, mx), o.y.coerceIn(-my, my))
    }

    fun animujDo(s: Float, o: Offset) {
        if (!ruch) {
            ustaw(s, o)
            return
        }
        val s0 = skala
        val o0 = przes
        zakres.launch { animate(0f, 1f, animationSpec = tween(220)) { f, _ -> ustaw(s0 + (s - s0) * f, o0 + (o - o0) * f) } }
    }

    val obraz = rememberAsyncImagePainter(z.adres, contentScale = ContentScale.Fit)
    val stan by obraz.state.collectAsState()
    Box(
        Modifier.fillMaxSize().clipToBounds()
            .pointerInput(z.id) {
                detectTapGestures(
                    onTap = { aktualnyStuk() },
                    onDoubleTap = { punkt ->
                        szer = size.width.toFloat()
                        wys = size.height.toFloat()
                        if (skala > 1.01f) animujDo(1f, Offset.Zero)
                        // punkt pod palcem zostaje w miejscu: przesunięcie = (środek − punkt) × (2,5 − 1)
                        else animujDo(2.5f, (Offset(szer / 2f, wys / 2f) - punkt) * 1.5f)
                    },
                )
            }
            .pointerInput(z.id) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    szer = size.width.toFloat()
                    wys = size.height.toFloat()
                    // 0 jeszcze nie wiadomo, 1 powiększanie i przesuwanie, 2 zamykanie w pionie, 3 przewijanie stron (pager)
                    var tryb = 0
                    var droga = Offset.Zero
                    val predkosc = VelocityTracker()
                    val slop = viewConfiguration.touchSlop
                    do {
                        val zd = awaitPointerEvent()
                        zd.changes.firstOrNull()?.let { predkosc.addPosition(it.uptimeMillis, it.position) }
                        if (tryb != 3 && aktualnaAktywna) {
                            val palce = zd.changes.count { it.pressed }
                            when {
                                palce >= 2 -> {
                                    if (tryb == 2) pionowo.floatValue = 0f
                                    tryb = 1
                                    // punkt między palcami zostaje pod palcami: t' = t·z + (g − c)(1 − z) + przesunięcie
                                    val s1 = (skala * zd.calculateZoom()).coerceIn(1f, 4f)
                                    val zz = s1 / skala
                                    val g = zd.calculateCentroid(useCurrent = true)
                                    val c = Offset(szer / 2f, wys / 2f)
                                    ustaw(s1, przes * zz + (g - c) * (1f - zz) + zd.calculatePan())
                                    zd.changes.forEach { if (it.positionChanged()) it.consume() }
                                }
                                tryb == 1 || skala > 1.01f -> {
                                    tryb = 1
                                    ustaw(skala, przes + zd.calculatePan())
                                    zd.changes.forEach { if (it.positionChanged()) it.consume() }
                                }
                                tryb == 0 -> {
                                    droga += zd.calculatePan()
                                    if (abs(droga.y) > slop && abs(droga.y) > abs(droga.x)) tryb = 2
                                    else if (abs(droga.x) > slop) tryb = 3
                                }
                                tryb == 2 -> {
                                    pionowo.floatValue += zd.calculatePan().y
                                    zd.changes.forEach { it.consume() }
                                }
                            }
                        }
                    } while (zd.changes.any { it.pressed })
                    if (tryb == 2) {
                        val p0 = pionowo.floatValue
                        val v = predkosc.calculateVelocity().y
                        if (abs(p0) > prog || abs(v) > progPredkosci) {
                            if (!ruch) aktualneZamkniecie()
                            else zakres.launch {
                                val cel = if (p0 + v * 0.1f >= 0f) wysokosc else -wysokosc
                                animate(p0, cel, animationSpec = tween(180)) { w, _ -> pionowo.floatValue = w }
                                aktualneZamkniecie()
                            }
                        } else if (!ruch) {
                            pionowo.floatValue = 0f
                        } else {
                            zakres.launch { animate(p0, 0f, animationSpec = spring()) { w, _ -> pionowo.floatValue = w } }
                        }
                    }
                }
            }
            .semantics { contentDescription = opis },
        contentAlignment = Alignment.Center,
    ) {
        Image(
            painter = obraz,
            contentDescription = null,
            modifier = Modifier.fillMaxSize().graphicsLayer {
                scaleX = skala
                scaleY = skala
                translationX = przes.x
                val dol = if (aktywna) pionowo.floatValue else 0f
                translationY = przes.y + dol
                alpha = (1f - abs(dol) / (wysokosc * 0.9f)).coerceIn(0.2f, 1f)
            },
            contentScale = ContentScale.Fit,
            colorFilter = if (m.motyw.szarosc) filtrSzarosci else null,
        )
        when (stan) {
            is AsyncImagePainter.State.Error -> Text(
                NapisyPogody.t("app.photo.error", "Nie udało się wczytać zdjęcia.", "The photo could not be loaded.", "Не вдалося завантажити фото."),
                Modifier.padding(24.dp), color = Color.White, fontSize = 15.sp, textAlign = TextAlign.Center,
            )
            is AsyncImagePainter.State.Success -> Unit
            else -> CircularProgressIndicator(Modifier.size(36.dp), color = Color.White.copy(alpha = 0.85f))
        }
    }
}
