package pl.tvml

import android.graphics.Bitmap
import android.view.ViewGroup
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel

/**
 * TVML 2.15: plik mp4 z tvml.pl („Tydzień w regionie”, prognozy pogody Kasi) na pełnym ekranie telewizora.
 * Odtwarzacz Media3 ma przyciski sterowane pilotem (OK = pauza, strzałki = przewijanie i pasek), Wstecz zamyka.
 */
@OptIn(UnstableApi::class)
@Composable
fun OdtwarzaczTv(adres: String, tytul: String, zamknij: () -> Unit) {
    val kontekst = LocalContext.current
    val gracz = remember(adres) {
        val http = DefaultHttpDataSource.Factory().setUserAgent(Siec.agent).setAllowCrossProtocolRedirects(true)
        ExoPlayer.Builder(kontekst)
            .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(kontekst, http)))
            .build().apply {
                setMediaItem(
                    MediaItem.Builder().setUri(adres)
                        .setMediaMetadata(MediaMetadata.Builder().setTitle(tytul).setArtist("TVML").build())
                        .build(),
                )
                playWhenReady = true
                prepare()
            }
    }
    DisposableEffect(gracz) { onDispose { gracz.release() } }
    // wyjście na ekran główny telewizora zatrzymuje film
    val cykl = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(cykl, gracz) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_STOP) gracz.pause() }
        cykl.addObserver(o)
        onDispose { cykl.removeObserver(o) }
    }
    BackHandler(onBack = zamknij)
    AndroidView(
        factory = { k ->
            PlayerView(k).apply {
                layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                player = gracz
                useController = true
                keepScreenOn = true
                setShowSubtitleButton(false)
                setShowShuffleButton(false)
                setShowNextButton(false)
                setShowPreviousButton(false)
                controllerShowTimeoutMs = 4_000
                isFocusable = true
                isFocusableInTouchMode = true
                post { requestFocus() }
            }
        },
        modifier = Modifier.fillMaxSize().background(Color.Black),
    )
}

/** Kod QR do zeskanowania telefonem (ciemne moduły na białym, margines 1 moduł); rysować bez wygładzania. */
object KodQr {
    fun obraz(tekst: String): ImageBitmap? = runCatching {
        val m = QRCodeWriter().encode(
            tekst, BarcodeFormat.QR_CODE, 0, 0,
            mapOf(EncodeHintType.MARGIN to 1, EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M, EncodeHintType.CHARACTER_SET to "UTF-8"),
        )
        val w = m.width
        val h = m.height
        val px = IntArray(w * h) { i -> if (m[i % w, i / w]) 0xFF0B1830.toInt() else 0xFFFFFFFF.toInt() }
        Bitmap.createBitmap(px, w, h, Bitmap.Config.ARGB_8888).asImageBitmap()
    }.getOrNull()
}
