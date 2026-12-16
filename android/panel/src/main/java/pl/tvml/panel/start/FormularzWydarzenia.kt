package pl.tvml.panel.start

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.Calendar
import java.util.Locale

// Nowe wydarzenie i poprawki; te same pola co w formularzu panelu, do trzech zdjęć (jak FormularzWydarzenia.swift).

private fun wybierzDzien(k: Context, teraz: String, gotowe: (String) -> Unit) {
    val c = Calendar.getInstance()
    val p = teraz.take(10).split("-").mapNotNull { it.toIntOrNull() }
    if (p.size == 3) c.set(p[0], p[1] - 1, p[2])
    DatePickerDialog(k, { _, r, m, d -> gotowe(String.format(Locale.US, "%04d-%02d-%02d", r, m + 1, d)) },
        c.get(Calendar.YEAR), c.get(Calendar.MONTH), c.get(Calendar.DAY_OF_MONTH)).show()
}

private fun wybierzGodzine(k: Context, teraz: String, gotowe: (String) -> Unit) {
    val p = teraz.split(":").mapNotNull { it.toIntOrNull() }
    TimePickerDialog(k, { _, g, m -> gotowe(String.format(Locale.US, "%02d:%02d", g, m)) }, p.getOrElse(0) { 18 }, p.getOrElse(1) { 0 }, true).show()
}

/** Zdjęcie z telefonu jako JPEG do 2000 px, żeby zmieściło się w limicie panelu. */
internal fun jpeg(k: Context, u: Uri): String {
    val b = if (Build.VERSION.SDK_INT >= 28) {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(k.contentResolver, u)) { d, i, _ ->
            val s = minOf(1f, 2000f / maxOf(i.size.width, i.size.height))
            d.setTargetSize(maxOf(1, (i.size.width * s).toInt()), maxOf(1, (i.size.height * s).toInt()))
            d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
    } else {
        @Suppress("DEPRECATION")
        val z = android.provider.MediaStore.Images.Media.getBitmap(k.contentResolver, u)
        val s = minOf(1f, 2000f / maxOf(z.width, z.height))
        Bitmap.createScaledBitmap(z, maxOf(1, (z.width * s).toInt()), maxOf(1, (z.height * s).toInt()), true)
    }
    val o = ByteArrayOutputStream()
    b.compress(Bitmap.CompressFormat.JPEG, 85, o)
    return "data:image/jpeg;base64," + Base64.encodeToString(o.toByteArray(), Base64.NO_WRAP)
}

@Composable
internal fun FormularzWydarzenia(m: SprawyStan, s: Sesja, x: Sprawa?) {
    val k = LocalContext.current
    val zakres = rememberCoroutineScope()
    fun poczatek(p: String) = x?.t(p).orEmpty()
    var tytul by remember { mutableStateOf(poczatek("title")) }
    var opis by remember { mutableStateOf(poczatek("description")) }
    var dzien by remember { mutableStateOf(poczatek("event_date").ifEmpty { Czas.dzis() }) }
    var godzina by remember { mutableStateOf(poczatek("event_time").take(5)) }
    var koniecDzien by remember { mutableStateOf(poczatek("event_end").take(10)) }
    var koniecGodzina by remember { mutableStateOf(poczatek("event_end").drop(11).take(5)) }
    var miejsce by remember { mutableStateOf(poczatek("location")) }
    var gmina by remember { mutableStateOf(poczatek("gmina")) }
    var organizator by remember { mutableStateOf(poczatek("organizer")) }
    var bilety by remember { mutableStateOf(poczatek("tickets")) }
    var zrodlo by remember { mutableStateOf(poczatek("source_url")) }
    var podpis by remember { mutableStateOf(poczatek("image_source")) }
    var status by remember { mutableStateOf(x?.status ?: "pending") }
    var stare by remember { mutableStateOf(poczatek("image_url").split(",").map { it.trim() }.filter { it.isNotEmpty() }) }
    var nowe by remember { mutableStateOf<List<Uri>>(emptyList()) }
    var blad by remember { mutableStateOf("") }
    var zapis by remember { mutableStateOf(false) }
    val wybor = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u -> if (u != null) nowe = nowe + u }

    fun zapisz() = zakres.launch {
        zapis = true
        blad = ""
        try {
            while (nowe.isNotEmpty()) {
                val d = withContext(Dispatchers.IO) { runCatching { jpeg(k, nowe.first()) }.getOrNull() }
                    ?: throw BladPanelu(0, "Nie udało się wczytać zdjęcia.")
                val j = PanelApi.zapytaj("tvml-db.php?action=media-upload", s,
                    JSONObject().put("dataUrl", d).put("name", "wydarzenie.jpg").put("folder", "wydarzenia"))
                val u = j.optJSONObject("media")?.optString("url").orEmpty()
                if (u.isEmpty()) throw BladPanelu(0, "Nie udało się wgrać zdjęcia.")
                stare = stare + u
                nowe = nowe.drop(1) // przy ponownej próbie nie wgrywamy go drugi raz
            }
            val d = JSONObject().put("title", tytul.trim()).put("description", opis.trim()).put("event_date", dzien).put("event_time", godzina)
                .put("event_end", if (koniecDzien.isEmpty()) "" else if (koniecGodzina.isEmpty()) koniecDzien else "$koniecDzien $koniecGodzina")
                .put("location", miejsce.trim()).put("gmina", gmina.trim()).put("organizer", organizator.trim()).put("tickets", bilety.trim())
                .put("source_url", zrodlo.trim()).put("image_source", podpis.trim()).put("image_url", stare.joinToString(",")).put("status", status)
            if (x != null) d.put("id", x.id.toIntOrNull() ?: 0)
            if (m.wyslij("tvml-db.php?action=events-save", d, s)) m.formularz = null else blad = m.blad
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) } finally { zapis = false }
    }

    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Napis("Anuluj", !zapis) { m.formularz = null }
            Text(if (x == null) "Nowe wydarzenie" else "Wydarzenie", color = Kolory.tekst, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.weight(1f).padding(horizontal = 8.dp))
            Napis(if (zapis) "Zapisuję…" else "Zapisz", !zapis && tytul.isNotBlank()) { zapisz() }
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (blad.isNotEmpty()) Text(blad, color = Kolory.czerwony, fontSize = 15.sp)
            PoleTekstu("Tytuł", tytul, { tytul = it }, jedna = true)
            PoleTekstu("Opis", opis, { opis = it })
            WierszWyboru("Dzień", Czas.dzien(dzien), null) { wybierzDzien(k, dzien) { dzien = it } }
            WierszWyboru("Godzina", godzina.ifEmpty { "Bez godziny" }, if (godzina.isEmpty()) null else ({ godzina = "" })) { wybierzGodzine(k, godzina) { godzina = it } }
            WierszWyboru("Koniec", if (koniecDzien.isEmpty()) "Nie podano" else Czas.dzien(koniecDzien) + (if (koniecGodzina.isEmpty()) "" else ", $koniecGodzina"),
                if (koniecDzien.isEmpty()) null else ({ koniecDzien = ""; koniecGodzina = "" })) {
                wybierzDzien(k, koniecDzien.ifEmpty { dzien }) { d -> koniecDzien = d; wybierzGodzine(k, koniecGodzina) { koniecGodzina = it } }
            }
            PoleTekstu("Miejsce", miejsce, { miejsce = it }, jedna = true)
            PoleTekstu("Gmina", gmina, { gmina = it }, jedna = true)
            PoleTekstu("Organizator", organizator, { organizator = it }, jedna = true)
            PoleTekstu("Bilety", bilety, { bilety = it }, jedna = true)
            PoleTekstu("Link do źródła", zrodlo, { zrodlo = it }, jedna = true, klawiatura = KeyboardType.Uri)
            Text("Zdjęcia (do 3)", color = Kolory.tekst2, fontSize = 12.sp)
            stare.forEach { a -> Zdjecie(Sprawa.adresObrazu(a)) { stare = stare - a } }
            nowe.forEachIndexed { i, u -> Zdjecie(u) { nowe = nowe.filterIndexed { n, _ -> n != i } } }
            if (stare.size + nowe.size < 3) GuzikSprawy("Dodaj zdjęcie", wlaczony = !zapis) {
                wybor.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }
            PoleTekstu("Podpis zdjęcia (źródło)", podpis, { podpis = it }, jedna = true)
            val stany = listOf("pending", "approved", "rejected")
            Wybor(listOf("Do sprawdzenia", "Zatwierdzone", "Odrzucone"), stany.indexOf(status).coerceAtLeast(0), Modifier.padding(bottom = 24.dp)) { status = stany[it] }
        }
    }
}

@Composable
private fun Napis(t: String, wlaczony: Boolean, onClick: () -> Unit) {
    Box(Modifier.heightIn(min = 48.dp).clickable(enabled = wlaczony, onClick = onClick).padding(horizontal = 8.dp), contentAlignment = Alignment.Center) {
        Text(t, color = if (wlaczony) Kolory.zloty else Kolory.tekst2, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun WierszWyboru(nazwa: String, wartosc: String, usun: (() -> Unit)?, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).background(Kolory.karta).clickable(onClick = onClick).padding(start = 12.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(nazwa, color = Kolory.tekst2, fontSize = 15.sp, modifier = Modifier.weight(1f))
        Text(wartosc, color = Kolory.tekst, fontSize = 15.sp, modifier = Modifier.padding(end = 12.dp))
        if (usun != null) Napis("Usuń", true, usun)
    }
}

@Composable
private fun Zdjecie(adres: Any, usun: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        AsyncImage(adres, null, Modifier.size(96.dp, 64.dp).clip(RoundedCornerShape(8.dp)).background(Kolory.karta2), contentScale = ContentScale.Crop)
        Box(Modifier.weight(1f))
        Napis("Usuń", true, usun)
    }
}
