package pl.tvml.panel.start

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.ByteArrayOutputStream

/**
 * Poprawki dla redakcji bez zachodu (jak StanAplikacji.swift, Karol 16.12.2026): „Jest nowa wersja”, „Co nowego”, wyłączniki
 * funkcji i „Zgłoś problem”. Wszystkim steruje strona „Aplikacja redakcji” w panelu (tvml-db.php?action=aplikacja).
 * Nic nie wysyła się samo: zgłoszenie idzie dopiero po „Wyślij”, zrzut widać przed wysłaniem i można go usunąć.
 */
data class WersjaAplikacji(val build: Long, val wersja: String, val opis: String, val obowiazkowa: Boolean) {
    companion object {
        fun z(o: JSONObject?) = o?.takeIf { it.optLong("build") > 0 }
            ?.let { WersjaAplikacji(it.optLong("build"), it.optString("wersja"), it.optString("opis"), it.optBoolean("obowiazkowa")) }
    }
}

class StanAplikacji(private val kontekst: Context) {
    private val pamiec = kontekst.getSharedPreferences("aplikacja", Context.MODE_PRIVATE)
    private val paczka = runCatching { kontekst.packageManager.getPackageInfo(kontekst.packageName, 0) }.getOrNull()
    val wersja = paczka?.versionName.orEmpty().substringBefore("-")
    val budowa = paczka?.let { if (Build.VERSION.SDK_INT >= 28) it.longVersionCode else @Suppress("DEPRECATION") it.versionCode.toLong() } ?: 0L

    var nowa by mutableStateOf<WersjaAplikacji?>(null)
    var coNowego by mutableStateOf<WersjaAplikacji?>(null)
    /** Ekran blokady albo nadawanie na żywo: żadne okienko nie może go zasłonić. */
    var zaslon by mutableStateOf(false)

    var zglaszam by mutableStateOf(false)
    internal var obraz by mutableStateOf<Bitmap?>(null)
    internal var tekst by mutableStateOf("")
    internal var wysylam by mutableStateOf(false)
    internal var wyslane by mutableStateOf(false)
    internal var blad by mutableStateOf("")

    // Ostatnia znana odpowiedź panelu: wyłączona funkcja jest wyłączona także przed pierwszą odpowiedzią.
    private var funkcje = runCatching { JSONObject(pamiec.getString("funkcje", null) ?: "{}") }.getOrDefault(JSONObject())
    private var ostatnio = 0L

    /** false = funkcję wyłączono w panelu; zamiast niej otwiera się zwykły panel. */
    fun wolno(klucz: String) = funkcje.optBoolean(klucz, true)

    suspend fun odswiez(s: Sesja) {
        val teraz = System.currentTimeMillis()
        if (teraz - ostatnio < 60_000) return
        ostatnio = teraz
        val j = try {
            PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "stan").put("platforma", "android").put("build", budowa))
        } catch (e: CancellationException) { throw e } catch (_: Exception) { ostatnio = 0; return }
        j.optJSONObject("funkcje")?.let {
            funkcje = it
            pamiec.edit().putString("funkcje", it.toString()).apply()
        }
        val n = WersjaAplikacji.z(j.optJSONObject("nowa"))
        val odlozona = n != null && pamiec.getLong("pozniej", 0) == n.build && teraz - pamiec.getLong("pozniejKiedy", 0) < 86_400_000
        nowa = n?.takeIf { it.obowiazkowa || !odlozona }
        WersjaAplikacji.z(j.optJSONObject("coNowego"))?.let { if (pamiec.getLong("widziane", 0) < it.build) coNowego = it }
    }

    fun pozniej() {
        val n = nowa?.takeIf { !it.obowiazkowa } ?: return
        pamiec.edit().putLong("pozniej", n.build).putLong("pozniejKiedy", System.currentTimeMillis()).apply()
        nowa = null
    }

    fun przeczytane() {
        coNowego?.let { pamiec.edit().putLong("widziane", it.build).apply() }
        coNowego = null
    }

    fun zglos(zrzut: Bitmap?) {
        if (zglaszam) return
        obraz = zrzut
        tekst = ""; blad = ""; wyslane = false
        zglaszam = true
    }

    internal suspend fun wyslij(s: Sesja) {
        if (wysylam || tekst.isBlank()) return
        wysylam = true
        blad = ""
        try {
            val d = JSONObject().put("op", "zglos").put("tekst", tekst).put("platforma", "android").put("build", budowa).put("wersja", wersja)
                .put("telefon", "${Build.MANUFACTURER} ${Build.MODEL}").put("system", "Android ${Build.VERSION.RELEASE}")
            obraz?.let { o -> d.put("zrzut", "data:image/jpeg;base64," + withContext(Dispatchers.Default) { jpeg(o) }) }
            PanelApi.zapytaj(ADRES, s, d)
            obraz = null
            wyslane = true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { blad = PanelApi.opis(e) } finally { wysylam = false }
    }

    internal suspend fun wybrany(u: Uri) {
        obraz = withContext(Dispatchers.IO) {
            runCatching {
                val wym = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                kontekst.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, wym) }
                val o = BitmapFactory.Options().apply { inSampleSize = maxOf(1, maxOf(wym.outWidth, wym.outHeight) / 1600) }
                kontekst.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, o) }
            }.getOrNull()
        } ?: obraz
    }

    /** Najwyżej 1600 px, żeby zgłoszenie przeszło też w słabym zasięgu. */
    private fun jpeg(b: Bitmap): String {
        val k = minOf(1f, 1600f / maxOf(b.width, b.height))
        val m = if (k < 1f) Bitmap.createScaledBitmap(b, (b.width * k).toInt().coerceAtLeast(1), (b.height * k).toInt().coerceAtLeast(1), true) else b
        return ByteArrayOutputStream().use { m.compress(Bitmap.CompressFormat.JPEG, 72, it); Base64.encodeToString(it.toByteArray(), Base64.NO_WRAP) }
    }

    private companion object { const val ADRES = "tvml-db.php?action=aplikacja" }
}

/** „Zgłoś problem” w nagłówkach natywnych ekranów; null = bez przycisku. */
internal val LokalneZglos = staticCompositionLocalOf<(() -> Unit)?> { null }

@Composable
internal fun IkonaZglos(zglos: () -> Unit) {
    Box(Modifier.size(48.dp).clip(CircleShape).clickable(onClick = zglos), contentAlignment = Alignment.Center) {
        Icon(Katalog.wektor("zglos"), "Zgłoś problem", tint = Kolory.zloty, modifier = Modifier.size(22.dp))
    }
}

/** Okienka nad całą aplikacją: zgłoszenie, nowa wersja (obowiązkowej nie da się odłożyć), a po aktualizacji „Co nowego”. */
@Composable
internal fun OkienkaAplikacji(a: StanAplikacji, s: Sesja, zaktualizuj: () -> Unit) {
    if (a.zaslon) return
    val n = a.nowa
    val c = a.coNowego
    when {
        a.zglaszam -> OknoZgloszenia(a, s)
        n != null -> Okno({ a.pozniej() }, zamykane = !n.obowiazkowa) {
            Naglowek("world", "Jest nowa wersja", "Panel TVML ${n.wersja}")
            Opis(listOf(n.opis, if (n.obowiazkowa) "Ta wersja jest potrzebna do dalszej pracy." else "").filter { it.isNotBlank() }.joinToString("\n\n"))
            DuzyPrzycisk("Zaktualizuj", true, klik = zaktualizuj)
            if (!n.obowiazkowa) DuzyPrzycisk("Później", false) { a.pozniej() }
        }
        c != null -> Okno({ a.przeczytane() }) {
            Naglowek("sparkles", "Co nowego", "Panel TVML ${c.wersja}")
            Opis(c.opis)
            DuzyPrzycisk("Dobrze", true) { a.przeczytane() }
        }
    }
}

@Composable
private fun OknoZgloszenia(a: StanAplikacji, s: Sesja) {
    val zakres = rememberCoroutineScope()
    val kontekst = LocalContext.current
    val wybor = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { u -> if (u != null) zakres.launch { a.wybrany(u) } }
    // Zaczęty opis nie znika od stuknięcia obok okna.
    Okno({ if (!a.wysylam) a.zglaszam = false }, obok = a.tekst.isBlank() || a.wyslane) {
        if (a.wyslane) {
            Naglowek("check", "Dziękujemy", "Zgłoszenie jest już w panelu.")
            DuzyPrzycisk("Zamknij", true) { a.zglaszam = false }
            return@Okno
        }
        Text("Zgłoś problem", color = Kolory.tekst, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Box(Modifier.fillMaxWidth()) { PoleTekstu("Co nie działa? Wystarczy jedno zdanie.", a.tekst, { a.tekst = it.take(1000) }, tlo = Kolory.karta2) }
        if (a.blad.isNotEmpty()) Text(a.blad, color = Kolory.czerwony, fontSize = 15.sp, modifier = Modifier.fillMaxWidth())
        a.obraz?.let { o ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Image(o.asImageBitmap(), "Zrzut ekranu, który zostanie wysłany", Modifier.widthIn(max = 120.dp).heightIn(max = 190.dp).clip(RoundedCornerShape(10.dp)))
                Column {
                    Text("Ten zrzut ekranu zobaczy administrator.", color = Kolory.tekst2, fontSize = 14.sp)
                    Odnosnik("Usuń zrzut") { a.obraz = null }
                }
            }
        }
        Odnosnik(if (a.obraz == null) "Dodaj zrzut ekranu" else "Wybierz inny") {
            runCatching { wybor.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
                .onFailure { android.widget.Toast.makeText(kontekst, "Ten telefon nie ma galerii.", android.widget.Toast.LENGTH_LONG).show() }
        }
        Text("Razem ze zgłoszeniem wyślemy model telefonu, wersję systemu i wersję aplikacji.", color = Kolory.tekst2, fontSize = 13.sp, modifier = Modifier.fillMaxWidth())
        DuzyPrzycisk(if (a.wysylam) "Wysyłam…" else "Wyślij", true, wlaczony = a.tekst.isNotBlank() && !a.wysylam) { zakres.launch { a.wyslij(s) } }
        DuzyPrzycisk("Anuluj", false, wlaczony = !a.wysylam) { a.zglaszam = false }
    }
}

// MARK: klocki

@Composable
private fun Okno(zamknij: () -> Unit, zamykane: Boolean = true, obok: Boolean = zamykane, tresc: @Composable () -> Unit) {
    Dialog({ if (zamykane) zamknij() }, DialogProperties(dismissOnBackPress = zamykane, dismissOnClickOutside = obok)) {
        Column(
            Modifier.widthIn(max = 420.dp).fillMaxWidth().background(Kolory.karta, RoundedCornerShape(24.dp)).verticalScroll(rememberScrollState()).padding(22.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp),
        ) { tresc() }
    }
}

@Composable
private fun Naglowek(ikona: String, tytul: String, podtytul: String) {
    Icon(Katalog.wektor(ikona), null, tint = Kolory.zloty, modifier = Modifier.size(40.dp))
    Text(tytul, color = Kolory.tekst, fontSize = 22.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
    Text(podtytul, color = Kolory.tekst2, fontSize = 15.sp, textAlign = TextAlign.Center)
}

@Composable
private fun Opis(t: String) {
    if (t.isNotBlank()) Text(t, color = Kolory.tekst, fontSize = 16.sp, lineHeight = 23.sp, modifier = Modifier.fillMaxWidth())
}

@Composable
private fun Odnosnik(t: String, klik: () -> Unit) {
    Box(Modifier.heightIn(min = 48.dp).clickable(onClick = klik), contentAlignment = Alignment.CenterStart) {
        Text(t, color = Kolory.zloty, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun DuzyPrzycisk(t: String, glowny: Boolean, wlaczony: Boolean = true, klik: () -> Unit) {
    val tlo = if (glowny) Kolory.zloty else Kolory.karta2
    Box(Modifier.fillMaxWidth().heightIn(min = 50.dp).clip(CircleShape).background(if (wlaczony) tlo else tlo.copy(alpha = 0.4f))
        .clickable(enabled = wlaczony, onClick = klik), contentAlignment = Alignment.Center) {
        Text(t, color = if (glowny) Kolory.naZlotym else Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    }
}
