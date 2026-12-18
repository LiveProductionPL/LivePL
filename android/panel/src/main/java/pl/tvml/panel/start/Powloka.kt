package pl.tvml.panel.start

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.Normalizer
import kotlin.math.roundToInt

/**
 * Natywna powłoka Panelu TVML (jak Powloka.swift): pasek kart Start, Artykuły, Studio, Powiadomienia, Skróty;
 * Start z kartą „Na teraz”, widżetami i kaflami działów; poddziały z kaflami narzędzi. Narzędzie otwiera panel
 * (ten sam WebView i sesja) z paskiem „‹ Panel”.
 */
private enum class Karta { START, ARTYKULY, STUDIO, POWIADOMIENIA, SKROTY }

@Composable
fun Powloka(stan: StartStan) {
    val s = stan.sesja ?: return
    var karta by rememberSaveable { mutableStateOf(Karta.START) }
    var dzial by rememberSaveable { mutableStateOf<String?>(null) }
    var edycja by remember { mutableStateOf(false) }
    val zakres = rememberCoroutineScope()

    LaunchedEffect(s.id) { stan.wczytajSkroty() }
    LaunchedEffect(s.token) { stan.odswiez(wymus = true) }
    val czynne = stan.czynne
    LaunchedEffect(s.token, czynne) {
        // licznik przy ikonie; otwarte Wiadomości odświeżają się same
        while (czynne && s.widok("wiadomosci") != null) { if (!stan.wiadomosciOtwarte) stan.wiadomosci.odswiez(s); delay(60_000) }
    }
    LaunchedEffect(s.token, czynne) {
        // dzwonek: zadania i uwagi co minutę, gdy aplikacja jest na wierzchu (odswiez sam pilnuje minuty)
        while (czynne) { delay(60_000); stan.odswiez() }
    }
    BackHandler(enabled = stan.edytor != null || stan.artykuly || stan.sprawy != null || stan.wiadomosciOtwarte || dzial != null || edycja || karta != Karta.START) {
        when {
            stan.edytor != null -> stan.zostawEdytor()
            stan.artykuly || stan.sprawy != null || stan.wiadomosciOtwarte -> stan.zamknijNatywne()
            edycja -> edycja = false
            dzial != null -> dzial = null
            else -> karta = Karta.START
        }
    }

    LaunchedEffect(s.token) { if (s.token != "podglad") stan.aplikacja.odswiez(s) }
    OkienkaAplikacji(stan.aplikacja, s) { stan.zaktualizuj() }

    CompositionLocalProvider(LokalneZglos provides { stan.zglosProblem() }) { Column(Modifier.fillMaxSize().background(Kolory.tlo)) {
        Box(Modifier.weight(1f)) {
            val sprawy = stan.sprawy
            val edytor = stan.edytor
            if (edytor != null) EkranEdytora(stan, edytor, s)
            else if (stan.wiadomosciOtwarte) EkranWiadomosci(stan, s) { stan.zamknijNatywne() }
            else if (sprawy != null) EkranSpraw(sprawy, s) { stan.sprawy = null }
            else if (stan.artykuly) EkranArtykulow(stan, s) { stan.artykuly = false } else when (karta) {
                Karta.START -> {
                    val d = dzial?.let { Katalog.dzial(it) }
                    if (d != null) EkranDzialu(stan, s, d, wstecz = { dzial = null })
                    else EkranStart(stan, s, otworzDzial = { dzial = it }, doListy = { karta = Karta.POWIADOMIENIA },
                        odswiez = { zakres.launch { stan.odswiez(wymus = true) } })
                }
                Karta.ARTYKULY -> Katalog.dzial("redakcja")?.let { EkranDzialu(stan, s, it) }
                Karta.STUDIO -> Katalog.dzial("wideo")?.let { EkranDzialu(stan, s, it) }
                Karta.POWIADOMIENIA -> EkranPowiadomien(stan)
                Karta.SKROTY -> if (edycja) EdycjaSkrotow(stan, s) { edycja = false } else EkranSkrotow(stan, s) { edycja = true }
            }
        }
        // W edytorze miejsce na dole zajmuje pasek pisania.
        if (stan.edytor == null && !(stan.wiadomosciOtwarte && stan.wiadomosci.otwarta != null)) PasekKart(karta, stan.dzwonek, maRedakcje = s.widoki("redakcja").isNotEmpty(), maWideo = s.widoki("wideo").isNotEmpty()) {
            if (!stan.zostawEdytor()) return@PasekKart
            if (it == karta && it == Karta.START) dzial = null
            karta = it
            edycja = false
            stan.zamknijNatywne()
        }
    } }
}

@Composable
private fun PasekKart(karta: Karta, licznik: Int, maRedakcje: Boolean, maWideo: Boolean, wybierz: (Karta) -> Unit) {
    val pozycje = buildList {
        add(Triple(Karta.START, "home", "Start"))
        if (maRedakcje) add(Triple(Karta.ARTYKULY, "news", "Artykuły"))
        if (maWideo) add(Triple(Karta.STUDIO, "video", "Studio"))
        add(Triple(Karta.POWIADOMIENIA, "bell", "Powiadomienia"))
        add(Triple(Karta.SKROTY, "grid", "Skróty"))
    }
    Column(Modifier.fillMaxWidth().background(Color(0xFF121214))) {
        HorizontalDivider(color = Color.White.copy(alpha = 0.12f), thickness = 0.5.dp)
        Row(Modifier.fillMaxWidth().height(58.dp)) {
            pozycje.forEach { (k, ik, nazwa) ->
                val c = if (k == karta) Kolory.zloty else Color(0xFF98989D)
                Column(
                    Modifier.weight(1f).fillMaxSize().clickable { wybierz(k) },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Box {
                        Icon(Katalog.wektor(ik), nazwa, tint = c, modifier = Modifier.size(25.dp))
                        if (k == Karta.POWIADOMIENIA && licznik > 0) {
                            Box(Modifier.align(Alignment.TopEnd).padding(start = 14.dp).size(17.dp).background(Kolory.czerwony, CircleShape),
                                contentAlignment = Alignment.Center) {
                                Text(if (licznik > 99) "99" else "$licznik", color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                    Text(nazwa, color = c, fontSize = 10.sp, fontWeight = FontWeight.Medium, maxLines = 1)
                }
            }
        }
    }
}

// MARK: klocki

@Composable
fun IkonaKwadrat(ikona: String, kolor: Color, rozmiar: Dp = 32.dp) {
    Box(Modifier.size(rozmiar).background(kolor, RoundedCornerShape(rozmiar * 0.27f)), contentAlignment = Alignment.Center) {
        Icon(Katalog.wektor(ikona), null, tint = Color.White, modifier = Modifier.size(rozmiar * 0.6f))
    }
}

@Composable
fun Licznik(n: Int, pilny: Boolean = false) {
    Box(Modifier.heightIn(min = 22.dp).widthIn(min = 24.dp).background(if (pilny) Kolory.czerwony else Kolory.karta2, CircleShape)
        .padding(horizontal = 8.dp), contentAlignment = Alignment.Center) {
        Text(if (n > 99) "99+" else "$n", color = if (pilny) Color.White else Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun Naglowek(tytul: String, akcja: String? = null, wykonaj: (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 8.dp), verticalAlignment = Alignment.Bottom) {
        Text(tytul, color = Kolory.tekst, fontSize = 22.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        if (akcja != null && wykonaj != null) Text(akcja, color = Kolory.zloty, fontSize = 16.sp, modifier = Modifier.clickable(onClick = wykonaj))
    }
}

@Composable
private fun Plytka(modifier: Modifier = Modifier, promien: Dp = 20.dp, onClick: (() -> Unit)? = null, tresc: @Composable () -> Unit) {
    var m = modifier.clip(RoundedCornerShape(promien)).background(Kolory.karta)
    if (onClick != null) m = m.clickable(onClick = onClick)
    Box(m) { tresc() }
}

@Composable
private fun Przycisk(tekst: String, tlo: Color, kolor: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(modifier.height(36.dp).clip(CircleShape).background(tlo).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Text(tekst, color = kolor, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

@Composable
internal fun DuzyTytul(tytul: String, wstecz: (() -> Unit)?) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        if (wstecz != null) {
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.clickable(onClick = wstecz), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Katalog.wektor("chevL"), "Wstecz", tint = Kolory.zloty, modifier = Modifier.size(26.dp))
                    Text("Panel", color = Kolory.zloty, fontSize = 17.sp)
                }
                Spacer(Modifier.weight(1f))
                LokalneZglos.current?.let { IkonaZglos(it) }
            }
        } else Spacer(Modifier.height(16.dp))
        Text(tytul, color = Kolory.tekst, fontSize = 34.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 4.dp, bottom = 8.dp))
    }
}

internal fun norm(s: String) = Normalizer.normalize(s.lowercase().replace("ł", "l"), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").trim()

private fun stopnie(t: Double): String {
    val r = t.roundToInt()
    return (if (r < 0) "−${-r}" else "$r") + "°"
}

// MARK: Start

@Composable
private fun EkranStart(stan: StartStan, s: Sesja, otworzDzial: (String) -> Unit, doListy: () -> Unit, odswiez: () -> Unit) {
    var szukaj by rememberSaveable { mutableStateOf("") }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.padding(top = 8.dp)) {
            Column(Modifier.weight(1f)) {
                Text(if (s.pierwszeImie.isEmpty()) "Dzień dobry" else "Dzień dobry, ${s.pierwszeImie}", color = Kolory.tekst2, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                Text("Panel", color = Kolory.tekst, fontSize = 34.sp, fontWeight = FontWeight.Bold)
            }
            IkonaZglos { stan.zglosProblem() }
            // Dzwonek (Karol 18.12.2026): co czeka na Ciebie — prowadzi do karty „Powiadomienia”.
            Box(Modifier.size(48.dp).clip(CircleShape).clickable(onClick = doListy), contentAlignment = Alignment.Center) {
                val n = stan.dzwonek
                Icon(Katalog.wektor("bell"), if (n > 0) "Do zrobienia i do przeczytania: $n" else "Do zrobienia i do przeczytania",
                    tint = Kolory.zloty, modifier = Modifier.size(24.dp))
                if (n > 0) Box(Modifier.align(Alignment.TopEnd).padding(top = 2.dp).heightIn(min = 18.dp).widthIn(min = 18.dp)
                    .background(Kolory.czerwony, CircleShape).padding(horizontal = 4.dp), contentAlignment = Alignment.Center) {
                    Text(if (n > 99) "99+" else "$n", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                }
            }
            if (s.widok("wiadomosci") != null) Box(Modifier.size(48.dp).clip(CircleShape).clickable { stan.otworz("wiadomosci", "Wiadomości") },
                contentAlignment = Alignment.Center) {
                val n = stan.wiadomosci.nowe
                Icon(Katalog.wektor("chat"), if (n > 0) "Wiadomości, nowe: $n" else "Wiadomości", tint = Kolory.zloty, modifier = Modifier.size(24.dp))
                if (n > 0) Box(Modifier.align(Alignment.TopEnd).padding(top = 2.dp).heightIn(min = 18.dp).widthIn(min = 18.dp)
                    .background(Kolory.czerwony, CircleShape).padding(horizontal = 4.dp), contentAlignment = Alignment.Center) {
                    Text(if (n > 99) "99+" else "$n", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                }
            }
            Box(Modifier.size(40.dp).clip(CircleShape).background(Kolory.karta2).clickable(onClick = odswiez), contentAlignment = Alignment.Center) {
                Text(s.inicjaly, color = Kolory.zloty, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        // wyszukiwarka narzędzi
        Row(Modifier.fillMaxWidth().height(40.dp).background(Kolory.karta, RoundedCornerShape(11.dp)).padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Katalog.wektor("search"), null, tint = Kolory.tekst2, modifier = Modifier.size(19.dp))
            Box(Modifier.weight(1f).padding(start = 8.dp)) {
                if (szukaj.isEmpty()) Text("Szukaj w panelu", color = Kolory.tekst2, fontSize = 16.sp)
                BasicTextField(szukaj, { szukaj = it }, singleLine = true, cursorBrush = SolidColor(Kolory.zloty),
                    textStyle = TextStyle(color = Kolory.tekst, fontSize = 16.sp), modifier = Modifier.fillMaxWidth())
            }
            if (szukaj.isNotEmpty()) Icon(Katalog.wektor("x"), "Wyczyść", tint = Kolory.tekst2, modifier = Modifier.size(18.dp).clickable { szukaj = "" })
        }
        if (szukaj.isNotBlank()) {
            val q = norm(szukaj)
            val wyniki = s.widoki.filter { norm(Katalog.nazwa(it)).contains(q) || norm(it.n).contains(q) }
            Plytka(promien = 16.dp) {
                Column {
                    if (wyniki.isEmpty()) Text("Nic nie znaleziono", color = Kolory.tekst2, modifier = Modifier.padding(20.dp))
                    wyniki.forEachIndexed { i, w ->
                        WierszNarzedzia(w, Katalog.dzial(w.g)?.tytul.orEmpty()) { stan.otworz(w.v, Katalog.nazwa(w)) }
                        if (i < wyniki.lastIndex) HorizontalDivider(Modifier.padding(start = 56.dp), color = Kolory.linia, thickness = 0.5.dp)
                    }
                }
            }
            return@Column
        }
        KartaNaTeraz(stan, doListy)
        Row(horizontalArrangement = Arrangement.spacedBy(13.dp)) {
            WidzetPogody(stan.pogoda, Modifier.weight(1f)) { if (s.widok("pogoda-kasia") != null) stan.otworz("pogoda-kasia", "Prognozy Kasi") }
            val dzis = stan.odslonyDzis
            if (dzis != null) WidzetOdslon(dzis, stan.odslonyWczoraj, stan.wykres, Modifier.weight(1f)) { stan.otworz("analytics", "Analityka") }
            else Widzet(Modifier.weight(1f), doListy) {
                Text("Do zrobienia", color = Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text("${stan.todoRazem}", color = Kolory.tekst, fontSize = 34.sp, fontWeight = FontWeight.SemiBold)
                Text(if (stan.todoRazem == 0) "wszystko gotowe" else "spraw czeka", color = Kolory.tekst2, fontSize = 12.sp)
            }
        }
        Naglowek("Działy")
        val dzialy = Katalog.dzialy.filter { s.widoki(it.id).isNotEmpty() }
        dzialy.chunked(2).forEach { para ->
            Row(horizontalArrangement = Arrangement.spacedBy(13.dp)) {
                para.forEach { d ->
                    Plytka(Modifier.weight(1f).height(60.dp), promien = 16.dp, onClick = { otworzDzial(d.id) }) {
                        Row(Modifier.fillMaxSize().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            IkonaKwadrat(d.ikona, d.kolor)
                            Text(d.nazwa, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                                overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f).padding(start = 10.dp))
                            val n = s.licznik(d.id)
                            if (n > 0) Licznik(n, pilny = d.id == "kontakt")
                            else Icon(Katalog.wektor("chevR"), null, tint = Color.White.copy(alpha = 0.25f), modifier = Modifier.size(18.dp))
                        }
                    }
                }
                if (para.size == 1) Spacer(Modifier.weight(1f))
            }
        }
        Spacer(Modifier.height(12.dp))
    }
}

@Composable
private fun KartaNaTeraz(stan: StartStan, doListy: () -> Unit) {
    val p = stan.naTeraz
    Plytka(Modifier.fillMaxWidth()) {
        if (p == null) {
            Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                IkonaKwadrat("check", Kolory.zielony, 40.dp)
                Column(Modifier.padding(start = 12.dp)) {
                    Text("Wszystko zrobione", color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    Text("Nic nie czeka na Twoją decyzję.", color = Kolory.tekst2, fontSize = 14.sp)
                }
            }
        } else {
            val (sek, z) = p
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("NA TERAZ", color = Kolory.zloty, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 1.sp)
                Row {
                    IkonaKwadrat(Katalog.ikona(z.widok), Katalog.kolor(z.widok), 48.dp)
                    Column(Modifier.padding(start = 12.dp)) {
                        Text(z.tytul, color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(listOf(sek.tytul, z.opis).filter { it.isNotBlank() }.joinToString(" · "), color = Kolory.tekst2, fontSize = 14.sp,
                            maxLines = 2, overflow = TextOverflow.Ellipsis)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Przycisk(if (stan.todoRazem > 1) "Wszystkie (${stan.todoRazem})" else "Lista", Kolory.karta2, Kolory.tekst, Modifier.weight(1f), doListy)
                    Przycisk("Otwórz", Kolory.zloty, Kolory.naZlotym, Modifier.weight(1f)) { stan.otworzGo(z.go, sek.tytul) }
                }
            }
        }
    }
}

@Composable
private fun Widzet(modifier: Modifier, onClick: () -> Unit, tresc: @Composable () -> Unit) {
    Plytka(modifier.heightIn(min = 104.dp), onClick = onClick) {
        Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) { tresc() }
    }
}

@Composable
private fun WidzetPogody(p: Pogoda?, modifier: Modifier, onClick: () -> Unit) {
    Widzet(modifier, onClick) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Leszno", color = Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Icon(Katalog.wektor("cloud"), null, tint = Color(0xFF64D2FF), modifier = Modifier.size(26.dp))
        }
        Text(p?.let { stopnie(it.temp) } ?: "—", color = Kolory.tekst, fontSize = 38.sp, fontWeight = FontWeight.Light)
        Text(when {
            p == null -> "Wczytuję…"
            p.max != null -> "${p.opis} · max ${stopnie(p.max)}"
            else -> p.opis
        }, color = Kolory.tekst2, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun WidzetOdslon(dzis: Int, wczoraj: Int?, wykres: List<Int>, modifier: Modifier, onClick: () -> Unit) {
    Widzet(modifier, onClick) {
        Text("Dziś na tvml.pl", color = Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("%,d".format(java.util.Locale.forLanguageTag("pl-PL"), dzis), color = Kolory.tekst, fontSize = 28.sp,
                fontWeight = FontWeight.SemiBold, maxLines = 1, modifier = Modifier.weight(1f))
            Canvas(Modifier.size(54.dp, 24.dp)) {
                if (wykres.size < 2) return@Canvas
                val mn = wykres.min(); val d = maxOf(1, wykres.max() - mn).toFloat()
                val pkt = wykres.mapIndexed { i, v -> Offset(size.width * i / (wykres.size - 1), size.height * (1 - (v - mn) / d)) }
                pkt.zipWithNext { a, b -> drawLine(Kolory.zielony, a, b, strokeWidth = 2.dp.toPx(), cap = StrokeCap.Round) }
            }
        }
        val zm = if (wczoraj != null && wczoraj > 0) {
            val p = ((dzis - wczoraj) * 100.0 / wczoraj).roundToInt()
            "odsłon · " + if (p >= 0) "+$p%" else "−${-p}%"
        } else "odsłon"
        Text(zm, color = Kolory.zielony, fontSize = 12.sp, maxLines = 1)
    }
}

// MARK: Poddział

@Composable
private fun EkranDzialu(stan: StartStan, s: Sesja, d: Dzial, wstecz: (() -> Unit)? = null) {
    val widoki = s.widoki(d.id)
    val wyr = when (d.id) { "redakcja" -> s.widok("editor"); "wideo" -> s.widok("studio-rolek"); else -> null }
    val narzedzia = widoki.filter { it.v != wyr?.v }
    val moje = widoki.map { it.v }.toSet()
    val zadania = stan.todo.flatMap { sek -> sek.zadania.map { sek to it } }
        .filter { it.second.widok in moje || (d.id == "redakcja" && it.second.widok == "editor") }.take(5)

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        DuzyTytul(d.tytul, wstecz)
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (wyr != null) {
                if (d.id == "wideo") {
                    KartaStudia(wyr.l) { stan.otworz(wyr.v, "Studio") }
                    OstatnieRolki(stan, s.token) { Naglowek("Ostatnie", "Wszystkie") { stan.otworz(wyr.v, "Studio") } }
                } else {
                    Box(Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp)).background(Kolory.zloty)
                        .clickable { stan.otworz(wyr.v, Katalog.nazwa(wyr)) }, contentAlignment = Alignment.Center) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Katalog.wektor(Katalog.ikona(wyr.v)), null, tint = Kolory.naZlotym, modifier = Modifier.size(22.dp))
                            Text("  " + Katalog.nazwa(wyr), color = Kolory.naZlotym, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
            if (zadania.isNotEmpty()) {
                Naglowek("Do zrobienia")
                ListaZadan(stan, zadania)
            }
            if (narzedzia.isNotEmpty()) {
                Naglowek("Narzędzia")
                SiatkaNarzedzi(narzedzia) { stan.otworz(it.v, Katalog.nazwa(it)) }
            }
            Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun SiatkaNarzedzi(lista: List<WidokPanelu>, otworz: (WidokPanelu) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        lista.chunked(2).forEach { para ->
            Row(horizontalArrangement = Arrangement.spacedBy(13.dp)) {
                para.forEach { w ->
                    Plytka(Modifier.weight(1f).height(88.dp), promien = 16.dp, onClick = { otworz(w) }) {
                        Column(Modifier.fillMaxSize().padding(12.dp)) {
                            Row {
                                IkonaKwadrat(Katalog.ikona(w.v), Katalog.kolor(w.v))
                                Spacer(Modifier.weight(1f))
                                if (w.l > 0) Licznik(w.l)
                            }
                            Spacer(Modifier.weight(1f))
                            Text(Katalog.nazwa(w), color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 2,
                                overflow = TextOverflow.Ellipsis, lineHeight = 18.sp)
                        }
                    }
                }
                if (para.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun WierszNarzedzia(w: WidokPanelu, opis: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        IkonaKwadrat(Katalog.ikona(w.v), Katalog.kolor(w.v))
        Column(Modifier.weight(1f).padding(start = 12.dp)) {
            Text(Katalog.nazwa(w), color = Kolory.tekst, fontSize = 16.sp)
            if (opis.isNotEmpty()) Text(opis, color = Kolory.tekst2, fontSize = 12.sp)
        }
        if (w.l > 0) Licznik(w.l)
        Icon(Katalog.wektor("chevR"), null, tint = Color.White.copy(alpha = 0.25f), modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun ListaZadan(stan: StartStan, zadania: List<Pair<SekcjaTodo, Zadanie>>) {
    Plytka(Modifier.fillMaxWidth(), promien = 16.dp) {
        Column {
            zadania.forEachIndexed { i, (sek, z) ->
                Row(Modifier.fillMaxWidth().clickable { stan.otworzGo(z.go, sek.tytul) }.padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    IkonaKwadrat(Katalog.ikona(z.widok), Katalog.kolor(z.widok), 34.dp)
                    Column(Modifier.weight(1f).padding(start = 12.dp)) {
                        Text(z.tytul, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        Text(listOf(sek.tytul, z.opis).filter { it.isNotBlank() }.joinToString(" · "), color = Kolory.tekst2, fontSize = 12.sp,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Icon(Katalog.wektor("chevR"), null, tint = Color.White.copy(alpha = 0.25f), modifier = Modifier.size(18.dp))
                }
                if (i < zadania.lastIndex) HorizontalDivider(Modifier.padding(start = 58.dp), color = Kolory.linia, thickness = 0.5.dp)
            }
        }
    }
}

// MARK: Powiadomienia i Skróty

/** „1 nieprzeczytana uwaga”, „3 nieprzeczytane uwagi”, „5 nieprzeczytanych uwag”. */
internal fun odmiana(n: Int, jeden: String, kilka: String, wiele: String): String {
    val j = n % 10; val d = n % 100
    return "$n " + if (n == 1) jeden else if (j in 2..4 && d !in 12..14) kilka else wiele
}

@Composable
private fun EkranPowiadomien(stan: StartStan) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        DuzyTytul("Powiadomienia", null)
        val zakres = rememberCoroutineScope()
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (stan.bladTodo.isNotEmpty()) Text(stan.bladTodo, color = Kolory.czerwony, fontSize = 15.sp)
            if (stan.schowane.isNotEmpty()) Plytka(Modifier.fillMaxWidth(), promien = 14.dp) {
                Row(Modifier.fillMaxWidth().padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(stan.schowane, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f))
                    Box(Modifier.heightIn(min = 48.dp).clickable { zakres.launch { stan.sprawdzone(null) } }.padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                        Text("Cofnij", color = Kolory.zloty, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            val noweOd = stan.noweOd
            if (noweOd.isNotEmpty()) {
                Naglowek("Wiadomości")
                Plytka(Modifier.fillMaxWidth(), promien = 16.dp) {
                    Column {
                        noweOd.forEachIndexed { i, w ->
                            Row(Modifier.fillMaxWidth().clickable { stan.pokazWiadomosci(w.z) }.padding(horizontal = 12.dp, vertical = 10.dp),
                                verticalAlignment = Alignment.CenterVertically) {
                                IkonaKwadrat("chat", Color(0xFF30D158), 34.dp)
                                Text(w.kto, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f).padding(start = 12.dp))
                                Licznik(w.ile, pilny = true)
                            }
                            if (i < noweOd.lastIndex) HorizontalDivider(Modifier.padding(start = 58.dp), color = Kolory.linia, thickness = 0.5.dp)
                        }
                    }
                }
            }
            if (stan.dzUwagi > 0) {
                Naglowek("Uwagi dla redakcji")
                Plytka(Modifier.fillMaxWidth(), promien = 16.dp, onClick = { stan.otworz("dashboard", "Pulpit") }) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        IkonaKwadrat("msg", Color(0xFFFF453A), 34.dp)
                        Column(Modifier.weight(1f).padding(start = 12.dp)) {
                            Text(odmiana(stan.dzUwagi, "nieprzeczytana uwaga", "nieprzeczytane uwagi", "nieprzeczytanych uwag"), color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                            Text(if (stan.dzUwagiWazne > 0) "w tym ważne: ${stan.dzUwagiWazne} · na Pulpicie" else "na Pulpicie", color = Kolory.tekst2, fontSize = 12.sp)
                        }
                        Licznik(stan.dzUwagi, pilny = stan.dzUwagiWazne > 0)
                    }
                }
            }
            if (stan.todo.isEmpty() && noweOd.isEmpty() && stan.dzUwagi == 0) {
                Column(Modifier.fillMaxWidth().padding(top = 80.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    IkonaKwadrat("check", Kolory.zielony, 48.dp)
                    Text("Wszystko zrobione", color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 12.dp))
                    Text("Gdy coś będzie czekało na Ciebie, pojawi się tutaj.", color = Kolory.tekst2, fontSize = 14.sp)
                }
            }
            stan.todo.forEach { sek ->
                Naglowek(sek.tytul + if (sek.ile > sek.zadania.size) " (${sek.ile})" else "")
                ListaZadan(stan, sek.zadania.map { sek to it })
                Plytka(Modifier.fillMaxWidth(), promien = 14.dp, onClick = { zakres.launch { stan.sprawdzone(sek) } }) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        Icon(Katalog.wektor("check"), null, tint = Kolory.tekst, modifier = Modifier.size(18.dp))
                        Text(if (stan.zapisTodo == sek.id) "Zapisuję…" else "Sprawdzone wszystkie", color = Kolory.tekst, fontSize = 16.sp,
                            fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp))
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun EkranSkrotow(stan: StartStan, s: Sesja, edytuj: () -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Row(Modifier.fillMaxWidth().padding(end = 16.dp, top = 12.dp), horizontalArrangement = Arrangement.End) {
            Text("Edytuj", color = Kolory.zloty, fontSize = 17.sp, modifier = Modifier.clickable(onClick = edytuj))
        }
        DuzyTytul("Skróty", null)
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            val lista = stan.skroty.mapNotNull { s.widok(it) }
            if (lista.isEmpty()) Text("Dodaj narzędzia, których używasz najczęściej — stukniesz je tu jednym palcem.", color = Kolory.tekst2, fontSize = 15.sp)
            SiatkaNarzedzi(lista) { stan.otworz(it.v, Katalog.nazwa(it)) }
        }
    }
}

@Composable
private fun EdycjaSkrotow(stan: StartStan, s: Sesja, gotowe: () -> Unit) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Edytuj skróty", color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Text("Gotowe", color = Kolory.zloty, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.clickable(onClick = gotowe))
        }
        @Composable
        fun Sekcja(tytul: String, lista: List<WidokPanelu>, wlaczone: Boolean) {
            if (lista.isEmpty()) return
            Text(tytul.uppercase(), color = Kolory.tekst2, fontSize = 12.sp, modifier = Modifier.padding(start = 32.dp, top = 18.dp, bottom = 6.dp))
            Plytka(Modifier.fillMaxWidth().padding(horizontal = 16.dp), promien = 12.dp) {
                Column {
                    lista.forEachIndexed { i, w ->
                        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(26.dp).clip(CircleShape).background(if (wlaczone) Kolory.czerwony else Kolory.zielony)
                                .clickable { stan.przelaczSkrot(w.v) }, contentAlignment = Alignment.Center) {
                                Icon(Katalog.wektor(if (wlaczone) "minus" else "plus"), if (wlaczone) "Usuń" else "Dodaj", tint = Color.White, modifier = Modifier.size(16.dp))
                            }
                            Spacer(Modifier.size(12.dp))
                            IkonaKwadrat(Katalog.ikona(w.v), Katalog.kolor(w.v), 28.dp)
                            Text(Katalog.nazwa(w), color = Kolory.tekst, fontSize = 16.sp, modifier = Modifier.weight(1f).padding(start = 12.dp))
                            if (wlaczone) {
                                if (i > 0) Icon(Katalog.wektor("chevL"), "Wyżej", tint = Kolory.tekst2,
                                    modifier = Modifier.size(28.dp).padding(4.dp).clickable { stan.przesunSkrot(w.v, -1) })
                                if (i < lista.lastIndex) Icon(Katalog.wektor("chevR"), "Niżej", tint = Kolory.tekst2,
                                    modifier = Modifier.size(28.dp).padding(4.dp).clickable { stan.przesunSkrot(w.v, 1) })
                            }
                        }
                        if (i < lista.lastIndex) HorizontalDivider(Modifier.padding(start = 50.dp), color = Kolory.linia, thickness = 0.5.dp)
                    }
                }
            }
        }
        Sekcja("Twoje skróty", stan.skroty.mapNotNull { s.widok(it) }, true)
        Katalog.dzialy.forEach { d -> Sekcja(d.tytul, s.widoki(d.id).filter { it.v !in stan.skroty }, false) }
        Spacer(Modifier.height(24.dp))
    }
}

/** Pasek nad panelem otwartym z natywnego startu: „‹ Panel” wraca do kafli. */
@Composable
fun PasekPanelu(tytul: String, zglos: () -> Unit, wroc: () -> Unit) {
    Box(Modifier.fillMaxWidth().height(48.dp).background(Color.Black)) {
        Row(Modifier.align(Alignment.CenterStart).padding(start = 6.dp).clickable(onClick = wroc).padding(6.dp),
            verticalAlignment = Alignment.CenterVertically) {
            Icon(Katalog.wektor("chevL"), "Wróć do startu", tint = Kolory.zloty, modifier = Modifier.size(24.dp))
            Text("Panel", color = Kolory.zloty, fontSize = 17.sp)
        }
        Text(tytul, color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.Center).padding(horizontal = 96.dp))
        Box(Modifier.align(Alignment.CenterEnd)) { IkonaZglos(zglos) }
    }
}
