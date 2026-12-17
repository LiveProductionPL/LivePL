package pl.tvml

import android.content.Context
import android.service.dreams.DreamService
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.setViewTreeLifecycleOwner
import androidx.savedstate.SavedStateRegistry
import androidx.savedstate.SavedStateRegistryController
import androidx.savedstate.SavedStateRegistryOwner
import androidx.savedstate.setViewTreeSavedStateRegistryOwner
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.random.Random

/**
 * TVML 2.13: wygaszacz ekranu „Zegar i pogoda TVML” (Karol 17.12.2026: „na wygaszaczu też fajnie, jakby ta pogoda była
 * widoczna tak jak zegar”). Na iPhonie to robią widżety na ekranie blokady i StandBy; na Androidzie aplikacja może
 * mieć własny wygaszacz: Ustawienia → Wyświetlacz → Wygaszacz ekranu (włącza się podczas ładowania albo w stacji).
 * Duży zegar, data, pogoda miejsca z widżetu (inaczej Leszno) i ostrzeżenie IMGW; czarne tło, przygaszony ekran
 * i powolne przesuwanie co minutę, żeby ekran się nie wypalał. Dane z tego samego API co widżet.
 */
class WygaszaczPogody : DreamService(), LifecycleOwner, SavedStateRegistryOwner {
    private val cykl = LifecycleRegistry(this)
    private val zapis = SavedStateRegistryController.create(this)
    override val lifecycle: Lifecycle get() = cykl
    override val savedStateRegistry: SavedStateRegistry get() = zapis.savedStateRegistry

    override fun onCreate() {
        super.onCreate()
        zapis.performRestore(null)
        cykl.currentState = Lifecycle.State.CREATED
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        isInteractive = false
        isFullscreen = true
        isScreenBright = false
        val miejsce = WidzetyPogody.miejsceWygaszacza(this)
        val widok = ComposeView(this).apply { setContent { EkranWygaszacza(miejsce, przesuwaj = true) } }
        window?.decorView?.let {
            it.setViewTreeLifecycleOwner(this)
            it.setViewTreeSavedStateRegistryOwner(this)
        }
        setContentView(widok)
    }

    override fun onDreamingStarted() {
        super.onDreamingStarted()
        cykl.currentState = Lifecycle.State.RESUMED
    }

    override fun onDreamingStopped() {
        cykl.currentState = Lifecycle.State.CREATED
        super.onDreamingStopped()
    }

    override fun onDetachedFromWindow() {
        cykl.currentState = Lifecycle.State.DESTROYED
        super.onDetachedFromWindow()
    }
}

private val JASNY = Color(0xffe4e8ef)
private val SZARY = Color(0xff9aa4b5)

/** Ekran wygaszacza (też do zrzutów: --es ekran widzety --es galeria wygaszacz w wersji debug). */
@Composable
fun EkranWygaszacza(miejsce: String, przesuwaj: Boolean) {
    val k = LocalContext.current
    val jezyk = remember { WzJezyk.aplikacji(k) }
    // zegar co minutę (dokładnie na pełnej minucie)
    val teraz by produceState(ZonedDateTime.now(Daty.strefa)) {
        while (true) {
            val t = ZonedDateTime.now(Daty.strefa)
            value = t
            delay((60 - t.second) * 1000L - t.nano / 1_000_000 + 50)
        }
    }
    // pogoda co 10 minut (pamięć widżetu, a gdy stara — serwer)
    val stan by produceState<WzStan?>(null, miejsce) {
        while (true) {
            value = withContext(Dispatchers.IO) { WzMagazyn.pogoda(k, miejsce)?.stan(ZonedDateTime.now(Daty.strefa), jezyk) } ?: value
            delay(10 * 60_000L)
        }
    }
    // co minutę nowe miejsce na ekranie (ochrona przed wypaleniem), płynnie przez 3 sekundy
    var cel by remember { mutableStateOf(0 to 0) }
    if (przesuwaj) {
        LaunchedEffect(teraz.minute) { cel = Random.nextInt(-28, 29) to Random.nextInt(-40, 41) }
    }
    val x by animateDpAsState(cel.first.dp, tween(3000), label = "x")
    val y by animateDpAsState(cel.second.dp, tween(3000), label = "y")
    val lokalizacja = when (jezyk) {
        "en" -> Locale.UK
        "uk" -> Locale.forLanguageTag("uk")
        else -> Locale.forLanguageTag("pl")
    }
    val godzina = DateTimeFormatter.ofPattern("H:mm", lokalizacja).format(teraz)
    val data = DateTimeFormatter.ofPattern("EEEE, d MMMM", lokalizacja).format(teraz).replaceFirstChar { it.titlecase(lokalizacja) }

    BoxWithConstraints(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) {
        val poziomo = maxWidth > maxHeight
        val m = Modifier.offset(x, y)
        if (poziomo) {
            Row(m, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(40.dp)) {
                Zegar(godzina, data, 120)
                Box(Modifier.width(1.dp).height(150.dp).background(Color(0x33ffffff)))
                Pogoda(stan, jezyk, teraz)
            }
        } else {
            Column(m, horizontalAlignment = Alignment.CenterHorizontally) {
                Zegar(godzina, data, 104)
                Spacer(Modifier.height(36.dp))
                Pogoda(stan, jezyk, teraz)
            }
        }
    }
}

@Composable
private fun Zegar(godzina: String, data: String, rozmiar: Int) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(godzina, color = JASNY, fontSize = rozmiar.sp, lineHeight = (rozmiar * 1.05f).sp, fontWeight = FontWeight.Light, maxLines = 1)
        Text(data, color = SZARY, fontSize = 20.sp, lineHeight = 26.sp, maxLines = 1)
    }
}

@Composable
private fun Pogoda(s: WzStan?, jezyk: String, teraz: ZonedDateTime) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (s != null) {
            val px = with(LocalDensity.current) { 64.dp.roundToPx() }
            val ikona = remember(s.stan, s.noc, px) { IkonyPogodyStrony.obraz(WzOpis.zestaw(s.stan), s.noc, px) }
            Row(
                Modifier.semantics { contentDescription = "${s.nazwa} ${s.tempTekst}, ${s.opis}" },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (ikona != null) Image(ikona, null, Modifier.size(64.dp).alpha(0.92f))
                Spacer(Modifier.width(14.dp))
                Text(s.tempTekst, color = JASNY, fontSize = 52.sp, lineHeight = 58.sp, fontWeight = FontWeight.Light, maxLines = 1)
                Spacer(Modifier.width(18.dp))
                Column {
                    Text(s.opis, color = JASNY, fontSize = 18.sp, lineHeight = 23.sp, maxLines = 1)
                    Text("${s.nazwa} · ${s.minMax}", color = SZARY, fontSize = 15.sp, lineHeight = 20.sp, maxLines = 1)
                }
            }
            s.ostrzezenie?.let { o ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(Color(0xff000000 or (o.kolor.trim().removePrefix("#").toLongOrNull(16) ?: 0xffd84d))))
                    Spacer(Modifier.width(8.dp))
                    Text("IMGW · ${o.zdarzenie} ${o.doTekst(jezyk, teraz)}", color = JASNY, fontSize = 15.sp, maxLines = 1)
                }
            }
        }
        Image(painterResource(R.drawable.logo_noc), "TVML", Modifier.padding(top = 6.dp).height(22.dp).alpha(0.55f))
    }
}

/** Ustawienia wygaszacza w telefonie (Ustawienia → Wyświetlacz → Wygaszacz ekranu). */
object Wygaszacz {
    fun otworzUstawienia(k: Context): Boolean = runCatching {
        k.startActivity(android.content.Intent(android.provider.Settings.ACTION_DREAM_SETTINGS).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
    }.isSuccess
}
