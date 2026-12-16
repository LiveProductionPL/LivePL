package pl.tvml.panel.start

import android.content.ClipData
import android.content.ClipboardManager
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import pl.tvml.panel.Powiadomienia
import pl.tvml.panel.RodzajPowiadomien

// Lista rozmów, rozmowa, wybór osoby i ustawienia powiadomień, jak Wiadomosci.swift na iPhonie.

@Composable
internal fun EkranWiadomosci(stan: StartStan, s: Sesja, wstecz: () -> Unit) {
    val w = stan.wiadomosci
    val zakres = rememberCoroutineScope()
    BackHandler(enabled = w.otwarta != null || w.wybor || w.ustawienia) { w.zamknij() }
    val z = w.otwarta
    if (z != null) { EkranRozmowy(stan, s, z); return }
    if (w.ustawienia) { UstawieniaPowiadomien { w.ustawienia = false }; return }
    if (w.wybor) { WyborOsoby(w); return }

    val czynne = stan.czynne
    LaunchedEffect(s.token, czynne) {
        while (czynne) { w.odswiez(s); delay(20_000) }
    }
    Column(Modifier.fillMaxSize()) {
        DuzyTytul("Wiadomości", wstecz)
        Row(Modifier.padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.weight(1f)) { GuzikSprawy("Napisz do…", Kolory.zloty) { w.wybor = true } }
            Box(Modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(Kolory.karta2).clickable { w.ustawienia = true }, contentAlignment = Alignment.Center) {
                Icon(Katalog.wektor("bell"), "Ustawienia powiadomień", tint = Kolory.tekst, modifier = Modifier.size(24.dp))
            }
        }
        if (w.blad.isNotEmpty()) PasekBledu(w.blad) { zakres.launch { w.odswiez(s) } }
        LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
            if (!w.wczytane && w.blad.isEmpty()) item { Text("Wczytuję…", color = Kolory.tekst2, fontSize = 17.sp, modifier = Modifier.padding(16.dp)) }
            items(w.rozmowy, key = { it.z }) { r -> WierszRozmowy(r) { w.otwarta = r.z } }
        }
    }
}

@Composable
private fun Naglowek(tytul: String, obok: String, wstecz: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(end = 16.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(52.dp).clickable(onClick = wstecz), contentAlignment = Alignment.Center) {
            Icon(Katalog.wektor("chevL"), "Wstecz", tint = Kolory.zloty, modifier = Modifier.size(28.dp))
        }
        Column {
            Text(tytul, color = Kolory.tekst, fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (obok.isNotEmpty()) Text(obok, color = Kolory.tekst2, fontSize = 12.sp)
        }
    }
}

@Composable
private fun KoloOsoby(nazwa: String, redakcja: Boolean) {
    Box(Modifier.size(44.dp).background(Kolory.karta2, CircleShape), contentAlignment = Alignment.Center) {
        if (redakcja) Icon(Katalog.wektor("users"), null, tint = Kolory.zloty, modifier = Modifier.size(22.dp))
        else Text(nazwa.split(" ").filter { it.isNotEmpty() }.take(2).joinToString("") { it.take(1) }.uppercase(),
            color = Kolory.zloty, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun WierszRozmowy(r: RozmowaSkrot, otworz: () -> Unit) {
    Column(Modifier.fillMaxWidth().clickable(onClick = otworz)) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            KoloOsoby(r.nazwa, r.z == 0)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(r.nazwa + if (r.asystent) " (AI)" else "", color = Kolory.tekst, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        fontWeight = if (r.nowe > 0) FontWeight.Bold else FontWeight.SemiBold, modifier = Modifier.weight(1f))
                    Text(krotkiCzas(r.kiedy), color = Kolory.tekst2, fontSize = 12.sp)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(r.ostatnia.ifEmpty { "Nikt jeszcze nie napisał" }, color = if (r.nowe > 0) Kolory.tekst else Kolory.tekst2, fontSize = 14.sp,
                        maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(end = 8.dp))
                    if (r.nowe > 0) Licznik(r.nowe, pilny = true)
                }
            }
        }
        HorizontalDivider(Modifier.padding(start = 72.dp), color = Kolory.linia, thickness = 0.5.dp)
    }
}

@Composable
private fun WyborOsoby(w: WiadomosciStan) {
    val wybierz: (Int) -> Unit = { w.wybor = false; w.otwarta = it }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Naglowek("Napisz do", "") { w.wybor = false }
        WierszOsoby(0, "Cała redakcja", wybierz)
        w.osoby.filter { !it.asystent }.forEach { WierszOsoby(it.id, it.nazwa, wybierz) }
        val ai = w.osoby.filter { it.asystent }
        if (ai.isNotEmpty()) Text("Asystenci AI", color = Kolory.tekst2, fontSize = 13.sp, modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 4.dp))
        ai.forEach { WierszOsoby(it.id, it.nazwa, wybierz) }
    }
}

@Composable
private fun WierszOsoby(id: Int, nazwa: String, wybierz: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { wybierz(id) }.padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        KoloOsoby(nazwa, id == 0)
        Text(nazwa, color = Kolory.tekst, fontSize = 17.sp)
    }
}

@Composable
private fun UstawieniaPowiadomien(wstecz: () -> Unit) {
    val ctx = LocalContext.current
    val jest = Powiadomienia.dostepne(ctx)
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Naglowek("Powiadomienia", "", wstecz)
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (!jest) Text("Ta wersja nie ma jeszcze powiadomień. Pojawią się po aktualizacji.", color = Kolory.tekst, fontSize = 15.sp)
            else if (!Powiadomienia.zgoda) {
                Text("Powiadomienia są wyłączone w ustawieniach telefonu.", color = Kolory.tekst, fontSize = 15.sp)
                GuzikSprawy("Otwórz ustawienia", Kolory.zloty) { Powiadomienia.otworzUstawieniaSystemu(ctx) }
            }
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Kolory.karta)) {
                RodzajPowiadomien.entries.forEach { r ->
                    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(r.nazwa, color = Kolory.tekst, fontSize = 16.sp, modifier = Modifier.weight(1f))
                        Switch(checked = r in Powiadomienia.rodzaje, onCheckedChange = { Powiadomienia.przelacz(ctx, r) }, enabled = jest && Powiadomienia.zgoda,
                            colors = SwitchDefaults.colors(checkedTrackColor = Kolory.zielony, checkedThumbColor = Color.White,
                                uncheckedTrackColor = Kolory.karta2, uncheckedThumbColor = Kolory.tekst2, uncheckedBorderColor = Kolory.tekst2))
                    }
                }
            }
            Text(Powiadomienia.blad.ifEmpty { "Ustawienie dotyczy tego telefonu. Gdy nadajesz na żywo, powiadomienia nie zasłaniają ekranu." },
                color = Kolory.tekst2, fontSize = 13.sp, modifier = Modifier.padding(bottom = 24.dp))
        }
    }
}

private val LINK = Regex("https?://[^\\s<>\"]+")

private fun zLinkami(t: String): AnnotatedString = buildAnnotatedString {
    append(t)
    for (m in LINK.findAll(t)) {
        val u = m.value.trimEnd('.', ',', ';', ':', '!', '?', ')', '”')
        addLink(LinkAnnotation.Url(u, TextLinkStyles(SpanStyle(textDecoration = TextDecoration.Underline))), m.range.first, m.range.first + u.length)
    }
}

@Composable
private fun EkranRozmowy(stan: StartStan, s: Sesja, z: Int) {
    val w = stan.wiadomosci
    val r = remember(s.id, z) { RozmowaStan(z, w) }
    val zakres = rememberCoroutineScope()
    val przewijanie = rememberLazyListState()
    var tekst by remember(z) { mutableStateOf(w.szkice[z].orEmpty()) }
    var doUsuniecia by remember { mutableStateOf<Wiadomosc?>(null) }
    val czynne = stan.czynne

    DisposableEffect(z, czynne) {
        if (czynne) Powiadomienia.otwarta = z
        onDispose { Powiadomienia.otwarta = null }
    }
    // W tle i pod blokadą nie pytamy, więc nic nie oznacza się samo jako przeczytane.
    LaunchedEffect(r, s.token, czynne) {
        while (czynne) { r.odswiez(s); delay(6_000) }
    }
    val ostatnia = r.lista.lastOrNull()
    LaunchedEffect(ostatnia?.id) {
        if (ostatnia != null && (ostatnia.moja || przewijanie.firstVisibleItemIndex <= 2)) przewijanie.scrollToItem(0)
    }

    Column(Modifier.fillMaxSize()) {
        Naglowek(w.nazwa(z), if (r.asystent) "Asystent AI. Odpisze, gdy zacznie następną pracę." else "") { w.otwarta = null }
        HorizontalDivider(color = Kolory.linia, thickness = 0.5.dp)
        val odKonca = r.lista.asReversed()
        val widziana = r.lista.lastOrNull { it.moja && it.id <= r.widziana }?.id
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 12.dp), state = przewijanie, reverseLayout = true,
            verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.Bottom)) {
            itemsIndexed(odKonca, key = { _, x -> x.id }) { i, x ->
                Column(Modifier.fillMaxWidth().padding(top = if (i == odKonca.lastIndex) 8.dp else 0.dp, bottom = if (i == 0) 8.dp else 0.dp)) {
                    if (i == odKonca.lastIndex || odKonca[i + 1].dzien != x.dzien)
                        Text(x.dzien, color = Kolory.tekst2, fontSize = 12.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp))
                    Dymek(x, pokazKto = z == 0 && !x.moja, przeczytane = x.id == widziana) { doUsuniecia = x }
                }
            }
            if (r.wiecej) item {
                Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { zakres.launch { r.starsze(s) } }, contentAlignment = Alignment.Center) {
                    Text("Pokaż starsze", color = Kolory.zloty, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            if (r.lista.isEmpty() && r.blad.isEmpty()) item {
                Text(if (r.gotowe) "Nikt jeszcze nie napisał." else "Wczytuję…", color = Kolory.tekst2, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(24.dp))
            }
        }
        if (r.blad.isNotEmpty()) PasekBledu(r.blad) { zakres.launch { r.odswiez(s); if (r.gotowe) r.blad = "" } }
        if (!r.mozna) Text("To konto jest wyłączone.", color = Kolory.tekst2, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
        else Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            BasicTextField(tekst, { tekst = it.take(4000); w.szkice[z] = tekst }, Modifier.weight(1f), maxLines = 6,
                textStyle = TextStyle(color = Kolory.tekst, fontSize = 16.sp), cursorBrush = SolidColor(Kolory.zloty),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                decorationBox = { pole ->
                    Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(22.dp)).background(Kolory.karta2)
                        .padding(horizontal = 16.dp, vertical = 13.dp)) {
                        if (tekst.isEmpty()) Text("Napisz wiadomość", color = Kolory.tekst2, fontSize = 16.sp)
                        pole()
                    }
                })
            val mozna = tekst.isNotBlank() && !r.wysyla
            Box(Modifier.size(48.dp).clip(CircleShape).background(Kolory.zloty.copy(alpha = if (mozna) 1f else 0.4f)).clickable(enabled = mozna) {
                val t = tekst
                zakres.launch { if (r.wyslij(t.trim(), s) && tekst == t) { tekst = ""; w.szkice.remove(z) } }
            }, contentAlignment = Alignment.Center) {
                Icon(Katalog.wektor("wyslij"), "Wyślij", tint = Kolory.naZlotym, modifier = Modifier.size(24.dp))
            }
        }
    }
    doUsuniecia?.let { x ->
        AlertDialog(onDismissRequest = { doUsuniecia = null }, containerColor = Kolory.karta2,
            text = { Text("Usunąć tę wiadomość u wszystkich?", color = Kolory.tekst, fontSize = 16.sp) },
            confirmButton = { TextButton(onClick = { doUsuniecia = null; zakres.launch { r.usun(x, s) } }) { Text("Usuń", color = Kolory.czerwony) } },
            dismissButton = { TextButton(onClick = { doUsuniecia = null }) { Text("Anuluj", color = Kolory.tekst) } })
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Dymek(x: Wiadomosc, pokazKto: Boolean, przeczytane: Boolean, usun: () -> Unit) {
    val ctx = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxWidth(), contentAlignment = if (x.moja) Alignment.CenterEnd else Alignment.CenterStart) {
        Column(Modifier.widthIn(max = 300.dp).clip(RoundedCornerShape(16.dp)).background(if (x.moja) Color(0xFF5A4A17) else Kolory.karta2)
            .combinedClickable(onLongClickLabel = "Kopiuj albo usuń", onLongClick = { menu = true }, onClick = {}).padding(horizontal = 12.dp, vertical = 8.dp)) {
            if (pokazKto) Text(x.kto, color = Kolory.zloty, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            Text(remember(x.id) { zLinkami(x.tresc) }, color = Kolory.tekst, fontSize = 16.sp, lineHeight = 21.sp)
            Text(x.godzina + if (przeczytane) ", przeczytane" else "", color = Kolory.tekst.copy(alpha = 0.65f), fontSize = 11.sp, modifier = Modifier.align(Alignment.End))
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = Kolory.karta2) {
            DropdownMenuItem(text = { Text("Kopiuj", color = Kolory.tekst) }, onClick = {
                menu = false
                ctx.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Wiadomość", x.tresc))
            })
            if (x.moja) DropdownMenuItem(text = { Text("Usuń", color = Kolory.czerwony) }, onClick = { menu = false; usun() })
        }
    }
}
