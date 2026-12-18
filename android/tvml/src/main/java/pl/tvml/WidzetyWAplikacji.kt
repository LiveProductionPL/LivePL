package pl.tvml

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.widget.FrameLayout
import android.widget.RemoteViews
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.glance.appwidget.compose
import androidx.glance.appwidget.updateAll
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.time.ZonedDateTime

/**
 * TVML 2.8: widżety pogody w aplikacji (projekt Figma, ekran 9; ios/TVML/WidzetyWAplikacji.swift): karta „Pogoda na
 * ekranie głównym” na zakładce Pogoda (znika po dodaniu widżetu albo po „Nie teraz”), „Dodaj widżet” (okno systemu
 * „Dodać do ekranu głównego?”, a gdy ekran główny go nie obsługuje — instrukcja), arkusz „Widżet pogody” (też Więcej →
 * Widżety pogody) i odświeżenie widżetów, gdy aplikacja pobierze pogodę.
 */
object WidzetyPogody {
    const val KLUCZ_NIE_TERAZ = "tvml-widzet-nie-teraz"
    private var kontekst: Context? = null
    @Volatile private var ostatnio = 0L
    private val odbiorniki = listOf(
        WidzetMalyOdbiornik::class.java, WidzetSredniOdbiornik::class.java, WidzetDuzyOdbiornik::class.java, WidzetPasekOdbiornik::class.java,
    )

    /** Galeria do zrzutów w wersji debug (--es ekran widzety, jak -ekran na iPhonie). */
    var galeria by mutableStateOf(false)

    /** TVML 2.13: strona galerii (--es galeria rozmiary|tla|uklady|duzy). */
    var galeriaStrona by mutableStateOf("rozmiary")

    /** Arkusz „Widżet pogody” (Glowny.kt): z karty na Pogodzie, z Więcej i do zrzutów (--es ekran jak-dodac); link z widżetu go zamyka. */
    var instrukcja by mutableStateOf(false)

    /** TVML 2.9: „Nie teraz” na karcie (wspólne dla karty i wiersza „Widżet na ekranie głównym” na Teraz); null = jeszcze nie czytane. */
    private var nieTerazStan by mutableStateOf<Boolean?>(null)

    fun nieTeraz(k: Context): Boolean =
        nieTerazStan ?: k.getSharedPreferences("tvml", Context.MODE_PRIVATE).getBoolean(KLUCZ_NIE_TERAZ, false).also { nieTerazStan = it }

    fun ustawNieTeraz(k: Context) {
        nieTerazStan = true
        k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit().putBoolean(KLUCZ_NIE_TERAZ, true).apply()
    }

    fun przygotuj(k: Context) {
        kontekst = k.applicationContext
    }

    /** Po pobraniu pogody w aplikacji: te same dane dla widżetów i ich odświeżenie (nie częściej niż co 10 minut). */
    fun poPobraniu(j: JSONObject) {
        val k = kontekst ?: return
        zakresWidzetow.launch(Dispatchers.IO) {
            WzMagazyn.zapamietaj(k, j)
            val teraz = System.currentTimeMillis()
            if (teraz - ostatnio < 600_000 || !dodany(k)) return@launch
            ostatnio = teraz
            // otwarte sesje Glance wczytują pogodę od nowa, pozostałe widżety rysują się z nowych danych
            WzZmiany.zglos()
            runCatching { WidzetPogody().updateAll(k) }
        }
    }

    /** Czy na telefonie jest już jakiś widżet TVML. */
    fun dodany(k: Context): Boolean = runCatching {
        val m = AppWidgetManager.getInstance(k)
        odbiorniki.any { m.getAppWidgetIds(ComponentName(k, it)).isNotEmpty() }
    }.getOrDefault(false)

    /** TVML 2.14: czy któryś widżet ma „Moje położenie” (wtedy aplikacja na ekranie odświeża położenie). */
    fun uzywaPolozenia(k: Context): Boolean = runCatching {
        val m = AppWidgetManager.getInstance(k)
        odbiorniki.any { o -> m.getAppWidgetIds(ComponentName(k, o)).any { WzMagazyn.miejsce(k, it) == WzMiejsceOpis.MOJE } }
    }.getOrDefault(false)

    /** TVML 2.13: miejsce wygaszacza ekranu — z pierwszego widżetu na telefonie, inaczej Leszno. */
    fun miejsceWygaszacza(k: Context): String = runCatching {
        val m = AppWidgetManager.getInstance(k)
        odbiorniki.asSequence().flatMap { m.getAppWidgetIds(ComponentName(k, it)).asSequence() }.firstOrNull()?.let { WzMagazyn.miejsce(k, it) }
    }.getOrNull() ?: WzMiejsceOpis.LESZNO

    /** Czy ekran główny pozwala aplikacji dodać widżet (okno „Dodać do ekranu głównego?”). */
    fun moznaDodac(k: Context): Boolean = runCatching { AppWidgetManager.getInstance(k).isRequestPinAppWidgetSupported }.getOrDefault(false)

    /** [rozmiar]: 0 mały (2 × 2), 1 średni (4 × 2), 2 duży (4 × 4), 3 pasek (4 × 1). */
    fun dodaj(k: Context, rozmiar: Int): Boolean = runCatching {
        AppWidgetManager.getInstance(k).requestPinAppWidget(ComponentName(k, odbiorniki[rozmiar]), null, null)
    }.getOrDefault(false)

    /** Podgląd: prawdziwa pogoda Leszna (gdy aplikacja albo widżet ją pobrały), inaczej przykład z projektu. */
    suspend fun stanPodgladu(k: Context, jezyk: String): WzStan = withContext(Dispatchers.IO) {
        WzMagazyn.zPamieci(k).second[WzMiejsceOpis.LESZNO]?.stan(ZonedDateTime.now(Daty.strefa), jezyk)
            ?: WzPrzyklad.stan(jezyk, ostrzezenie = false)
    }
}

/** Rozmiary podglądu jak na iPhonie (mały, średni, duży) i pasek 4 × 1 (tylko Android). */
val PODGLAD_MALY = DpSize(158.dp, 158.dp)
val PODGLAD_SREDNI = DpSize(338.dp, 158.dp)
val PODGLAD_DUZY = DpSize(338.dp, 354.dp)
val PODGLAD_PASEK = DpSize(338.dp, 64.dp)

/** Jasny widżet na granatowym tle w aplikacji (karta na Pogodzie, „Widżet pogody”), jak na iPhonie. */
private val OPCJE_W_APLIKACJI = WzOpcje(tlo = WzTlo.JASNE)

/**
 * Widżet w aplikacji: ten sam układ Glance co na ekranie głównym (RemoteViews), w skali [skala], z ustawieniami [opcje]
 * (TVML 2.13: tło, układ, prognoza, ostrzeżenia, logo).
 */
@Composable
fun PodgladWidzetu(s: WzStan, rozmiar: DpSize, skala: Float = 1f, opcje: WzOpcje = OPCJE_W_APLIKACJI) {
    val k = LocalContext.current
    var widoki by remember { mutableStateOf<RemoteViews?>(null) }
    LaunchedEffect(s, rozmiar, opcje) {
        widoki = runCatching { withContext(Dispatchers.Default) { WidzetPodglad(s, opcje).compose(k, size = rozmiar) } }.getOrNull()
    }
    val opis = "${s.nazwa} ${s.tempTekst}, ${s.opis}"
    Box(Modifier.size(rozmiar.width * skala, rozmiar.height * skala).clearAndSetSemantics { contentDescription = opis }) {
        val rv = widoki ?: return@Box
        key(rv) {
            AndroidView(
                factory = { c ->
                    FrameLayout(c).apply {
                        runCatching { addView(rv.apply(c, this), FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)) }
                    }
                },
                modifier = Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).requiredSize(rozmiar.width, rozmiar.height)
                    .graphicsLayer {
                        scaleX = skala
                        scaleY = skala
                        transformOrigin = TransformOrigin(0f, 0f)
                    },
            )
        }
    }
}

/** Karta na zakładce Pogoda: mały widżet, krótki opis, „Dodaj widżet” i „Nie teraz”. */
@Composable
fun KartaWidzetu(m: Magazyn, modifier: Modifier = Modifier) {
    val k = LocalContext.current
    val b = LocalBarwy.current
    val nieTeraz = WidzetyPogody.nieTeraz(k)
    // jak na iPhonie (b1bb779): dodany widżet chowa kartę, usunięty pokazuje ją znowu (chyba że „Nie teraz”);
    // sprawdzane od razu przy wejściu na Pogodę (bez mignięcia) i po każdym powrocie do aplikacji
    var maWidzet by remember { mutableStateOf(WidzetyPogody.dodany(k)) }
    LaunchedEffect(m.wznowienia) { maWidzet = withContext(Dispatchers.IO) { WidzetyPogody.dodany(k) } }
    if (nieTeraz || maWidzet) return
    val s by produceState<WzStan?>(null, Jezyk.biezacy, m.szczegolyPogody) { value = WidzetyPogody.stanPodgladu(k, Jezyk.biezacy) }
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp)).padding(14.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Box(Modifier.clip(RoundedCornerShape(16.dp)).background(Barwy.granat).padding(8.dp)) {
            val st = s
            if (st != null) PodgladWidzetu(st, PODGLAD_MALY, 0.62f) else Spacer(Modifier.size(PODGLAD_MALY.width * 0.62f, PODGLAD_MALY.height * 0.62f))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                NapisyPogody.t("app.widget.title", "Pogoda na ekranie głównym", "Weather on your Home screen", "Погода на головному екрані"),
                Modifier.semantics { heading() }, color = b.tekst, fontSize = 18.sp, lineHeight = 22.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
            Text(
                NapisyPogody.t(
                    "app.widget.text", "Temperatura, kolejne godziny i ostrzeżenia IMGW bez otwierania aplikacji.",
                    "Temperature, the next hours and IMGW warnings without opening the app.",
                    "Температура, найближчі години та попередження IMGW без відкриття застосунку.",
                ),
                color = b.slaby, fontSize = 14.sp, lineHeight = 19.sp,
            )
            Row(Modifier.padding(top = 2.dp), horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    NapisyPogody.t("app.widget.add", "Dodaj widżet", "Add widget", "Додати віджет"),
                    Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) {
                        // okno systemu z podglądem małego widżetu; bez niego (np. starszy ekran główny) instrukcja
                        if (!(WidzetyPogody.moznaDodac(k) && WidzetyPogody.dodaj(k, 0))) WidzetyPogody.instrukcja = true
                    }.padding(vertical = 6.dp),
                    color = b.link, fontSize = 15.sp, fontWeight = FontWeight.Bold,
                )
                Text(
                    NapisyPogody.t("app.widget.notNow", "Nie teraz", "Not now", "Не зараз"),
                    Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) {
                        WidzetyPogody.ustawNieTeraz(k)
                    }.padding(vertical = 6.dp),
                    color = b.slaby, fontSize = 15.sp,
                )
            }
        }
    }
}

/** „Widżet pogody”: opis, podgląd małego i średniego, dodanie w trzech rozmiarach i 4 kroki ręcznego dodania. */
@Composable
fun JakDodacWidzet(zamknij: () -> Unit) {
    val k = LocalContext.current
    val b = LocalBarwy.current
    val s by produceState<WzStan?>(null, Jezyk.biezacy) { value = WidzetyPogody.stanPodgladu(k, Jezyk.biezacy) }
    val dodawanie = remember { WidzetyPogody.moznaDodac(k) }
    val kroki = listOf(
        NapisyPogody.t(
            "app.widget.android.step1", "Przytrzymaj palec na pustym miejscu ekranu głównego.",
            "Touch and hold an empty area of the Home screen.", "Натисніть і утримуйте порожнє місце на головному екрані.",
        ),
        NapisyPogody.t("app.widget.android.step2", "Stuknij „Widżety”.", "Tap “Widgets”.", "Торкніться «Віджети»."),
        NapisyPogody.t(
            "app.widget.android.step3", "Znajdź TVML, przytrzymaj wybrany rozmiar i przeciągnij go na ekran.",
            "Find TVML, touch and hold a size and drag it to the screen.", "Знайдіть TVML, утримуйте вибраний розмір і перетягніть його на екран.",
        ),
        NapisyPogody.t(
            "app.widget.android.step4b", "Wygląd i miejsce zmienisz później: przytrzymaj widżet i stuknij ołówek albo „Ustawienia widżetu”.",
            "To change the look and place later, touch and hold the widget and tap the pencil or “Widget settings”.",
            "Щоб змінити вигляд і місце, утримуйте віджет і торкніться олівця або «Налаштування віджета».",
        ),
    )
    Arkusz(NapisyPogody.t("app.widget.sheetTitle", "Widżet pogody", "Weather widget", "Віджет погоди"), zamknij) {
        Column(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(
                NapisyPogody.t(
                    "app.widget.sheetText", "Widżet pokazuje pogodę dla wybranego miejsca i ostrzeżenia IMGW. Stuknięcie w widżet otwiera TVML.",
                    "The widget shows the weather for the place you choose and IMGW warnings. Tapping it opens TVML.",
                    "Віджет показує погоду для вибраного місця та попередження IMGW. Натискання відкриває TVML.",
                ),
                color = b.slaby, fontSize = 15.sp, lineHeight = 20.sp,
            )
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Barwy.granat).padding(vertical = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val st = s
                if (st != null) {
                    PodgladWidzetu(st, PODGLAD_MALY, 0.62f)
                    PodgladWidzetu(st, PODGLAD_SREDNI, 0.62f)
                } else {
                    Spacer(Modifier.height(PODGLAD_MALY.height * 0.62f))
                }
            }
            if (dodawanie) {
                Podpis(NapisyPogody.t("app.widget.addTitle", "DODAJ NA EKRAN GŁÓWNY", "ADD TO HOME SCREEN", "ДОДАТИ НА ГОЛОВНИЙ ЕКРАН"))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(
                        NapisyPogody.t("app.widget.small", "Mały", "Small", "Малий"),
                        NapisyPogody.t("app.widget.medium", "Średni", "Medium", "Середній"),
                        NapisyPogody.t("app.widget.large", "Duży", "Large", "Великий"),
                        NapisyPogody.t("app.widget.strip", "Pasek", "Strip", "Смуга"),
                    ).forEachIndexed { i, nazwa ->
                        Box(
                            Modifier.weight(1f).heightIn(min = 46.dp).clip(CircleShape).border(1.dp, b.ramka, CircleShape).background(b.karta)
                                .clickable(role = Role.Button) { WidzetyPogody.dodaj(k, i) },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(nazwa, color = b.link, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
            Podpis(
                if (dodawanie) NapisyPogody.t("app.widget.manual", "ALBO RĘCZNIE", "OR MANUALLY", "АБО ВРУЧНУ")
                else NapisyPogody.t("app.widget.onAndroid", "NA ANDROIDZIE", "ON ANDROID", "НА ANDROID"),
            )
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))) {
                kroki.forEachIndexed { i, krok ->
                    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Box(Modifier.size(26.dp).clip(CircleShape).background(b.tlo).clearAndSetSemantics { }, contentAlignment = Alignment.Center) {
                            Text("${i + 1}", color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                        }
                        Text(krok, Modifier.weight(1f).padding(top = 2.dp), color = b.tekst, fontSize = 16.sp, lineHeight = 21.sp)
                    }
                    if (i < kroki.size - 1) Box(Modifier.padding(start = 54.dp).fillMaxWidth().height(1.dp).background(b.ramka))
                }
            }
            // TVML 2.13 (Karol 17.12: „na wygaszaczu też … tak jak zegar”): własny wygaszacz ekranu przy ładowaniu
            Podpis(NapisyPogody.t("app.screensaver.title", "WYGASZACZ EKRANU", "SCREEN SAVER", "ЗАСТАВКА"))
            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    NapisyPogody.t(
                        "app.screensaver.text",
                        "Gdy telefon się ładuje, TVML może pokazywać duży zegar i pogodę. W ustawieniach wygaszacza wybierz „Zegar i pogoda TVML”.",
                        "While the phone is charging, TVML can show a large clock and the weather. In the screen saver settings choose “TVML clock and weather”.",
                        "Коли телефон заряджається, TVML може показувати великий годинник і погоду. У налаштуваннях заставки виберіть «Годинник і погода TVML».",
                    ),
                    color = b.tekst, fontSize = 16.sp, lineHeight = 21.sp,
                )
                Text(
                    NapisyPogody.t("app.screensaver.open", "Otwórz ustawienia wygaszacza", "Open screen saver settings", "Відкрити налаштування заставки"),
                    Modifier.clip(RoundedCornerShape(8.dp)).clickable(role = Role.Button) { Wygaszacz.otworzUstawienia(k) }.padding(vertical = 6.dp),
                    color = b.link, fontSize = 15.sp, fontWeight = FontWeight.Bold,
                )
            }
        }
    }
}

@Composable
private fun Podpis(tekst: String) {
    Text(tekst, Modifier.padding(top = 4.dp), color = LocalBarwy.current.slaby, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
}

/** Tapeta pod podglądem (zrzuty i ustawienia widżetu bez tapety telefonu): miękkie kolory jak zdjęcie nieba. */
val TapetaPodgladu = Brush.linearGradient(listOf(Color(0xff27466f), Color(0xff4f78a8), Color(0xff9bb8d6), Color(0xffd9c7b4)))

/**
 * Zrzuty w CI (--es ekran widzety, TVML 2.13 także --es galeria tla|uklady|duzy): widżet z prawdziwą pogodą Leszna
 * we wszystkich rozmiarach, tłach i układach, na tapecie.
 */
@Composable
fun GaleriaWidzetow() {
    // TVML 2.13: wygaszacz ekranu „Zegar i pogoda TVML” (--es galeria wygaszacz), ten sam widok co w WygaszaczPogody
    if (WidzetyPogody.galeriaStrona == "wygaszacz") {
        EkranWygaszacza(WzMiejsceOpis.LESZNO, przesuwaj = false)
        return
    }
    val k = LocalContext.current
    val s by produceState<WzStan?>(null, Jezyk.biezacy) { value = WidzetyPogody.stanPodgladu(k, Jezyk.biezacy) }
    Column(
        Modifier.fillMaxSize().background(TapetaPodgladu).verticalScroll(rememberScrollState()).statusBarsPadding().padding(vertical = 28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        val st = s ?: return@Column
        val przyklad = WzPrzyklad.stan(Jezyk.biezacy)
        when (WidzetyPogody.galeriaStrona) {
            "tla" -> {
                // przezroczyste leżą wprost na tapecie: z jasnym tekstem u góry (ciemna część), z ciemnym na dole (jasna)
                val l = listOf(
                    "Automatyczne" to WzOpcje(),
                    "Przezroczyste, jasny tekst" to WzOpcje(tlo = WzTlo.PRZEZROCZYSTE),
                    "Jasne" to WzOpcje(tlo = WzTlo.JASNE),
                    "Ciemne" to WzOpcje(tlo = WzTlo.CIEMNE),
                    "Granat TVML" to WzOpcje(tlo = WzTlo.GRANAT),
                    "Kolor pogody" to WzOpcje(tlo = WzTlo.POGODA),
                    "Granat, krycie 75%" to WzOpcje(tlo = WzTlo.GRANAT, krycie = 75),
                    "Przezroczyste, ciemny tekst" to WzOpcje(tlo = WzTlo.PRZEZROCZYSTE, jasnyTekst = false),
                )
                l.chunked(2).forEach { para ->
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        para.forEach { (nazwa, o) ->
                            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                Box(Modifier.padding(4.dp)) { PodgladWidzetu(st, PODGLAD_MALY, 0.98f, o) }
                                PodpisGalerii(nazwa)
                            }
                        }
                    }
                }
            }
            "uklady" -> {
                listOf(
                    "Standardowy · kolejne godziny" to WzOpcje(),
                    "Standardowy · kolejne dni · Granat TVML" to WzOpcje(tlo = WzTlo.GRANAT, prognoza = WzPrognoza.DNI),
                    "Ze szczegółami · Kolor pogody" to WzOpcje(tlo = WzTlo.POGODA, uklad = WzUklad.SZCZEGOLY),
                    "Duża temperatura · Ciemne" to WzOpcje(tlo = WzTlo.CIEMNE, uklad = WzUklad.DUZA_TEMPERATURA),
                ).forEach { (nazwa, o) ->
                    PodgladWidzetu(st, PODGLAD_SREDNI, opcje = o)
                    PodpisGalerii(nazwa)
                }
            }
            "duzy" -> {
                PodgladWidzetu(st, PODGLAD_DUZY, opcje = WzOpcje(tlo = WzTlo.POGODA, uklad = WzUklad.SZCZEGOLY))
                PodpisGalerii("Duży · ze szczegółami · Kolor pogody")
                PodgladWidzetu(st, PODGLAD_PASEK, opcje = WzOpcje(tlo = WzTlo.GRANAT, uklad = WzUklad.SZCZEGOLY))
                PodpisGalerii("Pasek 4 × 1 · ze szczegółami · Granat TVML")
                PodgladWidzetu(przyklad, PODGLAD_PASEK, opcje = WzOpcje(tlo = WzTlo.PRZEZROCZYSTE))
                PodpisGalerii("Pasek 4 × 1 · przezroczysty · ostrzeżenie IMGW")
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        PodgladWidzetu(st, PODGLAD_MALY, 0.98f, WzOpcje(uklad = WzUklad.SZCZEGOLY))
                        PodpisGalerii("Mały · ze szczegółami")
                    }
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        PodgladWidzetu(st, PODGLAD_MALY, 0.98f, WzOpcje(tlo = WzTlo.POGODA, uklad = WzUklad.DUZA_TEMPERATURA))
                        PodpisGalerii("Mały · duża temperatura")
                    }
                }
            }
            // TVML 2.14 (--es galeria polozenie): „Moje położenie” — miejscowość z położenia telefonu ze strzałką
            // i Leszno z dopiskiem „Włącz lokalizację” (bez zgody), na przykładzie z projektu
            "polozenie" -> {
                val j = Jezyk.biezacy
                val wroclaw = przyklad.copy(nazwa = "Wrocław", zPolozenia = true, ostrzezenie = null, ileOstrzezen = 0)
                val bez = st.copy(dopisek = WzJezyk.t(j, "Włącz lokalizację", "Turn on location", "Увімкніть геолокацію"))
                PodgladWidzetu(wroclaw, PODGLAD_PASEK, opcje = WzOpcje(tlo = WzTlo.GRANAT))
                PodpisGalerii("Moje położenie · pasek 4 × 1")
                PodgladWidzetu(wroclaw, PODGLAD_SREDNI, opcje = WzOpcje(tlo = WzTlo.POGODA))
                PodpisGalerii("Moje położenie · średni")
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        PodgladWidzetu(wroclaw, PODGLAD_MALY, 0.98f, WzOpcje())
                        PodpisGalerii("Moje położenie · mały")
                    }
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        PodgladWidzetu(bez, PODGLAD_MALY, 0.98f, WzOpcje())
                        PodpisGalerii("Bez zgody · mały")
                    }
                }
                PodgladWidzetu(bez, PODGLAD_PASEK, opcje = WzOpcje())
                PodpisGalerii("Bez zgody · pasek 4 × 1")
            }
            // obrazki do systemowej galerii widżetów (podglad_widzet_*.png): przykład bez ostrzeżenia na jednolitym tle,
            // wycinane ze zrzutów 43–45 budowy 118 (pl, en, uk)
            "podglady" -> {
                val p = WzPrzyklad.stan(Jezyk.biezacy, ostrzezenie = false)
                val o = WzOpcje(tlo = WzTlo.JASNE)
                Column(
                    Modifier.fillMaxWidth().background(Color(0xff3d5f8c)).padding(vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    PodgladWidzetu(p, PODGLAD_PASEK, opcje = o)
                    PodgladWidzetu(p, PODGLAD_MALY, opcje = o)
                    PodgladWidzetu(p, PODGLAD_SREDNI, opcje = o)
                    PodgladWidzetu(p, PODGLAD_DUZY, opcje = o)
                }
            }
            else -> {
                PodgladWidzetu(st, PODGLAD_PASEK, opcje = WzOpcje())
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    PodgladWidzetu(st, PODGLAD_MALY, opcje = WzOpcje())
                    PodgladWidzetu(przyklad, PODGLAD_MALY, opcje = WzOpcje())
                }
                PodgladWidzetu(st, PODGLAD_SREDNI, opcje = WzOpcje())
                PodgladWidzetu(st, PODGLAD_DUZY, opcje = WzOpcje())
            }
        }
    }
}

@Composable
private fun PodpisGalerii(tekst: String) {
    Text(
        tekst, Modifier.clip(RoundedCornerShape(8.dp)).background(Color(0x66000000)).padding(horizontal = 8.dp, vertical = 3.dp),
        color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
    )
}
