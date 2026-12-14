// Natywne Studio Rolek (Android) — podgląd „jak w gotowym filmie”: dwa odtwarzacze na zmianę (klipy parzyste i nieparzyste),
// żeby przejście pokazywało oba klipy naraz. Filtr, kadr (z rozmytym tłem), ruch, lustro i przejścia liczone na żywo,
// tak jak w edytorze panelu (efektPrz w panel-studio-rolek.js) i na iPhonie (Podglad.swift).
package pl.tvml.panel.rolki

import android.graphics.Bitmap
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.view.TextureView
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.zIndex
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.exoplayer.ExoPlayer
import coil3.compose.AsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/** Wygląd jednej warstwy w danej chwili przejścia. */
private class Styl(
    val alfa: Float = 1f, val tx: Float = 0f, val ty: Float = 0f, val sx: Float = 1f, val sy: Float = 1f,
    val ksztalt: Shape? = null, val rozmycie: Float = 0f,
)

private class Efekt(val a: Styl, val b: Styl, val aNaGorze: Boolean = false, val blysk: Float = 0f, val kolor: Color = Color.White)

/** a = klip, który się kończy, b = klip, który wchodzi; q = 0…1 (jak efektPrz w panelu). */
private fun efekt(rodz: String, q: Float, w: Float, h: Float, px: Float): Efekt {
    val s = if (q < .5f) 2 * q * q else 1 - (-2 * q + 2).pow(2) / 2
    val prze = sqrt((w * w + h * h) / 2)
    fun kolo(r: Float) = GenericShape { size, _ -> addOval(Rect(Offset(size.width / 2, size.height / 2), max(0.01f, r))) }
    fun prost(r: Rect) = GenericShape { _, _ -> addRect(r) }
    return when (rodz) {
        "przesun" -> Efekt(Styl(ty = -s * h), Styl(ty = (1 - s) * h))
        "wjazd_g" -> Efekt(Styl(ty = s * h), Styl(ty = -(1 - s) * h))
        "wygladz", "wjazd_p" -> Efekt(Styl(tx = -s * w), Styl(tx = (1 - s) * w))
        "zoom" -> Efekt(Styl(sx = 1 + .8f * s, sy = 1 + .8f * s, alfa = 1 - s), Styl(), aNaGorze = true)
        "blysk", "ciemnosc" -> Efekt(Styl(), Styl(alfa = if (q >= .5f) 1f else 0f), blysk = 1 - abs(2 * q - 1),
            kolor = if (rodz == "blysk") Color.White else Color.Black)
        "kolo" -> Efekt(Styl(), Styl(ksztalt = kolo(s * .75f * prze)))
        "kolo_zam" -> Efekt(Styl(ksztalt = kolo((1 - s) * .75f * prze)), Styl(), aNaGorze = true)
        "piksele", "rozmycie" -> Efekt(Styl(rozmycie = q * 14 * px), Styl(rozmycie = (1 - q) * 14 * px, alfa = q))
        "zaslona_l" -> Efekt(Styl(), Styl(ksztalt = prost(Rect((1 - s) * w, 0f, w, h))))
        "zaslona_g" -> Efekt(Styl(), Styl(ksztalt = prost(Rect(0f, (1 - s) * h, w, h))))
        "okno" -> Efekt(Styl(), Styl(ksztalt = prost(Rect((1 - s) * w / 2, (1 - s) * h / 2, (1 + s) * w / 2, (1 + s) * h / 2))))
        "drzwi" -> Efekt(Styl(), Styl(ksztalt = prost(Rect((1 - s) * w / 2, 0f, (1 + s) * w / 2, h))))
        "paski" -> Efekt(Styl(), Styl(ksztalt = GenericShape { _, _ -> for (j in 0 until 10) addRect(Rect(j * w / 10, 0f, j * w / 10 + s * w / 10, h)) }))
        "skos" -> Efekt(Styl(), Styl(ksztalt = GenericShape { _, _ -> moveTo(0f, 0f); lineTo(2 * s * w, 0f); lineTo(0f, 2 * s * h); close() }))
        "radar" -> Efekt(Styl(), Styl(ksztalt = GenericShape { _, _ ->
            val r = sqrt(w * w + h * h)
            moveTo(w / 2, h / 2)
            arcTo(Rect(Offset(w / 2, h / 2), r), -90f, max(0.1f, s * 360f), false)
            close()
        }))
        "sciskanie" -> Efekt(Styl(sx = max(0.001f, 1 - s)), Styl(), aNaGorze = true)
        else -> Efekt(Styl(), Styl(alfa = q))
    }
}

@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
@Composable
internal fun ObrazPodgladu(s: EdytorStan) {
    val ctx = LocalContext.current
    val gracze = remember { List(2) { ExoPlayer.Builder(ctx).build().apply { repeatMode = Player.REPEAT_MODE_OFF } } }
    val muzyka = remember { ExoPlayer.Builder(ctx).build() }
    val rozmiary = remember { mutableStateListOf(VideoSize.UNKNOWN, VideoSize.UNKNOWN) }
    DisposableEffect(Unit) {
        // zegar edytora stoi, gdy widoczny odtwarzacz czeka na dane z sieci (inaczej obraz rozjechałby się z osią)
        val sluchacze = gracze.mapIndexed { n, g ->
            object : Player.Listener {
                override fun onPlaybackStateChanged(stan: Int) {
                    s.buforuje = gracze.any { it.playbackState == Player.STATE_BUFFERING && it.playWhenReady }
                }
                override fun onVideoSizeChanged(v: VideoSize) { if (v.width > 0 && v.height > 0) rozmiary[n] = v }
            }.also { g.addListener(it) }
        }
        onDispose {
            gracze.forEachIndexed { n, g -> g.removeListener(sluchacze[n]); g.release() }
            muzyka.release(); s.buforuje = false
        }
    }
    val p = s.projekt
    // Oba odtwarzacze mają całą listę nagrań (przyciętych); indeksy[i] = pozycja klipu i na tej liście.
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
        gracze.forEach { it.setMediaItems(lista); it.prepare() }
        val mm = s.media[p.muzyka.m]?.let { s.zrodlo(it) }
        if (mm != null) { muzyka.setMediaItem(MediaItem.fromUri(mm)); muzyka.prepare() } else muzyka.clearMediaItems()
        mapa
    }

    val t = s.czas
    val j = p.klipW(t)
    val T = j?.let { p.przejscieDl(it) } ?: 0.0
    val wPrzejsciu = j != null && j > 0 && T > 0 && t < p.poczatki[j] + T
    val a = if (wPrzejsciu) j!! - 1 else null
    val b = j

    // Zegar edytora prowadzi oba odtwarzacze: widoczne klipy grają, następny czeka gotowy na swoim odtwarzaczu.
    LaunchedEffect(t, s.gra, indeksy) {
        for (slot in 0..1) {
            val g = gracze[slot]
            val c = listOfNotNull(a, b).firstOrNull { it % 2 == slot }
                ?: j?.let { it + 1 }?.takeIf { it < p.klipy.size && it % 2 == slot }
            val widoczny = c != null && (c == a || c == b)
            val k = c?.let { p.klipy.getOrNull(it) }
            val idx = c?.let { indeksy[it] }
            if (k == null || idx == null) { g.playWhenReady = false; continue }
            val poz = if (widoczny) ((t - p.poczatki[c]) * max(0.25, k.tempo) * 1000).toLong().coerceAtLeast(0) else 0L
            g.playbackParameters = PlaybackParameters(k.tempo.toFloat())
            g.volume = if (widoczny) k.glos.toFloat().coerceIn(0f, 1f) else 0f
            val gra = s.gra && widoczny
            val rozjazd = abs(g.currentPosition - poz)
            if (g.currentMediaItemIndex != idx || (!gra && rozjazd > 40) || (gra && rozjazd > 1000)) g.seekTo(idx, poz)
            g.playWhenReady = gra
        }
        if (muzyka.mediaItemCount > 0) {
            val pm = ((p.muzyka.od + t) * 1000).toLong()
            muzyka.volume = p.muzyka.glos.toFloat().coerceIn(0f, 1f)
            if ((!s.gra && abs(muzyka.currentPosition - pm) > 40) || (s.gra && abs(muzyka.currentPosition - pm) > 1000)) muzyka.seekTo(pm)
            muzyka.playWhenReady = s.gra && !s.buforuje
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().clipToBounds()) {
        val w = constraints.maxWidth.toFloat()
        val h = constraints.maxHeight.toFloat()
        val px = with(LocalDensity.current) { 1.dp.toPx() } * (maxWidth.value / 360f)   // 14 px rozmycia z panelu (podgląd ~360 px)
        val q = if (wPrzejsciu) ((t - p.poczatki[j!!]) / T).toFloat().coerceIn(0f, 1f) else 1f
        val e = efekt(if (wPrzejsciu) p.klipy[j!! - 1].przejscie else "brak", q, w, h, px)
        for (slot in 0..1) {
            val c = listOfNotNull(a, b).firstOrNull { it % 2 == slot }
            val jestA = c != null && c == a
            val styl = when { c == null -> null; jestA -> e.a; else -> if (wPrzejsciu) e.b else Styl() }
            val gora = if (jestA) e.aNaGorze else !e.aNaGorze
            Warstwa(s, c, gracze[slot], rozmiary[slot], styl, t, w, h, Modifier.zIndex(if (gora) 1f else 0f))
        }
        if (e.blysk > 0f && wPrzejsciu) Box(Modifier.fillMaxSize().zIndex(2f).background(e.kolor.copy(alpha = e.blysk)))
    }
}

@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
@Composable
private fun Warstwa(s: EdytorStan, c: Int?, gracz: ExoPlayer, vs: VideoSize, styl: Styl?, t: Double, w: Float, h: Float, mod: Modifier) {
    val p = s.projekt
    val k = c?.let { p.klipy.getOrNull(it) }
    val md = k?.let { s.media[it.m] }
    val src = md?.let { s.zrodlo(it) }
    val widoczna = styl != null && k != null && src != null
    val st = styl ?: Styl()
    val gestosc = LocalDensity.current
    val obraz = md?.typ == "obraz"
    val dopasuj = k?.kadr == "dopasuj"
    val tablica = k?.let { Filtry.tablica(it.filtr) }
    val filtrCompose = remember(k?.filtr) { tablica?.let { ColorFilter.colorMatrix(ColorMatrix(it)) } }
    // ruch kamery: postęp w klipie 0…1
    val pr = if (k != null && c != null) ((t - p.poczatki[c]) / max(0.05, k.dlugosc)).toFloat().coerceIn(0f, 1f) else 0f
    val (rs, rtx) = when (k?.ruch) {
        "najazd" -> (1 + .12f * pr) to 0f
        "odjazd" -> (1.12f - .12f * pr) to 0f
        "panorama" -> 1.16f to (.16f * w / 2) * (1 - 2 * pr)
        else -> 1f to 0f
    }
    Box(mod.fillMaxSize()
        .graphicsLayer {
            alpha = if (widoczna) st.alfa else 0f
            translationX = st.tx; translationY = st.ty; scaleX = st.sx; scaleY = st.sy
            st.ksztalt?.let { shape = it; clip = true } ?: run { shape = RectangleShape; clip = false }
        }
        .then(if (st.rozmycie > 0.5f) Modifier.blur(with(gestosc) { st.rozmycie.toDp() }) else Modifier)
        .background(Color.Black)) {
        Box(Modifier.fillMaxSize().graphicsLayer {
            scaleX = rs * (if (k?.lustro == true) -1f else 1f); scaleY = rs; translationX = rtx
        }, contentAlignment = Alignment.Center) {
            // rozmyte tło przy kadrze „dopasuj” (jak serwer: zmniejszony, rozmyty, przyciemniony kadr)
            if (widoczna && dopasuj) {
                if (obraz) {
                    AsyncImage(src, null, Modifier.fillMaxSize().blur(24.dp).graphicsLayer { alpha = .82f },
                        contentScale = ContentScale.Crop, colorFilter = filtrCompose)
                } else {
                    val klucz = "${md!!.id}@${k!!.od}"
                    var tlo by remember(klucz) { mutableStateOf<Bitmap?>(pamiecMiniatur[klucz]) }
                    LaunchedEffect(klucz) {
                        if (tlo == null) { tlo = withContext(Dispatchers.IO) { klatka(src!!, k.od) }; pamiecMiniatur[klucz] = tlo }
                    }
                    tlo?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize().blur(24.dp).graphicsLayer { alpha = .82f },
                        contentScale = ContentScale.Crop, colorFilter = filtrCompose) }
                }
            }
            // nagranie — zawsze w drzewie, żeby odtwarzacz miał powierzchnię (następny klip czeka gotowy)
            val va = if (vs.width > 0 && vs.height > 0) vs.width * vs.pixelWidthHeightRatio / vs.height else w / h
            val (fw, fh) = if ((va > w / h) == dopasuj) w to w / va else h * va to h
            val paint = remember(tablica?.contentHashCode()) { tablica?.let { Paint().apply { colorFilter = ColorMatrixColorFilter(it) } } }
            AndroidView({ cx -> TextureView(cx).also { gracz.setVideoTextureView(it) } },
                Modifier.requiredSize(with(gestosc) { fw.toDp() }, with(gestosc) { fh.toDp() })
                    .graphicsLayer { alpha = if (widoczna && !obraz) 1f else 0f },
                update = { tv -> tv.setLayerPaint(paint) })
            if (widoczna && obraz) {
                AsyncImage(src, null, Modifier.fillMaxSize(), contentScale = if (dopasuj) ContentScale.Fit else ContentScale.Crop,
                    colorFilter = filtrCompose)
            }
        }
    }
}
