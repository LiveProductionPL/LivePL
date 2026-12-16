package pl.tvml.panel.start

import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale

// Artykuły natywnie (Karol 16.12.2026), jak EkranArtykulow.swift: te same zapytania co zakładka Artykuły w panelu.
// user-posts (lista i „Usunięte”), post-detail DELETE (kosz na 30 dni), post-restore. Uprawnienia sprawdza serwer.
// Pisanie i publikacja na razie w edytorze panelu, który otwiera się po stuknięciu artykułu.

internal class Artykul(j: JSONObject) {
    val id = j.optInt("id")
    val tytul = j.optString("title").trim().ifEmpty { "Bez tytułu" }
    val status = j.optString("status", "draft")
    private val kategoria = j.optJSONArray("categories")?.optString(0).orEmpty()
    private val autor = j.optString("author")
    val obraz = j.optString("featured_image").let { if (it.startsWith("https://")) it else if (it.startsWith("/")) "https://tvml.pl$it" else null }
    val adres = j.optString("link")
    val odslony = j.optInt("views")
    val usunal = j.optString("deleted_by")
    val opis = listOf(kategoria, autor, data(j.optString("date"))).filter { it.isNotBlank() }.joinToString(" · ")
    val doSzukania = norm("$tytul $kategoria $autor")
    val stan: Pair<String, Color> = when (status) {
        "publish" -> "Opublikowany" to Kolory.zielony
        "pending" -> "Do akceptacji" to Kolory.zloty
        "ready" -> "Gotowy" to Kolory.zloty
        "future" -> "Zaplanowany" to Color(0xFF64D2FF)
        "private" -> "Prywatny" to Kolory.tekst2
        "trash" -> "Usunięty" to Kolory.czerwony
        else -> "Szkic" to Kolory.tekst2
    }

    // Serwer podaje czas polski i tak go pokazujemy, bez przeliczania stref.
    private fun data(s: String): String = runCatching {
        SimpleDateFormat("d MMM yyyy, HH:mm", Locale("pl", "PL")).format(SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).parse(s)!!)
    }.getOrDefault("")
}

internal enum class FiltrArtykulow(val nazwa: String) { WSZYSTKIE("Wszystkie"), SZKICE("Szkice"), NA_STRONIE("Na stronie"), USUNIETE("Usunięte") }

private class Odmowa(val kod: Int, tresc: String) : Exception(tresc)

/** Przykładowe wpisy do zrzutów (PodgladActivity, tylko debug). */
internal var podgladArtykulow: JSONObject? = null

/** Żyje w StartStan, więc po powrocie z edytora lista jest w tym samym miejscu. */
internal class ArtykulyStan {
    var lista by mutableStateOf<List<Artykul>>(emptyList())
    var kosz by mutableStateOf<List<Artykul>>(emptyList())
    var filtr by mutableStateOf(FiltrArtykulow.WSZYSTKIE)
    var szukaj by mutableStateOf("")
    var laduje by mutableStateOf(false)
    var wczytane by mutableStateOf(false)
    var blad by mutableStateOf("")
    var usuniety by mutableStateOf<Artykul?>(null)
    private var limit by mutableIntStateOf(60)
    private var tylkoMoje = false
    private var numer = 0
    private var zajety = false

    val moznaStarsze get() = limit < WSZYSTKICH && lista.size >= limit
    val widoczne: List<Artykul> get() {
        val z = when (filtr) {
            FiltrArtykulow.WSZYSTKIE -> lista
            FiltrArtykulow.SZKICE -> lista.filter { it.status != "publish" }
            FiltrArtykulow.NA_STRONIE -> lista.filter { it.status == "publish" }
            FiltrArtykulow.USUNIETE -> kosz
        }
        val q = norm(szukaj)
        return if (q.isEmpty()) z else z.filter { q in it.doSzukania }
    }

    private suspend fun zapytaj(q: String, s: Sesja, metoda: String = "GET"): JSONObject = withContext(Dispatchers.IO) {
        val c = URL("https://tvml.pl/tvml-db.php?action=$q").openConnection() as HttpURLConnection
        c.requestMethod = metoda
        c.connectTimeout = 15000
        c.readTimeout = 40000
        c.setRequestProperty("Accept", "application/json")
        c.setRequestProperty("X-TVML-Auth", s.token)
        c.setRequestProperty("X-TVML-User-ID", s.id)
        try {
            if (metoda == "POST") { c.doOutput = true; c.outputStream.use { } }
            val kod = c.responseCode
            val t = (if (kod in 200..299) c.inputStream else c.errorStream)?.bufferedReader()?.readText().orEmpty()
            val j = runCatching { JSONObject(t) }.getOrNull()
            if (kod !in 200..299 || j == null || !j.optBoolean("success", true))
                throw Odmowa(kod, j?.optString("message").orEmpty().ifEmpty { "Panel nie odpowiada. Spróbuj za chwilę." })
            j
        } finally { c.disconnect() }
    }

    private suspend fun wpisy(q: String, s: Sesja): List<Artykul> {
        val j = podgladArtykulow ?: zapytaj(q, s)
        return withContext(Dispatchers.Default) {
            val p = j.optJSONArray("posts") ?: return@withContext emptyList()
            List(p.length()) { Artykul(p.getJSONObject(it)) }.filter { it.id > 0 }
        }
    }

    suspend fun wczytaj(s: Sesja) {
        val moj = ++numer
        laduje = true
        try {
            if (filtr == FiltrArtykulow.USUNIETE) {
                val n = wpisy("user-posts&status=trash", s)
                if (moj == numer) kosz = n
            } else {
                val n = try { wpisy("user-posts&limit=$limit" + if (tylkoMoje) "" else "&all_users=1", s) } catch (e: Odmowa) {
                    if (e.kod != 403 || tylkoMoje) throw e
                    tylkoMoje = true // redaktor widzi swoje artykuły, administrator wszystkie
                    wpisy("user-posts&limit=$limit", s)
                }
                if (moj == numer) lista = n
            }
            if (moj == numer) blad = ""
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            if (moj == numer) blad = if (e is Odmowa) e.message.orEmpty() else "Brak połączenia. Sprawdź internet i spróbuj jeszcze raz."
        } finally {
            if (moj == numer) { laduje = false; wczytane = true }
        }
    }

    /** Szukanie i „Pokaż starsze” biorą wszystkie artykuły, nie tylko 60 najnowszych. */
    suspend fun wszystkie(s: Sesja) {
        if (limit >= WSZYSTKICH) return
        limit = WSZYSTKICH
        wczytaj(s)
    }

    suspend fun usun(a: Artykul, s: Sesja) = zmien(s) { zapytaj("post-detail&id=${a.id}", s, "DELETE"); usuniety = a }
    suspend fun przywroc(a: Artykul, s: Sesja, cofnij: Boolean) =
        zmien(s) { zapytaj("post-restore&id=${a.id}" + if (cofnij) "&undo=1" else "", s, "POST"); usuniety = null }

    private suspend fun zmien(s: Sesja, co: suspend () -> Unit) {
        if (zajety) return
        zajety = true
        try { co() } catch (e: CancellationException) { throw e } catch (e: Exception) {
            blad = if (e is Odmowa) e.message.orEmpty() else "Brak połączenia. Nic nie zostało zmienione."
            return
        } finally { zajety = false }
        wczytaj(s)
    }

    private companion object { const val WSZYSTKICH = 2500 }
}

@Composable
internal fun EkranArtykulow(stan: StartStan, s: Sesja, wstecz: () -> Unit) {
    val m = stan.artykulyStan
    val zakres = rememberCoroutineScope()
    var doUsuniecia by remember { mutableStateOf<Artykul?>(null) }
    LaunchedEffect(m.filtr, s.token, stan.otwarty == null) { if (stan.otwarty == null) m.wczytaj(s) }
    LaunchedEffect(m.szukaj.length > 1) { if (m.szukaj.length > 1 && m.filtr != FiltrArtykulow.USUNIETE) m.wszystkie(s) }

    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { DuzyTytul("Artykuły", wstecz) }
            s.widok("editor")?.let { e ->
                Box(Modifier.size(56.dp).clickable { stan.otworz("editor", Katalog.nazwa(e)) }, contentAlignment = Alignment.Center) {
                    Icon(Katalog.wektor("pencil"), "Nowy artykuł", tint = Kolory.zloty, modifier = Modifier.size(24.dp))
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp).height(44.dp).clip(RoundedCornerShape(11.dp)).background(Kolory.karta)
            .padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Katalog.wektor("search"), null, tint = Kolory.tekst2, modifier = Modifier.size(20.dp))
            Box(Modifier.weight(1f).padding(horizontal = 8.dp)) {
                if (m.szukaj.isEmpty()) Text("Tytuł, kategoria albo autor", color = Kolory.tekst2, fontSize = 16.sp)
                BasicTextField(m.szukaj, { m.szukaj = it }, Modifier.fillMaxWidth(), singleLine = true,
                    textStyle = TextStyle(color = Kolory.tekst, fontSize = 16.sp), cursorBrush = SolidColor(Kolory.zloty))
            }
            if (m.szukaj.isNotEmpty()) Box(Modifier.size(44.dp).clickable { m.szukaj = "" }, contentAlignment = Alignment.Center) {
                Icon(Katalog.wektor("x"), "Wyczyść", tint = Kolory.tekst2, modifier = Modifier.size(18.dp))
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).clip(RoundedCornerShape(11.dp)).background(Kolory.karta)) {
            FiltrArtykulow.entries.forEach { f ->
                Box(Modifier.weight(1f).height(44.dp).padding(3.dp).clip(RoundedCornerShape(9.dp))
                    .background(if (f == m.filtr) Kolory.karta2 else Color.Transparent).clickable { m.usuniety = null; m.filtr = f }, contentAlignment = Alignment.Center) {
                    Text(f.nazwa, color = if (f == m.filtr) Kolory.tekst else Kolory.tekst2, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                }
            }
        }
        if (m.blad.isNotEmpty()) Pasek(m.blad, "Ponów") { zakres.launch { m.wczytaj(s) } }
        m.usuniety?.let { u -> Pasek("Przeniesiono do Usuniętych", "Cofnij") { zakres.launch { m.przywroc(u, s, true) } } }
        val widoczne = m.widoczne
        LazyColumn(Modifier.weight(1f).fillMaxWidth()) {
            if (widoczne.isEmpty()) item {
                val t = when {
                    m.laduje || !m.wczytane -> "Wczytuję…"
                    m.blad.isNotEmpty() -> ""
                    m.szukaj.isNotEmpty() -> "Nic nie znaleziono"
                    m.filtr == FiltrArtykulow.USUNIETE -> "Kosz jest pusty"
                    else -> "Nie ma tu artykułów"
                }
                Box(Modifier.fillMaxWidth().padding(top = 60.dp), contentAlignment = Alignment.Center) { Text(t, color = Kolory.tekst2, fontSize = 17.sp) }
            }
            items(widoczne, key = { it.id }) { a ->
                Wiersz(a, edytuj = { stan.otworzGo(JSONObject().put("view", "editor").put("postId", a.id).put("status", a.status), "Artykuł") },
                    usun = { doUsuniecia = a }, przywroc = { zakres.launch { m.przywroc(a, s, false) } })
            }
            if (m.filtr != FiltrArtykulow.USUNIETE && m.moznaStarsze) item {
                Box(Modifier.fillMaxWidth().padding(16.dp).clip(RoundedCornerShape(14.dp)).background(Kolory.karta2)
                    .clickable(enabled = !m.laduje) { zakres.launch { m.wszystkie(s) } }.heightIn(min = 48.dp), contentAlignment = Alignment.Center) {
                    Text(if (m.laduje) "Wczytuję…" else "Pokaż starsze", color = Kolory.tekst, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
    doUsuniecia?.let { a ->
        AlertDialog(onDismissRequest = { doUsuniecia = null }, containerColor = Kolory.karta2,
            title = { Text("Przenieść do Usuniętych?", color = Kolory.tekst) },
            text = { Text("„${a.tytul}” zniknie ze strony. Przez 30 dni możesz go przywrócić.", color = Kolory.tekst) },
            confirmButton = { TextButton(onClick = { doUsuniecia = null; zakres.launch { m.usun(a, s) } }) { Text("Przenieś", color = Kolory.czerwony) } },
            dismissButton = { TextButton(onClick = { doUsuniecia = null }) { Text("Anuluj", color = Kolory.tekst) } })
    }
}

@Composable
private fun Pasek(tekst: String, akcja: String, wykonaj: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp).clip(RoundedCornerShape(12.dp)).background(Kolory.karta).padding(start = 14.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(tekst, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.weight(1f).padding(vertical = 10.dp))
        Box(Modifier.heightIn(min = 48.dp).clickable(onClick = wykonaj).padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
            Text(akcja, color = Kolory.zloty, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Wiersz(a: Artykul, edytuj: () -> Unit, usun: () -> Unit, przywroc: () -> Unit) {
    val k = LocalContext.current
    val kosz = a.status == "trash"
    var menu by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.fillMaxWidth().combinedClickable(onLongClick = { menu = true }) { if (kosz) menu = true else edytuj() }
            .padding(start = 16.dp, top = 10.dp, bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(92.dp, 68.dp).clip(RoundedCornerShape(10.dp)).background(Kolory.karta2), contentAlignment = Alignment.Center) {
                Icon(Katalog.wektor("news"), null, tint = Kolory.tekst2, modifier = Modifier.size(24.dp))
                if (a.obraz != null) AsyncImage(a.obraz, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(a.tytul, color = Kolory.tekst, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis, lineHeight = 19.sp)
                Text(a.opis, color = Kolory.tekst2, fontSize = 12.sp, maxLines = 2, lineHeight = 16.sp)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(a.stan.first, color = a.stan.second, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    if (a.odslony > 0) Text("Odsłony: ${a.odslony}", color = Kolory.tekst2, fontSize = 12.sp)
                    if (kosz && a.usunal.isNotEmpty()) Text("Usunięcie: ${a.usunal}", color = Kolory.tekst2, fontSize = 12.sp, maxLines = 1)
                }
            }
            Box(Modifier.size(48.dp).clickable { menu = true }, contentAlignment = Alignment.Center) {
                Text("⋯", color = Kolory.tekst2, fontSize = 22.sp)
                DropdownMenu(menu, { menu = false }, containerColor = Kolory.karta2) {
                    @Composable
                    fun poz(t: String, kolor: Color = Kolory.tekst, co: () -> Unit) =
                        DropdownMenuItem(text = { Text(t, color = kolor, fontSize = 16.sp) }, onClick = { menu = false; co() })
                    if (kosz) poz("Przywróć") { przywroc() } else {
                        poz("Edytuj") { edytuj() }
                        if (a.status == "publish" && a.adres.startsWith("https://")) {
                            poz("Zobacz na stronie") { runCatching { k.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(a.adres))) } }
                            poz("Udostępnij") {
                                k.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, a.adres), a.tytul))
                            }
                        }
                        poz("Usuń", Kolory.czerwony) { usun() }
                    }
                }
            }
        }
        HorizontalDivider(Modifier.align(Alignment.BottomCenter).padding(start = 120.dp), color = Kolory.linia, thickness = 0.5.dp)
    }
}
