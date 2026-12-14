// Natywne Studio Rolek (Android, Compose) — podgląd na górze, oś czasu przewijana palcem z głowicą na środku,
// szczypnięcie = przybliżenie, pasek narzędzi zależny od zaznaczenia. Jak na iPhonie (EdytorRolki.swift).
package pl.tvml.panel.rolki

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import coil3.compose.AsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

private val Tlo = Color(0xFF0D0F14)
private val TloOsi = Color(0xFF0A0C11)
private val Zloty = Color(0xFFF5A623)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EdytorRolki(s: EdytorStan, zamknij: () -> Unit, wPrzegladarce: () -> Unit) {
    var arkusz by remember { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }
    val wybor = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { uris ->
        if (uris.isNotEmpty()) s.dodaj(uris)
    }
    fun dodaj() = wybor.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
    // systemowe „wstecz” = ✕ (zapis zmian, nie w trakcie wysyłki)
    androidx.activity.compose.BackHandler { s.zamknij(zamknij) }

    MaterialTheme(colorScheme = darkColorScheme(primary = Zloty, background = Tlo, surface = Color(0xFF171A21))) {
        Column(Modifier.fillMaxSize().background(Tlo).systemBarsPadding()) {
            // ── górny pasek ──
            Row(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButtonTekst("✕") { s.zamknij(zamknij) }
                Column(Modifier.weight(1f).padding(start = 4.dp)) {
                    Text(s.tytul, color = Color.White, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(s.zapis, color = Color.Gray, fontSize = 12.sp)
                }
                Box {
                    IconButtonTekst("⋯") { menu = true }
                    DropdownMenu(menu, { menu = false }) {
                        Slowniki.format.forEach { f ->
                            DropdownMenuItem({ Text("Format " + f.replace('x', ':') + if (s.projekt.format == f) "  ✓" else "") },
                                { menu = false; s.zmien { it.copy(format = f) } })
                        }
                        HorizontalDivider()
                        DropdownMenuItem({ Text("Logo TVML" + if (s.projekt.logo) "  ✓" else "") }, { menu = false; s.zmien { it.copy(logo = !it.logo) } })
                        DropdownMenuItem({ Text("Plansza końcowa" + if (s.projekt.koniecOn) "  ✓" else "") },
                            { menu = false; s.zmien { it.copy(koniecOn = !it.koniecOn) } })
                        HorizontalDivider()
                        DropdownMenuItem({ Text("Otwórz w edytorze panelu") }, { menu = false; s.zamknij(wPrzegladarce) })
                    }
                }
                val renderTrwa = s.render?.stan == "kolejka" || s.render?.stan == "render"
                Button({ s.renderuj() }, enabled = s.projekt.klipy.isNotEmpty() && s.wysylanie.isEmpty() && !renderTrwa,
                    colors = ButtonDefaults.buttonColors(containerColor = Zloty, contentColor = Color.Black),
                    contentPadding = PaddingValues(horizontal = 14.dp)) { Text("Utwórz film", fontWeight = FontWeight.Bold) }
            }

            // ── podgląd ──
            Box(Modifier.weight(1f).fillMaxWidth().padding(vertical = 6.dp), contentAlignment = Alignment.Center) {
                Podglad(s, Modifier.aspectRatio(s.projekt.proporcje, matchHeightConstraintsFirst = true)) { dodaj() }
            }

            // ── sterowanie ──
            Row(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("${czasTekst(s.czas)} / ${czasTekst(s.projekt.calosc)}", color = Color.Gray, fontSize = 13.sp, modifier = Modifier.weight(1f))
                Box(Modifier.size(46.dp).clip(CircleShape).background(Color.White).clickable { s.graj() }, contentAlignment = Alignment.Center) {
                    Text(if (s.gra) "❚❚" else "▶", color = Color.Black, fontSize = 18.sp)
                }
                Row(Modifier.weight(1f), horizontalArrangement = Arrangement.End) {
                    IconButtonTekst("↶", s.mozeCofnac) { s.cofnij() }
                    IconButtonTekst("↷", s.mozePonowic) { s.ponow() }
                }
            }

            OsCzasu(s, Modifier.fillMaxWidth().height(176.dp))
            Pasek(s, dodaj = { dodaj() }, otworz = { arkusz = it }, wPrzegladarce = { s.pauza(); wPrzegladarce() })
        }

        if (s.blad != null) {
            AlertDialog({ s.blad = null }, confirmButton = { TextButton({ s.blad = null }) { Text("OK") } },
                title = { Text("Studio Rolek") }, text = { Text(s.blad ?: "") })
        } else if (s.niedokonczone.isNotEmpty() && !s.laduje) {
            val n = s.niedokonczone.size
            AlertDialog({ s.niedokonczone.clear() },
                confirmButton = { TextButton({ s.usunNiedokonczone() }) { Text("Usuń je") } },
                dismissButton = { TextButton({ s.niedokonczone.clear() }) { Text("Zostaw") } },
                title = { Text("Niedokończone pliki") },
                text = { Text("Wysyłka " + (if (n == 1) "jednego pliku" else "$n plików") + " się nie dokończyła. Dopóki są w rolce, film się nie złoży. Usunąć je? Potem dodaj je jeszcze raz.") })
        }
        s.komunikat?.let { t ->
            Box(Modifier.fillMaxSize().padding(bottom = 90.dp, start = 20.dp, end = 20.dp), contentAlignment = Alignment.BottomCenter) {
                Text(t, Modifier.background(Color.Black.copy(alpha = 0.85f), RoundedCornerShape(50)).padding(horizontal = 16.dp, vertical = 10.dp),
                    color = Color.White, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
            }
        }
        arkusz?.let { a ->
            ModalBottomSheet({ arkusz = null }) {
                when (a) {
                    "napis" -> EdycjaNapisu(s) { arkusz = null }
                    "galeria" -> GaleriaMuzyki(s) { arkusz = null }
                    else -> ArkuszSuwaka(s, a)
                }
                Spacer(Modifier.height(24.dp))
            }
        }
    }
}

@Composable
private fun IconButtonTekst(t: String, wlaczony: Boolean = true, akcja: () -> Unit) {
    Box(Modifier.size(44.dp).clip(CircleShape).clickable(enabled = wlaczony, onClick = akcja), contentAlignment = Alignment.Center) {
        Text(t, color = if (wlaczony) Color.White else Color.DarkGray, fontSize = 22.sp)
    }
}

// ── podgląd ──

@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
@Composable
private fun Podglad(s: EdytorStan, mod: Modifier, dodaj: () -> Unit) {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val gracz = remember { ExoPlayer.Builder(ctx).build().apply { repeatMode = Player.REPEAT_MODE_OFF } }
    val muzyka = remember { ExoPlayer.Builder(ctx).build() }
    DisposableEffect(Unit) {
        // zegar edytora stoi, gdy odtwarzacz czeka na dane z sieci (inaczej obraz by się rozjechał z osią)
        val sluchacz = object : Player.Listener {
            override fun onPlaybackStateChanged(stan: Int) { s.buforuje = stan == Player.STATE_BUFFERING && gracz.playWhenReady }
        }
        gracz.addListener(sluchacz)
        onDispose { gracz.removeListener(sluchacz); gracz.release(); muzyka.release(); s.buforuje = false }
    }
    val p = s.projekt
    // Odtwarzacz dostaje tylko klipy wideo (przycięte); zdjęcia rysuje Compose. indeksy[i] = pozycja klipu i na liście.
    val indeksy = remember(s.wersjaPodgladu, s.media.size) {
        val mapa = HashMap<Int, Int>()
        val lista = ArrayList<MediaItem>()
        p.klipy.forEachIndexed { i, k ->
            val m = s.media[k.m] ?: return@forEachIndexed
            val src = s.zrodlo(m) ?: return@forEachIndexed
            if (m.typ != "wideo") return@forEachIndexed
            mapa[i] = lista.size
            lista.add(MediaItem.Builder().setUri(src).setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder().setStartPositionMs((k.od * 1000).toLong()).setEndPositionMs((k.koniec * 1000).toLong()).build()
            ).build())
        }
        gracz.setMediaItems(lista)
        gracz.prepare()
        // muzyka pod całą rolką
        val mm = s.media[p.muzyka.m]?.let { s.zrodlo(it) }
        if (mm != null) { muzyka.setMediaItem(MediaItem.fromUri(mm)); muzyka.prepare() } else muzyka.clearMediaItems()
        mapa
    }
    val i = p.klipW(s.czas)
    val k = i?.let { p.klipy.getOrNull(it) }
    val md = k?.let { s.media[it.m] }
    // Zegar edytora prowadzi odtwarzacz: właściwy klip, pozycja, tempo i głośność. W trakcie grania przeskakujemy tylko
    // przy zmianie klipu albo dużym rozjeździe (częste seekTo zacina obraz).
    LaunchedEffect(s.czas, s.gra, indeksy) {
        val idx = i?.let { indeksy[it] }
        if (i == null || k == null || idx == null) {
            gracz.playWhenReady = false
        } else {
            val poz = ((s.czas - p.poczatki[i]) * maxOf(0.25, k.tempo) * 1000).toLong()   // pozycja w przyciętym klipie
            gracz.playbackParameters = PlaybackParameters(k.tempo.toFloat())
            gracz.volume = k.glos.toFloat().coerceIn(0f, 1f)
            val rozjazd = abs(gracz.currentPosition - poz)
            if (gracz.currentMediaItemIndex != idx || (!s.gra && rozjazd > 40) || (s.gra && rozjazd > 1000)) gracz.seekTo(idx, poz)
            gracz.playWhenReady = s.gra
        }
        if (muzyka.mediaItemCount > 0) {
            val pm = ((p.muzyka.od + s.czas) * 1000).toLong()
            muzyka.volume = p.muzyka.glos.toFloat().coerceIn(0f, 1f)
            if ((!s.gra && abs(muzyka.currentPosition - pm) > 40) || (s.gra && abs(muzyka.currentPosition - pm) > 1000)) muzyka.seekTo(pm)
            muzyka.playWhenReady = s.gra && !s.buforuje
        }
    }
    BoxWithConstraints(mod.clip(RoundedCornerShape(10.dp)).background(Color.Black).clickable { s.graj() }, contentAlignment = Alignment.Center) {
        // dp podglądu na 1 piksel gotowego filmu (napisy w tych samych proporcjach co w filmie)
        val skala = maxWidth.value / (if (p.format == "16x9") 1920f else 1080f)
        val dopasuj = k?.kadr == "dopasuj"
        val lustro = k?.lustro == true
        AndroidView({ c -> PlayerView(c).apply { useController = false; player = gracz; setShutterBackgroundColor(android.graphics.Color.BLACK) } },
            Modifier.fillMaxSize(),
            update = { v ->
                v.resizeMode = if (dopasuj) AspectRatioFrameLayout.RESIZE_MODE_FIT else AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                v.scaleX = if (lustro) -1f else 1f
            })
        if (md?.typ == "obraz") {
            // czarne tło zakrywa ostatnią klatkę poprzedniego filmu
            Box(Modifier.fillMaxSize().background(Color.Black))
            AsyncImage(s.zrodlo(md), null, Modifier.fillMaxSize().graphicsLayer { scaleX = if (lustro) -1f else 1f },
                contentScale = if (dopasuj) ContentScale.Fit else ContentScale.Crop)
        } else if (k == null || md == null || s.zrodlo(md) == null) {
            Box(Modifier.fillMaxSize().background(Color.Black))
        }
        p.napisy.forEach { n -> if (s.czas >= n.od && s.czas <= n.koniec) NapisNaPodgladzie(n, skala) }
        if (k != null && k.filtr != "brak") {
            Text("Filtr „${Slowniki.nazwa(k.filtr)}” zobaczysz w gotowym filmie", Modifier.align(Alignment.TopCenter).padding(top = 8.dp)
                .background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 3.dp),
                color = Color.White, fontSize = 11.sp)
        }
        if (s.buforuje && s.gra) CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 2.dp)
        if (p.klipy.isEmpty() && !s.laduje && s.wczytano) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text("Dodaj nagrania z telefonu", color = Color.White, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(10.dp))
                Button(dodaj) { Text("Dodaj nagrania") }
            }
        }
        s.render?.let { r -> RenderNakladka(r) { s.render = null } }
        if (s.laduje) CircularProgressIndicator(color = Zloty)
    }
}

@Composable
private fun BoxScope.NapisNaPodgladzie(n: Napis, skala: Float) {
    val (tlo, kolorTekstu) = when (n.styl) {
        "tabliczka", "pilne", "czarny_pasek" -> Color.Black.copy(alpha = 0.75f) to null
        "bialy_pasek" -> Color.White.copy(alpha = 0.9f) to Color.Black
        "zolty" -> Color(0xFFFFD60A) to Color.Black
        else -> Color.Transparent to null
    }
    val wyrownanie = when (n.poz) { "gora" -> Alignment.TopCenter; "srodek" -> Alignment.Center; else -> Alignment.BottomCenter }
    // skala = dp na piksel filmu, więc rozmiary jak w gotowym filmie (64 px tekstu, 180 px marginesu)
    Text(n.t, Modifier.align(wyrownanie).padding(vertical = (180 * skala).dp, horizontal = (40 * skala).dp)
        .background(tlo, RoundedCornerShape(6.dp)).padding(horizontal = (20 * skala).dp, vertical = (8 * skala).dp),
        color = kolorTekstu ?: kolor(n.kolor), fontSize = (64 * skala * n.rozmiar).sp.coerceAtLeastSp(9f),
        fontWeight = FontWeight.Black, textAlign = TextAlign.Center,
        style = LocalTextStyle.current.copy(shadow = androidx.compose.ui.graphics.Shadow(Color.Black.copy(alpha = 0.8f), blurRadius = 6f)))
}

private fun androidx.compose.ui.unit.TextUnit.coerceAtLeastSp(min: Float) = if (value < min) min.sp else this

@Composable
private fun RenderNakladka(r: StanRenderu, zamknij: () -> Unit) {
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.7f)), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(24.dp)) {
            when (r.stan) {
                "gotowa" -> {
                    Text("✓", color = Color(0xFF34C759), fontSize = 40.sp)
                    Text("Film gotowy", color = Color.White, fontWeight = FontWeight.Bold)
                    Text("Pobierz go albo opublikuj na FB/IG w panelu.", color = Color.LightGray, fontSize = 13.sp, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(10.dp)); Button(zamknij) { Text("OK") }
                }
                "blad" -> {
                    Text(r.komunikat.ifEmpty { "Nie udało się złożyć filmu." }, color = Color.White, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(10.dp)); Button(zamknij) { Text("OK") }
                }
                else -> {
                    LinearProgressIndicator({ r.postep / 100f }, Modifier.width(180.dp), color = Zloty)
                    Spacer(Modifier.height(10.dp))
                    Text(if (r.stan == "kolejka") "Czeka w kolejce…" else "Serwer składa film… ${r.postep}%", color = Color.White, fontWeight = FontWeight.Bold)
                    if (r.komunikat.isNotEmpty()) Text(r.komunikat, color = Color.Gray, fontSize = 12.sp, textAlign = TextAlign.Center)
                }
            }
        }
    }
}

// ── oś czasu ──

@Composable
private fun OsCzasu(s: EdytorStan, mod: Modifier) {
    val przewijanie = rememberScrollState()
    val gestosc = LocalDensity.current
    val pxNaS = with(gestosc) { s.px.dp.toPx() }
    // Palec przewija oś → czas; odtwarzanie przesuwa oś.
    LaunchedEffect(przewijanie.value, przewijanie.isScrollInProgress) {
        if (przewijanie.isScrollInProgress) { if (s.gra) s.pauza(); s.skocz(przewijanie.value / pxNaS.toDouble()) }
    }
    LaunchedEffect(s.czas, pxNaS) {
        if (!przewijanie.isScrollInProgress) {
            val cel = (s.czas * pxNaS).roundToInt()
            if (abs(przewijanie.value - cel) > 1) przewijanie.scrollTo(cel)
        }
    }
    BoxWithConstraints(mod.background(TloOsi)
        // dwa palce = przybliżenie osi (jeden palec przewija normalnie)
        .pointerInput(Unit) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false)
                do {
                    val e = awaitPointerEvent(PointerEventPass.Initial)
                    if (e.changes.count { it.pressed } >= 2) {
                        val z = e.calculateZoom()
                        if (z != 1f) s.px = (s.px * z).coerceIn(12f, 320f)
                        e.changes.forEach { it.consume() }
                    }
                } while (e.changes.any { it.pressed })
            }
        }) {
        val pol = maxWidth / 2
        val szer = (s.projekt.calosc * s.px).dp.coerceAtLeast(1.dp)
        Row(Modifier.fillMaxSize().horizontalScroll(przewijanie)) {
            Spacer(Modifier.width(pol))
            // stuknięcie w oś przestawia głowicę w to miejsce (i zdejmuje zaznaczenie)
            Box(Modifier.width(szer).fillMaxHeight().pointerInput(pxNaS) {
                detectTapGestures { o -> s.zaznaczenie = null; s.pauza(); s.skocz(o.x / pxNaS.toDouble()) }
            }) {
                Skala(s, Modifier.padding(top = 4.dp).height(18.dp))
                SciezkaKlipow(s, Modifier.padding(top = 26.dp).height(62.dp))
                SciezkaNapisow(s, Modifier.padding(top = 96.dp).height(30.dp))
                if (s.projekt.muzyka.m.isNotEmpty()) SciezkaMuzyki(s, Modifier.padding(top = 134.dp).height(30.dp).width(szer))
            }
            Spacer(Modifier.width(pol))
        }
        // głowica
        Box(Modifier.align(Alignment.TopCenter).width(2.dp).fillMaxHeight().background(Color.White))
        Box(Modifier.align(Alignment.TopCenter).size(10.dp).clip(CircleShape).background(Color.White))
    }
}

@Composable
private fun Skala(s: EdytorStan, mod: Modifier) {
    val krok = if (s.px > 120) 1 else if (s.px > 40) 5 else 10
    Box(mod) {
        var t = 0
        while (t <= s.projekt.calosc) {
            Text("%d:%02d".format(t / 60, t % 60), Modifier.offset(x = (t * s.px).dp - 12.dp), color = Color.Gray, fontSize = 10.sp)
            t += krok
        }
    }
}

@Composable
private fun SciezkaKlipow(s: EdytorStan, mod: Modifier) {
    val p = s.projekt
    val starty = p.poczatki
    Box(mod) {
        p.klipy.forEachIndexed { i, k ->
            key(k.klucz) {
                BlokKlipu(s, i, k, Modifier.offset(x = (starty[i] * s.px).dp).width(((p.widoczne(i) * s.px).dp - 2.dp).coerceAtLeast(8.dp)).height(62.dp))
            }
        }
    }
}

@Composable
private fun BlokKlipu(s: EdytorStan, i: Int, k: Klip, mod: Modifier) {
    val zazn = s.zaznaczenie == Zaznaczenie.KlipZ(i)
    val gestosc = LocalDensity.current
    Box(mod) {
        Box(Modifier.fillMaxSize().clip(RoundedCornerShape(8.dp)).background(Color(0xFF262626))
            .border(2.dp, if (zazn) Color.White else Color.Transparent, RoundedCornerShape(8.dp))
            .clickable { s.zaznaczKlip(i) }) {
            Miniatury(s, k)
            s.wysylanie[k.m]?.let { w ->
                Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.5f)), contentAlignment = Alignment.Center) {
                    LinearProgressIndicator({ w }, Modifier.padding(horizontal = 8.dp).fillMaxWidth(), color = Color.Yellow)
                }
            }
            Text("%.1f s".format(k.dlugosc), Modifier.padding(4.dp).background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(4.dp))
                .padding(horizontal = 4.dp), color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Bold)
            if (k.przejscie != "brak") Text("⧉", Modifier.align(Alignment.BottomEnd).padding(3.dp).clip(CircleShape).background(Color.White)
                .padding(horizontal = 4.dp), color = Color.Black, fontSize = 10.sp)
        }
        if (zazn) {
            // Uchwyty przycinania: lewy zmienia początek, prawy koniec (w sekundach nagrania, z tempem).
            // aktualny klip (np. po zmianie prędkości) — gest nie może liczyć ze starego tempa
            val biezacy by rememberUpdatedState(k)
            for (lewy in listOf(true, false)) {
                var start by remember { mutableStateOf<Pair<Double, Double>?>(null) }
                var dx by remember { mutableStateOf(0f) }
                Box(Modifier.align(if (lewy) Alignment.CenterStart else Alignment.CenterEnd).offset(x = if (lewy) (-9).dp else 9.dp)
                    .width(18.dp).fillMaxHeight().clip(RoundedCornerShape(4.dp)).background(Color.White)
                    .pointerInput(i, lewy) {
                        detectHorizontalDragGestures(
                            onDragStart = { s.projekt.klipy.getOrNull(i)?.let { kk -> start = kk.od to kk.koniec; dx = 0f; s.pauza() } },
                            onDragEnd = {
                                val nowy = s.projekt.klipy.getOrNull(i); val st = start
                                if (nowy != null && st != null) {
                                    s.naZywo(s.projekt.copy(klipy = s.projekt.klipy.toMutableList().also { it[i] = nowy.copy(od = st.first, koniec = st.second) }))
                                    s.zmienKlip(i) { nowy }
                                }
                                start = null
                            },
                        ) { ch, d ->
                            ch.consume()
                            val st = start ?: return@detectHorizontalDragGestures
                            dx += d
                            val kb = biezacy
                            val dt = dx / with(gestosc) { s.px.dp.toPx() } * maxOf(0.25, kb.tempo)
                            val obraz = s.media[kb.m]?.typ == "obraz"
                            val maks = if (obraz) 30.0 else maxOf(s.media[kb.m]?.dlugosc ?: 0.0, st.second)
                            val kk = s.projekt.klipy.getOrNull(i) ?: return@detectHorizontalDragGestures
                            val nowy = if (lewy) {
                                if (obraz) kk.copy(od = 0.0, koniec = (st.second - dt).coerceIn(0.5, 30.0))
                                else kk.copy(od = (st.first + dt).coerceIn(0.0, st.second - 0.3))
                            } else kk.copy(koniec = (st.second + dt).coerceIn(st.first + 0.3, maks))
                            s.naZywo(s.projekt.copy(klipy = s.projekt.klipy.toMutableList().also { it[i] = nowy }))
                        }
                    }, contentAlignment = Alignment.Center) {
                    Box(Modifier.width(2.dp).height(18.dp).background(Color.Black))
                }
            }
        }
    }
}

/** Miniatury klatek z nagrania (pamięć podręczna na czas edycji). */
private val pamiecMiniatur = HashMap<String, Bitmap?>()
private val kolejkaMiniatur = Semaphore(2)

@Composable
private fun Miniatury(s: EdytorStan, k: Klip) {
    val m = s.media[k.m] ?: return
    val src = s.zrodlo(m) ?: return
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val n = (maxWidth / 46.dp).toInt().coerceAtLeast(1)
        Row(Modifier.fillMaxSize()) {
            repeat(n) { j ->
                Box(Modifier.weight(1f).fillMaxHeight()) {
                    if (m.typ == "obraz") {
                        AsyncImage(src, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    } else {
                        val t = ((k.od + (k.koniec - k.od) * j / n) * 2).roundToInt() / 2.0
                        val klucz = "${m.id}@$t"
                        var bmp by remember(klucz) { mutableStateOf(pamiecMiniatur[klucz]) }
                        LaunchedEffect(klucz) {
                            if (bmp == null && !pamiecMiniatur.containsKey(klucz)) {
                                bmp = kolejkaMiniatur.withPermit { withContext(Dispatchers.IO) { klatka(src, t) } }
                                pamiecMiniatur[klucz] = bmp
                            }
                        }
                        bmp?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
                    }
                }
            }
        }
    }
}

private fun klatka(src: String, t: Double): Bitmap? {
    val r = MediaMetadataRetriever()
    return try {
        if (src.startsWith("http")) r.setDataSource(src, HashMap()) else r.setDataSource(android.net.Uri.parse(src).path)
        val b = r.getFrameAtTime((t * 1_000_000).toLong(), MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: return null
        val skala = 160f / maxOf(b.width, b.height)
        Bitmap.createScaledBitmap(b, (b.width * skala).toInt().coerceAtLeast(1), (b.height * skala).toInt().coerceAtLeast(1), true)
    } catch (e: Exception) { null } finally { r.release() }
}

@Composable
private fun SciezkaNapisow(s: EdytorStan, mod: Modifier) {
    val gestosc = LocalDensity.current
    Box(mod) {
        s.projekt.napisy.forEachIndexed { i, n ->
            key(n.klucz) {
                val zazn = s.zaznaczenie == Zaznaczenie.NapisZ(i)
                var dx by remember { mutableStateOf(0f) }
                Box(Modifier.offset(x = (n.od * s.px).dp + with(gestosc) { dx.toDp() })
                    .width((((n.koniec - n.od) * s.px).dp - 2.dp).coerceAtLeast(16.dp)).height(28.dp)
                    .clip(RoundedCornerShape(7.dp)).background(Color(0xFF6E29D9))
                    .border(2.dp, if (zazn) Color.White else Color.Transparent, RoundedCornerShape(7.dp))
                    .clickable { s.zaznaczenie = if (zazn) null else Zaznaczenie.NapisZ(i) }
                    .then(if (!zazn) Modifier else Modifier.pointerInput(i) {
                        // zaznaczony napis przesuwa się palcem po osi
                        detectHorizontalDragGestures(onDragEnd = {
                            val dt = dx / with(gestosc) { s.px.dp.toPx() }
                            dx = 0f
                            s.zmienNapis(i) { m -> val d = m.koniec - m.od; val od = (m.od + dt).coerceIn(0.0, maxOf(0.0, s.projekt.calosc - 0.2)); m.copy(od = od, koniec = od + d) }
                        }) { ch, d -> ch.consume(); dx += d }
                    }), contentAlignment = Alignment.CenterStart) {
                    Text("T  " + n.t, Modifier.padding(horizontal = 8.dp), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun SciezkaMuzyki(s: EdytorStan, mod: Modifier) {
    val zazn = s.zaznaczenie == Zaznaczenie.MuzykaZ
    Box(mod.clip(RoundedCornerShape(7.dp)).background(Color(0xFF145430)).border(2.dp, if (zazn) Color.White else Color.Transparent, RoundedCornerShape(7.dp))
        .clickable { s.zaznaczenie = if (zazn) null else Zaznaczenie.MuzykaZ }, contentAlignment = Alignment.CenterStart) {
        Text("♪  " + (s.media[s.projekt.muzyka.m]?.nazwa ?: "Muzyka"), Modifier.padding(horizontal = 8.dp), color = Color.White, fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

// ── pasek narzędzi ──

@Composable
private fun Pasek(s: EdytorStan, dodaj: () -> Unit, otworz: (String) -> Unit, wPrzegladarce: () -> Unit) {
    var menuFiltr by remember { mutableStateOf(false) }
    var menuPrzejscie by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().height(68.dp).background(Tlo).horizontalScroll(rememberScrollState()).padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        if (s.zaznaczenie != null) Narzedzie("Wróć", "‹") { s.zaznaczenie = null }
        when (val z = s.zaznaczenie) {
            is Zaznaczenie.KlipZ -> {
                val i = z.i
                val obraz = s.projekt.klipy.getOrNull(i)?.let { s.czyObraz(it) } == true
                Narzedzie("Podziel", "✂") { s.podziel() }
                if (!obraz) {
                    // zdjęcie nie ma tempa ani dźwięku (serwer i tak ustawia tempo 1)
                    Narzedzie("Prędkość", "⏩") { otworz("tempo") }
                    Narzedzie("Głośność", "🔊") { otworz("glos") }
                }
                Box {
                    Narzedzie("Filtr", "◐") { menuFiltr = true }
                    DropdownMenu(menuFiltr, { menuFiltr = false }) {
                        Slowniki.filtr.forEach { f -> DropdownMenuItem({ Text(Slowniki.nazwa(f)) }, { menuFiltr = false; s.zmienKlip(i) { it.copy(filtr = f) } }) }
                    }
                }
                Box {
                    Narzedzie("Przejście", "⧉") { menuPrzejscie = true }
                    DropdownMenu(menuPrzejscie, { menuPrzejscie = false }) {
                        Slowniki.przejscie.forEach { f -> DropdownMenuItem({ Text(Slowniki.nazwa(f)) }, {
                            menuPrzejscie = false; s.zmienKlip(i) { it.copy(przejscie = f) }
                            if (f != "brak") s.pokaz(if (i + 1 < s.projekt.klipy.size) "Przejście do następnego klipu zobaczysz w gotowym filmie." else "Przejście działa tylko między klipami — ten jest ostatni.")
                        }) }
                    }
                }
                Narzedzie("Kadr", "⛶") { s.zmienKlip(i) { it.copy(kadr = if (it.kadr == "dopasuj") "wypelnij" else "dopasuj") } }
                Narzedzie("Lustro", "⇋") { s.zmienKlip(i) { it.copy(lustro = !it.lustro) } }
                Narzedzie("W lewo", "←") { s.przesun(-1) }
                Narzedzie("W prawo", "→") { s.przesun(1) }
                Narzedzie("Duplikuj", "⧉+") { s.duplikuj() }
                Narzedzie("Usuń", "🗑", Color(0xFFFF453A)) { s.usun() }
            }
            is Zaznaczenie.NapisZ -> {
                Narzedzie("Edytuj", "✎") { otworz("napis") }
                Narzedzie("Duplikuj", "⧉+") { s.duplikuj() }
                Narzedzie("Usuń", "🗑", Color(0xFFFF453A)) { s.usun() }
            }
            Zaznaczenie.MuzykaZ -> {
                Narzedzie("Głośność", "🔊") { otworz("muzyka") }
                Narzedzie("Usuń", "🗑", Color(0xFFFF453A)) { s.usun() }
            }
            null -> {
                Narzedzie("Dodaj", "＋") { dodaj() }
                Narzedzie("Tekst", "T") { s.dodajNapis(); otworz("napis") }
                Narzedzie("Podziel", "✂") { s.podziel() }
                if (s.projekt.muzyka.m.isNotEmpty()) Narzedzie("Muzyka", "♪") { otworz("muzyka") }
                Narzedzie("Muzyka z galerii", "♫") { s.pauza(); otworz("galeria") }
            }
        }
    }
}

@Composable
private fun Narzedzie(tytul: String, ikona: String, kolor: Color = Color.White, akcja: () -> Unit) {
    Column(Modifier.widthIn(min = 64.dp).fillMaxHeight().clickable(onClick = akcja).padding(horizontal = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(ikona, color = kolor, fontSize = 20.sp)
        Text(tytul, color = kolor, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

// ── arkusze ──

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun EdycjaNapisu(s: EdytorStan, gotowe: () -> Unit) {
    val i = s.zaznaczonyNapis ?: return
    val n = s.projekt.napisy[i]
    var tekst by remember(i) { mutableStateOf(n.t) }
    Column(Modifier.padding(horizontal = 20.dp).verticalScrollSafe()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Napis", fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.weight(1f))
            TextButton({ val t = tekst.trim(); if (t.isNotEmpty()) s.zmienNapis(i) { it.copy(t = t) }; gotowe() }) { Text("Gotowe") }
        }
        OutlinedTextField(tekst, { tekst = it }, Modifier.fillMaxWidth(), maxLines = 4)
        Wybor("Styl", Slowniki.styl, n.styl) { v -> s.zmienNapis(i) { it.copy(styl = v) } }
        Wybor("Animacja", Slowniki.anim, n.anim) { v -> s.zmienNapis(i) { it.copy(anim = v) } }
        Wybor("Miejsce", Slowniki.poz, n.poz) { v -> s.zmienNapis(i) { it.copy(poz = v) } }
        Text("Kolor", Modifier.padding(top = 12.dp), color = Color.Gray)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("#ffffff", "#ffd60a", "#f5a623", "#ff453a", "#34c759", "#0a84ff", "#bf5af2", "#000000").forEach { c ->
                Box(Modifier.padding(top = 6.dp).size(32.dp).clip(CircleShape).background(kolor(c))
                    .border(2.dp, if (n.kolor.equals(c, true)) Zloty else Color.Gray, CircleShape)
                    .clickable { s.zmienNapis(i) { it.copy(kolor = c) } })
            }
        }
        Text("Wielkość", Modifier.padding(top = 12.dp), color = Color.Gray)
        var w by remember(i) { mutableStateOf(n.rozmiar.toFloat()) }
        Slider(w, { w = it }, valueRange = 0.6f..1.8f, onValueChangeFinished = { s.zmienNapis(i) { it.copy(rozmiar = (w * 10).roundToInt() / 10.0) } })
    }
}

@Composable
private fun Modifier.verticalScrollSafe() = this.then(Modifier.verticalScroll(rememberScrollState()))

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Wybor(tytul: String, opcje: List<String>, wybrana: String, zmien: (String) -> Unit) {
    Text(tytul, Modifier.padding(top = 12.dp), color = Color.Gray)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        opcje.forEach { o -> FilterChip(o == wybrana, { zmien(o) }, { Text(Slowniki.nazwa(o)) }) }
    }
}

@Composable
private fun ArkuszSuwaka(s: EdytorStan, rodzaj: String) {
    val i = s.zaznaczonyKlip
    val start = when (rodzaj) {
        "tempo" -> i?.let { s.projekt.klipy[it].tempo } ?: 1.0
        "glos" -> i?.let { s.projekt.klipy[it].glos } ?: 1.0
        else -> s.projekt.muzyka.glos
    }
    var w by remember { mutableStateOf(start.toFloat()) }
    val zakres = when (rodzaj) { "tempo" -> 0.25f..4f; "glos" -> 0f..2f; else -> 0f..1.5f }
    Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(when (rodzaj) { "tempo" -> "Prędkość klipu"; "glos" -> "Głośność nagrania"; else -> "Głośność muzyki" }, fontWeight = FontWeight.Bold)
        Text(if (rodzaj == "tempo") "%.2f×".format(w) else "${(w * 100).roundToInt()}%", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Slider(w, { w = it }, valueRange = zakres, onValueChangeFinished = {
            val v = (w * 100).roundToInt() / 100.0
            when (rodzaj) {
                "tempo" -> i?.let { s.zmienKlip(it) { k -> k.copy(tempo = v) } }
                "glos" -> i?.let { s.zmienKlip(it) { k -> k.copy(glos = v) } }
                else -> s.zmien { it.copy(muzyka = it.muzyka.copy(glos = v)) }
            }
        })
    }
}

private fun kolor(hex: String): Color = runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(Color.White)

private fun czasTekst(t: Double): String {
    val s = maxOf(0.0, t)
    return "%d:%04.1f".format((s / 60).toInt(), s % 60)
}
