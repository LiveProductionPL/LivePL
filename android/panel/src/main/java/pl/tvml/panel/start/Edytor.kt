package pl.tvml.panel.start

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import coil3.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject

// Ekran natywnego edytora (jak EkranEdytora.swift). Pisanie: EdytorWidok.kt, dane i zapis: EdytorStan.kt.

private val STANY = mapOf("draft" to "Szkic", "pending" to "Do akceptacji", "publish" to "Na stronie", "future" to "Zaplanowany", "private" to "Prywatny")

private enum class Zakladka { SZCZEGOLY, HISTORIA }

private fun schowajKlawiature(k: Context, w: android.view.View?) {
    if (w == null) return
    k.getSystemService(android.view.inputmethod.InputMethodManager::class.java)?.hideSoftInputFromWindow(w.windowToken, 0)
}

@Composable
internal fun EkranEdytora(stan: StartStan, m: EdytorStan, s: Sesja) {
    val k = LocalContext.current
    val zakres = rememberCoroutineScope()
    var widok by remember(m) { mutableStateOf<WidokEdytora?>(null) }
    var zakladka by remember(m) { mutableStateOf<Zakladka?>(null) }
    var blok by remember(m) { mutableStateOf<Blok.Staly?>(null) }
    var linkDo by remember(m) { mutableStateOf<PoleTresci?>(null) }
    var publikacja by remember(m) { mutableStateOf(false) }
    var menu by remember(m) { mutableStateOf(false) }
    var zamknijPo by remember(m) { mutableStateOf(false) }
    var wskazowka by remember(m) { mutableStateOf("") }
    var proba by remember(m) { mutableStateOf(0) }

    fun wyjdz() { stan.edytorPytaj = false; stan.edytor = null }
    fun zapisz(nadpisz: Boolean = false, adnotacja: String = "", rodo: Boolean = false) = zakres.launch {
        if (m.zapisz(k, s, nadpisz, adnotacja, rodo)) { if (zamknijPo && !m.zmienione) wyjdz() }
        // po nieudanym zapisie nie zamykamy edytora znienacka przy następnym
        if (m.blad.isNotEmpty()) zamknijPo = false
    }
    fun chceZapisac() { schowajKlawiature(k, widok); if (m.pierwszaPublikacja) publikacja = true else zapisz() }

    LaunchedEffect(m, proba) { if (!m.gotowe) m.wczytaj(k, s) }
    LaunchedEffect(m) { while (true) { delay(30_000); if (m.gotowe && podgladEdytora == null) m.odswiezBlokade(s) } }
    LaunchedEffect(m) { while (true) { delay(5_000); m.zapiszKopie(k, s) } }
    LaunchedEffect(wskazowka) { if (wskazowka.isNotEmpty()) { delay(3_000); wskazowka = "" } }
    DisposableEffect(m) { onDispose { m.html(); CoroutineScope(Dispatchers.Main).launch { m.zwolnij(s) } } }
    BackHandler(enabled = zakladka != null) { zakladka = null }

    val zdjecieWTresc = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u ->
        if (u != null) zakres.launch {
            wskazowka = "Wgrywam zdjęcie…"
            m.wgraj(k, s, u)?.let { a -> m.dodajZdjecie(a); widok?.wstawZdjecie(a) }
            wskazowka = ""
        }
    }

    Box(Modifier.fillMaxSize().background(Kolory.tlo)) {
        Column(Modifier.fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Napis("Zamknij") { schowajKlawiature(k, widok); stan.zostawEdytor() }
                Text(when { m.zajety -> "Zapisuję…"; m.zmienione -> "Niezapisane"; else -> STANY[m.statusNaSerwerze] ?: "Artykuł" },
                    color = Kolory.tekst2, fontSize = 14.sp, maxLines = 1, modifier = Modifier.weight(1f).padding(horizontal = 4.dp))
                if (m.gotowe && m.statusNaSerwerze != "publish") {
                    if (m.mozePublikowac) Napis("Opublikuj", m.moznaZapisac) { m.status = "publish"; chceZapisac() }
                    else if (m.statusNaSerwerze != "pending") Napis("Do akceptacji", m.moznaZapisac) { m.status = "pending"; chceZapisac() }
                }
                Napis("Zapisz", m.moznaZapisac) { chceZapisac() }
                Box {
                    Napis("⋯", m.gotowe) { menu = true }
                    DropdownMenu(menu, { menu = false }, containerColor = Kolory.karta2) {
                        @Composable
                        fun poz(t: String, co: () -> Unit) = DropdownMenuItem(text = { Text(t, color = Kolory.tekst, fontSize = 16.sp) }, onClick = { menu = false; co() })
                        poz("Szczegóły artykułu") { schowajKlawiature(k, widok); zakladka = Zakladka.SZCZEGOLY }
                        if (m.id > 0) poz("Wcześniejsze wersje") { schowajKlawiature(k, widok); zakladka = Zakladka.HISTORIA }
                        if (m.statusNaSerwerze == "publish" && m.adres.startsWith("https://"))
                            poz("Zobacz na stronie") { runCatching { k.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(m.adres))) } }
                        poz("Zgłoś problem") { schowajKlawiature(k, widok); stan.zglosProblem() }
                        // AI, social media, tłumaczenia i uwagi są na razie w edytorze panelu.
                        if (m.id > 0) poz("Więcej w panelu (AI, social)") {
                            if (m.zmienione) wskazowka = "Najpierw zapisz zmiany" else {
                                val go = JSONObject().put("view", "editor").put("postId", m.id).put("status", m.statusNaSerwerze).put("web", true)
                                wyjdz()
                                stan.otworzGo(go, "Artykuł")
                            }
                        }
                    }
                }
            }
            if (m.tylkoPodglad) Pasek(if (m.przejete) "${m.edytujeInny}: edycja przejęta. Twój tekst jest nadal tutaj." else "${m.edytujeInny} edytuje teraz ten artykuł.", "Przejmij") { zakres.launch { m.przejmij(s) } }
            if (m.blad.isNotEmpty()) Pasek(m.blad, if (m.gotowe) "OK" else "Ponów") { m.blad = ""; if (!m.gotowe) proba++ }
            if (m.komunikat.isNotEmpty()) Pasek(m.komunikat, "OK") { m.komunikat = "" }
            if (wskazowka.isNotEmpty()) Pasek(wskazowka, "") {}

            if (!m.gotowe) Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                if (m.blad.isEmpty()) Text("Wczytuję…", color = Kolory.tekst2, fontSize = 17.sp)
            } else {
                AndroidView(factory = { c -> WidokEdytora(c, m, naKursor = {}, naBlok = { blok = it }).also { widok = it } },
                    modifier = Modifier.weight(1f).fillMaxWidth(),
                    update = { w ->
                        // odczyt stanu tutaj, żeby widok odświeżył się po wczytaniu innej treści albo zmianie blokady
                        if (m.wczytanie >= 0 && (m.tylkoPodglad || !m.tylkoPodglad)) w.odswiez()
                    })
                if (!m.tylkoPodglad) PasekPisania(
                    styl = { tag, nazwy -> if (widok?.aktywne?.przelacz(tag, nazwy) != true) wskazowka = "Najpierw zaznacz tekst" },
                    rodzaj = { o -> val p = widok?.aktywne
                        if (p == null) wskazowka = "Najpierw stuknij w tekst"
                        else if (!p.ustawRodzaj(o)) wskazowka = "Najpierw napisz ten wiersz, potem zmień jego wygląd" },
                    link = {
                        val p = widok?.aktywne
                        if (p == null || (p.selectionStart == p.selectionEnd && p.link() == null)) wskazowka = "Najpierw zaznacz tekst" else linkDo = p
                    },
                    zdjecie = { zdjecieWTresc.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    szczegoly = { schowajKlawiature(k, widok); zakladka = Zakladka.SZCZEGOLY })
            }
        }
        // Nad edytorem, a nie zamiast niego: pole tekstu zachowuje treść, kursor i cofanie.
        zakladka?.let { z ->
            Column(Modifier.fillMaxSize().background(Kolory.tlo).pointerInput(Unit) {}) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(if (z == Zakladka.SZCZEGOLY) "Szczegóły artykułu" else "Wcześniejsze wersje", color = Kolory.tekst, fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f).padding(start = 12.dp))
                    Napis("Gotowe") { zakladka = null }
                }
                if (z == Zakladka.SZCZEGOLY) Szczegoly(m, s) else Historia(m, s) { zakladka = null }
            }
        }
    }

    blok?.let { b -> OknoBloku(b, zamknij = { blok = null }, widok = widok) }
    linkDo?.let { p -> OknoLinku(p) { linkDo = null } }
    if (publikacja) OknoPublikacji(m, anuluj = { publikacja = false; zamknijPo = false; m.status = m.statusNaSerwerze }) { publikacja = false; zapisz() }
    if (m.wymogi.isNotEmpty()) OknoWymogow(m, anuluj = { m.wymogi = emptyList(); zamknijPo = false }) { adnotacja, rodo -> m.wymogi = emptyList(); zapisz(adnotacja = adnotacja, rodo = rodo) }
    if (m.konflikt.isNotEmpty()) Okno("Ktoś zapisał zmiany", "W międzyczasie artykuł zapisał(a): ${m.konflikt}. Możesz nadpisać tamte zmiany swoimi. Poprzednia wersja zostanie w historii.",
        "Nadpisz", "Anuluj", { m.konflikt = ""; zamknijPo = false }) { m.konflikt = ""; zapisz(nadpisz = true) }
    if (m.kopia != null) Okno("Niezapisany tekst", "Na tym telefonie została wersja, która nie trafiła do panelu. Przywrócić ją?",
        "Przywróć", "Usuń ją", { zakres.launch { m.usunKopie(k, s) } }, poza = false) { m.uzyjKopii() }
    if (stan.edytorPytaj) AlertDialog(onDismissRequest = { stan.edytorPytaj = false }, containerColor = Kolory.karta2,
        title = { Text("Zapisać zmiany?", color = Kolory.tekst) },
        text = { Text("Masz niezapisane zmiany w tym artykule.", color = Kolory.tekst) },
        confirmButton = {
            TextButton(enabled = m.moznaZapisac, onClick = { stan.edytorPytaj = false; zamknijPo = true; chceZapisac() }) { Text("Zapisz", color = Kolory.zloty) }
        },
        dismissButton = {
            TextButton(onClick = { zakres.launch { m.zmienione = false; m.usunKopie(k, s); wyjdz() } }) { Text("Odrzuć zmiany", color = Kolory.czerwony) }
            TextButton(onClick = { stan.edytorPytaj = false }) { Text("Wróć", color = Kolory.tekst) }
        })
}

@Composable
private fun Napis(t: String, wlaczony: Boolean = true, onClick: () -> Unit) {
    Box(Modifier.heightIn(min = 48.dp).widthIn(min = 44.dp).clickable(enabled = wlaczony, onClick = onClick).padding(horizontal = 8.dp), contentAlignment = Alignment.Center) {
        Text(t, color = if (wlaczony) Kolory.zloty else Kolory.tekst2, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

@Composable
private fun Pasek(tekst: String, akcja: String, wykonaj: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).clip(RoundedCornerShape(12.dp)).background(Kolory.karta).padding(start = 14.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(tekst, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f).padding(vertical = 12.dp))
        if (akcja.isNotEmpty()) Napis(akcja, onClick = wykonaj)
    }
}

@Composable
private fun PasekPisania(styl: (String, Set<String>) -> Unit, rodzaj: (String) -> Unit, link: () -> Unit, zdjecie: () -> Unit, szczegoly: () -> Unit) {
    Row(Modifier.fillMaxWidth().background(Kolory.karta).horizontalScroll(rememberScrollState()).padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        @Composable
        fun guzik(t: String, waga: FontWeight = FontWeight.Medium, kroj: FontStyle = FontStyle.Normal, co: () -> Unit) =
            Box(Modifier.height(48.dp).widthIn(min = 46.dp).clickable(onClick = co).padding(horizontal = 10.dp), contentAlignment = Alignment.Center) {
                Text(t, color = Kolory.tekst, fontSize = 16.sp, fontWeight = waga, fontStyle = kroj, maxLines = 1)
            }
        guzik("B", FontWeight.Black) { styl("<strong>", setOf("strong", "b")) }
        guzik("I", kroj = FontStyle.Italic) { styl("<em>", setOf("em", "i")) }
        guzik("Link", co = link)
        guzik("Zdjęcie", co = zdjecie)
        guzik("Śródtytuł") { rodzaj("<h2>") }
        guzik("• Lista") { rodzaj("<ul><li>") }
        guzik("1. Lista") { rodzaj("<ol><li>") }
        guzik("Cytat") { rodzaj("<blockquote>") }
        guzik("Szczegóły", co = szczegoly)
    }
}

@Composable
private fun Okno(tytul: String, tekst: String, tak: String, nie: String, anuluj: () -> Unit, poza: Boolean = true, wykonaj: () -> Unit) {
    AlertDialog(onDismissRequest = { if (poza) anuluj() }, containerColor = Kolory.karta2,
        title = { Text(tytul, color = Kolory.tekst) }, text = { Text(tekst, color = Kolory.tekst) },
        confirmButton = { TextButton(onClick = wykonaj) { Text(tak, color = Kolory.zloty) } },
        dismissButton = { TextButton(onClick = anuluj) { Text(nie, color = Kolory.tekst) } })
}

@Composable
private fun OknoBloku(b: Blok.Staly, zamknij: () -> Unit, widok: WidokEdytora?) {
    val zdjecie = Tresc.zdjecia(b.raw).size == 1
    var opis by remember(b) { mutableStateOf(Tresc.opisZdjecia(b.raw)) }
    AlertDialog(onDismissRequest = zamknij, containerColor = Kolory.karta2,
        title = { Text(if (zdjecie) "Zdjęcie" else "Element artykułu", color = Kolory.tekst) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (zdjecie) PoleTekstu("Opis zdjęcia dla osób niewidomych", opis, { opis = it }, jedna = true)
                else Text(Tresc.opisStalego(b.raw), color = Kolory.tekst2, fontSize = 14.sp, maxLines = 4)
                GuzikSprawy("Przesuń wyżej") { widok?.przesun(b, true) }
                GuzikSprawy("Przesuń niżej") { widok?.przesun(b, false) }
                GuzikSprawy("Usuń z artykułu", Kolory.czerwony) { zamknij(); widok?.usun(b) }
            }
        },
        confirmButton = {
            TextButton(onClick = { zamknij(); if (zdjecie && opis != Tresc.opisZdjecia(b.raw)) widok?.opisZdjecia(b, opis) }) { Text("Gotowe", color = Kolory.zloty) }
        })
}

@Composable
private fun OknoLinku(p: PoleTresci, zamknij: () -> Unit) {
    val stary = remember(p) { p.link()?.let { Tresc.adresLinku(it.tag) } }
    var adres by remember(p) { mutableStateOf(stary.orEmpty()) }
    val tag = Tresc.link(adres)
    AlertDialog(onDismissRequest = zamknij, containerColor = Kolory.karta2,
        title = { Text("Link", color = Kolory.tekst) },
        text = { PoleTekstu("Adres, na przykład tvml.pl", adres, { adres = it }, jedna = true, klawiatura = KeyboardType.Uri) },
        confirmButton = {
            TextButton(enabled = tag != null, onClick = { if (adres != stary) p.ustawLink(tag); zamknij() }) { Text("Wstaw", color = if (tag != null) Kolory.zloty else Kolory.tekst2) }
        },
        dismissButton = {
            if (stary != null) TextButton(onClick = { p.ustawLink(null); zamknij() }) { Text("Usuń link", color = Kolory.czerwony) }
            TextButton(onClick = zamknij) { Text("Anuluj", color = Kolory.tekst) }
        })
}

@Composable
private fun Przelacznik(nazwa: String, wartosc: Boolean, zmien: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { zmien(!wartosc) }, verticalAlignment = Alignment.CenterVertically) {
        Text(nazwa, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f).padding(end = 10.dp))
        Switch(wartosc, zmien, colors = SwitchDefaults.colors(checkedTrackColor = Kolory.zloty, checkedThumbColor = Kolory.naZlotym))
    }
}

@Composable
private fun OknoPublikacji(m: EdytorStan, anuluj: () -> Unit, wykonaj: () -> Unit) {
    AlertDialog(onDismissRequest = anuluj, containerColor = Kolory.karta2,
        title = { Text("Opublikować na tvml.pl?", color = Kolory.tekst) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("„${m.tytul.trim()}”", color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Text(m.kategoria.ifEmpty { "Bez kategorii" } + if (m.glowne.isEmpty()) " · bez zdjęcia głównego" else "", color = Kolory.tekst2, fontSize = 14.sp)
                Przelacznik("Wyślij powiadomienie do aplikacji", m.push) { m.push = it }
                if (m.push && m.administrator) Przelacznik("Jako pilne", m.pilne) { m.pilne = it }
                Przelacznik("Bez automatycznych postów w social mediach", m.bezSocial) { m.bezSocial = it }
            }
        },
        confirmButton = { TextButton(onClick = wykonaj) { Text("Opublikuj", color = Kolory.zloty) } },
        dismissButton = { TextButton(onClick = anuluj) { Text("Anuluj", color = Kolory.tekst) } })
}

/** Te same cztery punkty co w panelu (wymogi.php, rodoItems). */
private val RODO = listOf("Bez pełnych nazwisk osób prywatnych (np. Jan K.)", "Bez numerów rejestracyjnych, tablice na zdjęciach zamazane",
    "Bez wizerunku i danych osób nieletnich", "Bez adresów prywatnych i innych danych pozwalających wskazać osobę")

@Composable
private fun OknoWymogow(m: EdytorStan, anuluj: () -> Unit, wykonaj: (String, Boolean) -> Unit) {
    var potwierdzone by remember { mutableStateOf(setOf<Int>()) }
    var adnotacja by remember { mutableStateOf("") }
    val rodo = m.wymogi.any { it.id == "rodo" }
    val inne = m.wymogi.any { it.id != "rodo" }
    val rodoOk = !rodo || potwierdzone.size == RODO.size
    // Bez spełnienia wymogów dalej idzie tylko kierownik, z adnotacją.
    val mozna = (rodoOk && !inne) || (m.moznaPominac && adnotacja.trim().length >= 5)
    AlertDialog(onDismissRequest = anuluj, containerColor = Kolory.karta2,
        title = { Text("Czego jeszcze brakuje", color = Kolory.tekst) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                m.wymogi.filter { it.id != "rodo" }.forEach { w ->
                    Text(w.nazwa, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    if (w.opis.isNotEmpty()) Text(w.opis, color = Kolory.tekst2, fontSize = 14.sp)
                }
                if (rodo) {
                    Text("Potwierdź ochronę danych", color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    RODO.forEachIndexed { i, t -> Przelacznik(t, i in potwierdzone) { potwierdzone = if (it) potwierdzone + i else potwierdzone - i } }
                }
                if (m.moznaPominac && inne) PoleTekstu("Adnotacja, dlaczego mimo to zapisać", adnotacja, { adnotacja = it }, jedna = true)
            }
        },
        confirmButton = { TextButton(enabled = mozna, onClick = { wykonaj(adnotacja, rodo && rodoOk) }) { Text("Zapisz", color = if (mozna) Kolory.zloty else Kolory.tekst2) } },
        dismissButton = { TextButton(onClick = anuluj) { Text("Popraw tekst", color = Kolory.tekst) } })
}

@Composable
private fun WierszListy(nazwa: String, wartosc: String, pozycje: List<Pair<String, String>>, wybierz: (Pair<String, String>) -> Unit) {
    var otwarte by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).background(Kolory.karta).clickable(enabled = pozycje.isNotEmpty()) { otwarte = true }
            .padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(nazwa, color = Kolory.tekst2, fontSize = 15.sp, modifier = Modifier.weight(1f))
            Text(wartosc, color = Kolory.tekst, fontSize = 15.sp)
        }
        DropdownMenu(otwarte, { otwarte = false }, containerColor = Kolory.karta2) {
            pozycje.forEach { p -> DropdownMenuItem(text = { Text(p.second, color = Kolory.tekst, fontSize = 16.sp) }, onClick = { otwarte = false; wybierz(p) }) }
        }
    }
}

@Composable
private fun Szczegoly(m: EdytorStan, s: Sesja) {
    val k = LocalContext.current
    val zakres = rememberCoroutineScope()
    var tag by remember { mutableStateOf("") }
    var podpowiedzi by remember { mutableStateOf<List<String>>(emptyList()) }
    var wgrywa by remember { mutableStateOf(false) }
    val mozna = !m.tylkoPodglad
    val wybor = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u ->
        if (u != null) zakres.launch { wgrywa = true; m.wgraj(k, s, u)?.let { m.glowne = it; m.zmienione = true }; wgrywa = false }
    }
    LaunchedEffect(tag) {
        if (tag.trim().length < 2) { podpowiedzi = emptyList(); return@LaunchedEffect }
        delay(300)
        podpowiedzi = m.podpowiedzi(s, tag.trim())
    }
    fun dodajTag(t: String) {
        val nowe = t.split(",").map { it.trim() }.filter { n -> n.isNotEmpty() && m.tagi.none { it.equals(n, true) } }
        if (nowe.isNotEmpty()) { m.tagi = m.tagi + nowe; m.zmienione = true }
        tag = ""
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (m.blad.isNotEmpty()) Text(m.blad, color = Kolory.czerwony, fontSize = 15.sp)
        if (m.glowne.isNotEmpty()) AsyncImage(Sprawa.adresObrazu(m.glowne), "Zdjęcie główne",
            Modifier.fillMaxWidth().height(200.dp).clip(RoundedCornerShape(14.dp)).background(Kolory.karta2), contentScale = ContentScale.Crop)
        GuzikSprawy(if (wgrywa) "Wgrywam zdjęcie…" else if (m.glowne.isEmpty()) "Dodaj zdjęcie główne" else "Zmień zdjęcie główne", wlaczony = mozna && !wgrywa) {
            wybor.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        }
        if (m.glowne.isNotEmpty()) GuzikSprawy("Usuń zdjęcie główne", Kolory.czerwony, mozna && !wgrywa) { m.glowne = ""; m.zmienione = true }
        PoleTekstu("Źródło zdjęcia", m.zrodloZdjecia, { if (mozna) { m.zrodloZdjecia = it; m.zmienione = true } }, jedna = true)
        WierszListy("Kategoria", m.kategoria.ifEmpty { "Wybierz" }, if (mozna) m.kategorie else emptyList()) { m.kategoria = it.first; m.zmienione = true }
        // Autora zmienia kierownik; serwer i tak to sprawdza.
        WierszListy("Autor", m.autorNazwa.ifEmpty { if (m.id == 0) s.imie else m.autor }, if (mozna && (m.kierownik || m.administrator)) m.autorzy else emptyList()) {
            m.autor = it.first; m.autorNazwa = it.second; m.zmienione = true
        }
        val stany = buildList {
            add("draft"); add("pending")
            if (m.mozePublikowac || m.statusNaSerwerze == "publish") add("publish")
            if (m.statusNaSerwerze !in this) add(m.statusNaSerwerze)
        }.map { it to (STANY[it] ?: it) }
        WierszListy("Stan", STANY[m.status] ?: m.status, if (mozna) stany else emptyList()) { m.status = it.first; m.zmienione = true }
        Text("Tagi", color = Kolory.tekst2, fontSize = 12.sp)
        m.tagi.forEach { t ->
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Kolory.karta).padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(t, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f))
                if (mozna) Napis("Usuń") { m.tagi = m.tagi - t; m.zmienione = true }
            }
        }
        if (mozna) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { PoleTekstu("Nowy tag", tag, { if (it.endsWith(",")) dodajTag(it) else tag = it }, jedna = true, podpis = false) }
                Napis("Dodaj", tag.isNotBlank()) { dodajTag(tag) }
            }
            podpowiedzi.forEach { t ->
                Text(t, color = Kolory.zloty, fontSize = 15.sp, modifier = Modifier.fillMaxWidth().clickable { dodajTag(t) }.padding(horizontal = 12.dp, vertical = 12.dp))
            }
        }
        Text("Zmiany trafią do panelu po stuknięciu „Zapisz”.", color = Kolory.tekst2, fontSize = 13.sp, modifier = Modifier.padding(bottom = 24.dp))
    }
}

@Composable
private fun Historia(m: EdytorStan, s: Sesja, gotowe: () -> Unit) {
    val zakres = rememberCoroutineScope()
    var lista by remember { mutableStateOf<List<WersjaArtykulu>?>(null) }
    var blad by remember { mutableStateOf("") }
    var wybrana by remember { mutableStateOf<WersjaArtykulu?>(null) }
    LaunchedEffect(Unit) {
        try { lista = m.wersje(s) } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val l = lista
        if (l.isNullOrEmpty()) Text(blad.ifEmpty { if (l == null) "Wczytuję…" else "Nie ma wcześniejszych wersji" }, color = Kolory.tekst2, fontSize = 16.sp)
        l?.forEach { w ->
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Kolory.karta).clickable(enabled = !m.tylkoPodglad) { wybrana = w }.padding(12.dp)) {
                Text(w.kiedy, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Text(listOf(w.kto, w.rodzaj).filter { it.isNotBlank() }.joinToString(" · "), color = Kolory.tekst2, fontSize = 13.sp)
            }
        }
    }
    wybrana?.let { w ->
        Okno("Wczytać tę wersję?", "Tekst w edytorze zmieni się na wersję: ${w.kiedy}. Na stronie nic się nie zmieni, dopóki nie zapiszesz.", "Wczytaj", "Anuluj", { wybrana = null }) {
            wybrana = null
            zakres.launch { m.przywroc(s, w); gotowe() }
        }
    }
}
