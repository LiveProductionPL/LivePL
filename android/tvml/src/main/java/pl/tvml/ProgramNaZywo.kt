package pl.tvml

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.net.toUri
import kotlinx.coroutines.delay
import org.json.JSONObject

/*
 * TVML 2.11 (Karol 15.12.2026: „Gdy będzie publikacja live, to w aplikacji też powinna być informacja, że program jest
 * na żywo”): czerwony pasek „NA ŻYWO” z tytułem i „Oglądaj” pod banerem na Starcie, gdy trwa program.
 * Dane z GET /api/v1/live (TVML Connect, Panel-TVML#434): {"live": null} albo {"live": {id, title, startedAt, url, orientation}}.
 * Bez pamięci podręcznej; błąd sieci, 404 (serwer jeszcze bez tej trasy) albo adres inny niż http(s) = bez paska.
 * Osobno od paska wiadomości z napisem „NA ŻYWO” (NaZywo w Baner.kt, config.ticker.live). Jak na iPhonie (TVML iOS 2.11).
 * Bez identyfikatorów i statystyk: zapytanie ma tylko lang=.
 */

private fun tn(klucz: String, pl: String, en: String, uk: String) = NapisyPogody.t(klucz, pl, en, uk)

/** Program nadawany teraz na żywo (transmisja na Facebooku). */
data class ProgramNaZywo(val id: String, val tytul: String, val adres: String)

object ProgramyNaZywo {
    /** Czerwień paska, ta sama w jasnym i ciemnym wyglądzie (#c22021, jak „NA ŻYWO” na tvml.pl). */
    val CZERWIEN = Color(0xFFC22021)

    /** Do zrzutu w wersji debug (--ez naZywo true): serwer ma teraz Facebooka wyłączonego, więc zawsze zwraca null. */
    val przyklad = ProgramNaZywo("l-przyklad", "Jarmark świąteczny na Rynku", "https://www.facebook.com/")

    /** Bieżący program albo null (brak programu, błąd sieci, 404). */
    suspend fun pobierz(): ProgramNaZywo? {
        val (kod, j) = Siec.v1BezSchowka("live", emptyMap())
        if (kod != 200 || j == null) return null
        return zJson(j.optJSONObject("live"))
    }

    fun zJson(l: JSONObject?): ProgramNaZywo? {
        if (l == null) return null
        val adres = l.s("url").trim()
        val schemat = runCatching { adres.toUri().scheme?.lowercase() }.getOrNull()
        if (schemat != "https" && schemat != "http") return null
        return ProgramNaZywo(l.s("id"), l.s("title").trim(), adres)
    }
}

/**
 * Pasek „NA ŻYWO” na Starcie. Sprawdza program przy wejściu na Start, po powrocie do aplikacji i co 60 s, dopóki Start
 * jest na ekranie; po zakończeniu programu znika sam. Stuknięcie otwiera transmisję w systemie: aplikacja Facebook,
 * jeśli przejmuje takie linki, inaczej przeglądarka.
 */
@Composable
fun PasekProgramuNaZywo(m: Magazyn) {
    LaunchedEffect(m.naEkranie, m.wznowienia) {
        while (m.naEkranie) {
            m.sprawdzNaZywo()
            delay(60_000)
        }
    }
    val p = m.programNaZywo ?: return
    val kontekst = LocalContext.current
    val naZywo = tn("app.liveNow", "NA ŻYWO", "LIVE", "НАЖИВО")
    val ogladaj = tn("app.liveWatch", "Oglądaj", "Watch", "Дивитися")
    // czytnik ekranu: „Na żywo: Jarmark świąteczny na Rynku. Oglądaj” (napis zwykłymi literami, nie wersalikami)
    val mowiony = naZywo.lowercase(Jezyk.locale).replaceFirstChar { it.titlecase(Jezyk.locale) }
    val opis = if (p.tytul.isEmpty()) "$mowiony. $ogladaj" else "$mowiony: ${p.tytul}. $ogladaj"
    // spokojne pulsowanie kropki: 1 → 0,35 → 1 w 1,6 s
    val puls by rememberInfiniteTransition(label = "naZywo").animateFloat(
        initialValue = 1f,
        targetValue = 0.35f,
        animationSpec = infiniteRepeatable(tween(800, easing = LinearEasing), RepeatMode.Reverse),
        label = "kropka",
    )
    Row(
        Modifier
            .fillMaxWidth()
            .height(44.dp)
            .background(ProgramyNaZywo.CZERWIEN)
            .clickable { otworzWSystemie(kontekst, p.adres.toUri()) }
            .clearAndSetSemantics {
                contentDescription = opis
                role = Role.Button
            }
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(Modifier.size(8.dp).alpha(puls).clip(CircleShape).background(Color.White))
        Text(naZywo, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Black, letterSpacing = 1.sp, maxLines = 1)
        Text(
            p.tytul,
            color = Color.White,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Box(
            Modifier.height(28.dp).clip(CircleShape).background(Color.White).padding(horizontal = 12.dp),
            contentAlignment = Alignment.Center,
        ) {
            Text(ogladaj, color = ProgramyNaZywo.CZERWIEN, fontSize = 13.sp, fontWeight = FontWeight.Bold, maxLines = 1)
        }
    }
}
