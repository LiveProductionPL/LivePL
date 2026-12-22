package pl.tvml

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

/**
 * TVML 2.15: wersja na telewizor (Android TV, Google TV). Osobny ekran z LEANBACK_LAUNCHER w manifeście, sterowany
 * pilotem (strzałki, OK, Wstecz), zawsze ciemny. Projekt: Figma „TV · Android TV i Apple TV” (22.12.2026).
 * Telefonowy MainActivity zostaje bez zmian.
 */
class TvActivity : ComponentActivity() {
    private lateinit var dane: DaneTv

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Siec.przygotuj(this)
        Jezyk.przygotuj(this)
        Jezyk.naTelewizorze()
        // telewizor: bez pasków systemowych (na niektórych telewizorach i w emulatorze zasłaniały logo i zegar)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        WindowCompat.getInsetsController(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        Dostepnosc.przygotuj(this)
        SingletonImageLoader.setSafe { kontekst ->
            val klient = OkHttpClient.Builder()
                .addInterceptor { lancuch -> lancuch.proceed(lancuch.request().newBuilder().header("User-Agent", Siec.agent).build()) }
                .build()
            ImageLoader.Builder(kontekst)
                .components { add(OkHttpNetworkFetcherFactory(callFactory = { klient })) }
                .crossfade(true)
                .build()
        }
        dane = DaneTv(lifecycleScope)
        // na wierzchu: odświeżenie (najwyżej co 2 min), transmisja co minutę, całość co 10 minut
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                dane.odswiez()
                var minuty = 0
                while (true) {
                    delay(60_000)
                    minuty++
                    if (minuty % 10 == 0) dane.odswiez(wymus = true) else dane.sprawdzNaZywo()
                }
            }
        }
        setContent {
            MaterialTheme(colorScheme = darkColorScheme(surface = Barwy.noc.karta, background = Barwy.noc.tlo)) {
                CompositionLocalProvider(LocalBarwy provides Barwy.noc, LocalCiemny provides true) {
                    AplikacjaTv(dane, zakoncz = { finish() })
                }
            }
        }
    }

    override fun onStop() {
        super.onStop()
        // lektor nie czyta dalej, gdy ktoś wyjdzie z aplikacji na ekran główny telewizora
        if (Lektor.mowi) Lektor.zatrzymaj()
    }
}
