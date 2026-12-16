package pl.tvml.panel.start

import android.graphics.Bitmap
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import pl.tvml.panel.R
import pl.tvml.panel.rolki.RolkiApi
import pl.tvml.panel.rolki.klatka

// „Wideo i social” według projektu z Figmy (37:3, zatwierdzony 16.12.2026), jak WideoSocial.swift: karta Studia
// ze zdjęciem kamery i dwie ostatnie rolki. „Na żywo” jest w środku Studia, nie powielamy go na tej karcie.

@Composable
internal fun KartaStudia(licznik: Int, otworz: () -> Unit) {
    val ksztalt = RoundedCornerShape(24.dp)
    Box(Modifier.fillMaxWidth().heightIn(min = 204.dp).clip(ksztalt).background(Color.Black).clickable(onClick = otworz)) {
        Image(painterResource(R.drawable.studio_kamera), null, Modifier.matchParentSize(), alignment = Alignment.CenterEnd, contentScale = ContentScale.Crop)
        Box(Modifier.matchParentSize().background(Brush.horizontalGradient(0f to Color.Black.copy(alpha = 0.72f), 0.62f to Color.Transparent))
            .border(1.dp, Color.White.copy(alpha = 0.14f), ksztalt))
        Column(Modifier.padding(20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Studio", color = Color.White, fontSize = 34.sp, fontWeight = FontWeight.Bold)
                if (licznik > 0) Licznik(licznik)
            }
            Text("Rolki, filmy\ni transmisje na żywo", color = Color.White.copy(alpha = 0.78f), fontSize = 15.sp, lineHeight = 20.sp,
                modifier = Modifier.padding(top = 4.dp, bottom = 26.dp))
            Row(Modifier.heightIn(min = 38.dp).background(Kolory.zloty, CircleShape).padding(start = 18.dp, end = 12.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Otwórz", color = Kolory.naZlotym, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Icon(Katalog.wektor("chevR"), null, tint = Kolory.naZlotym, modifier = Modifier.size(18.dp))
            }
        }
    }
}

private class RolkaSkrot(j: JSONObject) {
    val id: String = j.optString("id")
    val tytul: String = j.optString("tytul").ifBlank { "Bez tytułu" }
    val stan: String = j.optString("stan")
    val zmieniono: String = j.optString("zmieniono")
    val dlugosc = j.optDouble("dlugosc", 0.0).let { if (it.isNaN()) 0 else it.toInt() }
    val film = j.optString("format") == "16x9"
    private val podglad = j.optJSONObject("podglad")
    private val typ = podglad?.optString("typ").orEmpty()
    private val plakat = j.optString("plakat")
    val obrazek = pelny(plakat.ifEmpty { if (typ == "obraz") podglad?.optString("src").orEmpty() else "" })
    val wideo = if (plakat.isEmpty() && typ == "wideo") pelny(podglad?.optString("src").orEmpty()) else null
    val t = podglad?.optDouble("t", 0.1)?.takeIf { !it.isNaN() } ?: 0.1
    val skladaSie get() = stan == "kolejka" || stan == "render"

    private fun pelny(s: String): String? = when {
        s.isEmpty() -> null
        s.startsWith("http") -> s
        else -> "https://tvml.pl/" + s.trimStart('/')
    }
}

private val klatkiRolek = HashMap<String, Bitmap>()

/** Przykładowe rolki do zrzutów z emulatora; ustawia je tylko PodgladActivity z wersji debug. */
internal var podgladRolek: JSONArray? = null

/** Dwie ostatnio zmieniane rolki; stuknięcie otwiera od razu edytor. Pusta lista nie zajmuje miejsca na ekranie. */
@Composable
internal fun OstatnieRolki(stan: StartStan, token: String, naglowek: @Composable () -> Unit) {
    var rolki by remember(token) { mutableStateOf<List<RolkaSkrot>>(emptyList()) }
    var blad by remember { mutableStateOf(false) }
    val postep = remember { mutableStateMapOf<String, Int>() }

    // Wczytuje listę, a gdy któraś rolka się składa — co 6 s odświeża jej postęp aż do końca. Pod otwartym panelem nie pyta.
    LaunchedEffect(token, stan.otwarty, stan.rolkiWersja) {
        if (stan.otwarty != null) return@LaunchedEffect
        val api = RolkiApi(token)
        while (true) {
            try {
                val l = podgladRolek ?: api.wyslij(JSONObject().put("op", "list")).optJSONArray("rolki")
                rolki = (0 until (l?.length() ?: 0)).mapNotNull { l?.optJSONObject(it) }.map(::RolkaSkrot)
                    .sortedByDescending { it.zmieniono }.take(2)
                blad = false
            } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = true; break }
            val wToku = rolki.filter { it.skladaSie }
            if (wToku.isEmpty()) break
            for (r in wToku) {
                try {
                    val j = api.wyslij(JSONObject().put("op", "stan").put("id", r.id))
                    (j.optJSONObject("rolka") ?: j).optInt("postep", -1).takeIf { it >= 0 }?.let { postep[r.id] = it.coerceAtMost(100) }
                } catch (e: CancellationException) { throw e } catch (_: Exception) { }
            }
            delay(6_000)
        }
    }

    if (rolki.isNotEmpty()) {
        naglowek()
        Row(horizontalArrangement = Arrangement.spacedBy(13.dp)) {
            rolki.forEach { r -> KafelRolki(r, postep[r.id], Modifier.weight(1f)) { stan.otworzRolke(r.id) } }
            if (rolki.size == 1) Spacer(Modifier.weight(1f))
        }
    } else if (blad) {
        Text("Nie udało się pobrać ostatnich rolek.", color = Kolory.tekst2, fontSize = 13.sp, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun KafelRolki(r: RolkaSkrot, postep: Int?, modifier: Modifier, otworz: () -> Unit) {
    val (tekst, kolor, pasek) = when {
        r.skladaSie -> Triple(if (postep != null) "Składa się $postep%" else "Czeka na złożenie", Kolory.zloty, (postep ?: 0) / 100f)
        r.stan == "gotowa" -> Triple("Gotowy film", Kolory.zielony, 1f)
        r.stan == "blad" -> Triple("Błąd składania", Kolory.czerwony, 1f)
        else -> Triple("Robocza", Kolory.tekst2, 0f)
    }
    Column(modifier.clip(RoundedCornerShape(16.dp)).background(Kolory.karta).clickable(onClick = otworz)) {
        Box(Modifier.fillMaxWidth().height(104.dp).background(Kolory.karta2), contentAlignment = Alignment.Center) {
            Icon(Katalog.wektor("video"), null, tint = Kolory.tekst2, modifier = Modifier.size(28.dp))
            if (r.obrazek != null) {
                AsyncImage(model = r.obrazek, contentDescription = null, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else if (r.wideo != null) {
                val klucz = r.wideo + "#" + r.t
                var bmp by remember(klucz) { mutableStateOf(klatkiRolek[klucz]) }
                LaunchedEffect(klucz) {
                    if (bmp == null) bmp = withContext(Dispatchers.IO) { klatka(r.wideo, r.t, 640f) }?.also { klatkiRolek[klucz] = it }
                }
                bmp?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
            }
            if (r.dlugosc > 0) {
                Text("%d:%02d".format(r.dlugosc / 60, r.dlugosc % 60), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.align(Alignment.BottomEnd).padding(8.dp).background(Color.Black.copy(alpha = 0.62f), RoundedCornerShape(7.dp))
                        .padding(horizontal = 9.dp, vertical = 2.dp))
            }
        }
        Column(Modifier.padding(12.dp)) {
            Text(r.tytul, color = Kolory.tekst, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(if (r.film) "Film" else "Rolka", color = Kolory.tekst2, fontSize = 12.sp)
            Box(Modifier.padding(top = 8.dp, bottom = 4.dp).fillMaxWidth().height(4.dp).clip(CircleShape).background(Kolory.karta2)) {
                if (pasek > 0f) Box(Modifier.fillMaxWidth(pasek).height(4.dp).background(kolor, CircleShape))
            }
            Text(tekst, color = if (r.skladaSie) Kolory.tekst2 else kolor, fontSize = 11.sp, fontWeight = FontWeight.Medium, maxLines = 1)
        }
    }
}
