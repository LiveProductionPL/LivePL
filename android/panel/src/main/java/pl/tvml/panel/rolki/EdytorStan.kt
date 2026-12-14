// Natywne Studio Rolek (Android) — stan edytora: projekt, zaznaczenie, historia (cofnij/ponów), zapis po chwili,
// zegar podglądu i kolejka wysyłki nagrań z telefonu. Zasady bezpieczeństwa jak na iPhonie: zapis TYLKO po udanym
// wczytaniu i tylko gdy coś się zmieniło (nieudane wczytanie nie może nadpisać rolki pustym projektem).
package pl.tvml.panel.rolki

import android.app.Application
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

sealed interface Zaznaczenie {
    data class KlipZ(val i: Int) : Zaznaczenie
    data class NapisZ(val i: Int) : Zaznaczenie
    data object MuzykaZ : Zaznaczenie
}

class EdytorStan(app: Application) : AndroidViewModel(app) {
    lateinit var id: String
    private lateinit var api: RolkiApi

    var tytul by mutableStateOf("Rolka")
    var projekt by mutableStateOf(Projekt())
        private set
    val media = mutableStateMapOf<String, Media>()
    var zaznaczenie by mutableStateOf<Zaznaczenie?>(null)
    var czas by mutableStateOf(0.0)
    var gra by mutableStateOf(false)
    var px by mutableStateOf(60f)            // dp na sekundę osi
    var zapis by mutableStateOf("Zapisano")
    var blad by mutableStateOf<String?>(null)
    /** Krótka podpowiedź na dole ekranu (znika sama). */
    var komunikat by mutableStateOf<String?>(null)
    var laduje by mutableStateOf(true)
    val wysylanie = mutableStateMapOf<String, Float>()
    var render by mutableStateOf<StanRenderu?>(null)
    /** Pliki po przerwanej wysyłce — blokują render, do usunięcia. */
    val niedokonczone = mutableStateListOf<String>()
    /** Zwiększany, gdy podgląd trzeba złożyć od nowa (klipy, muzyka, format). */
    var wersjaPodgladu by mutableStateOf(0)
        private set
    /** Odtwarzacz czeka na dane — zegar stoi. */
    var buforuje by mutableStateOf(false)

    var wczytano = false
        private set
    private var zmiany = 0
    private var zapisane = 0
    private val historia = ArrayDeque<Projekt>()
    private val przyszlosc = ArrayDeque<Projekt>()
    private var ostatniaScalana: Pair<String, Long>? = null
    private var zapisJob: Job? = null
    private var zegar: Job? = null
    private var komunikatJob: Job? = null
    private var start = false
    private val kolejka = ArrayDeque<Wysylka>()
    private var wysylkaTrwa = false

    private class Wysylka(val mid: String, val plik: File, val typ: String, val nazwa: String, val dlugosc: Double)

    fun start(id: String, token: String) {
        if (start) return
        start = true
        this.id = id
        api = RolkiApi(token)
        viewModelScope.launch {
            try {
                val r = api.wczytaj(id)
                tytul = r.tytul
                projekt = r.projekt
                r.media.forEach { media[it.id] = it }
                niedokonczone.addAll(r.media.filter { !it.gotowy }.map { it.id })
                if (r.stan.stan == "kolejka" || r.stan.stan == "render") { render = r.stan; sledzRender() }
                wczytano = true
                wersjaPodgladu++
            } catch (e: Exception) {
                blad = e.message ?: "Nie udało się otworzyć rolki."
            }
            laduje = false
        }
    }

    fun pokaz(t: String) {
        komunikat = t
        komunikatJob?.cancel()
        komunikatJob = viewModelScope.launch { delay(2600); komunikat = null }
    }

    // ── zmiany i historia ──
    val mozeCofnac get() = historia.isNotEmpty()
    val mozePonowic get() = przyszlosc.isNotEmpty()
    val saZmiany get() = zmiany != zapisane

    /** `scal`: kolejne zmiany z tym samym kluczem w ciągu 1,5 s to jeden krok cofania (suwak, kolor). */
    fun zmien(scal: String? = null, f: (Projekt) -> Projekt) {
        if (!wczytano) return
        val przed = projekt
        val po = f(przed)
        if (po == przed) return
        val teraz = System.currentTimeMillis()
        val o = ostatniaScalana
        if (!(scal != null && o != null && o.first == scal && teraz - o.second < 1500)) {
            historia.addLast(przed)
            if (historia.size > 80) historia.removeFirst()
        }
        ostatniaScalana = scal?.let { it to teraz }
        przyszlosc.clear()
        ustaw(po, przed)
    }

    private fun ustaw(po: Projekt, przed: Projekt) {
        projekt = po
        czas = min(czas, projekt.calosc)
        // napisy rysuje Compose — odtwarzacz składamy od nowa tylko przy zmianie klipów, muzyki albo formatu
        if (po.klipy != przed.klipy || po.muzyka != przed.muzyka || po.format != przed.format) wersjaPodgladu++
        zmiany++
        planujZapis()
    }

    /** Podgląd przy przeciąganiu uchwytu (bez historii i zapisu); na końcu zmien(). */
    fun naZywo(p: Projekt) { projekt = p }

    fun cofnij() {
        val p = historia.removeLastOrNull() ?: return
        przyszlosc.addLast(projekt); zaznaczenie = null; ostatniaScalana = null; ustaw(p, projekt)
    }

    fun ponow() {
        val p = przyszlosc.removeLastOrNull() ?: return
        historia.addLast(projekt); zaznaczenie = null; ostatniaScalana = null; ustaw(p, projekt)
    }

    private fun planujZapis() {
        zapis = "Zapisywanie…"
        zapisJob?.cancel()          // przesuwa tylko odliczanie — nie przerywa zapisu, który już leci
        zapisJob = viewModelScope.launch {
            delay(900)
            viewModelScope.launch { zapiszTeraz() }   // osobne zadanie: kolejna zmiana go nie anuluje
        }
    }

    private val zapisMutex = kotlinx.coroutines.sync.Mutex()

    /** Zapis na serwer — tylko po udanym wczytaniu i gdy są niezapisane zmiany. Zapisy idą po kolei. */
    suspend fun zapiszTeraz() {
        zapisMutex.withLock {
            if (!wczytano) return
            if (!saZmiany) { zapis = "Zapisano"; return }
            val nr = zmiany
            try {
                val ostrzezenie = api.zapisz(id, projekt)
                zapisane = max(zapisane, nr)
                zapis = if (saZmiany) "Zapisywanie…" else "Zapisano"
                if (!ostrzezenie.isNullOrEmpty()) pokaz(ostrzezenie)
            } catch (e: kotlinx.coroutines.CancellationException) {
                zapis = "Nie zapisano"; throw e
            } catch (e: Exception) { zapis = "Nie zapisano"; blad = e.message }
        }
        if (saZmiany && zapis == "Zapisywanie…") planujZapis()
    }

    /** Zamknięcie edytora: nie w trakcie wysyłki (przerwałaby się), zapis tylko zmian, sprzątanie kopii plików. */
    fun zamknij(potem: () -> Unit) {
        if (wysylanie.isNotEmpty()) { pokaz("Poczekaj, aż nagrania się wyślą — inaczej wysyłka się przerwie."); return }
        pauza()
        zapisJob?.cancel()
        viewModelScope.launch {
            zapiszTeraz()
            sprzataj()
            potem()
        }
    }

    private fun sprzataj() {
        lokalne.values.forEach { runCatching { it.delete() } }
        lokalne.clear()
    }

    override fun onCleared() { sprzataj() }

    // ── zegar podglądu (stoi, gdy odtwarzacz buforuje) ──
    fun graj() {
        if (gra) { pauza(); return }
        if (projekt.calosc <= 0) return
        if (czas >= projekt.calosc - 0.05) czas = 0.0
        gra = true
        zegar?.cancel()
        zegar = viewModelScope.launch {
            var ostatni = System.nanoTime()
            while (isActive && gra) {
                delay(16)
                val teraz = System.nanoTime()
                if (!buforuje) czas = min(projekt.calosc, czas + (teraz - ostatni) / 1e9)
                ostatni = teraz
                if (czas >= projekt.calosc - 0.01) pauza()
                stopW?.let { if (czas >= it) pauza() }
            }
        }
    }

    fun pauza() { gra = false; stopW = null; zegar?.cancel() }

    /** Koniec krótkiego pokazu (np. świeżo wybranego przejścia). */
    private var stopW: Double? = null

    /** Arkusz otwierany z osi czasu (przycisk przejścia między klipami). */
    var arkuszZOsi by mutableStateOf<String?>(null)

    /** Przejście za klipem i: chwila przed, przejście, chwila po. */
    fun pokazPrzejscie(i: Int) {
        if (i + 1 >= projekt.klipy.size) return
        val t = projekt.poczatki[i + 1]
        val d = projekt.przejscieDl(i + 1)
        pauza()
        skocz(t - 0.7)
        graj()
        stopW = t + d + 0.7
    }

    // ── montaż AI (op ai_montaz, jak w panelu) ──

    /** Kadry do AI: po kilka z każdego nagrania, razem najwyżej 48; JPEG ~384 px. */
    private suspend fun kadryAI(mids: List<String>, postep: (Float) -> Unit): org.json.JSONObject = withContext(kotlinx.coroutines.Dispatchers.IO) {
        val lista = mids.mapNotNull { media[it] }
        val budzet = max(1, 48 / max(1, lista.size))
        fun ile(m: Media) = if (m.typ == "obraz") 1 else min(budzet, max(2, min(8, Math.round((if (m.dlugosc > 0) m.dlugosc else 4.0) / 3).toInt())))
        val razem = max(1, lista.sumOf { ile(it) })
        var n = 0
        fun jpg(b: android.graphics.Bitmap): String {
            val k = 384f / max(b.width, b.height)
            val maly = if (k < 1f) android.graphics.Bitmap.createScaledBitmap(b, max(16, (b.width * k).toInt()), max(16, (b.height * k).toInt()), true) else b
            val out = java.io.ByteArrayOutputStream()
            maly.compress(android.graphics.Bitmap.CompressFormat.JPEG, 62, out)
            return "data:image/jpeg;base64," + android.util.Base64.encodeToString(out.toByteArray(), android.util.Base64.NO_WRAP)
        }
        val wynik = org.json.JSONObject()
        for (m in lista) {
            val src = zrodlo(m) ?: continue
            val kadry = org.json.JSONArray()
            if (m.typ == "obraz") {
                runCatching {
                    val opcje = android.graphics.BitmapFactory.Options().apply { inSampleSize = 4 }
                    val b = if (src.startsWith("http")) java.net.URL(src).openStream().use { android.graphics.BitmapFactory.decodeStream(it, null, opcje) }
                        else android.graphics.BitmapFactory.decodeFile(android.net.Uri.parse(src).path, opcje)
                    if (b != null) kadry.put(org.json.JSONObject().put("t", 0).put("img", jpg(b)))
                }
                n++; withContext(kotlinx.coroutines.Dispatchers.Main) { postep(n.toFloat() / razem) }
            } else {
                val r = android.media.MediaMetadataRetriever()
                try {
                    if (src.startsWith("http")) r.setDataSource(src, HashMap()) else r.setDataSource(android.net.Uri.parse(src).path)
                    val dl = if (m.dlugosc > 0) m.dlugosc else 4.0
                    val q = ile(m)
                    for (j in 0 until q) {
                        val t = Math.round(dl * (j + 0.5) / q * 100) / 100.0
                        r.getFrameAtTime((t * 1_000_000).toLong(), android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let {
                            kadry.put(org.json.JSONObject().put("t", t).put("img", jpg(it)))
                        }
                        n++; withContext(kotlinx.coroutines.Dispatchers.Main) { postep(min(0.99f, n.toFloat() / razem)) }
                    }
                } catch (_: Exception) {
                } finally { runCatching { r.release() } }
            }
            wynik.put(m.id, kadry)
        }
        wynik
    }

    /** Prośba do AI; ułożona rolka zastępuje oś czasu jednym krokiem (da się cofnąć). */
    suspend fun montazAI(mids: List<String>, opis: String, styl: String, dlugosc: Int, opcje: Map<String, Boolean>, etap: (String) -> Unit): Boolean {
        pauza()
        zapiszTeraz()
        etap("Oglądam nagrania…")
        val kadry = kadryAI(mids) { etap("Oglądam nagrania… ${(it * 100).toInt()}%") }
        etap("AI układa rolkę… (do minuty)")
        return try {
            val j = api.wyslij(org.json.JSONObject().put("op", "ai_montaz").put("id", id).put("opis", opis).put("styl", styl)
                .put("dlugosc", dlugosc).put("mids", org.json.JSONArray(mids)).put("kadry", kadry)
                .put("opcje", org.json.JSONObject(opcje)))
            val pj = j.optJSONObject("projekt") ?: run { blad = "AI nie ułożyło rolki — spróbuj jeszcze raz."; return false }
            val nowy = Projekt.z(pj)
            j.optJSONObject("media")?.let { Media.z(it) }?.let { media[it.id] = it }
            j.optString("tytul").takeIf { it.isNotEmpty() }?.let { tytul = it }
            zaznaczenie = null
            zmien { nowy }
            skocz(0.0)
            pokaz("Gotowe — AI ułożyło rolkę: ${nowy.klipy.size} ujęć. Obejrzyj ▶ i popraw, co chcesz.")
            true
        } catch (e: kotlinx.coroutines.CancellationException) { throw e
        } catch (e: Exception) { blad = e.message ?: "AI nie ułożyło rolki."; false }
    }

    fun skocz(t: Double) { czas = max(0.0, min(projekt.calosc, t)) }

    // ── montaż ──
    val zaznaczonyKlip: Int? get() = (zaznaczenie as? Zaznaczenie.KlipZ)?.i?.takeIf { it in projekt.klipy.indices }
    val zaznaczonyNapis: Int? get() = (zaznaczenie as? Zaznaczenie.NapisZ)?.i?.takeIf { it in projekt.napisy.indices }

    fun czyObraz(k: Klip) = media[k.m]?.typ == "obraz"

    fun zmienKlip(i: Int, scal: String? = null, f: (Klip) -> Klip) =
        zmien(scal) { p -> if (i !in p.klipy.indices) p else p.copy(klipy = p.klipy.toMutableList().also { it[i] = f(it[i]) }) }
    fun zmienNapis(i: Int, scal: String? = null, f: (Napis) -> Napis) =
        zmien(scal) { p -> if (i !in p.napisy.indices) p else p.copy(napisy = p.napisy.toMutableList().also { it[i] = f(it[i]) }) }

    /** Zaznaczenie klipu: głowica wskakuje w ten klip, jeśli stoi poza nim (jak w panelu). */
    fun zaznaczKlip(i: Int) {
        if (i !in projekt.klipy.indices) return
        if (zaznaczenie == Zaznaczenie.KlipZ(i)) { zaznaczenie = null; return }
        zaznaczenie = Zaznaczenie.KlipZ(i)
        val s = projekt.poczatki[i]; val e = s + projekt.widoczne(i)
        if (czas < s || czas >= e) { pauza(); skocz(s + min(0.5, projekt.widoczne(i) / 2)) }
    }

    fun podziel() {
        val i = zaznaczonyKlip ?: projekt.klipW(czas) ?: run { pokaz("Ustaw białą kreskę na klipie, który chcesz podzielić."); return }
        val k = projekt.klipy[i]
        val lok = czas - projekt.poczatki[i]
        if (lok <= 0.2 || lok >= k.dlugosc - 0.2) { pokaz("Przesuń białą kreskę dalej od brzegu klipu."); return }
        val (a, b) = if (czyObraz(k)) {
            // zdjęcie: serwer liczy tylko długość (od zawsze 0)
            k.copy(od = 0.0, koniec = lok, przejscie = "brak") to k.copy(od = 0.0, koniec = k.koniec - k.od - lok, klucz = UUID.randomUUID().toString())
        } else {
            val w = k.od + lok * max(0.25, k.tempo)
            k.copy(koniec = w, przejscie = "brak") to k.copy(od = w, klucz = UUID.randomUUID().toString())
        }
        zmien { p -> p.copy(klipy = p.klipy.toMutableList().apply { this[i] = a; add(i + 1, b) }) }
        zaznaczenie = Zaznaczenie.KlipZ(i + 1)
        pokaz("Podzielono klip.")
    }

    fun usun() {
        when (val z = zaznaczenie) {
            is Zaznaczenie.KlipZ -> if (z.i in projekt.klipy.indices) zmien { p -> p.copy(klipy = p.klipy.filterIndexed { j, _ -> j != z.i }) }
            is Zaznaczenie.NapisZ -> if (z.i in projekt.napisy.indices) zmien { p -> p.copy(napisy = p.napisy.filterIndexed { j, _ -> j != z.i }) }
            Zaznaczenie.MuzykaZ -> zmien { p -> p.copy(muzyka = p.muzyka.copy(m = "")) }
            null -> {}
        }
        zaznaczenie = null
    }

    fun duplikuj() {
        when (val z = zaznaczenie) {
            is Zaznaczenie.KlipZ -> if (z.i in projekt.klipy.indices) {
                zmien { p -> p.copy(klipy = p.klipy.toMutableList().apply { add(z.i + 1, this[z.i].copy(klucz = UUID.randomUUID().toString())) }) }
                zaznaczenie = Zaznaczenie.KlipZ(z.i + 1)
            }
            is Zaznaczenie.NapisZ -> if (z.i in projekt.napisy.indices) {
                val n = projekt.napisy[z.i]; val d = n.koniec - n.od
                zmien { p -> p.copy(napisy = p.napisy + n.copy(od = n.koniec, koniec = n.koniec + d, klucz = UUID.randomUUID().toString())) }
                zaznaczenie = Zaznaczenie.NapisZ(projekt.napisy.size - 1)
            }
            else -> {}
        }
    }

    fun przesun(o: Int) {
        val i = zaznaczonyKlip ?: return
        if (i + o !in projekt.klipy.indices) return
        zmien { p -> p.copy(klipy = p.klipy.toMutableList().apply { val t = this[i]; this[i] = this[i + o]; this[i + o] = t }) }
        zaznaczenie = Zaznaczenie.KlipZ(i + o)
        skocz(projekt.poczatki[i + o] + 0.01)
    }

    fun dodajNapis() {
        if (!wczytano) return
        val od = if (projekt.calosc > 0) min(czas, max(0.0, projekt.calosc - 1)) else 0.0
        zmien { p -> p.copy(napisy = p.napisy + Napis("Twój napis", od, od + 3)) }
        zaznaczenie = Zaznaczenie.NapisZ(projekt.napisy.size - 1)
    }

    fun api(): RolkiApi = api

    /** Utwór z galerii redakcji → kopia w rolce → muzyka pod całością. */
    fun uzyjMuzyki(u: Utwor, potem: () -> Unit) {
        pauza()
        viewModelScope.launch {
            zapiszTeraz()
            try {
                val md = api.muzykaUzyj(id, u.id)
                media[md.id] = md
                zmien { it.copy(muzyka = it.muzyka.copy(m = md.id)) }
                pokaz("♪ „${u.tytul}” gra pod rolką.")
            } catch (e: Exception) { blad = e.message }
            potem()
        }
    }

    // ── film na serwerze ──
    fun renderuj() {
        pauza()
        if (niedokonczone.isNotEmpty()) { blad = "Najpierw usuń pliki, których wysyłka się nie dokończyła."; return }
        viewModelScope.launch {
            zapiszTeraz()
            try { render = StanRenderu("kolejka", 0, api.renderuj(id)); sledzRender() } catch (e: Exception) { blad = e.message }
        }
    }

    private fun sledzRender() {
        viewModelScope.launch {
            while (render?.stan == "kolejka" || render?.stan == "render") {
                delay(3000)
                try { render = api.stan(id) } catch (_: Exception) {}
            }
        }
    }

    // ── nagrania z telefonu: najpierw wszystkie klipy na oś, potem wysyłka po kolei ──
    fun dodaj(uris: List<Uri>) {
        if (!wczytano) return
        val ctx = getApplication<Application>()
        viewModelScope.launch {
            for (u in uris) {
                val typMime = ctx.contentResolver.getType(u) ?: ""
                val typ = if (typMime.startsWith("image")) "obraz" else "wideo"
                var nazwa = "nagranie"
                ctx.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                    if (c.moveToFirst()) nazwa = c.getString(0) ?: nazwa
                }
                // zdjęcia wysyłamy jako JPG, więc i nazwa z .jpg
                val nazwaWys = if (typ == "obraz") nazwa.substringBeforeLast('.') + ".jpg" else nazwa
                val plik = File(ctx.cacheDir, UUID.randomUUID().toString() + "-" + nazwaWys.replace(Regex("[^\\w.\\-]"), "_"))
                val ok = withContext(Dispatchers.IO) {
                    runCatching {
                        if (typ == "obraz") {
                            // zdjęcia (też HEIC) zawsze jako JPG — serwer przyjmuje JPG, PNG i WebP
                            val bmp = ctx.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it) } ?: error("brak obrazu")
                            plik.outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 90, it) }
                            bmp.recycle()
                        } else {
                            ctx.contentResolver.openInputStream(u)?.use { i -> plik.outputStream().use { i.copyTo(it) } } ?: error("brak pliku")
                        }
                    }.isSuccess
                }
                if (!ok) { blad = "„$nazwa”: nie udało się odczytać pliku."; runCatching { plik.delete() }; continue }
                var dl = 0.0
                if (typ == "wideo") withContext(Dispatchers.IO) {
                    val r = MediaMetadataRetriever()
                    try {
                        r.setDataSource(plik.path)
                        dl = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDoubleOrNull() ?: 0.0) / 1000
                    } catch (_: Exception) {} finally { r.release() }
                }
                val mid = RolkiApi.nowyMid()
                media[mid] = Media(mid, typ, nazwaWys, false, dl, "")
                lokalne[mid] = plik
                wysylanie[mid] = 0f
                val na = projekt.klipy.size
                zmien { p -> p.copy(klipy = p.klipy + Klip(mid, 0.0, if (typ == "obraz") 4.0 else max(0.5, dl), ruch = if (typ == "obraz") "najazd" else "brak")) }
                zaznaczenie = Zaznaczenie.KlipZ(na)
                kolejka.addLast(Wysylka(mid, plik, typ, nazwaWys, dl))
                if (!wysylkaTrwa) wysylaj()
            }
        }
    }

    private fun wysylaj() {
        wysylkaTrwa = true
        viewModelScope.launch {
            try {
                while (kolejka.isNotEmpty()) {
                    val z = kolejka.removeFirst()
                    try {
                        val g = api.wgraj(id, z.mid, z.plik, z.nazwa, z.typ, z.dlugosc) { p -> wysylanie[z.mid] = p }
                        media[z.mid] = g?.let { if (it.dlugosc == 0.0) it.copy(dlugosc = z.dlugosc) else it } ?: media[z.mid]!!.copy(gotowy = true)
                        wysylanie.remove(z.mid)
                        zapiszTeraz()
                    } catch (e: Exception) {
                        // nieudany plik znika z rolki (i z serwera), żeby nie blokował renderu
                        wysylanie.remove(z.mid)
                        usunKlipyPliku(z.mid)
                        api.usunMedia(id, z.mid)
                        media.remove(z.mid)
                        lokalne.remove(z.mid)?.let { runCatching { it.delete() } }
                        blad = "„${z.nazwa}” nie wysłał się: ${e.message}"
                    }
                }
            } finally { wysylkaTrwa = false }
        }
    }

    private fun usunKlipyPliku(mid: String) {
        if (projekt.klipy.none { it.m == mid }) return
        zmien { p -> p.copy(klipy = p.klipy.filter { it.m != mid }) }
        zaznaczenie = null
    }

    /** Usuwa pliki po przerwanej wysyłce (z osi i z serwera). */
    fun usunNiedokonczone() {
        val lista = niedokonczone.toList()
        niedokonczone.clear()
        viewModelScope.launch {
            for (mid in lista) { usunKlipyPliku(mid); api.usunMedia(id, mid); media.remove(mid) }
            zapiszTeraz()
        }
    }

    /** Pliki z telefonu, zanim serwer odda adres — podgląd gra je od razu z pamięci telefonu. */
    val lokalne = mutableMapOf<String, File>()

    fun zrodlo(m: Media): String? = lokalne[m.id]?.let { Uri.fromFile(it).toString() } ?: m.url
}
