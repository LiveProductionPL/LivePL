// Natywne Studio Rolek (Android) — galeria muzyki redakcji (op muzyka_lista / muzyka_uzyj), bez wychodzenia z edytora.
package pl.tvml.panel.rolki

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.MediaItem
import androidx.media3.exoplayer.ExoPlayer
import org.json.JSONObject

data class Utwor(val id: String, val tytul: String, val kategoria: String, val dlugosc: Double, val src: String) {
    val url: String? get() = if (src.isEmpty()) null else if (src.startsWith("http")) src else "https://tvml.pl/" + src.trimStart('/')
}

suspend fun RolkiApi.muzykaLista(): List<Utwor> {
    val a = wyslij(JSONObject().put("op", "muzyka_lista")).optJSONArray("utwory") ?: return emptyList()
    return (0 until a.length()).mapNotNull { a.optJSONObject(it) }.map {
        Utwor(it.optString("id"), it.optString("tytul"), it.optString("kategoria", "inne"), it.optDouble("dlugosc", 0.0), it.optString("src"))
    }
}

suspend fun RolkiApi.muzykaUzyj(id: String, mid: String): Media {
    val m = wyslij(JSONObject().put("op", "muzyka_uzyj").put("id", id).put("mid", mid)).optJSONObject("media")
        ?: throw BladApi("Nie udało się dodać utworu.")
    return Media.z(m)
}

@Composable
fun GaleriaMuzyki(s: EdytorStan, zamknij: () -> Unit) {
    val ctx = LocalContext.current
    val odsluch = remember { ExoPlayer.Builder(ctx).build() }
    DisposableEffect(Unit) { onDispose { odsluch.release() } }
    var utwory by remember { mutableStateOf<List<Utwor>?>(null) }
    var gra by remember { mutableStateOf<String?>(null) }
    var dodaje by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) {
        utwory = try { s.api().muzykaLista() } catch (e: Exception) { s.blad = e.message; emptyList() }
    }
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Muzyka z galerii", fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.weight(1f))
            TextButton({ odsluch.stop(); zamknij() }) { Text("Zamknij") }
        }
        val lista = utwory
        when {
            lista == null -> Box(Modifier.fillMaxWidth().height(160.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            lista.isEmpty() -> Text("Galeria jest pusta. Utwory dodasz w panelu na komputerze (Studio Rolek → Muzyka).",
                Modifier.padding(vertical = 24.dp), color = Color.Gray)
            else -> LazyColumn(Modifier.heightIn(max = 480.dp)) {
                items(lista, key = { it.id }) { u ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextButton({
                            if (gra == u.id) { odsluch.stop(); gra = null }
                            else u.url?.let { odsluch.setMediaItem(MediaItem.fromUri(it)); odsluch.prepare(); odsluch.play(); gra = u.id }
                        }) { Text(if (gra == u.id) "■" else "▶", fontSize = 20.sp) }
                        Column(Modifier.weight(1f)) {
                            Text(u.tytul, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(Slowniki.nazwa(u.kategoria) + " · " + "%d:%02d".format(u.dlugosc.toInt() / 60, u.dlugosc.toInt() % 60),
                                color = Color.Gray, fontSize = 12.sp)
                        }
                        if (dodaje == u.id) CircularProgressIndicator(Modifier.size(24.dp))
                        else Button({
                            dodaje = u.id; odsluch.stop(); gra = null
                            s.uzyjMuzyki(u) { dodaje = null; zamknij() }
                        }, enabled = dodaje == null) { Text("Użyj") }
                    }
                }
            }
        }
    }
}
