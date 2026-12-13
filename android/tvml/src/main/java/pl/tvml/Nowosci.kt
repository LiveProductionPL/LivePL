package pl.tvml

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

/*
 * TVML 2.7 (Karol 5.12.2026: „Tak zrób w 2.7”): czytelnik dowiaduje się o nowej wersji w samej aplikacji, bez powiadomień.
 * 1) „Nowości w TVML” — jedna karta raz po aktualizacji, tylko z funkcjami włączonymi w panelu (zakładki pogody, ostrzeżenia
 *    na Starcie) i tabletem na tablecie. Teksty wbudowane pl/en/uk; serwer może je podmienić w config.whatsNew.
 * 2) „Dostępna nowa wersja” — spokojny pasek na górze Startu, gdy w Google Play jest nowsza wersja (Play In-App Updates, bez
 *    danych o czytelniku) albo config.latestVersion.android jest wyższe. Zamknięcie do kolejnej wersji.
 * 1:1 z Nowosci.swift w TVML na iPhonie (ios-tvml-27, 9414d83).
 */

private fun tn(klucz: String, pl: String, en: String, uk: String, vararg zamiany: Pair<String, String>) =
    NapisyPogody.t(klucz, pl, en, uk, *zamiany)

// region Nowości po aktualizacji

class PozycjaNowosci(val id: String, val tekst: String)

/** Karta nowości dla bieżącej wersji: z config.whatsNew (gdy wersja się zgadza), inaczej wbudowana. */
fun Magazyn.nowosciTejWersji(tablet: Boolean): Pair<String, List<PozycjaNowosci>> {
    val wersja = Wersja.nowosci
    val tytul = tn("app.whatsNew.title", "Nowości w TVML {v}", "What's new in TVML {v}", "Що нового в TVML {v}", "v" to wersja)
    nowosciZSerwera?.takeIf { it.s("version") == wersja }?.let { s ->
        val j = Jezyk.biezacy
        val tytulSerwera = s.o("title").s(j).ifEmpty { s.o("title").s("pl") }
        val lista = s.o("items").optJSONArray(j) ?: s.o("items").optJSONArray("pl")
        val pozycje = lista?.let { a -> (0 until a.length()).mapNotNull { a.opt(it) as? String } }.orEmpty()
            .filter { it.isNotBlank() }.mapIndexed { i, t -> PozycjaNowosci("s$i", t) }
        if (pozycje.isNotEmpty()) return tytulSerwera.ifEmpty { tytul } to pozycje
    }
    val p = mutableListOf<PozycjaNowosci>()
    // TVML 2.10: „Tydzień w regionie” na Starcie, gdy panel ma ten blok w układzie (jak iOS 1eef67d)
    if (Wersja.conajmniej("2.10", wersja) && bloki.any { it.typ == "tydzien" }) {
        p += PozycjaNowosci(
            "tydzien",
            tn(
                "app.whatsNew.week",
                "„Tydzień w regionie” na ekranie Start: cotygodniowe wydanie wideo. Film rusza dopiero po stuknięciu.",
                "“Week in the region” on the Home screen: a weekly video edition. The video starts only when you tap it.",
                "«Тиждень у регіоні» на головному екрані: щотижневий відеовипуск. Відео запускається лише після натискання.",
            ),
        )
    }
    // TVML 2.9: pogoda w zakładkach z żywą mapą (wyłącznik weatherTabs jak w 2.6); od 2.10 tylko dla tych, którzy karty 2.9 nie widzieli
    val przed29 = poprzednieNowosci?.let { !Wersja.conajmniej("2.9", it) } ?: true
    if (Wersja.conajmniej("2.9", wersja) && (wersja == "2.9" || przed29) && zakladkiPogody) {
        p += PozycjaNowosci(
            "pogoda29",
            tn(
                "app.whatsNew.weather29",
                "Pogoda w zakładkach: Teraz, Mapa, Godziny, 14 dni i Wideo. Ruchome ikony i żywa mapa gmin, która płynnie przechodzi w noc.",
                "Weather in tabs: Now, Map, Hours, 14 days and Video. Animated icons and a live municipality map that fades smoothly into night.",
                "Погода у вкладках: Зараз, Мапа, Години, 14 днів і Відео. Анімовані іконки та жива мапа гмін, що плавно переходить у ніч.",
            ),
        )
    }
    // TVML 2.8: widżety pogody są w każdej aplikacji (nie zależą od panelu); bez ekranu blokady, którego Android nie ma.
    // W 2.9 tylko dla tych, którzy karty 2.8 nie widzieli (jak przed28 na iPhonie).
    val przed28 = poprzednieNowosci?.let { !Wersja.conajmniej("2.8", it) } ?: true
    if (Wersja.conajmniej("2.8", wersja) && (wersja == "2.8" || przed28)) {
        p += PozycjaNowosci(
            "widzety",
            tn(
                "app.whatsNew.widgets.android",
                "Widżety pogody na ekranie głównym: temperatura, kolejne godziny i ostrzeżenia IMGW dla Leszna albo Twojej gminy.",
                "Weather widgets for the Home screen: temperature, the next hours and IMGW warnings for Leszno or your municipality.",
                "Віджети погоди на головному екрані: температура, найближчі години та попередження IMGW для Лешна або вашої гміни.",
            ),
        )
    }
    // nowości z 2.7 tylko dla tych, którzy karty 2.7 nie widzieli (aktualizacja np. z 2.6 prosto do 2.8)
    val stare = poprzednieNowosci?.let { !Wersja.conajmniej("2.7", it) } ?: true
    if (zakladkiPogody && stare) {
        p += PozycjaNowosci(
            "pogoda",
            tn(
                "app.whatsNew.weather",
                "Nowa pogoda: mapa Leszna i gmin powiatu, prognoza na 48 godzin, pomiary ze stacji, prognozy Kasi i ostrzeżenia IMGW.",
                "New weather: map of Leszno and the county, 48-hour forecast, live station data, Kasia's forecasts and IMGW warnings.",
                "Нова погода: мапа Лешна та гмін повіту, прогноз на 48 годин, дані зі станцій, прогнози Касі та попередження IMGW.",
            ),
        )
    }
    if (ostrzezeniaNaStarcie && stare) {
        p += PozycjaNowosci(
            "imgw",
            tn(
                "app.whatsNew.homeWarnings",
                "Ostrzeżenia IMGW na ekranie Start, nad pogodą.",
                "IMGW warnings on the Home screen, above the weather.",
                "Попередження IMGW на головному екрані, над погодою.",
            ),
        )
    }
    // tablet na całą szerokość od TVML 2.6 (na iPhonie: iPad); osobny klucz, żeby serwer nie podał tu tekstu o iPadzie
    if (tablet && stare) {
        p += PozycjaNowosci(
            "tablet",
            tn(
                "app.whatsNew.tablet",
                "Na tablecie aplikacja zajmuje cały ekran.",
                "On tablets the app now uses the whole screen.",
                "На планшеті застосунок займає весь екран.",
            ),
        )
    }
    return tytul to p
}

/** Karta „Nowości w TVML 2.7”: krótka lista i przycisk do pogody. Arkusz od dołu na wysokość treści, treść do 560 dp na środku. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KartaNowosci(m: Magazyn) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val (tytul, pozycje) = m.nowosciTejWersji(m.tablet)
    // od razu cała karta (jest krótka): na tablecie w poziomie połowa ekranu ucinała „Gotowe”
    val stan = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val zakres = rememberCoroutineScope()
    val akcent = m.motyw.akcent.w(ciemny)
    // zamknięcie z animacją, potem ewentualnie pogoda
    fun zamknij(potem: () -> Unit = {}) {
        zakres.launch { stan.hide() }.invokeOnCompletion {
            m.pokazNowosci = false
            potem()
        }
    }
    ModalBottomSheet(onDismissRequest = { m.pokazNowosci = false }, sheetState = stan, containerColor = b.karta, contentColor = b.tekst) {
        Column(
            Modifier.align(Alignment.CenterHorizontally).widthIn(max = 560.dp).fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding()
                .padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                tytul, Modifier.semantics { heading() },
                color = b.tekst, fontSize = 24.sp, lineHeight = 30.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                pozycje.forEach { p ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                        Box(Modifier.padding(top = 8.dp).size(7.dp).clip(CircleShape).background(akcent))
                        Text(p.tekst, color = b.tekst, fontSize = 16.sp, lineHeight = 22.sp)
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (m.zakladkiPogody || m.ostrzezeniaNaStarcie) {
                    Box(
                        Modifier.fillMaxWidth().heightIn(min = 50.dp).clip(CircleShape).background(akcent)
                            .clickable(role = Role.Button) { zamknij { m.pokaz(ZakladkaApp.Cel.Pogoda) } },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            tn("app.whatsNew.seeWeather", "Zobacz pogodę", "See the weather", "Переглянути погоду"),
                            color = m.motyw.napisNaAkcencie.w(ciemny), fontSize = 16.sp, fontWeight = FontWeight.Bold,
                        )
                    }
                }
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 50.dp).clip(CircleShape).border(1.dp, b.ramka, CircleShape)
                        .clickable(role = Role.Button) { zamknij() },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(tl("app.done", "Gotowe"), color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

// endregion

// region Dostępna nowa wersja

/** Nowsza wersja w Google Play: nazwa (z config.latestVersion.android albo testu; z samego Sklepu nieznana) i klucz zamknięcia. */
data class NowaWersjaSklepu(val nazwa: String?, val klucz: String)

/**
 * Pasek na górze Startu: „Dostępna nowa wersja TVML”, „Wersja 2.8 w Google Play”, „Aktualizuj” (Sklep Google Play)
 * i krzyżyk (do kolejnej wersji). Play In-App Updates podaje tylko numer budowy, więc bez nazwy wersji drugi wiersz to
 * „W Google Play”.
 */
@Composable
fun PasekNowejWersji(m: Magazyn) {
    val w = m.nowaWersja ?: return
    if (m.wymaganaAktualizacja) return
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val kontekst = LocalContext.current
    val akcent = m.motyw.akcent.w(ciemny)
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))
            .padding(start = 14.dp, end = 6.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(Ikony.aktualizacja, null, tint = akcent, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                tn("app.update.title", "Dostępna nowa wersja TVML", "A new version of TVML is available", "Доступна нова версія TVML"),
                color = b.tekst, fontSize = 14.sp, fontWeight = FontWeight.Bold,
            )
            Text(
                w.nazwa?.let { v -> tn("app.update.versionPlay", "Wersja {v} w Google Play", "Version {v} on Google Play", "Версія {v} в Google Play", "v" to v) }
                    ?: tn("app.update.play", "W Google Play", "On Google Play", "У Google Play"),
                color = b.slaby, fontSize = 12.sp,
            )
        }
        Box(
            Modifier.heightIn(min = 36.dp).clip(CircleShape).background(akcent)
                .clickable(role = Role.Button) { AktualizacjaAplikacji.otworzSklep(kontekst) }.padding(horizontal = 14.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(tn("app.update.button", "Aktualizuj", "Update", "Оновити"), color = m.motyw.napisNaAkcencie.w(ciemny), fontSize = 14.sp, fontWeight = FontWeight.Bold)
        }
        val zamknij = tn("app.update.close", "Zamknij", "Close", "Закрити")
        Box(
            Modifier.size(36.dp).clip(CircleShape).clickable(role = Role.Button) { m.zamknijNowaWersje() }
                .semantics { contentDescription = zamknij },
            contentAlignment = Alignment.Center,
        ) {
            Icon(Ikony.zamknij, null, tint = b.slaby, modifier = Modifier.size(14.dp))
        }
    }
}

// endregion
