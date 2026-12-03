package pl.tvml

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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/** Strony na pewno z treścią: tylko je pokazuje starszy serwer (bez pól ready i app), zanim aplikacja sprawdzi pozostałe. */
private val stronyPewne = setOf("o-nas", "redakcja", "kontakt", "regulamin", "polityka-prywatnosci")

/** Mapy strony www w aplikacji nie ma (same linki do list portalu). */
private val stronyPomijane = setOf("mapa-strony")

/**
 * Więcej: zgłoszenie zdarzenia, kafle działów, zapisane artykuły, wygląd, rozmiar tekstu, podstrony redakcji
 * w sekcjach „TVML” i „Dokumenty” (otwierają się w aplikacji) i media społecznościowe. Strony w budowie się nie pokazują.
 * Powiadomienia (FCM) w osobnym ekranie Więcej → Powiadomienia; newsletter wejdzie z kolejnym krokiem API.
 */
@Composable
fun WiecejEkran(m: Magazyn) {
    val b = LocalBarwy.current
    val kontekst = LocalContext.current
    var rozwiniete by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(m.strony) { m.sprawdzStrony() }
    Column(Modifier.fillMaxSize().background(b.tlo).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Naglowek(m.zakladki.firstOrNull { it.cel == ZakladkaApp.Cel.Wiecej }?.tytul?.ifEmpty { null } ?: tl("app.tab.more", "Więcej"), wielkosc = 24)
        // Alert TVML wyłączony w panelu (config.features.alerts albo modules.alerts): bez przycisku
        if (m.funkcja(Funkcje.ALERTY)) Row(
            Modifier.fillMaxWidth().height(52.dp).clip(RoundedCornerShape(14.dp)).background(kolor(0xc8102e))
                // formularz w aplikacji przy config.alerts.native, inaczej jak dotąd tvml.pl/#alert
                .clickable(role = Role.Button) { m.zglosZdarzenie(kontekst) },
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Ikony.alarm, null, tint = Color.White, modifier = Modifier.size(20.dp))
            Text("  " + tl("app.reportIncident", "Zgłoś zdarzenie (Alert TVML)"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Black)
        }
        // bez podpisu „Formularz jest na stronie głównej…”: tvml.pl/#alert otwiera formularz od razu (PR #124)

        // kafle jak w projekcie: trzy w rzędzie; ogłoszenia i fotorelacje tylko wtedy, gdy coś w nich jest,
        // a artykułów sponsorowanych w aplikacji nie ma (Karol, 22.11.2026)
        val kafle = listOfNotNull(
            Kafel(tl("app.communes", "Gminy powiatu"), "G", 0xe7eefb, 0x0a3a8c) { m.otworz(Ekran.Gminy) },
            if (m.maOgloszenia && m.modul("classifieds")) Kafel(tl("app.classifieds", "Ogłoszenia"), "O", 0xfdf1dc, 0x8a5400) { m.otworz(Ekran.Ogloszenia) } else null,
            if (m.maFotorelacje) Kafel(tl("app.photoReports", "Fotorelacje"), "F", 0xe6f4ee, 0x0d7351) {
                m.otworz(Ekran.Lista(tl("app.photoReports", "Fotorelacje"), "articles", mapOf("photoReport" to "1", "limit" to "20")))
            } else null,
            Kafel(tl("app.mostRead", "Najczęściej czytane"), "10", 0xf3e8ff, 0x6b21a8) { m.otworz(Ekran.Lista(tl("app.mostRead", "Najczęściej czytane"), "articles/most-read", mapOf("limit" to "20"))) },
            Kafel(tl("app.saved", "Zapisane") + if (m.zapisane.isEmpty()) "" else " (${m.zapisane.size})", "★", 0xe0f2fe, 0x0369a1) { m.otworz(Ekran.Zapisane) },
        )
        kafle.chunked(3).forEach { rzad ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                rzad.forEach { k -> KafelWiecej(k, Modifier.weight(1f)) }
                // niepełny rząd: kafle tej samej szerokości co wyżej
                repeat(3 - rzad.size) { Spacer(Modifier.weight(1f)) }
            }
        }

        Karta {
            val wyglady = listOf("auto" to tl("app.themeAuto", "Jak w telefonie"), "dzien" to tl("app.themeLight", "Dzień"), "noc" to tl("app.themeDark", "Noc"))
            Wiersz(tl("app.theme", "Wygląd"), wyglady.firstOrNull { it.first == m.wyglad }?.second ?: wyglady[0].second, pierwszy = true) {
                rozwiniete = if (rozwiniete == "wyglad") null else "wyglad"
            }
            if (rozwiniete == "wyglad") Wybor(wyglady, m.wyglad) { m.ustawWyglad(it) }
            val rozmiary = listOf(tl("app.textSmall", "Mały"), tl("app.textMedium", "Średni"), tl("app.textLarge", "Duży"))
            Wiersz(tl("app.textSize", "Rozmiar tekstu"), rozmiary[m.rozmiar]) {
                rozwiniete = if (rozwiniete == "rozmiar") null else "rozmiar"
            }
            if (rozwiniete == "rozmiar") Wybor(rozmiary.mapIndexed { i, n -> i.toString() to n }, m.rozmiar.toString()) { m.ustawRozmiar(it.toInt()) }
            // push (FCM): tylko w wersji z Firebase i gdy redakcja włączyła powiadomienia w panelu (config.push.enabled)
            if (Powiadomienia.naSerwerze && Powiadomienia.dostepne(kontekst)) {
                val wl = Powiadomienia.wlaczone && Powiadomienia.zgoda
                Wiersz(tl("app.notifications", "Powiadomienia"), if (wl) tl("app.on", "Włączone") else tl("app.off", "Wyłączone")) {
                    m.otworz(Ekran.Powiadomienia)
                }
            }
            // API 1.8.0: język treści i napisów; tylko języki włączone w panelu (config.languages)
            if (Jezyk.dostepne.size > 1) {
                val jezyki = listOf(Jezyk.SYSTEM to tl("app.languageSystem", "Jak w systemie")) +
                    Jezyk.znane.filter { it in Jezyk.dostepne }.map { it to Jezyk.nazwy.getValue(it) }
                Wiersz(tl("app.language", "Język"), jezyki.firstOrNull { it.first == Jezyk.wybor }?.second.orEmpty()) {
                    rozwiniete = if (rozwiniete == "jezyk") null else "jezyk"
                }
                if (rozwiniete == "jezyk") {
                    WyborJezyka(jezyki, Jezyk.wybor) { m.ustawJezyk(it) }
                    Text(
                        tl("app.languageHint", "Treść artykułów tłumaczy redakcja. Teksty, których jeszcze nie przetłumaczono, są po polsku."),
                        Modifier.padding(start = 14.dp, end = 14.dp, bottom = 12.dp), color = b.slaby, fontSize = 12.sp, lineHeight = 16.sp,
                    )
                }
            }
        }

        // podstrony w kolejności z serwera: najpierw sekcja „TVML”, potem „Dokumenty” (API 1.7.1, pole section)
        val strony = m.strony.filter { s ->
            s.slug !in stronyPomijane && (s.gotowa ?: m.stronyGotowe?.contains(s.slug) ?: (s.slug in stronyPewne))
        }
        for ((tytul, lista) in listOf(
            "TVML" to strony.filter { it.sekcja != StronaRedakcji.DOKUMENTY },
            tl("app.documents", "Dokumenty") to strony.filter { it.sekcja == StronaRedakcji.DOKUMENTY },
        )) {
            if (lista.isNotEmpty()) {
                Naglowek(tytul, wielkosc = 18)
                Karta {
                    lista.forEachIndexed { i, s ->
                        Wiersz(s.tytul, "", pierwszy = i == 0) { m.otworz(Ekran.Strona(s.slug)) }
                    }
                }
            }
        }

        // „Podgląd dnia” był tylko w testach (Karol 24.11: „usun podglad dnia bo bylo tylko w testach”):
        // w wersji do sklepu go nie ma, zostaje w wersji debug do sprawdzania motywów
        if (BuildConfig.DEBUG) PodgladDnia(m)
        if (BuildConfig.DEBUG || BuildConfig.TESTY) TestFilmuKarta(m)

        // TVML 2.5: linki z panelu (config.social); pusta lista = bez sekcji
        if (m.linkiSpoleczne.isNotEmpty()) {
            Naglowek(tl("app.followUs", "Obserwuj nas"), wielkosc = 18)
            Spolecznosc(m.linkiSpoleczne)
        }

        Text(
            "TVML ${BuildConfig.VERSION_NAME} · ${m.stopka}",
            Modifier.fillMaxWidth().padding(vertical = 12.dp), color = b.slaby, fontSize = 12.sp, textAlign = TextAlign.Center,
        )
    }
}

/**
 * Test czarnego ekranu filmu (tylko wersja [tvml-test] i debug): wybór sposobu odtwarzania dla wszystkich filmów
 * i od razu najnowszy film. D otwiera film w aplikacji YouTube, E to A bez reszty aplikacji pod odtwarzaczem, F–H to A
 * z poprawkami (TestFilmu). „Kopiuj dziennik filmu” kopiuje dziennik aplikacji do schowka.
 */
@Composable
private fun TestFilmuKarta(m: Magazyn) {
    val kontekst = LocalContext.current
    val id = m.filmy.firstOrNull()?.id
    val sposoby = listOf("A: nasz odtwarzacz (jak w sklepie)", "B: zwykły odtwarzacz YouTube", "C: film MP4 bez YouTube")
    Karta {
        sposoby.forEachIndexed { i, nazwa ->
            Wiersz(nazwa, if (TestFilmu.tryb == i) "wybrany" else "", pierwszy = i == 0) {
                TestFilmu.tryb = i
                if (id != null) m.film = id
            }
        }
        Wiersz("D: aplikacja YouTube", "") {
            if (id != null) runCatching { kontekst.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://www.youtube.com/watch?v=$id"))) }
        }
        listOf(3 to "E: nasz odtwarzacz, nic pod spodem", 4 to "F: nasz, warstwa sprzętowa", 5 to "G: nasz, ramka 0,999", 6 to "H: nasz, przezroczyste okno", 7 to "I: małe okienko YouTube jak na stronie", 8 to "J: YouTube poza Compose, cały ekran", 9 to "K: strona tvml.pl w TVML", 10 to "L: strona tvml.pl poza Compose").forEach { (t, nazwa) ->
            Wiersz(nazwa, if (TestFilmu.tryb == t) "wybrany" else "") {
                TestFilmu.tryb = t
                if (id != null) m.film = id
            }
        }
        // ustawienia ekranu aplikacji i telefonu (czy system skaluje okno TVML inaczej niż ekran): Karol robi zdjęcie
        val widok = androidx.compose.ui.platform.LocalView.current
        val skalaCzcionki = androidx.compose.ui.platform.LocalDensity.current.fontScale
        val ekran = remember(widok.width, widok.height, skalaCzcionki) {
            val a = kontekst.resources.displayMetrics
            val sys = android.content.res.Resources.getSystem().displayMetrics
            val tryb = widok.display?.mode
            val okno = IntArray(2).also { widok.getLocationOnScreen(it) }
            "aplikacja ${a.widthPixels}×${a.heightPixels} ${a.densityDpi} dpi, system ${sys.widthPixels}×${sys.heightPixels} ${sys.densityDpi} dpi, " +
                "panel ${tryb?.physicalWidth}×${tryb?.physicalHeight} ${tryb?.refreshRate?.toInt()} Hz, widok ${widok.width}×${widok.height} w ${okno[0]},${okno[1]}, " +
                "skala czcionki $skalaCzcionki"
        }
        Text(ekran, Modifier.padding(16.dp), fontSize = 12.sp)
        // dziennik tej aplikacji (WebView, dekoder filmu, grafika) do schowka: Karol wkleja go w czacie
        Wiersz("Kopiuj dziennik filmu", "") {
            Thread {
                val tekst = runCatching {
                    val p = Runtime.getRuntime().exec(arrayOf("logcat", "-d", "-v", "time", "--pid=${android.os.Process.myPid()}", "-t", "4000"))
                    val waga = Regex("chromium|cr_|TVML|MediaCodec|CCodec|Codec2|ACodec|SurfaceControl|BLASTBuffer|BufferQueue|SurfaceTexture|SurfaceView|OpenGLRenderer|HWUI|Adreno|EGL|GLES|Vulkan|AwDrawFn|Overlay|overlay|ImageReader|HardwareBuffer|video|Video|webview|WebView")
                    p.inputStream.bufferedReader().readLines().filter { waga.containsMatchIn(it) }.takeLast(300).joinToString("\n")
                }.getOrElse { "błąd odczytu: $it" }
                val wstep = "TVML ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), ${android.os.Build.MODEL}, Android ${android.os.Build.VERSION.RELEASE}, WebView ${android.webkit.WebView.getCurrentWebViewPackage()?.versionName}\n"
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    val schowek = kontekst.getSystemService(android.content.Context.CLIPBOARD_SERVICE) as android.content.ClipboardManager
                    schowek.setPrimaryClip(android.content.ClipData.newPlainText("Dziennik TVML", wstep + tekst))
                    android.widget.Toast.makeText(kontekst, "Skopiowano dziennik (${tekst.lines().size} wierszy)", android.widget.Toast.LENGTH_LONG).show()
                }
            }.start()
        }
    }
}

/**
 * „Podgląd dnia” (tylko wersja testowa): data i godzina, na które Start pokazuje scenę, motyw i belkę z harmonogramu
 * (np. 1.12 zima, 24.12 Wigilia), żeby Karol zobaczył zmiany przed czasem. Noc według przybliżonego wschodu i zachodu
 * słońca w Lesznie (SUN_LESZNO z weather-icons.js). „Teraz” wraca do prawdziwej chwili.
 */
@Composable
private fun PodgladDnia(m: Magazyn) {
    val kontekst = LocalContext.current
    @Suppress("UNUSED_VARIABLE") val odswiez = m.zegarScen
    val chwila = m.chwilaTestowa
    val opis = chwila?.let { String.format(Jezyk.locale, "%s, %02d:%02d", Daty.dzienTygodniaIData(it.toLocalDate()), it.hour, it.minute) } ?: "teraz"
    Karta {
        Wiersz("Podgląd dnia (test)", opis, pierwszy = true) {
            val od = chwila ?: java.time.ZonedDateTime.now(Daty.strefa)
            android.app.DatePickerDialog(kontekst, { _, r, mies, d ->
                android.app.TimePickerDialog(kontekst, { _, g, min ->
                    val nowa = java.time.ZonedDateTime.of(r, mies + 1, d, g, min, 0, 0, Daty.strefa)
                    // przybliżony wschód i zachód słońca w Lesznie (minuty, połowa miesiąca) jak na stronie
                    val slonce = listOf(475 to 980, 435 to 1035, 370 to 1075, 360 to 1185, 305 to 1235, 275 to 1270,
                        295 to 1260, 340 to 1215, 390 to 1150, 440 to 1085, 435 to 970, 475 to 950)[mies]
                    val minuty = g * 60 + min
                    m.ustawPodgladDnia(nowa, minuty < slonce.first || minuty >= slonce.second)
                }, od.hour, od.minute, true).show()
            }, od.year, od.monthValue - 1, od.dayOfMonth).show()
        }
        if (chwila != null) Wiersz("Wróć do teraz", "") { m.ustawPodgladDnia(null, null) }
    }
}

private class Kafel(val nazwa: String, val znak: String, val tlo: Long, val kolor: Long, val akcja: () -> Unit)

@Composable
private fun KafelWiecej(k: Kafel, modifier: Modifier) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    Column(
        modifier.heightIn(min = 78.dp).clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
            .clickable(role = Role.Button, onClick = k.akcja).padding(6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
    ) {
        Box(
            Modifier.size(32.dp).clip(RoundedCornerShape(10.dp)).background(if (ciemny) kolor(k.kolor).copy(alpha = 0.25f) else kolor(k.tlo)),
            contentAlignment = Alignment.Center,
        ) {
            Text(k.znak, color = if (ciemny) kolor(k.tlo) else kolor(k.kolor), fontSize = 15.sp, fontWeight = FontWeight.Black)
        }
        Text(k.nazwa, color = b.tekst, fontSize = 12.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, lineHeight = 15.sp)
    }
}

@Composable
private fun Karta(tresc: @Composable () -> Unit) {
    val b = LocalBarwy.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))) { tresc() }
}

@Composable
private fun Wiersz(nazwa: String, wartosc: String, pierwszy: Boolean = false, akcja: () -> Unit) {
    val b = LocalBarwy.current
    if (!pierwszy) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
    Row(
        Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button, onClick = akcja).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(nazwa, Modifier.weight(1f), color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        if (wartosc.isNotEmpty()) Text(wartosc, color = b.slaby, fontSize = 13.sp)
        Icon(Ikony.dalej, null, tint = b.slaby, modifier = Modifier.padding(start = 6.dp).size(16.dp))
    }
}

@Composable
private fun Wybor(opcje: List<Pair<String, String>>, wybrana: String, wybierz: (String) -> Unit) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        opcje.forEach { (klucz, nazwa) ->
            val tak = klucz == wybrana
            Box(
                Modifier.weight(1f).height(38.dp).clip(CircleShape)
                    .background(if (tak) m.motyw.akcent.w(ciemny) else b.tlo)
                    .clickable(role = Role.RadioButton) { wybierz(klucz) },
                contentAlignment = Alignment.Center,
            ) {
                Text(nazwa, color = if (tak) m.motyw.napisNaAkcencie.w(ciemny) else b.tekst, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

/** Języki jeden pod drugim (nazwy są długie: „Українська”), z kółkiem wyboru jak przełącznik radiowy. */
@Composable
private fun WyborJezyka(opcje: List<Pair<String, String>>, wybrana: String, wybierz: (String) -> Unit) {
    val m = LocalMagazyn.current
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val akcent = m.motyw.akcent.w(ciemny)
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 4.dp)) {
        opcje.forEach { (klucz, nazwa) ->
            val tak = klucz == wybrana
            Row(
                Modifier.fillMaxWidth().heightIn(min = 44.dp).clip(RoundedCornerShape(10.dp))
                    .selectable(selected = tak, role = Role.RadioButton) { wybierz(klucz) }.padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    Modifier.size(20.dp).clip(CircleShape).border(2.dp, if (tak) akcent else b.slaby, CircleShape),
                    contentAlignment = Alignment.Center,
                ) { if (tak) Box(Modifier.size(10.dp).clip(CircleShape).background(akcent)) }
                Text(nazwa, color = b.tekst, fontSize = 15.sp, fontWeight = if (tak) FontWeight.Bold else FontWeight.Normal)
            }
        }
    }
}

/** Szukaj na tvml.pl: wyniki otwierają się w bieżącej zakładce. */
@Composable
fun SzukajArkusz(m: Magazyn) {
    val b = LocalBarwy.current
    val zakres = rememberCoroutineScope()
    val klawiatura = LocalSoftwareKeyboardController.current
    val fokus = remember { FocusRequester() }
    var fraza by remember { mutableStateOf("") }
    var wyniki by remember { mutableStateOf<List<Artykul>?>(null) }
    var szuka by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { runCatching { fokus.requestFocus() } }
    Arkusz(tl("app.search", "Szukaj"), { m.arkuszSzukaj = false }, przycisk = tl("app.close", "Zamknij")) {
        OutlinedTextField(
            fraza, { fraza = it },
            Modifier.fillMaxWidth().focusRequester(fokus),
            placeholder = { Text(tl("app.searchPlaceholder", "Szukaj na tvml.pl")) },
            leadingIcon = { Icon(Ikony.szukaj, null, Modifier.size(20.dp)) },
            singleLine = true,
            shape = RoundedCornerShape(14.dp),
            colors = OutlinedTextFieldDefaults.colors(focusedTextColor = b.tekst, unfocusedTextColor = b.tekst, focusedBorderColor = b.link, unfocusedBorderColor = b.ramka, cursorColor = b.link),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = {
                klawiatura?.hide()
                zakres.launch { szuka = true; wyniki = m.szukaj(fraza.trim()); szuka = false }
            }),
        )
        when {
            szuka -> Postep()
            wyniki?.isEmpty() == true -> Text(tl("app.noResults", "Nic nie znaleziono."), color = b.slaby, fontSize = 15.sp, modifier = Modifier.padding(vertical = 16.dp))
            else -> wyniki.orEmpty().forEach { a ->
                Column(
                    Modifier.fillMaxWidth().clickable(role = Role.Button) { m.arkuszSzukaj = false; m.otworz(a) }.padding(vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(a.tytul, color = b.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    Text(listOf(a.kategoria, a.kiedy).filter { it.isNotEmpty() }.joinToString(" · "), color = b.slaby, fontSize = 12.sp)
                }
                Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
            }
        }
    }
}
