// Natywne Studio Rolek (Android) — stan edytora: projekt, zaznaczenie, historia (cofnij/ponów), zapis po chwili,
// zegar podglądu (własny, bo zdjęcia nie są w odtwarzaczu) i wysyłka nagrań z telefonu.
package pl.tvml.panel.rolki

import android.app.Application
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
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
    var laduje by mutableStateOf(true)
    val wysylanie = mutableStateMapOf<String, Float>()
    var render by mutableStateOf<StanRenderu?>(null)
    /** Zwiększany przy każdej zmianie, po której podgląd trzeba złożyć od nowa. */
    var wersjaPodgladu by mutableStateOf(0)
        private set

    private val historia = ArrayDeque<Projekt>()
    private val przyszlosc = ArrayDeque<Projekt>()
    private var zapisJob: Job? = null
    private var zegar: Job? = null
    private var start = false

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
                if (r.stan.stan == "kolejka" || r.stan.stan == "render") { render = r.stan; sledzRender() }
                wersjaPodgladu++
            } catch (e: Exception) {
                blad = e.message ?: "Nie udało się otworzyć rolki."
            }
            laduje = false
        }
    }

    // ── zmiany i historia ──
    val mozeCofnac get() = historia.isNotEmpty()
    val mozePonowic get() = przyszlosc.isNotEmpty()

    fun zmien(f: (Projekt) -> Projekt) {
        val przed = projekt
        val po = f(przed)
        if (po == przed) return
        historia.addLast(przed)
        if (historia.size > 80) historia.removeFirst()
        przyszlosc.clear()
        projekt = po
        czas = min(czas, projekt.calosc)
        wersjaPodgladu++
        planujZapis()
    }

    /** Podgląd przy przeciąganiu uchwytu (bez historii i zapisu); na końcu zmien(). */
    fun naZywo(p: Projekt) { projekt = p }

    fun cofnij() {
        val p = historia.removeLastOrNull() ?: return
        przyszlosc.addLast(projekt); projekt = p; zaznaczenie = null; wersjaPodgladu++; planujZapis()
    }

    fun ponow() {
        val p = przyszlosc.removeLastOrNull() ?: return
        historia.addLast(projekt); projekt = p; zaznaczenie = null; wersjaPodgladu++; planujZapis()
    }

    private fun planujZapis() {
        zapis = "Zapisywanie…"
        zapisJob?.cancel()
        zapisJob = viewModelScope.launch { delay(900); zapiszTeraz() }
    }

    suspend fun zapiszTeraz() {
        try { api.zapisz(id, projekt); zapis = "Zapisano" } catch (e: Exception) { zapis = "Nie zapisano"; blad = e.message }
    }

    fun zapiszIZamknij(potem: () -> Unit) {
        pauza()
        zapisJob?.cancel()
        viewModelScope.launch { zapiszTeraz(); potem() }
    }

    // ── zegar podglądu ──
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
                czas = min(projekt.calosc, czas + (teraz - ostatni) / 1e9)
                ostatni = teraz
                if (czas >= projekt.calosc - 0.01) pauza()
            }
        }
    }

    fun pauza() { gra = false; zegar?.cancel() }

    fun skocz(t: Double) { czas = max(0.0, min(projekt.calosc, t)) }

    // ── montaż ──
    val zaznaczonyKlip: Int? get() = (zaznaczenie as? Zaznaczenie.KlipZ)?.i?.takeIf { it in projekt.klipy.indices }
    val zaznaczonyNapis: Int? get() = (zaznaczenie as? Zaznaczenie.NapisZ)?.i?.takeIf { it in projekt.napisy.indices }

    fun zmienKlip(i: Int, f: (Klip) -> Klip) = zmien { p -> p.copy(klipy = p.klipy.toMutableList().also { it[i] = f(it[i]) }) }
    fun zmienNapis(i: Int, f: (Napis) -> Napis) = zmien { p -> p.copy(napisy = p.napisy.toMutableList().also { it[i] = f(it[i]) }) }

    fun podziel() {
        val i = zaznaczonyKlip ?: projekt.klipW(czas) ?: return
        val k = projekt.klipy[i]
        val w = k.od + (czas - projekt.poczatki[i]) * max(0.25, k.tempo)
        if (w <= k.od + 0.2 || w >= k.koniec - 0.2) return
        zmien { p ->
            p.copy(klipy = p.klipy.toMutableList().apply {
                this[i] = k.copy(koniec = w, przejscie = "brak")
                add(i + 1, k.copy(od = w, klucz = UUID.randomUUID().toString()))
            })
        }
        zaznaczenie = Zaznaczenie.KlipZ(i + 1)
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
        val od = if (projekt.calosc > 0) min(czas, max(0.0, projekt.calosc - 1)) else 0.0
        zmien { p -> p.copy(napisy = p.napisy + Napis("Twój napis", od, od + 3)) }
        zaznaczenie = Zaznaczenie.NapisZ(projekt.napisy.size - 1)
    }

    fun api(): RolkiApi = api

    /** Utwór z galerii redakcji → kopia w rolce → muzyka pod całością. */
    fun uzyjMuzyki(u: Utwor, potem: () -> Unit) {
        pauza()
        viewModelScope.launch {
            zapisJob?.cancel()
            zapiszTeraz()
            try {
                val md = api.muzykaUzyj(id, u.id)
                media[md.id] = md
                zmien { it.copy(muzyka = it.muzyka.copy(m = md.id)) }
            } catch (e: Exception) { blad = e.message }
            potem()
        }
    }

    // ── film na serwerze ──
    fun renderuj() {
        pauza()
        zapisJob?.cancel()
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

    // ── nagrania z telefonu ──
    fun dodaj(uris: List<Uri>) {
        val ctx = getApplication<Application>()
        viewModelScope.launch {
            for (u in uris) {
                val typMime = ctx.contentResolver.getType(u) ?: ""
                val typ = if (typMime.startsWith("image")) "obraz" else "wideo"
                var nazwa = "nagranie"
                ctx.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                    if (c.moveToFirst()) nazwa = c.getString(0) ?: nazwa
                }
                val plik = File(ctx.cacheDir, UUID.randomUUID().toString() + "-" + nazwa.replace(Regex("[^\\w.\\-]"), "_"))
                try {
                    kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                        ctx.contentResolver.openInputStream(u)?.use { i -> plik.outputStream().use { i.copyTo(it) } }
                    }
                } catch (e: Exception) { blad = "„$nazwa”: nie udało się odczytać pliku."; continue }
                var dl = 0.0
                if (typ == "wideo") runCatching {
                    val r = MediaMetadataRetriever()
                    try {
                        r.setDataSource(plik.path)
                        dl = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDoubleOrNull() ?: 0.0) / 1000
                    } finally { r.release() }
                }
                val mid = RolkiApi.nowyMid()
                media[mid] = Media(mid, typ, nazwa, false, dl, "")
                lokalne[mid] = plik
                wysylanie[mid] = 0f
                val na = projekt.klipy.size
                zmien { p -> p.copy(klipy = p.klipy + Klip(mid, 0.0, if (typ == "obraz") 4.0 else max(0.5, dl), ruch = if (typ == "obraz") "najazd" else "brak")) }
                zaznaczenie = Zaznaczenie.KlipZ(na)
                try {
                    val g = api.wgraj(id, mid, plik, nazwa, typ, dl) { p -> wysylanie[mid] = p }
                    if (g != null) media[mid] = if (g.dlugosc == 0.0) g.copy(dlugosc = dl) else g
                    wysylanie.remove(mid)
                    wersjaPodgladu++
                    zapiszTeraz()
                } catch (e: Exception) {
                    wysylanie.remove(mid)
                    blad = "„$nazwa”: ${e.message}"
                }
            }
        }
    }

    /** Pliki z telefonu, zanim serwer odda adres — podgląd gra je od razu z pamięci telefonu. */
    val lokalne = mutableMapOf<String, File>()

    fun zrodlo(m: Media): String? = lokalne[m.id]?.let { Uri.fromFile(it).toString() } ?: m.url
}
