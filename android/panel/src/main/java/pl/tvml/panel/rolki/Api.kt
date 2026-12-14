// Natywne Studio Rolek (Android) — rozmowa z serwerem panelu: tvml-db.php?action=reels, ten sam token sesji co panel
// (nagłówek X-TVML-Auth). Nagrania idą kawałkami po 8 MB, jak w przeglądarkowym edytorze.
package pl.tvml.panel.rolki

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.SecureRandom

class BladApi(wiadomosc: String) : IOException(wiadomosc)

class RolkiApi(private val token: String) {
    private val adres = "https://tvml.pl/app/panel/tvml-db.php?action=reels"

    private fun polacz(): HttpURLConnection = (URL(adres).openConnection() as HttpURLConnection).apply {
        requestMethod = "POST"
        connectTimeout = 20_000
        readTimeout = 120_000
        doOutput = true
        setRequestProperty("X-TVML-Auth", token)
        setRequestProperty("Accept", "application/json")
    }

    private fun odpowiedz(c: HttpURLConnection): JSONObject {
        val kod = c.responseCode
        val tekst = (if (kod < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
        if (kod == 401) throw BladApi("Sesja wygasła — zaloguj się ponownie w panelu.")
        val j = try { JSONObject(tekst) } catch (e: Exception) { throw BladApi("Serwer odpowiedział błędem ($kod).") }
        if (!j.optBoolean("ok", kod < 400)) throw BladApi(j.optString("error", j.optString("blad", "Błąd serwera ($kod).")))
        return j
    }

    suspend fun wyslij(dane: JSONObject): JSONObject = withContext(Dispatchers.IO) {
        val c = polacz()
        c.setRequestProperty("Content-Type", "application/json; charset=utf-8")
        c.outputStream.use { it.write(dane.toString().toByteArray()) }
        odpowiedz(c)
    }

    class Wczytana(val tytul: String, val projekt: Projekt, val media: List<Media>, val stan: StanRenderu)

    private fun rolka(j: JSONObject): Wczytana {
        val r = j.optJSONObject("rolka") ?: j
        val m = r.optJSONArray("media")
        return Wczytana(
            r.optString("tytul", "Rolka"),
            Projekt.z(r.optJSONObject("projekt")),
            if (m == null) emptyList() else (0 until m.length()).mapNotNull { m.optJSONObject(it)?.let(Media::z) },
            r.optString("stan", "szkic").let { st -> StanRenderu(st, r.optInt("postep", 0), if (st == "blad") r.optString("komunikat") else r.optString("etap")) },
        )
    }

    suspend fun wczytaj(id: String) = rolka(wyslij(JSONObject().put("op", "wczytaj").put("id", id)))
    suspend fun stan(id: String) = rolka(wyslij(JSONObject().put("op", "stan").put("id", id))).stan
    suspend fun zapisz(id: String, p: Projekt) { wyslij(JSONObject().put("op", "zapisz").put("id", id).put("projekt", p.json())) }
    suspend fun renderuj(id: String): String = wyslij(JSONObject().put("op", "renderuj").put("id", id)).optString("komunikat", "")

    /** Wysyła plik kawałkami; zwraca gotowy wpis media (albo null, gdy serwer go nie podał). */
    suspend fun wgraj(id: String, mid: String, plik: File, nazwa: String, typ: String, dlugosc: Double, postep: (Float) -> Unit): Media? =
        withContext(Dispatchers.IO) {
            val kawalek = 8L * 1024 * 1024
            val rozmiar = plik.length()
            val ile = maxOf(1, ((rozmiar + kawalek - 1) / kawalek).toInt())
            var wynik: JSONObject? = null
            RandomAccessFile(plik, "r").use { raf ->
                var nr = 0
                while (nr < ile) {
                    val dl = minOf(kawalek, rozmiar - nr * kawalek).toInt().coerceAtLeast(0)
                    val bajty = ByteArray(dl)
                    raf.seek(nr * kawalek)
                    raf.readFully(bajty)
                    var proba = 0
                    while (true) {
                        try {
                            wynik = wyslijKawalek(id, mid, nr, nr == ile - 1, nazwa, rozmiar, typ, dlugosc, bajty)
                            break
                        } catch (e: BladApi) {
                            // serwer oczekuje innego kawałka (np. po wznowieniu) — przeskocz tam
                            val oczek = Regex("oczekiwano (\\d+)").find(e.message ?: "")?.groupValues?.get(1)?.toIntOrNull()
                            if (oczek != null && oczek != nr) { nr = oczek - 1; break }
                            if (++proba >= 3) throw e
                            delay(1500L * proba)
                        } catch (e: IOException) {
                            if (++proba >= 3) throw e
                            delay(1500L * proba)
                        }
                    }
                    nr++
                    postep(nr.toFloat() / ile)
                }
            }
            wynik?.optJSONObject("media")?.let(Media::z)
        }

    private fun wyslijKawalek(id: String, mid: String, nr: Int, koniec: Boolean, nazwa: String, rozmiar: Long, typ: String,
                              dlugosc: Double, bajty: ByteArray): JSONObject {
        val granica = "----tvml" + System.nanoTime()
        val c = polacz()
        c.setRequestProperty("Content-Type", "multipart/form-data; boundary=$granica")
        c.outputStream.buffered().use { o ->
            fun pole(n: String, w: String) {
                o.write("--$granica\r\nContent-Disposition: form-data; name=\"$n\"\r\n\r\n$w\r\n".toByteArray())
            }
            pole("op", "wgraj"); pole("id", id); pole("mid", mid); pole("nr", nr.toString()); pole("koniec", if (koniec) "1" else "0")
            pole("nazwa", nazwa); pole("rozmiar", rozmiar.toString()); pole("typ", typ); pole("dlugosc", dlugosc.toString())
            o.write("--$granica\r\nContent-Disposition: form-data; name=\"kawalek\"; filename=\"kawalek\"\r\nContent-Type: application/octet-stream\r\n\r\n".toByteArray())
            o.write(bajty)
            o.write("\r\n--$granica--\r\n".toByteArray())
        }
        return odpowiedz(c)
    }

    companion object {
        fun nowyMid(): String {
            val b = ByteArray(8); SecureRandom().nextBytes(b)
            return "m" + b.joinToString("") { "%02x".format(it) }
        }
    }
}
