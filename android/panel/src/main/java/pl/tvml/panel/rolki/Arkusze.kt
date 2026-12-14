// Natywne Studio Rolek (Android) — arkusze z kaflami: filtr (podgląd na klatce klipu), przejście (od razu pokazane
// w podglądzie) i „Rolka z AI” (op ai_montaz, jak w panelu i na iPhonie).
package pl.tvml.panel.rolki

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val ZlotyA = Color(0xFFF5A623)

/** Kafelki wyboru jednej opcji. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Kafelki(opcje: List<Pair<String, String>>, wybrana: String, wybierz: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        opcje.forEach { (id, nazwa) ->
            val tak = id == wybrana
            Text(nazwa, Modifier.clip(RoundedCornerShape(10.dp)).background(if (tak) ZlotyA else Color.White.copy(alpha = 0.08f))
                .clickable { wybierz(id) }.padding(horizontal = 14.dp, vertical = 10.dp),
                color = if (tak) Color.Black else Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 1)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ArkuszFiltra(s: EdytorStan, i: Int) {
    val k = s.projekt.klipy.getOrNull(i) ?: return
    val md = s.media[k.m]
    val src = md?.let { s.zrodlo(it) }
    var klatkaKlipu by remember { mutableStateOf<Bitmap?>(null) }
    if (md != null && src != null && md.typ != "obraz") {
        LaunchedEffect(md.id, k.od) {
            val klucz = "${md.id}@${k.od}"
            klatkaKlipu = pamiecMiniatur[klucz] ?: withContext(Dispatchers.IO) { klatka(src, k.od) }.also { pamiecMiniatur[klucz] = it }
        }
    }
    Column(Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState())) {
        Text("Filtr", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Spacer(Modifier.height(12.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Filtry.filtry.forEach { f ->
                val tak = k.filtr == f.id
                val cf = remember(f.id) { Filtry.tablica(f.id)?.let { ColorFilter.colorMatrix(ColorMatrix(it)) } }
                Column(Modifier.width(80.dp).clickable { s.zmienKlip(i) { it.copy(filtr = f.id) } }, horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.size(80.dp).clip(RoundedCornerShape(10.dp)).background(Color(0xFF262626))
                        .border(3.dp, if (tak) ZlotyA else Color.Transparent, RoundedCornerShape(10.dp))) {
                        if (md?.typ == "obraz") AsyncImage(src, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, colorFilter = cf)
                        else klatkaKlipu?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, colorFilter = cf) }
                    }
                    Text(f.nazwa, color = Color.White, fontSize = 12.sp, fontWeight = if (tak) FontWeight.Bold else FontWeight.Normal,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        Spacer(Modifier.height(14.dp))
        OutlinedButton({
            val f = k.filtr
            s.zmien { p -> p.copy(klipy = p.klipy.map { it.copy(filtr = f) }) }
            s.pokaz("Filtr „${Filtry.nazwaFiltra(f)}” na wszystkich klipach.")
        }) { Text("Ten filtr na wszystkie klipy") }
    }
}

@Composable
fun ArkuszPrzejscia(s: EdytorStan, i: Int) {
    val k = s.projekt.klipy.getOrNull(i) ?: return
    Column(Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState())) {
        Text("Przejście", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("Między klipem ${i + 1} a ${i + 2}. Stuknij, a zobaczysz je od razu w podglądzie.", color = Color.Gray, fontSize = 13.sp)
        Spacer(Modifier.height(12.dp))
        Kafelki(Filtry.przejscia, k.przejscie) { v ->
            s.zmienKlip(i) { it.copy(przejscie = v) }
            if (v != "brak") s.pokazPrzejscie(i)
        }
        Spacer(Modifier.height(14.dp))
        OutlinedButton({
            val v = k.przejscie
            s.zmien { p -> p.copy(klipy = p.klipy.mapIndexed { j, kk -> if (j < p.klipy.size - 1) kk.copy(przejscie = v) else kk }) }
            s.pokaz("„${Filtry.nazwaPrzejscia(v)}” między wszystkimi klipami.")
        }) { Text("To przejście między wszystkimi klipami") }
    }
}

private val STYLE_AI = listOf("auto" to "Sam dobierz", "na-sygnale" to "Na sygnale", "sport" to "Sport", "pogoda" to "Pogoda",
    "kultura" to "Kultura", "wydarzenie" to "Wydarzenie")

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MontazAI(s: EdytorStan, zamknij: () -> Unit) {
    val nagrania = s.media.values.filter { it.typ != "audio" }.sortedBy { it.id }
    val wybrane = remember { mutableStateListOf<String>().apply { addAll(nagrania.filter { it.gotowy }.map { it.id }) } }
    var opis by remember { mutableStateOf("") }
    var styl by remember { mutableStateOf("auto") }
    var dl by remember { mutableStateOf("30") }
    var ujecia by remember { mutableStateOf(true) }
    var tytul by remember { mutableStateOf(true) }
    var muzyka by remember { mutableStateOf(true) }
    var post by remember { mutableStateOf(true) }
    var trwa by remember { mutableStateOf(false) }
    var etap by remember { mutableStateOf("") }
    val zakres = rememberCoroutineScope()
    Column(Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState())) {
        Text("Rolka z AI", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("Wybierz nagrania i napisz jednym zdaniem, o czym jest rolka. AI obejrzy nagrania, wybierze najlepsze ujęcia, ułoży je, doda napisy i planszę. Potem wszystko poprawisz.",
            color = Color.Gray, fontSize = 13.sp)
        Spacer(Modifier.height(12.dp))
        Text("1. Nagrania (${wybrane.size} z ${nagrania.size})", color = Color.White, fontWeight = FontWeight.Bold)
        if (nagrania.isEmpty()) Text("Najpierw dodaj nagrania do rolki (przycisk „Dodaj”).", color = Color.Gray, fontSize = 13.sp)
        Spacer(Modifier.height(8.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            nagrania.forEach { m ->
                val tak = m.id in wybrane
                val src = s.zrodlo(m)
                var kl by remember(m.id) { mutableStateOf(pamiecMiniatur["${m.id}@0.0"]) }
                if (m.typ != "obraz" && src != null) LaunchedEffect(m.id) {
                    if (kl == null) kl = withContext(Dispatchers.IO) { klatka(src, 0.0) }.also { pamiecMiniatur["${m.id}@0.0"] = it }
                }
                Box(Modifier.size(76.dp, 100.dp).clip(RoundedCornerShape(8.dp)).background(Color(0xFF262626))
                    .border(2.dp, if (tak) ZlotyA else Color.Transparent, RoundedCornerShape(8.dp))
                    .clickable(enabled = m.gotowy) { if (tak) wybrane.remove(m.id) else wybrane.add(m.id) }) {
                    if (m.typ == "obraz") AsyncImage(src, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    else kl?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
                    if (!m.gotowy) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.6f)))
                    Text(if (tak) "✓" else "", Modifier.align(Alignment.TopEnd).padding(4.dp).size(22.dp).clip(RoundedCornerShape(11.dp))
                        .background(if (tak) ZlotyA else Color.Black.copy(alpha = 0.4f)), color = Color.Black, fontWeight = FontWeight.Black,
                        fontSize = 13.sp, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    Text(if (m.typ == "obraz") "Zdjęcie" else "%.0f s".format(m.dlugosc), Modifier.align(Alignment.BottomStart).padding(4.dp)
                        .background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(4.dp)).padding(horizontal = 3.dp),
                        color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
        Spacer(Modifier.height(14.dp))
        Text("2. O czym jest rolka?", color = Color.White, fontWeight = FontWeight.Bold)
        OutlinedTextField(opis, { opis = it.take(600) }, Modifier.fillMaxWidth(), minLines = 2, maxLines = 6,
            placeholder = { Text("np. Pożar stodoły w Wilkowicach, gasiło 6 zastępów straży, nikt nie ucierpiał") })
        Text("AI pisze napisy tylko z Twojego opisu i z tego, co widać — nie zmyśla nazwisk ani liczb.", color = Color.Gray, fontSize = 12.sp)
        Spacer(Modifier.height(14.dp))
        Text("3. Styl", color = Color.White, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(6.dp))
        Kafelki(STYLE_AI, styl) { styl = it }
        Spacer(Modifier.height(14.dp))
        Text("Długość", color = Color.White, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(6.dp))
        Kafelki(listOf("15", "30", "45", "60").map { it to "$it s" }, dl) { dl = it }
        Spacer(Modifier.height(14.dp))
        Text("AI ma też", color = Color.White, fontWeight = FontWeight.Bold)
        Przelacznik("Wybrać najlepsze ujęcia", ujecia) { ujecia = it }
        Przelacznik("Dodać planszę tytułową", tytul) { tytul = it }
        Przelacznik("Podłożyć muzykę", muzyka) { muzyka = it }
        Przelacznik("Napisać tekst posta FB/IG", post) { post = it }
        if (s.projekt.klipy.isNotEmpty()) Text("Ułożona rolka zastąpi obecną oś czasu (możesz to cofnąć przyciskiem ↶).", color = Color.Gray, fontSize = 12.sp)
        Spacer(Modifier.height(12.dp))
        Button({
            trwa = true
            zakres.launch {
                val ok = s.montazAI(wybrane.toList(), opis, styl, dl.toInt(),
                    mapOf("ujecia" to ujecia, "tytul" to tytul, "muzyka" to muzyka, "post" to post)) { etap = it }
                trwa = false
                if (ok) zamknij()
            }
        }, Modifier.fillMaxWidth().height(52.dp), enabled = !trwa && wybrane.isNotEmpty(),
            colors = ButtonDefaults.buttonColors(containerColor = Color(0xFFBF5AF2), contentColor = Color.White)) {
            if (trwa) { CircularProgressIndicator(Modifier.size(18.dp), color = Color.White, strokeWidth = 2.dp); Spacer(Modifier.width(10.dp)) }
            Text(if (trwa) etap else "✨ Zrób rolkę", fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun Przelacznik(t: String, v: Boolean, z: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { z(!v) }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(t, Modifier.weight(1f), color = Color.White)
        Switch(v, z)
    }
}

/** „Szablony i plansze” jak w panelu: kolory szablonu, ramka, logo, plansza tytułowa i końcowa (składa je serwer). */
private val SZABLONY = listOf(
    Triple("tvml", "TVML", "#d4af37" to "#0b1124"), Triple("na-sygnale", "Na sygnale", "#e11d2e" to "#120708"),
    Triple("sport", "Sport", "#22c55e" to "#06170d"), Triple("pogoda", "Pogoda", "#38bdf8" to "#071a2b"),
    Triple("kultura", "Kultura", "#a78bfa" to "#140d27"), Triple("czysty", "Czysty", "#ffffff" to "#000000"),
)
private val RAMKI = listOf(
    "brak" to "Bez ramki", "biala" to "Biała", "czarna" to "Czarna", "kolor" to "W kolorze szablonu",
    "polaroid" to "Polaroid", "kino" to "Kinowe pasy", "okno" to "Okno na rozmytym tle", "tvml" to "TVML z paskiem",
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ArkuszSzablonow(s: EdytorStan) {
    val p = s.projekt
    var tytul by remember { mutableStateOf(p.intro.optString("tytul")) }
    var pod by remember { mutableStateOf(p.intro.optString("pod")) }
    var koniec by remember { mutableStateOf(p.koniecTekst) }
    fun intro(k: String, v: Any) = s.zmien("intro.$k") { it.copy(intro = org.json.JSONObject(it.intro.toString()).put(k, v)) }
    Column(Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState())) {
        Text("Szablony i plansze", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp)
        Text("Szablon (kolory napisów, belek i planszy)", Modifier.padding(top = 12.dp, bottom = 6.dp), color = Color.Gray)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SZABLONY.forEach { (id, nazwa, k) ->
                val tak = p.szablon == id
                Column(Modifier.width(100.dp).clip(RoundedCornerShape(12.dp))
                    .background(if (tak) ZlotyA.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.05f))
                    .border(2.dp, if (tak) ZlotyA else Color.Transparent, RoundedCornerShape(12.dp))
                    .clickable { s.zmien { it.copy(szablon = id) } }.padding(6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.fillMaxWidth().height(44.dp).clip(RoundedCornerShape(8.dp)).background(kolor(k.second)),
                        contentAlignment = Alignment.Center) { Text("Aa", color = kolor(k.first), fontWeight = FontWeight.Black, fontSize = 18.sp) }
                    Text(nazwa, color = Color.White, fontSize = 12.sp, fontWeight = if (tak) FontWeight.Bold else FontWeight.Normal, maxLines = 1)
                }
            }
        }
        Text("Ramka rolki", Modifier.padding(top = 14.dp, bottom = 6.dp), color = Color.Gray)
        Kafelki(RAMKI, p.ramka) { v -> s.zmien { it.copy(ramka = v) } }
        Spacer(Modifier.height(10.dp))
        Przelacznik("Logo TVML w rogu (białe)", p.logo) { v -> s.zmien { it.copy(logo = v) } }
        Text("Plansza tytułowa (pierwsze 3 s)", Modifier.padding(top = 14.dp), color = Color.Gray)
        Przelacznik("Pokaż", p.intro.optBoolean("on")) { v -> intro("on", v) }
        OutlinedTextField(tytul, { tytul = it.take(90); intro("tytul", tytul) }, Modifier.fillMaxWidth(), label = { Text("Tytuł") }, singleLine = true)
        OutlinedTextField(pod, { pod = it.take(90); intro("pod", pod) }, Modifier.fillMaxWidth(), label = { Text("Podtytuł (np. miejsce i dzień)") }, singleLine = true)
        Text("Plansza końcowa z logo (2,5 s)", Modifier.padding(top = 14.dp), color = Color.Gray)
        Przelacznik("Pokaż", p.koniecOn) { v -> s.zmien { it.copy(koniecOn = v) } }
        OutlinedTextField(koniec, { koniec = it.take(60); s.zmien("koniec.tekst") { pr -> pr.copy(koniecTekst = koniec) } },
            Modifier.fillMaxWidth(), label = { Text("Napis") }, singleLine = true)
        Text("Szablon, ramkę i plansze składa serwer — zobaczysz je w gotowym filmie.", Modifier.padding(top = 10.dp), color = Color.Gray, fontSize = 12.sp)
    }
}
