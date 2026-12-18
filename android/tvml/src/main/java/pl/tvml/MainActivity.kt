package pl.tvml

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.lifecycleScope
import coil3.ImageLoader
import coil3.SingletonImageLoader
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import coil3.request.crossfade
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

/**
 * TVML: serwis informacyjny tvml.pl natywnie, jak TVML na iPhonie. Wszystko ustawia redakcja w panelu
 * tvml.pl/app/panel (zakładki, bloki Startu, wersja wyglądu z kolorami i ikoną, pasek „NA ŻYWO”, imieniny).
 *
 * Do zrzutów ekranu: --es ekran pogoda|artykul|wideo|wiecej|szukaj, --es motyw zima|czapeczka|wigilia|…,
 * --es wyglad dzien|noc, --es ikona zwykla|zima|swieta, --es jezyk pl|uk|en|system, --ez bezPowiadomien true,
 * --es scena autumn-forest|leszno-andrzejki|leszno-zima|… (scena pogody ze strony, ScenyStrony.znane), --es pora dzien|noc,
 * --ez dzienTestowy true (belka karty pogody z 11 listopada: święto i trzy imiona),
 * --es komunikat aktualizacja|redakcja|pilny|wymagana (pasek nowej wersji, komunikat redakcji, ekran aktualizacji),
 * w wersji testowej --es ekran alert --ez alertNatywny true [--es alertPrzyklad YES|wyslane] (formularz Alertu TVML).
 */
class MainActivity : ComponentActivity() {
    private lateinit var m: Magazyn
    /** Do testów ikony: --es ikona zwykla|zima|swieta (zmiana przy zejściu aplikacji z ekranu). */
    private var ikonaTestowa: IkonaAplikacji.Rodzaj? = null

    /**
     * Po config z serwera: kanały powiadomień i rejestracja (albo wyrejestrowanie) z aktualnymi tematami i językiem.
     * O zgodę aplikacja sama nie pyta: dopiero po włączeniu w Więcej → Powiadomienia (PowiadomieniaEkran).
     */
    private fun powiadomienia() {
        if (!Powiadomienia.dostepne(this)) return
        Powiadomienia.przygotujKanaly(this)
        Powiadomienia.zarejestruj(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Siec.przygotuj(this)
        Jezyk.przygotuj(this)
        // TVML 2.8: widżety pogody biorą pogodę pobraną przez aplikację (WidzetyWAplikacji.kt)
        WidzetyPogody.przygotuj(this)
        Powiadomienia.przygotuj(this)
        SingletonImageLoader.setSafe { kontekst ->
            val klient = OkHttpClient.Builder()
                .addInterceptor { lancuch -> lancuch.proceed(lancuch.request().newBuilder().header("User-Agent", Siec.agent).build()) }
                .build()
            ImageLoader.Builder(kontekst)
                .components {
                    add(OkHttpNetworkFetcherFactory(callFactory = { klient }))
                    // sceny pogody SVG ze Studia motywów (ScenaStrony)
                    add(coil3.svg.SvgDecoder.Factory())
                }
                .crossfade(true)
                .build()
        }
        // TVML 2.12: Wygląd i dostępność (rozmiar tekstu, kontrast, pogrubienie…), przed pierwszym ekranem
        Dostepnosc.przygotuj(this)
        m = Magazyn(this, lifecycleScope)
        argumenty(intent, start = true)

        setContent {
            val ciemny = when (m.wyglad) {
                "dzien" -> false
                "noc" -> true
                else -> isSystemInDarkTheme()
            }
            // przeglądarka zdjęć (TVML 2.12) ma czarne tło, więc jasne ikony paska nawigacji także w dzień
            val ciemnyPasek = ciemny || m.przeglad != null
            LaunchedEffect(ciemnyPasek) {
                // baner jest zawsze ciemny, więc jasne ikony paska stanu; pasek nawigacji jak tło zakładek
                enableEdgeToEdge(
                    statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
                    navigationBarStyle = if (ciemnyPasek) SystemBarStyle.dark(Color.TRANSPARENT) else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT),
                )
            }
            LaunchedEffect(m.konfiguracjaPush) { if (m.konfiguracjaPush > 0) powiadomienia() }
            // granice okien motywów (np. Andrzejki 28.11 od 16:00): scena zmienia się od razu, a config dociąga etap motywu
            LaunchedEffect(m.nadchodzaceSceny, m.koniecMotywu) {
                while (true) {
                    val nast = m.nastepnaZmianaSceny() ?: break
                    val ile = java.time.Duration.between(java.time.ZonedDateTime.now(Daty.strefa), nast).toMillis()
                    kotlinx.coroutines.delay(ile.coerceIn(1_000, 6 * 3_600_000L) + 1_000)
                    m.zegarScen++
                    if (!java.time.ZonedDateTime.now(Daty.strefa).isBefore(nast)) m.odswiez(wymus = true)
                }
            }
            // TVML 2.12: wysoki kontrast z Więcej → Wygląd i dostępność albo z ustawień Androida 14
            val barwy = Barwy.dla(ciemny, Dostepnosc.wysokiKontrast)
            // rozmiar tekstu z aplikacji (95–235%) przez gęstość: działa w całej aplikacji, także w WebView (textZoom);
            // „jak w telefonie” = gęstość telefonu bez zmian
            val gestoscTelefonu = LocalDensity.current
            val skala = Dostepnosc.skala
            val gestosc = remember(gestoscTelefonu, skala) { skala?.let { GestoscTekstu(gestoscTelefonu.density, it) } }
            MaterialTheme(colorScheme = if (ciemny) darkColorScheme(surface = barwy.karta, background = barwy.tlo) else lightColorScheme(surface = barwy.karta, background = barwy.tlo)) {
                CompositionLocalProvider(
                    LocalBarwy provides barwy, LocalCiemny provides ciemny, LocalMagazyn provides m,
                    LocalDensity provides (gestosc ?: gestoscTelefonu), LocalGestoscTekstu provides gestosc,
                ) {
                    // zmiana języka buduje ekrany od nowa (bez restartu aplikacji), więc listy i strony pobierają się w nowym języku
                    // TVML 2.8: zrzut --es ekran widzety (wszystkie rozmiary widżetu pogody), tylko wersja debug
                    if (BuildConfig.DEBUG && WidzetyPogody.galeria) GaleriaWidzetow() else key(Jezyk.biezacy) { Glowny(m) }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        argumenty(intent, start = false)
    }

    override fun onResume() {
        super.onResume()
        // jak na iPhonie: po powrocie do aplikacji odświeżenie (najwyżej co 2 minuty); przy „Jak w systemie” także nowy język telefonu
        m.sprawdzJezyk()
        // „Kontrast kolorów” mógł się zmienić w ustawieniach telefonu (Android 14+)
        Dostepnosc.sprawdzSystem(this)
        m.wznowienia++
        m.odswiez()
        // zgoda na powiadomienia mogła się zmienić w ustawieniach telefonu
        val zgodaPrzed = Powiadomienia.zgoda
        Powiadomienia.przygotuj(this)
        if (Powiadomienia.zgoda != zgodaPrzed) Powiadomienia.zarejestruj(this)
        // TVML 2.14: widżet z „Moim położeniem” — położenie tylko przy aplikacji na ekranie (też po stuknięciu w widżet)
        WzPunkt.poOtwarciu(this)
    }

    override fun onStart() {
        super.onStart()
        m.naEkranie = true
    }

    override fun onStop() {
        super.onStop()
        m.naEkranie = false
        // ikona sezonowa z panelu zmienia się, gdy aplikacja schodzi z ekranu
        val ikona = ikonaTestowa ?: m.motyw.ikona.takeIf { m.motywTestowy == null }
        if (ikona != null) runCatching { IkonaAplikacji.ustaw(this, ikona) }
    }

    /**
     * Link z powiadomienia albo z adresu przez [Trasa]. Artykuł otwiera się od razu; zakładka, dział, gmina, strona czy
     * sonda czekają na config (najwyżej 6 s przy zimnym starcie), bo dopiero z niego wiadomo, jakie zakładki ustawił panel.
     */
    private fun otworzLink(adres: String) {
        val cel = Trasa.cel(adres, m.kategorieSubportali.keys) ?: return
        if (!Trasa.potrzebujeKonfiguracji(cel) || m.konfiguracjaPush > 0) {
            Trasa.otworz(m, this, cel, adres)
            return
        }
        lifecycleScope.launch {
            kotlinx.coroutines.withTimeoutOrNull(6_000) { androidx.compose.runtime.snapshotFlow { m.konfiguracjaPush }.first { it > 0 } }
            Trasa.otworz(m, this@MainActivity, Trasa.cel(adres, m.kategorieSubportali.keys) ?: cel, adres)
        }
    }

    private fun argumenty(i: Intent, start: Boolean) {
        Motyw.zArgumentu(i.getStringExtra("motyw"))?.let { m.motywTestowy = it; m.motyw = it }
        i.getStringExtra("wyglad")?.let { m.ustawWyglad(it) }
        i.getStringExtra("jezyk")?.let { m.ustawJezyk(it) }
        if (i.getBooleanExtra("bezPowiadomien", false)) Powiadomienia.wylaczDoZrzutow(this)
        i.getStringExtra("scena")?.let { m.scenaTestowa = it; m.zegarScen++ }
        i.getStringExtra("komunikat")?.let { m.komunikatTestowy = it }
        if (BuildConfig.DEBUG && i.getBooleanExtra("banerTestowy", false)) m.banerTestowy = true
        if (BuildConfig.DEBUG && i.getBooleanExtra("scenaWbudowana", false)) m.scenaWbudowana = true
        if (BuildConfig.DEBUG && i.getBooleanExtra("przyklad24", false)) m.przyklad24 = true
        if (BuildConfig.DEBUG && i.getBooleanExtra("spolecznoscNaGorze", false)) m.spolecznoscNaGorze = true
        if (BuildConfig.DEBUG && i.getBooleanExtra("blokiTestowe", false)) m.blokiTestowe = true
        // TVML 2.7 do zrzutów (jak -ostrzezenie-testowe i -ostrzezenia-start na iPhonie): dwa przykładowe ostrzeżenia zamiast
        // listy z serwera i pasek ostrzeżeń na Starcie bez wyłącznika z panelu
        if (BuildConfig.DEBUG && i.getBooleanExtra("ostrzezenieTestowe", false)) m.ostrzezenieTestowe = true
        if (BuildConfig.DEBUG && i.getBooleanExtra("ostrzezeniaStart", false)) {
            m.ostrzezeniaStartTestowe = true
            lifecycleScope.launch { m.wczytajSzczegolyPogody() }
        }
        // TVML 2.6 do zrzutów (jak -pogoda-zakladki, -pogoda-przewin i -zakladka-pogody na iPhonie): zakładki pogody bez
        // wyłącznika z panelu, ekran przewinięty do mapy albo zakładek, wybrana zakładka (48h|14|prognozy|pomiary|zrodla)
        if (BuildConfig.DEBUG && i.getBooleanExtra("pogodaZakladki", false)) {
            m.zakladkiPogodyTestowe = true
            lifecycleScope.launch { m.wczytajSzczegolyPogody() }
        }
        if (BuildConfig.DEBUG) i.getStringExtra("pogodaPrzewin")?.let { m.pogodaPrzewin = it }
        if (BuildConfig.DEBUG) i.getStringExtra("zakladkaPogody")?.let { m.zakladkaPogody = it }
        // TVML 2.9 do zrzutów (jak -pogoda-zakladka, -mapa-pozycja i -mapa-godziny-test na iPhonie): zakładka Pogody,
        // godzina na pasku mapy i godziny gmin z godzin Leszna (dopóki serwer nie podaje map.areas[].hourly48)
        if (BuildConfig.DEBUG) i.getStringExtra("pogodaZakladka")?.let { m.zakladka29Testowa = it }
        if (BuildConfig.DEBUG) i.getStringExtra("mapaPozycja")?.toDoubleOrNull()?.let { m.mapaPozycjaTestowa = it }
        if (BuildConfig.DEBUG && i.getBooleanExtra("mapaGodzinyTest", false)) SzczegolyPogody.godzinyGminTestowe = true
        // do sprawdzania trasy linków w wersji debug: --es link https://tvml.pl/wydarzenia?id=25
        if (BuildConfig.DEBUG) i.getStringExtra("link")?.let { otworzLink(it) }
        if (BuildConfig.DEBUG) i.getStringExtra("wylacz")?.let { ScenyStrony.wylaczone = it.split(',').map { s -> s.trim() }.toSet() }
        // TVML 2.12 do zrzutów (jak -tvml-tekst, -tvml-kontrast… na iPhonie): --ei tekst 0–7, --ez kontrast|pogrubienie|linki|odstepy true
        Dostepnosc.zArgumentow(i)
        if (i.getBooleanExtra("dzienTestowy", false)) {
            m.dzienTestowy = true
            m.dzisiaj = Dzisiaj("poniedziałek, 11 listopada 2026", listOf("Bartłomieja", "Marcina", "Prota"), java.time.LocalDate.of(2026, 11, 11), "Narodowe Święto Niepodległości")
            // karta pokazuje dane dnia tylko z bieżącego dnia, więc chwila też 11 listopada (o ile nie podano innej)
            if (i.getStringExtra("chwila") == null) m.chwilaTestowa = java.time.ZonedDateTime.of(2026, 11, 11, 12, 0, 0, 0, Daty.strefa)
        }
        // test: chwila jak „Podgląd dnia” w Więcej (scena i szata graficzna na tę chwilę)
        i.getStringExtra("chwila")?.let { m.ustawPodgladDnia(Daty.iso(it), m.nocTestowa) }
        i.getStringExtra("pora")?.let { m.nocTestowa = when (it) { "noc" -> true; "dzien" -> false; else -> null } }
        i.getStringExtra("ikona")?.let { n -> ikonaTestowa = IkonaAplikacji.Rodzaj.entries.firstOrNull { it.name.equals(n, ignoreCase = true) } }
        i.data?.let { u ->
            // podgląd szkicu z panelu (kod QR): https://tvml.pl/app/podglad?t=… albo tvml://preview?t=…
            val podglad = (u.scheme == "tvml" && u.host == "preview") || (u.host == "tvml.pl" && u.path.orEmpty().startsWith("/app/podglad"))
            if (podglad) u.getQueryParameter("t")?.let { m.wlaczPodglad(it) }
            // link do aplikacji (https://tvml.pl/artykul/123[-tytul]) przez jedną trasę linków, jak push; stuknięty widżet
            // (tvml://pogoda, tvml://index) zamyka arkusz „Widżet pogody”, który mógł zostać otwarty przy dodawaniu
            else {
                WidzetyPogody.instrukcja = false
                otworzLink(u.toString())
            }
            // ten sam link nie otwiera się drugi raz po obróceniu ekranu
            i.data = null
        }
        // stuknięte powiadomienie: dane wiadomości FCM w extras (url albo articleId), TVML 2.4 także bez artykułu
        Powiadomienia.adres(i)?.let { adres ->
            listOf("articleId", "url").forEach { i.removeExtra(it) }
            otworzLink(adres)
        }
        // Alert TVML, tylko w wersji testowej (jak -alert-natywny i -alert-przyklad na iPhonie): --ez alertNatywny true
        // (formularz w aplikacji bez config.alerts.native), --es alertPrzyklad YES|wyslane (przykład przewinięty na dół
        // albo potwierdzenie A-1234; nic nie idzie do serwera). Formularz otwiera --es ekran alert.
        if (BuildConfig.DEBUG) {
            if (i.getBooleanExtra("alertNatywny", false)) m.alertNatywnyTestowy = true
            i.getStringExtra("alertPrzyklad")?.let {
                m.alertPrzyklad = it
                m.formularzAlertu?.sprzataj()
                m.formularzAlertu = null
            }
        }
        // TVML 2.7 do zrzutów (jak -nowosci i -nowa-wersja-test na iPhonie): karta „Nowości w TVML” bez sprawdzania wersji
        // i pasek „Dostępna nowa wersja” z podaną wersją; zrzuty z --es ekran bez karty
        if (BuildConfig.DEBUG && i.getBooleanExtra("nowosci", false)) m.nowosciTestowe = true
        // TVML 2.11 do zrzutu: pasek „NA ŻYWO” z przykładowym programem (serwer ma teraz Facebooka wyłączonego)
        if (BuildConfig.DEBUG && i.getBooleanExtra("naZywo", false)) m.naZywoTestowe = true
        if (BuildConfig.DEBUG) i.getStringExtra("nowaWersjaTest")?.let { m.nowaWersjaTest = it }
        if (i.getStringExtra("ekran") != null) m.bezNowosci = true
        // do zrzutów: pasek podglądu bez pytania serwera (jak -ekran podglad na iPhonie)
        if (i.getStringExtra("ekran") == "podglad") m.podgladTestowy()
        val ekran = i.getStringExtra("ekran") ?: return
        lifecycleScope.launch {
            m.odswiezTeraz(wymus = start)
            when (ekran) {
                "pogoda" -> m.pokaz(ZakladkaApp.Cel.Pogoda)
                "wideo" -> m.pokaz(ZakladkaApp.Cel.Wideo)
                "wiecej" -> m.pokaz(ZakladkaApp.Cel.Wiecej)
                "szukaj" -> m.arkuszSzukaj = true
                "artykul" -> m.najnowsze.firstOrNull()?.let { m.otworz(it) }
                // TVML 2.12 (jak -ekran dostepnosc na iPhonie): Więcej → Wygląd i dostępność → Rozmiar tekstu i czytelność
                "dostepnosc" -> {
                    m.pokaz(ZakladkaApp.Cel.Wiecej)
                    m.otworz(Ekran.WygladIDostepnosc)
                }
                // TVML 2.12 (jak -ekran zdjecia na iPhonie): artykuł z kilkoma zdjęciami i przeglądarka na drugim zdjęciu
                "zdjecia" -> if (BuildConfig.DEBUG) {
                    val a = m.artykul(i.getIntExtra("artykulId", 57535)) ?: m.najnowsze.firstOrNull()?.let { m.artykul(it.id) }
                    if (a != null) {
                        m.otworz(a)
                        // te same zdjęcia, które pokaże artykuł (bloki z API albo obrazy z contentHtml)
                        val bloki = a.bloki.takeIf { it.isNotEmpty() && m.funkcjaJawna(Funkcje.BLOKI_TRESCI) }
                        val zdjecia = ZdjeciePelne.artykulu(a, bloki, if (bloki == null) a.tresc?.let { Html.bloki(it) } else null)
                        // drugie zdjęcie po id: artykuł poda potem pełną listę, a przeglądarka zostanie na nim
                        if (zdjecia.isNotEmpty()) m.przeglad = Przeglad(zdjecia[if (zdjecia.size > 1) 1 else 0].id, zdjecia, a.id)
                    }
                }
                // TVML 2.10 (jak -ekran tydzien na iPhonie): „Tydzień w regionie” z prawdziwymi odcinkami na górze Startu
                "tydzien" -> if (BuildConfig.DEBUG) {
                    val b = m.bloki.firstOrNull { it.typ == "tydzien" } ?: BlokStartu("tydzien-zrzut", "tydzien", "Tydzień w regionie", false, 7, null)
                    m.bloki = listOf(b) + m.bloki.filter { it.typ != "tydzien" }
                    m.wczytajTydzien(b.limit)
                    // zrzut okna poprzednich odcinków (jak -tydzien-lista YES na iPhonie)
                    if (i.getBooleanExtra("tydzienLista", false) && m.tydzien.size > 1) m.arkuszTygodnia = true
                    // TVML 2.10.1 (jak -tydzien-film YES na iPhonie): najnowszy film od razu, w poziomie; zrzut sprawdza, że się nie zamyka
                    if (i.getBooleanExtra("tydzienFilm", false)) m.tydzien.firstOrNull()?.let { m.plikFilmu = it.url }
                }
                // jak stuknięcie „Zgłoś zdarzenie”: formularz w aplikacji albo strona (bez config.alerts.native i alertNatywny)
                "alert" -> if (BuildConfig.DEBUG) m.zglosZdarzenie(this@MainActivity)
                // TVML 2.8 (jak -ekran widzety / jak-dodac na iPhonie): pogoda do podglądu, potem galeria albo instrukcja
                "widzety", "jak-dodac" -> {
                    WzMagazyn.pobierz()?.let { WzMagazyn.zapamietaj(this@MainActivity, it) }
                    if (ekran == "widzety") {
                        WidzetyPogody.galeria = BuildConfig.DEBUG
                        // TVML 2.13: --es galeria tla|uklady|duzy (domyślnie wszystkie rozmiary)
                        if (BuildConfig.DEBUG) i.getStringExtra("galeria")?.let { WidzetyPogody.galeriaStrona = it }
                    } else {
                        m.pokaz(ZakladkaApp.Cel.Wiecej)
                        WidzetyPogody.instrukcja = true
                    }
                }
            }
        }
    }
}
