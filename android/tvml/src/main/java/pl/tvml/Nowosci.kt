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
 * 1) „Nowości w TVML” — jedna karta raz po aktualizacji, tylko z tym, co nowe w tej wersji i włączone w panelu.
 *    Od 14.12.2026 bez pogody, widżetów pogody, ostrzeżeń IMGW i tabletu z wcześniejszych wersji (Karol: „w nowościach
 *    nie podawaj już pogody, bo to już nie nowość”), bez przycisku „Zobacz pogodę”; 1:1 z iOS 7c4d623.
 *    Teksty wbudowane pl/en/uk; serwer może je podmienić w config.whatsNew.
 * 2) „Dostępna nowa wersja” — spokojny pasek na górze Startu, gdy w Google Play jest nowsza wersja (Play In-App Updates, bez
 *    danych o czytelniku) albo config.latestVersion.android jest wyższe. Zamknięcie do kolejnej wersji.
 * Jak Nowosci.swift w TVML na iPhonie.
 */

private fun tn(klucz: String, pl: String, en: String, uk: String, vararg zamiany: Pair<String, String>) =
    NapisyPogody.t(klucz, pl, en, uk, *zamiany)

// region Nowości po aktualizacji

class PozycjaNowosci(val id: String, val tekst: String)

/** Karta nowości dla bieżącej wersji: z config.whatsNew (gdy wersja się zgadza), inaczej wbudowana. Pusta = bez karty. */
fun Magazyn.nowosciTejWersji(): Pair<String, List<PozycjaNowosci>> {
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
    // TVML 2.10: „Tydzień w regionie” na Starcie, gdy panel ma ten blok w układzie (jak iOS 1eef67d);
    // od 2.11 tylko dla tych, którzy karty 2.10 nie widzieli (jak iOS 7c4d623)
    val przed210 = poprzednieNowosci?.let { !Wersja.conajmniej("2.10", it) } ?: true
    if (Wersja.conajmniej("2.10", wersja) && (wersja == "2.10" || przed210) && bloki.any { it.typ == "tydzien" }) {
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
    return tytul to p
}

/** Karta „Nowości w TVML”: krótka lista i „Gotowe”. Arkusz od dołu na wysokość treści, treść do 560 dp na środku. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun KartaNowosci(m: Magazyn) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val (tytul, pozycje) = m.nowosciTejWersji()
    // od razu cała karta (jest krótka): na tablecie w poziomie połowa ekranu ucinała „Gotowe”
    val stan = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val zakres = rememberCoroutineScope()
    val akcent = m.motyw.akcent.w(ciemny)
    // zamknięcie z animacją
    fun zamknij() {
        zakres.launch { stan.hide() }.invokeOnCompletion { m.pokazNowosci = false }
    }
    ModalBottomSheet(onDismissRequest = { m.pokazNowosci = false }, sheetState = stan, containerColor = b.karta, contentColor = b.tekst) {
        // arkusz to osobne okno z gęstością telefonu: tekst w rozmiarze z aplikacji (Dostepnosc.kt)
        val kolumna = this
        ZTekstemAplikacji { with(kolumna) { Column(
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
                // jedyny przycisk, więc w kolorze akcentu (wcześniej obok „Zobacz pogodę”)
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 50.dp).clip(CircleShape).background(akcent)
                        .clickable(role = Role.Button) { zamknij() },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(tl("app.done", "Gotowe"), color = m.motyw.napisNaAkcencie.w(ciemny), fontSize = 16.sp, fontWeight = FontWeight.Bold)
                }
            }
        } } }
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
