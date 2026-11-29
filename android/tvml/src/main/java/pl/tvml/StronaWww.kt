package pl.tvml

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import coil3.compose.AsyncImagePainter
import coil3.compose.rememberAsyncImagePainter
import org.json.JSONObject
import kotlin.math.roundToInt

/** Host tvml.pl albo jego subdomena (skrypty w WebView tylko tam). */
fun naszaDomena(h: String?): Boolean {
    val host = h?.lowercase() ?: return false
    return host == "tvml.pl" || host.endsWith(".tvml.pl")
}

/** Adres z parametrem motyw=jasny|ciemny (wersja strony dla aplikacji w kolorach trybu dzień/noc), także z #kotwicą. */
private fun zMotywemStrony(adres: String, ciemny: Boolean): String {
    val u = Uri.parse(adres)
    if (!naszaDomena(u.host) || u.getQueryParameter("motyw") != null) return adres
    return u.buildUpon().appendQueryParameter("motyw", if (ciemny) "ciemny" else "jasny").build().toString()
}

/** Ten sam adres strony bez parametrów aplikacji (motyw, widok, osadzony) i bez kotwicy. */
private fun tenSamAdres(a: Uri, b: Uri): Boolean {
    fun bez(u: Uri): String {
        val q = u.queryParameterNames.filter { it !in setOf("motyw", "widok", "osadzony") }.sorted()
            .joinToString("&") { k -> "$k=${u.getQueryParameter(k)}" }
        return "${u.host?.removePrefix("www.")}${u.path.orEmpty().trimEnd('/')}?$q"
    }
    return bez(a) == bez(b)
}

/** Link ze strony w aplikacji: przez [Trasa]; link do tej samej strony nic nie otwiera. */
private fun linkZeStrony(m: Magazyn, kontekst: Context, obecny: String, u: Uri) {
    if (tenSamAdres(Uri.parse(obecny), u)) return
    Trasa.otworz(m, kontekst, u.toString())
}

/**
 * Okno aplikacji ze stroną tvml.pl, której aplikacja nie zna ([Ekran.Www], z [Trasa]): „Wróć” i strona w WebView,
 * linki dalej przez Trasę (Karol 28.11: „Tak, przekaż”, plan TVML 2.4). Tak samo na iOS.
 */
@Composable
fun StronaWwwEkran(m: Magazyn, adres: String) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    Column(Modifier.fillMaxSize().background(if (ciemny) b.tlo else b.karta)) {
        Box(Modifier.padding(horizontal = 16.dp)) { Wroc() }
        StronaWWidoku(m, adres, Modifier.fillMaxWidth().weight(1f))
    }
}

/**
 * Zakładka ze stroną (target „page” albo „web”, API 1.11.0): wersja strony dla aplikacji (appUrl, a przy podstronie
 * także appUrl z config.pages) na całą zakładkę, bez „Wróć”.
 */
@Composable
fun ZakladkaStrony(m: Magazyn, c: ZakladkaApp.Cel.Strona) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val adres = c.adresApp ?: c.slug?.let { s -> m.strony.firstOrNull { it.slug == s }?.adresApp?.ifEmpty { null } } ?: c.adres
    Box(Modifier.fillMaxSize().background(if (ciemny) b.tlo else b.karta)) {
        StronaWWidoku(m, adres, Modifier.fillMaxSize())
    }
}

/** Strona w WebView z napisem i „Spróbuj ponownie” przy błędzie (bez internetu, 404). */
@Composable
private fun StronaWWidoku(m: Magazyn, adres: String, modifier: Modifier) {
    val ciemny = LocalCiemny.current
    val kontekst = LocalContext.current
    var blad by remember(adres) { mutableStateOf(false) }
    var proba by remember(adres) { mutableIntStateOf(0) }
    if (blad) {
        BladStrony(adres, modifier) { blad = false; proba++ }
        return
    }
    key(proba) {
        HtmlWidok(zMotywemStrony(adres, ciemny), null, { u -> linkZeStrony(m, kontekst, adres, u) }, { blad = true }, modifier)
    }
}

@Composable
private fun BladStrony(adres: String, modifier: Modifier, ponow: () -> Unit) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    Column(modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(tl("app.pageLoadError", "Nie udało się wczytać strony."), color = b.slaby, fontSize = 15.sp)
        Text(
            tl("app.retry", "Spróbuj ponownie"),
            Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button, onClick = ponow).padding(4.dp),
            color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
        )
        Text(
            tl("app.seeOnWebsite", "Zobacz na tvml.pl"),
            Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) { otworzStrone(kontekst, adres) }.padding(4.dp),
            color = b.link, fontSize = 15.sp, fontWeight = FontWeight.SemiBold,
        )
    }
}

/**
 * Blok „web” na Starcie (API 1.11.0): podstrona tvml.pl w wersji osadzonej (widok=app&osadzony=1, bez nagłówka).
 * Najpierw wysokość z panelu, potem ze strony: app-wysokosc.js wysyła {"type":"tvml-height","height":N} (px CSS = dp)
 * przez window.TVMLBridge.postMessage, najwyżej maxHeight. Stuknięty link nie otwiera się w bloku, tylko przez [Trasa].
 * Strona, która się nie wczyta, znika bez napisu o błędzie. Tak samo na iOS (handler „tvml”).
 */
@Composable
fun BlokStrony(m: Magazyn, blok: BlokStartu, web: BlokStartu.Web) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val kontekst = LocalContext.current
    val adres = zMotywemStrony(web.adres, ciemny)
    var blad by remember(adres) { mutableStateOf(false) }
    var gotowa by remember(adres) { mutableStateOf(false) }
    if (blad) return
    val wysokosc = (if (web.auto) m.wysokosciStron[adres] else null) ?: web.wysokosc
    val powiekszenie = (LocalDensity.current.fontScale * 100 * listOf(0.9f, 1f, 1.15f)[m.rozmiar.coerceIn(0, 2)]).roundToInt()
    val aktualnyKontekst by rememberUpdatedState(kontekst)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (!blok.ukryjTytul && blok.tytul.isNotEmpty()) Naglowek(blok.tytul)
        // nowy widok przy zmianie adresu (tryb dzień/noc), żeby wysokość i stan trafiały do nowej strony
        key(adres) { Box(
            Modifier.fillMaxWidth().height(wysokosc.dp).clip(RoundedCornerShape(14.dp))
                .background(if (gotowa) Color.Transparent else b.karta),
        ) {
            AndroidView(
                factory = { ctx ->
                    WidokBloku(ctx).apply {
                        przygotuj(
                            gotowe = { gotowa = true },
                            blad = { blad = true },
                            wysokosc = { px -> if (web.auto) m.wysokosciStron[adres] = px.coerceIn(80, web.maks) },
                            link = { u -> linkZeStrony(m, aktualnyKontekst, web.adres, u) },
                        )
                    }
                },
                update = { w ->
                    w.settings.textZoom = powiekszenie
                    if (w.tag != adres) {
                        w.tag = adres
                        w.loadUrl(adres)
                    }
                },
                onRelease = { it.zniszcz() },
                modifier = Modifier.fillMaxSize(),
            )
        } }
    }
}

/** WebView bloku „web”: bez przewijania (wysokość ze strony), most TVMLBridge tylko dla wysokości. */
@SuppressLint("SetJavaScriptEnabled", "ViewConstructor")
private class WidokBloku(kontekst: Context) : WebView(kontekst) {
    private val glowny = Handler(Looper.getMainLooper())

    fun przygotuj(gotowe: () -> Unit, blad: () -> Unit, wysokosc: (Int) -> Unit, link: (Uri) -> Unit) {
        setBackgroundColor(android.graphics.Color.TRANSPARENT)
        isVerticalScrollBarEnabled = false
        isHorizontalScrollBarEnabled = false
        overScrollMode = View.OVER_SCROLL_NEVER
        settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            allowFileAccess = false
            allowContentAccess = false
            mediaPlaybackRequiresUserGesture = true
            setSupportZoom(false)
            userAgentString = "$userAgentString ${Siec.agent}"
        }
        // app-wysokosc.js: window.TVMLBridge.postMessage(JSON.stringify({type: "tvml-height", height: N}))
        addJavascriptInterface(Most(wysokosc), "TVMLBridge")
        webViewClient = object : WebViewClient() {
            private var pierwsza = true

            override fun shouldOverrideUrlLoading(v: WebView, r: WebResourceRequest): Boolean {
                if (!r.isForMainFrame) return false
                // przekierowanie przy pierwszym wczytaniu (np. www → bez www) zostaje w bloku, tylko na tvml.pl
                if (pierwsza && !r.hasGesture() && r.url.scheme == "https" && naszaDomena(r.url.host)) return false
                link(r.url)
                return true
            }

            override fun onPageFinished(v: WebView, url: String?) {
                pierwsza = false
                gotowe()
            }

            override fun onReceivedError(v: WebView, r: WebResourceRequest, e: WebResourceError) {
                if (r.isForMainFrame) blad()
            }

            override fun onReceivedHttpError(v: WebView, r: WebResourceRequest, odp: WebResourceResponse) {
                if (r.isForMainFrame && odp.statusCode >= 400) blad()
            }

            /** System zamknął proces strony: blok znika, aplikacja działa dalej. */
            override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean {
                blad()
                return true
            }
        }
    }

    fun zniszcz() {
        glowny.removeCallbacksAndMessages(null)
        stopLoading()
        destroy()
    }

    /** Wiadomość ze strony; tylko {"type":"tvml-height","height":N}, inne są pomijane. */
    private inner class Most(private val wysokosc: (Int) -> Unit) {
        @JavascriptInterface
        fun postMessage(tekst: String?) {
            val j = runCatching { JSONObject(tekst.orEmpty()) }.getOrNull() ?: return
            if (j.s("type") != "tvml-height") return
            val h = j.d("height")?.takeIf { it > 0 && it.isFinite() } ?: return
            glowny.post { wysokosc(kotlin.math.ceil(h).toInt()) }
        }
    }
}

/**
 * Blok „cards” na Starcie (API 1.11.0): 1–3 kolumny kafelków z obrazkiem (16:9), plakietką w kolorze akcentu motywu
 * i tytułem. Stuknięcie otwiera adres kafelka przez [Trasa] (appUrl, gdy aplikacja nie zna strony).
 */
@Composable
fun BlokKafelkow(m: Magazyn, blok: BlokStartu, k: BlokStartu.Kafelki) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (!blok.ukryjTytul && blok.tytul.isNotEmpty()) Naglowek(blok.tytul)
        k.elementy.chunked(k.kolumny).forEach { rzad ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                rzad.forEach { e -> Kafelek(m, e, k.kolumny, Modifier.weight(1f)) }
                repeat(k.kolumny - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun Kafelek(m: Magazyn, e: BlokStartu.Kafelek, kolumny: Int, modifier: Modifier) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val kontekst = LocalContext.current
    Column(
        modifier.clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
            .clickable(role = Role.Button) { Trasa.otworz(m, kontekst, e.adres, e.adresApp) }
            .semantics(mergeDescendants = true) { contentDescription = listOfNotNull(e.plakietka, e.tytul).joinToString(", ") },
    ) {
        if (e.obraz != null) {
            Box(Modifier.fillMaxWidth().aspectRatio(if (kolumny == 1) 2.2f else 16f / 9f)) {
                Obraz(e.obraz, Modifier.fillMaxSize())
                e.plakietka?.let { Plakietka(it, m, ciemny, Modifier.align(Alignment.TopStart).padding(8.dp)) }
            }
        }
        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (e.obraz == null) e.plakietka?.let { Plakietka(it, m, ciemny) }
            Text(
                e.tytul, color = b.tekst, fontSize = if (kolumny == 3) 13.sp else 15.sp, lineHeight = if (kolumny == 3) 17.sp else 19.sp,
                fontWeight = FontWeight.Bold, maxLines = if (kolumny == 1) 2 else 3, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun Plakietka(tekst: String, m: Magazyn, ciemny: Boolean, modifier: Modifier = Modifier) {
    Text(
        tekst.uppercase(Jezyk.locale),
        modifier.clip(RoundedCornerShape(6.dp)).background(m.motyw.akcent.w(ciemny)).padding(horizontal = 7.dp, vertical = 3.dp),
        color = m.motyw.napisNaAkcencie.w(ciemny), fontSize = 10.sp, fontWeight = FontWeight.Black, maxLines = 1,
    )
}

/**
 * Ikona zakładki: obrazek z panelu (iconUrl, jednokolorowy szablon barwiony jak pozostałe ikony), a do czasu
 * wczytania, bez sieci i przy błędzie stała ikona z nazwy (icon).
 */
@Composable
fun IkonaZakladki(z: ZakladkaApp) {
    val adres = z.ikonaAdres
    if (adres == null) {
        Icon(Ikony.zakladki(z.ikona), null, Modifier.width(24.dp).height(24.dp))
        return
    }
    // stały rozmiar: obrazek wczytuje się, zanim zostanie narysowany (do czasu wczytania widać stałą ikonę)
    val kontekst = LocalContext.current
    val zadanie = remember(adres) { coil3.request.ImageRequest.Builder(kontekst).data(adres).size(96).build() }
    val obraz = rememberAsyncImagePainter(zadanie, contentScale = ContentScale.Fit)
    val stan by obraz.state.collectAsState()
    if (stan is AsyncImagePainter.State.Success) Icon(obraz, null, Modifier.width(24.dp).height(24.dp))
    else Icon(Ikony.zakladki(z.ikona), null, Modifier.width(24.dp).height(24.dp))
}

/** Sonda z linku (tvml.pl/?sonda=12): pytanie, głosowanie albo wyniki, jak w bloku na Starcie. */
@Composable
fun SondaEkran(m: Magazyn, id: String) {
    val b = LocalBarwy.current
    val blok = remember(id) { BlokStartu("sonda-$id", "poll", "", true, 0, null, ankieta = id) }
    var wczytana by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) {
        m.sonda(id)?.let { m.spotlight[blok.id] = Spotlight.ZSonda(it) }
        wczytana = true
    }
    LazyColumn(Modifier.fillMaxSize().background(b.tlo), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item(key = "wroc") { Wroc() }
        item(key = "tytul") { Naglowek(tl("app.poll", "Sonda"), wielkosc = 26) }
        when (val s = m.spotlight[blok.id]) {
            is Spotlight.ZSonda -> item(key = "sonda") { WidokSondy(m, s.sonda, blok) }
            // po 409 (sonda zakończona) spotlight może podać kalendarz: wtedy napis, że głosowanie się skończyło
            is Spotlight.ZKalendarzem -> item(key = "koniec") { Text(tl("app.pollClosed", "Głosowanie w tej sondzie zostało zakończone."), color = b.slaby, fontSize = 15.sp) }
            null -> item(key = "laduje") {
                if (wczytana) Text(tl("app.pageLoadError", "Nie udało się wczytać strony."), color = b.slaby, fontSize = 15.sp)
                else Postep()
            }
        }
    }
}

/** Kalendarz wydarzeń z linku (tvml.pl/wydarzenia): nadchodzące wydarzenia z /api/v1/events. */
@Composable
fun WydarzeniaEkran(m: Magazyn) {
    val b = LocalBarwy.current
    var lista by remember { mutableStateOf<List<Wydarzenie>?>(null) }
    var wczytana by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        lista = m.wszystkieWydarzenia()
        wczytana = true
    }
    LazyColumn(Modifier.fillMaxSize().background(b.tlo), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item(key = "wroc") { Wroc() }
        item(key = "tytul") { Naglowek(tl("app.events", "Kalendarz wydarzeń"), wielkosc = 26) }
        val l = lista
        when {
            l != null && l.isNotEmpty() -> item(key = "lista") { ListaWydarzen(m, l, zOdnosnikiem = false) }
            l != null -> item(key = "pusta") { Text(tl("app.noEvents", "Brak nadchodzących wydarzeń."), color = b.slaby, fontSize = 15.sp) }
            wczytana -> item(key = "blad") { Text(tl("app.pageLoadError", "Nie udało się wczytać strony."), color = b.slaby, fontSize = 15.sp) }
            else -> item(key = "laduje") { Postep() }
        }
    }
}
