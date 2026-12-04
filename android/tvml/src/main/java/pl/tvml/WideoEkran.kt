package pl.tvml

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.ActivityInfo
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import kotlin.math.max
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.platform.LocalAccessibilityManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.net.toUri
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val tloWideo = kolor(0x070d1a)
private val szaryWideo = kolor(0xa8b3c8)

/** Wideo z kanału YouTube TVML (@TVMLlive): wyróżniony film i lista. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WideoEkran(m: Magazyn) {
    val zakres = rememberCoroutineScope()
    PullToRefreshBox(isRefreshing = m.laduje, onRefresh = { zakres.launch { m.odswiezTeraz(wymus = true) } }, modifier = Modifier.fillMaxSize().background(tloWideo)) {
        // tablet (TVML 2.6): wyróżniony film większy, reszta w siatce po 2–3 z tytułem i datą pod miniaturą, jak na iPadzie
        BoxWithConstraints(Modifier.fillMaxSize()) {
        val szeroki = UkladTabletu.szeroki(maxWidth)
        val margines = UkladTabletu.margines(szeroki)
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(margines), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            item(key = "naglowek") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tl("app.video", "Wideo"), Modifier.weight(1f), color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow)
                    Icon(Ikony.youtube, null, tint = szaryWideo, modifier = Modifier.size(16.dp))
                    Text(" YouTube @TVMLlive", color = szaryWideo, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            if (m.filmy.isEmpty()) item(key = "laduje") { Postep() }
            m.filmy.firstOrNull()?.let { f ->
                item(key = f.id) {
                    Column(Modifier.clickable(role = Role.Button) { m.film = f.id }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.fillMaxWidth().height(if (szeroki) 440.dp else 200.dp).clip(RoundedCornerShape(16.dp)).background(kolor(0x1c2840))) {
                            AsyncImage(f.obraz, null, Modifier.matchParentSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                            Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.75f))))
                            Text(
                                tl("app.featured", "Wyróżnione").uppercase(Jezyk.locale), Modifier.padding(12.dp).clip(RoundedCornerShape(6.dp)).background(kolor(0xc8102e)).padding(horizontal = 8.dp, vertical = 4.dp),
                                color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Black, letterSpacing = 1.sp,
                            )
                            Box(Modifier.align(Alignment.Center).size(64.dp).clip(CircleShape).background(Barwy.zloto.copy(alpha = 0.95f)), contentAlignment = Alignment.Center) {
                                Icon(Ikony.odtworz, tl("app.playVideo", "Odtwórz"), tint = kolor(0x1d1400), modifier = Modifier.size(26.dp))
                            }
                        }
                        Text(f.tytul, color = Color.White, fontSize = 18.sp, lineHeight = 23.sp, fontWeight = FontWeight.Bold)
                        Text(f.kiedy, color = szaryWideo, fontSize = 12.sp)
                    }
                }
            }
            if (szeroki) {
                val reszta = m.filmy.drop(1)
                val n = max(UkladTabletu.kolumny(maxWidth - margines * 2), 2)
                reszta.chunked(n).forEach { rzad ->
                    item(key = "rzad-" + rzad.first().id) {
                        Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
                            rzad.forEach { f ->
                                Column(
                                    Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { m.film = f.id },
                                    verticalArrangement = Arrangement.spacedBy(6.dp),
                                ) {
                                    KafelFilmu(f, Modifier.fillMaxWidth(), zPodpisem = false, wlasnyKlik = false)
                                    Text(f.tytul, color = Color.White, fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                    Text(f.kiedy, color = szaryWideo, fontSize = 12.sp)
                                }
                            }
                            repeat(n - rzad.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            } else items(m.filmy.drop(1), key = { it.id }) { f ->
                Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { m.film = f.id }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    KafelFilmu(f, Modifier.width(150.dp), zPodpisem = false, wlasnyKlik = false)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(f.tytul, color = Color.White, fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.Bold, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        Text(f.kiedy, color = szaryWideo, fontSize = 12.sp)
                    }
                }
            }
            // na końcu listy przycisk „Starsze filmy” (app.videoMore): kolejne 15 po stuknięciu, nie wszystkie od razu
            // (Karol 25.11: „miało wczytywac filmy po 15 i dac opcje wczytania kolejnych”)
            if (m.filmyKursor != null && m.filmy.isNotEmpty()) item(key = "starsze") {
                Box(Modifier.fillMaxWidth().padding(vertical = 4.dp), contentAlignment = Alignment.Center) {
                    if (m.ladujeFilmy) {
                        Postep()
                    } else {
                        Text(
                            tl("app.videoMore", "Starsze filmy"),
                            Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.12f))
                                .clickable(role = Role.Button) { zakres.launch { m.wiecejFilmow() } }
                                .padding(horizontal = 22.dp, vertical = 12.dp),
                            color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold,
                        )
                    }
                }
            }
        }
        }
    }
}

/**
 * Miniatura filmu z przyciskiem odtwarzania; stuknięcie otwiera odtwarzacz (chyba że robi to wiersz listy).
 * Odtwarzacz jest jeden, nad całą aplikacją (m.film w Glowny), a nie w kafelku: kafelek na Starcie leży w LazyColumn,
 * więc po obróceniu do poziomu wypadał z ekranu, lista go usuwała razem z odtwarzaczem, ekran wracał do pionu
 * i film otwierał się znowu (Karol 3.12: „obraz obraca się poziomo i cofa lub czarny ekran”; błąd od 2.2).
 */
@Composable
fun KafelFilmu(f: Film, modifier: Modifier = Modifier, zPodpisem: Boolean = true, wlasnyKlik: Boolean = true) {
    val b = LocalBarwy.current
    val m = LocalMagazyn.current
    Column(
        modifier.then(if (wlasnyKlik) Modifier.clickable(role = Role.Button) { m.film = f.id } else Modifier)
            .semantics(mergeDescendants = true) { contentDescription = tl("app.videoItem", "Film") + ": ${f.tytul}" },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(RoundedCornerShape(12.dp)).background(kolor(0x1c2840)), contentAlignment = Alignment.Center) {
            AsyncImage(f.obraz, null, Modifier.matchParentSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
            Box(Modifier.size(40.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)), contentAlignment = Alignment.Center) {
                Icon(Ikony.odtworz, null, tint = Color.White, modifier = Modifier.size(18.dp))
            }
        }
        if (zPodpisem) Text(f.tytul, color = b.tekst, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** Stany odtwarzacza YouTube IFrame API (YT.PlayerState). */
private object StanYT {
    const val NIE_RUSZYL = -1
    const val KONIEC = 0
    const val GRA = 1
    const val BUFOROWANIE = 3
}

private val ID_FILMU = Regex("[A-Za-z0-9_-]{6,20}")

private fun Context.aktywnosc(): Activity? {
    var c: Context = this
    while (c is ContextWrapper) {
        if (c is Activity) return c
        c = c.baseContext
    }
    return null
}

/** Most JavaScript → Kotlin: stan, czas i długość filmu co pół sekundy, kod błędu YouTube. Zawsze na wątku głównym. */
private class MostFilmu(val naStan: (Int, Double, Double) -> Unit, val naBlad: (Int) -> Unit) {
    private val glowny = Handler(Looper.getMainLooper())
    @JavascriptInterface fun stan(s: Int, czas: Double, dlugosc: Double) { glowny.post { naStan(s, czas, dlugosc) } }
    @JavascriptInterface fun blad(kod: Int) { glowny.post { naBlad(kod) } }
}

private fun mmss(s: Double): String {
    val c = s.coerceAtLeast(0.0).toInt()
    return if (c >= 3600) "%d:%02d:%02d".format(c / 3600, c / 60 % 60, c % 60) else "%d:%02d".format(c / 60, c % 60)
}

/** Stan filmu wspólny dla [Odtwarzacz] (Compose aplikacji) i nakładki z przyciskami (osobny ComposeView nad filmem). */
private class StanOdtwarzacza(bladNaStart: Int?) {
    var stan by mutableIntStateOf(StanYT.NIE_RUSZYL)
    var czas by mutableDoubleStateOf(0.0)
    var dlugosc by mutableDoubleStateOf(0.0)
    var przeciagany by mutableStateOf<Float?>(null)
    var blad by mutableStateOf(bladNaStart)
    var widoczne by mutableStateOf(true)
    var dotyk by mutableLongStateOf(0L)
    var web: WebView? = null
    fun pokaz() { widoczne = true; dotyk = System.nanoTime() }
    fun js(kod: String) { web?.evaluateJavascript("try{$kod}catch(e){}", null); pokaz() }
}

/**
 * Film z YouTube od razu na pełnym ekranie w poziomie (Karol, 24.11, „droga 1”): odtwarzacz IFrame API bez
 * przycisków i podpowiedzi YouTube (controls=0, rel=0, iv_load_policy=3, fs=0, disablekb=1), z własnym paskiem:
 * start/pauza, ±10 s, postęp z przewijaniem, zamknij. Logo i tytułu YouTube nie zasłaniamy (warunki YouTube API).
 * youtube-nocookie na stronie o adresie https://tvml.pl (bez tego „Błąd 153”). Paski systemowe schowane (wracają po
 * przesunięciu palcem); po zamknięciu poprzednia orientacja. Przy błędzie odtwarzania „Otwórz w YouTube”.
 *
 * WebView z filmem i przyciski są zwykłymi widokami Androida w warstwie nad aplikacją (android.R.id.content), a nie
 * w Compose (AndroidView). Karol 3.12 (Galaxy S24 Ultra, Android 17, WebView 158; ludzie zgłaszali też inne marki):
 * WebView osadzony przez AndroidView, w oknie Dialog i w oknie aplikacji, grał dźwięk, a obraz filmu był czarny albo
 * był tylko małym kawałkiem w lewym górnym rogu ekranu (wersje testowe 39–44, warianty A–L). Ten sam film w WebView
 * dodanym zwykłym widokiem (wersja testowa 44, wariant J) miał pełny obraz.
 */
@SuppressLint("SetJavaScriptEnabled")
@Composable
fun Odtwarzacz(id: String, zamknij: () -> Unit) {
    val kontekst = LocalContext.current
    val aktywnosc = remember(kontekst) { kontekst.aktywnosc() }
    DisposableEffect(aktywnosc) {
        val poprzednia = aktywnosc?.requestedOrientation
        aktywnosc?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        onDispose { if (aktywnosc != null && poprzednia != null) aktywnosc.requestedOrientation = poprzednia }
    }
    val s = remember(id) { StanOdtwarzacza(if (ID_FILMU.matches(id)) null else 2) }
    // z TalkBackiem pasek zostaje cały czas (jak z VoiceOver na iPhonie)
    val czytnik = remember(kontekst) {
        (kontekst.getSystemService(Context.ACCESSIBILITY_SERVICE) as? android.view.accessibility.AccessibilityManager)?.isTouchExplorationEnabled == true
    }
    // pasek chowa się po 3 s grania (z TalkBackiem dłużej, według ustawień dostępności)
    val dostepnosc = LocalAccessibilityManager.current
    LaunchedEffect(s.widoczne, s.dotyk, s.stan) {
        if (s.widoczne && s.stan == StanYT.GRA && s.przeciagany == null) {
            delay(dostepnosc?.calculateRecommendedTimeoutMillis(3000, containsIcons = true, containsControls = true) ?: 3000)
            s.widoczne = false
        }
    }
    // w tle film staje (i nie gra dźwięk), po powrocie można go wznowić paskiem
    val cykl = LocalLifecycleOwner.current
    DisposableEffect(cykl) {
        val obserwator = LifecycleEventObserver { _, z ->
            when (z) {
                Lifecycle.Event.ON_PAUSE -> { s.web?.evaluateJavascript("try{gracz.pauseVideo()}catch(e){}", null); s.web?.onPause() }
                Lifecycle.Event.ON_RESUME -> s.web?.onResume()
                else -> {}
            }
        }
        cykl.lifecycle.addObserver(obserwator)
        onDispose { cykl.lifecycle.removeObserver(obserwator) }
    }
    // Wstecz zamyka film; Glowny chowa resztę aplikacji przed czytnikiem ekranu
    BackHandler(onBack = zamknij)
    val widok = LocalView.current
    DisposableEffect(aktywnosc, widok) {
        val sterownik = aktywnosc?.window?.let { WindowCompat.getInsetsController(it, widok) }
        sterownik?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        sterownik?.hide(WindowInsetsCompat.Type.systemBars())
        onDispose { sterownik?.show(WindowInsetsCompat.Type.systemBars()) }
    }
    val zamknijTeraz by rememberUpdatedState(zamknij)
    // warstwa nad całą aplikacją: czarne tło, WebView z filmem i ComposeView z przyciskami; zabiera wszystkie dotknięcia
    DisposableEffect(aktywnosc, id) {
        val korzen = aktywnosc?.findViewById<android.view.ViewGroup>(android.R.id.content)
        if (aktywnosc == null || korzen == null) return@DisposableEffect onDispose { }
        val warstwa = android.widget.FrameLayout(aktywnosc).apply {
            setBackgroundColor(android.graphics.Color.BLACK)
            isClickable = true
        }
        if (s.blad == null) {
            val w = WebView(aktywnosc).apply {
                setBackgroundColor(android.graphics.Color.BLACK)
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                settings.userAgentString = settings.userAgentString + " " + Siec.agent
                webViewClient = object : WebViewClient() {
                    // logo YouTube i tytuł filmu prowadzą do YouTube: w aplikacji YouTube albo w przeglądarce
                    override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest): Boolean {
                        if (!r.isForMainFrame) return false
                        runCatching { aktywnosc.startActivity(Intent(Intent.ACTION_VIEW, r.url)) }
                        return true
                    }
                }
                addJavascriptInterface(MostFilmu({ st, t, d ->
                    // w wersji debug stan odtwarzacza w dzienniku (test-filmu.sh na emulatorze GitHuba)
                    if (BuildConfig.DEBUG && (st != s.stan || t.toInt() != s.czas.toInt())) android.util.Log.d("TVML-Film", "stan=$st czas=${t.toInt()} dlugosc=${d.toInt()}")
                    s.stan = st; s.czas = t; s.dlugosc = d
                }, { k -> if (BuildConfig.DEBUG) android.util.Log.d("TVML-Film", "blad=$k"); s.blad = k }), "TVML")
                // WebChromeClient zawsze: bez niego film w WebView potrafi zostać czarny. Dziennik tylko w debug.
                webChromeClient = object : android.webkit.WebChromeClient() {
                    override fun onConsoleMessage(m: android.webkit.ConsoleMessage): Boolean {
                        if (BuildConfig.DEBUG) android.util.Log.d("TVML-Film", "${m.message()} (${m.lineNumber()})")
                        return true
                    }
                }
                val strona = """<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
                    |<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style></head>
                    |<body><div id="p"></div><script>
                    |var gracz;
                    |function zglos(){try{TVML.stan(gracz.getPlayerState(),gracz.getCurrentTime()||0,gracz.getDuration()||0)}catch(e){}}
                    |function onYouTubeIframeAPIReady(){gracz=new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:'$id',width:'100%',height:'100%',
                    |playerVars:{autoplay:1,controls:0,rel:0,iv_load_policy:3,fs:0,playsinline:1,disablekb:1,origin:'https://tvml.pl'},
                    |events:{onReady:function(e){e.target.playVideo();zglos()},onStateChange:zglos,onError:function(e){TVML.blad(e.data|0)}}})}
                    |setInterval(zglos,500);
                    |</script><script src="https://www.youtube.com/iframe_api"></script></body></html>""".trimMargin()
                loadDataWithBaseURL(Siec.BAZA, strona, "text/html", "utf-8", null)
            }
            s.web = w
            warstwa.addView(w, android.widget.FrameLayout.LayoutParams(-1, -1))
        }
        val przyciski = androidx.compose.ui.platform.ComposeView(aktywnosc).apply {
            setViewCompositionStrategy(androidx.compose.ui.platform.ViewCompositionStrategy.DisposeOnDetachedFromWindow)
            setContent { NakladkaFilmu(id, s, czytnik) { zamknijTeraz() } }
        }
        warstwa.addView(przyciski, android.widget.FrameLayout.LayoutParams(-1, -1))
        korzen.addView(warstwa, -1, -1)
        onDispose {
            korzen.removeView(warstwa)
            s.web?.destroy()
            s.web = null
        }
    }
}

/**
 * Przyciski nad filmem (osobny ComposeView w warstwie odtwarzacza). Przezroczysta warstwa na całym filmie (bez
 * przyciemniania, logo i tytuł YouTube zostają widoczne): stuknięcie pokazuje albo chowa pasek, więc nic nie otwiera
 * YouTube przypadkiem (jak na iPhonie).
 */
@Composable
private fun NakladkaFilmu(id: String, s: StanOdtwarzacza, czytnik: Boolean, zamknij: () -> Unit) {
    Box(Modifier.fillMaxSize()) {
        Box(
            Modifier.fillMaxSize().clearAndSetSemantics { }
                .pointerInput(Unit) { detectTapGestures { if (s.widoczne) s.widoczne = false else s.pokaz() } },
        )
        val blad = s.blad
        if (blad != null) {
            // błąd YouTube (osadzanie wyłączone, „potwierdź, że nie jesteś botem”…): czarne tło zasłania stronę błędu,
            // zostaje komunikat, „Otwórz w YouTube” i samo „Zamknij”
            Box(Modifier.fillMaxSize().background(Color.Black))
            BladFilmu(id)
            PrzyciskFilmu(Ikony.zamknij, tl("app.close", "Zamknij"), Modifier.align(Alignment.TopStart).padding(start = 20.dp, top = 12.dp), 44.dp, onClick = zamknij)
        } else AnimatedVisibility(s.widoczne || s.stan != StanYT.GRA || czytnik, Modifier.fillMaxSize(), enter = fadeIn(), exit = fadeOut()) {
            PasekFilmu(
                gotowy = s.dlugosc > 0,
                gra = s.stan == StanYT.GRA || s.stan == StanYT.BUFOROWANIE,
                czas = s.przeciagany?.let { it * s.dlugosc } ?: s.czas, dlugosc = s.dlugosc,
                naPrzycisk = {
                    when (s.stan) {
                        StanYT.GRA, StanYT.BUFOROWANIE -> s.js("gracz.pauseVideo()")
                        StanYT.KONIEC -> s.js("gracz.seekTo(0,true);gracz.playVideo()")
                        else -> s.js("gracz.playVideo()")
                    }
                },
                naPrzesun = { o ->
                    val cel = (s.czas + o).coerceIn(0.0, (s.dlugosc - 1).coerceAtLeast(0.0))
                    s.czas = cel
                    s.js("gracz.seekTo($cel,true)")
                },
                naSuwak = { s.przeciagany = it; s.pokaz() },
                naSuwakKoniec = { s.przeciagany?.let { u -> s.js("gracz.seekTo(${u * s.dlugosc},true)"); s.czas = u * s.dlugosc }; s.przeciagany = null },
                zamknij = zamknij,
            )
        }
    }
}

/**
 * Własny pasek filmu jak na iPhonie: zamknij w lewym górnym rogu, przyciski na środku (nieaktywne, dopóki film
 * się nie wczyta), postęp na dole z wolnym prawym miejscem na logo YouTube.
 */
@Composable
private fun PasekFilmu(
    gotowy: Boolean, gra: Boolean, czas: Double, dlugosc: Double,
    naPrzycisk: () -> Unit, naPrzesun: (Int) -> Unit, naSuwak: (Float) -> Unit, naSuwakKoniec: () -> Unit, zamknij: () -> Unit,
) {
    Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal))) {
        PrzyciskFilmu(Ikony.zamknij, tl("app.close", "Zamknij"), Modifier.align(Alignment.TopStart).padding(start = 20.dp, top = 12.dp), 44.dp, onClick = zamknij)
        Row(
            Modifier.align(Alignment.Center).graphicsLayer { alpha = if (gotowy) 1f else 0.5f },
            horizontalArrangement = Arrangement.spacedBy(44.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            PrzyciskFilmu(Ikony.cofnij, tl("app.videoBack10", "Cofnij o 10 sekund"), rozmiar = 57.dp, napis = "10", wlaczony = gotowy) { naPrzesun(-10) }
            PrzyciskFilmu(
                if (gra) Ikony.pauza else Ikony.odtworz,
                if (gra) tl("app.pause", "Pauza") else tl("app.play", "Odtwórz"),
                rozmiar = 76.dp, wlaczony = gotowy, onClick = naPrzycisk,
            )
            PrzyciskFilmu(Ikony.przewin, tl("app.videoForward10", "Do przodu o 10 sekund"), rozmiar = 57.dp, napis = "10", wlaczony = gotowy) { naPrzesun(10) }
        }
        Row(
            Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(start = 24.dp, end = 130.dp, bottom = 18.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(mmss(czas), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            val opis = tl("app.videoProgress", "Postęp filmu")
            val wartosc = "${mmss(czas)} / ${mmss(dlugosc)}"
            Slider(
                value = if (dlugosc > 0) (czas / dlugosc).toFloat().coerceIn(0f, 1f) else 0f,
                onValueChange = naSuwak, onValueChangeFinished = naSuwakKoniec, enabled = gotowy,
                modifier = Modifier.weight(1f).semantics { contentDescription = opis; stateDescription = wartosc },
                colors = SliderDefaults.colors(thumbColor = Barwy.zloto, activeTrackColor = Barwy.zloto, inactiveTrackColor = Color.White.copy(alpha = 0.35f)),
            )
            Text(mmss(dlugosc), color = Color.White.copy(alpha = 0.8f), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun PrzyciskFilmu(
    ikona: androidx.compose.ui.graphics.vector.ImageVector, opis: String, modifier: Modifier = Modifier, rozmiar: androidx.compose.ui.unit.Dp,
    napis: String? = null, wlaczony: Boolean = true, onClick: () -> Unit,
) {
    Box(
        modifier.size(rozmiar).clip(CircleShape).background(Color.Black.copy(alpha = 0.45f))
            .clickable(enabled = wlaczony, role = Role.Button, onClickLabel = opis, onClick = onClick).semantics { contentDescription = opis },
        contentAlignment = Alignment.Center,
    ) {
        Icon(ikona, null, tint = Color.White, modifier = Modifier.size(rozmiar * 0.5f))
        if (napis != null) Text(napis, color = Color.White, fontSize = 9.sp, fontWeight = FontWeight.Black, modifier = Modifier.padding(top = 2.dp))
    }
}

/**
 * Film, którego YouTube nie pozwala odtworzyć w aplikacji (osadzanie wyłączone, „potwierdź, że nie jesteś botem”):
 * komunikat i przejście do YouTube, jak na iPhonie (komunikatBledu).
 */
@Composable
private fun androidx.compose.foundation.layout.BoxScope.BladFilmu(id: String) {
    val kontekst = LocalContext.current
    Column(
        Modifier.align(Alignment.Center).padding(24.dp).clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.08f)).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp), horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(tl("app.videoUnavailable", "Tego filmu nie da się odtworzyć w aplikacji."), color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
        Text(
            tl("app.openYoutube", "Otwórz w YouTube"),
            Modifier.clip(CircleShape).background(Barwy.zloto).clickable(role = Role.Button) {
                runCatching { kontekst.startActivity(Intent(Intent.ACTION_VIEW, "https://www.youtube.com/watch?v=$id".toUri())) }
            }.padding(horizontal = 18.dp, vertical = 10.dp),
            color = kolor(0x1d1400), fontSize = 15.sp, fontWeight = FontWeight.Bold,
        )
    }
}
