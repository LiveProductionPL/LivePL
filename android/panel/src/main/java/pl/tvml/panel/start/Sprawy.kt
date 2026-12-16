package pl.tvml.panel.start

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.launch
import org.json.JSONObject

// Lista i szczegóły dla Komentarzy, Kontaktu, Wydarzeń i Ogłoszeń, jak EkranSpraw.swift.

@Composable
internal fun EkranSpraw(m: SprawyStan, s: Sesja, wstecz: () -> Unit) {
    val zakres = rememberCoroutineScope()
    val przewijanie = rememberLazyListState()
    var filtr by remember(m) { mutableIntStateOf(0) }
    var szukaj by remember(m) { mutableStateOf("") }
    LaunchedEffect(m, s.token) { m.wczytaj(s) }
    BackHandler(enabled = m.otwarta != null || m.formularz != null) { if (m.formularz != null) m.formularz = null else m.otwarta = null }

    m.formularz?.let { f ->
        FormularzWydarzenia(m, s, m.lista.firstOrNull { it.id == f })
        return
    }
    m.otwarta?.let { o ->
        EkranSprawy(m, s, m.lista.firstOrNull { it.id == o })
        return
    }

    val q = norm(szukaj)
    val widoczne = m.lista.filter {
        (filtr == 2 || (filtr == 0) == it.czeka) &&
            (q.isEmpty() || q in norm(listOf(it.tytul, it.tresc, it.opis, it.t("email"), it.t("contact")).joinToString(" ")))
    }
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { DuzyTytul(m.dzial.tytul, wstecz) }
            if (m.dzial == DzialSpraw.WYDARZENIA) Box(Modifier.size(56.dp).clickable { m.formularz = "" }, contentAlignment = Alignment.Center) {
                Icon(Katalog.wektor("plus"), "Nowe wydarzenie", tint = Kolory.zloty, modifier = Modifier.size(26.dp))
            }
        }
        Box(Modifier.padding(horizontal = 16.dp)) { PoleTekstu("Szukaj", szukaj, { szukaj = it }, jedna = true, podpis = false) }
        Wybor(listOf("Czekają (${m.lista.count { it.czeka }})", "Załatwione", "Wszystkie"), filtr, Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) { filtr = it }
        if (m.blad.isNotEmpty()) PasekBledu(m.blad) { zakres.launch { m.wczytaj(s) } }
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), state = przewijanie) {
            if (widoczne.isEmpty()) item {
                val t = when {
                    m.laduje || !m.wczytane -> "Wczytuję…"
                    m.blad.isNotEmpty() -> ""
                    szukaj.isNotEmpty() -> "Nic nie znaleziono"
                    filtr == 0 -> "Wszystko sprawdzone"
                    else -> "Pusto"
                }
                Box(Modifier.fillMaxWidth().padding(top = 60.dp), contentAlignment = Alignment.Center) { Text(t, color = Kolory.tekst2, fontSize = 17.sp) }
            }
            items(widoczne, key = { it.id }) { x -> WierszSprawy(x) { m.blad = ""; m.otwarta = x.id } }
        }
    }
}

@Composable
internal fun Wybor(nazwy: List<String>, wybrany: Int, modifier: Modifier = Modifier, wybierz: (Int) -> Unit) {
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(11.dp)).background(Kolory.karta)) {
        nazwy.forEachIndexed { i, n ->
            Box(Modifier.weight(1f).height(44.dp).padding(3.dp).clip(RoundedCornerShape(9.dp))
                .background(if (i == wybrany) Kolory.karta2 else Color.Transparent).clickable { wybierz(i) }, contentAlignment = Alignment.Center) {
                Text(n, color = if (i == wybrany) Kolory.tekst else Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
    }
}

@Composable
internal fun PasekBledu(tekst: String, ponow: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).clip(RoundedCornerShape(12.dp)).background(Kolory.karta).padding(start = 14.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(tekst, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f).padding(vertical = 10.dp))
        Box(Modifier.heightIn(min = 48.dp).clickable(onClick = ponow).padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
            Text("Odśwież", color = Kolory.zloty, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
internal fun PoleTekstu(nazwa: String, wartosc: String, zmien: (String) -> Unit, jedna: Boolean = false, podpis: Boolean = true,
                        klawiatura: KeyboardType = KeyboardType.Text, tlo: Color = Kolory.karta) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(5.dp)) {
        if (podpis) Text(nazwa, color = Kolory.tekst2, fontSize = 12.sp)
        BasicTextField(wartosc, zmien, Modifier.fillMaxWidth(), singleLine = jedna, minLines = if (jedna) 1 else 3,
            textStyle = TextStyle(color = Kolory.tekst, fontSize = 16.sp), cursorBrush = SolidColor(Kolory.zloty),
            keyboardOptions = KeyboardOptions(keyboardType = klawiatura),
            decorationBox = { pole ->
                Box(Modifier.fillMaxWidth().heightIn(min = 46.dp).clip(RoundedCornerShape(12.dp)).background(tlo).padding(12.dp)) {
                    if (!podpis && wartosc.isEmpty()) Text(nazwa, color = Kolory.tekst2, fontSize = 16.sp)
                    pole()
                }
            })
    }
}

@Composable
internal fun GuzikSprawy(nazwa: String, kolor: Color = Kolory.tekst, wlaczony: Boolean = true, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(14.dp)).background(Kolory.karta2)
        .clickable(enabled = wlaczony, onClick = onClick), contentAlignment = Alignment.Center) {
        Text(nazwa, color = if (wlaczony) kolor else kolor.copy(alpha = 0.4f), fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun WierszSprawy(x: Sprawa, otworz: () -> Unit) {
    Column(Modifier.fillMaxWidth().clickable(onClick = otworz)) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(x.tytul, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(x.opis, color = Kolory.tekst2, fontSize = 12.sp, maxLines = 2, lineHeight = 16.sp)
                if (x.dzial != DzialSpraw.WYDARZENIA) Text(x.tresc, color = Kolory.tekst.copy(alpha = 0.8f), fontSize = 14.sp, maxLines = 3,
                    overflow = TextOverflow.Ellipsis, lineHeight = 19.sp)
                Text(x.stan.first + if (x.odLukasza) " · Łukasz AI" else "", color = x.stan.second, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
            x.obrazy.firstOrNull()?.let {
                AsyncImage(it, null, Modifier.size(72.dp).clip(RoundedCornerShape(10.dp)).background(Kolory.karta2), contentScale = ContentScale.Crop)
            }
        }
        HorizontalDivider(Modifier.padding(start = 16.dp), color = Kolory.linia, thickness = 0.5.dp)
    }
}

@Composable
private fun EkranSprawy(m: SprawyStan, s: Sesja, x: Sprawa?) {
    val zakres = rememberCoroutineScope()
    val linki = LocalUriHandler.current
    var pytanie by remember { mutableStateOf<AkcjaSprawy?>(null) }
    var odpowiedz by remember { mutableStateOf("") }
    var komunikat by remember { mutableStateOf("") }
    var notatka by remember(x?.id) { mutableStateOf(x?.t("internal_notes").orEmpty()) }

    fun wykonaj(a: AkcjaSprawy) = zakres.launch {
        if (!m.wyslij(a.adres, a.dane, s)) return@launch
        if (a.nazwa == "Usuń") m.otwarta = null
        if (a.nazwa == "Wyślij") { odpowiedz = ""; komunikat = "Odpowiedź wysłana" }
    }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
        Row(Modifier.padding(start = 16.dp, top = 8.dp).heightIn(min = 44.dp).clickable { m.otwarta = null }, verticalAlignment = Alignment.CenterVertically) {
            Icon(Katalog.wektor("chevL"), "Wstecz", tint = Kolory.zloty, modifier = Modifier.size(26.dp))
            Text(m.dzial.tytul, color = Kolory.zloty, fontSize = 17.sp)
        }
        if (m.blad.isNotEmpty()) PasekBledu(m.blad) { zakres.launch { m.wczytaj(s) } }
        if (x == null) {
            Text("Tej pozycji już nie ma", color = Kolory.tekst2, modifier = Modifier.padding(16.dp))
            return@Column
        }
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(x.tytul, color = Kolory.tekst, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Column {
                Text(x.stan.first, color = x.stan.second, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text(x.opis, color = Kolory.tekst2, fontSize = 13.sp)
            }
            x.obrazy.forEach { AsyncImage(it, null, Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)), contentScale = ContentScale.FillWidth) }
            if (x.tresc.isNotEmpty()) SelectionContainer { Text(x.tresc, color = Kolory.tekst, fontSize = 16.sp, lineHeight = 23.sp) }
            if (x.pola.isNotEmpty()) Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Kolory.karta).padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)) {
                x.pola.forEach { p ->
                    Column(if (p.link.isEmpty()) Modifier.fillMaxWidth() else Modifier.fillMaxWidth().clickable { runCatching { linki.openUri(p.link) } }) {
                        Text(p.nazwa, color = Kolory.tekst2, fontSize = 12.sp)
                        Text(p.wartosc, color = if (p.link.isEmpty()) Kolory.tekst else Kolory.zloty, fontSize = 16.sp)
                    }
                }
            }
            if (x.dzial == DzialSpraw.KONTAKT) {
                x.j.optJSONArray("replies_log")?.let { l ->
                    repeat(l.length()) { i ->
                        val o = l.optJSONObject(i) ?: return@repeat
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Kolory.karta).padding(14.dp)) {
                            Text("Wysłano: " + Czas.ladnie(o.optString("sent_at")), color = Kolory.tekst2, fontSize = 12.sp)
                            Text(o.optString("message"), color = Kolory.tekst, fontSize = 15.sp)
                        }
                    }
                }
                PoleTekstu("Odpowiedź e-mailem do ${x.t("email")}", odpowiedz, { odpowiedz = it })
                if (komunikat.isNotEmpty()) Text(komunikat, color = Kolory.zielony, fontSize = 14.sp)
                GuzikSprawy("Wyślij odpowiedź", Kolory.zloty, !m.zajety && odpowiedz.isNotBlank()) {
                    komunikat = ""
                    pytanie = AkcjaSprawy("Wyślij", "tvml-db.php?action=contact-send-reply",
                        JSONObject().put("id", x.id.toIntOrNull() ?: 0).put("message", odpowiedz), pytanie = "Wysłać odpowiedź na adres ${x.t("email")}?")
                }
                PoleTekstu("Notatka dla redakcji", notatka, { notatka = it })
                if (notatka.trim() != x.t("internal_notes")) GuzikSprawy("Zapisz notatkę", wlaczony = !m.zajety) {
                    wykonaj(AkcjaSprawy("Zapisz", "tvml-db.php?action=contact-update-message",
                        JSONObject().put("id", x.id.toIntOrNull() ?: 0).put("status", x.status).put("internal_notes", notatka)))
                }
            }
            Spacer(Modifier.height(2.dp))
            if (x.dzial == DzialSpraw.WYDARZENIA) GuzikSprawy("Edytuj", wlaczony = !m.zajety) { m.blad = ""; m.formularz = x.id }
            x.akcje.forEach { a ->
                GuzikSprawy(a.nazwa, if (a.grozna) Kolory.czerwony else Kolory.tekst, !m.zajety) { if (a.pytanie != null) pytanie = a else wykonaj(a) }
            }
        }
    }
    pytanie?.let { a ->
        AlertDialog(onDismissRequest = { pytanie = null }, containerColor = Kolory.karta2,
            text = { Text(a.pytanie.orEmpty(), color = Kolory.tekst, fontSize = 16.sp) },
            confirmButton = { TextButton(onClick = { pytanie = null; wykonaj(a) }) { Text(a.nazwa, color = if (a.grozna) Kolory.czerwony else Kolory.zloty) } },
            dismissButton = { TextButton(onClick = { pytanie = null }) { Text("Anuluj", color = Kolory.tekst) } })
    }
}
