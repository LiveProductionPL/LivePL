package pl.tvml

import android.animation.ValueAnimator
import android.content.Context
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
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

    /**
     * Adres tvml.pl i YouTube przez trasę aplikacji (jak inne linki z panelu), każdy inny w systemie: aplikacja Facebook,
     * jeśli przejmuje takie linki, inaczej przeglądarka (Trasa otwiera zewnętrzne w karcie przeglądarki, bez Facebooka).
     */
    fun otworz(m: Magazyn, kontekst: Context, adres: String) {
        val c = Trasa.cel(adres, m.kategorieSubportali.keys)
        if (c == null || c is CelLinku.Zewnetrzny) otworzWSystemie(kontekst, adres.toUri()) else Trasa.otworz(m, kontekst, c, adres)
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
 * Pasek „NA ŻYWO” na Starcie, 1:1 z TVML iOS 2.11. Sprawdza program przy wejściu na Start, po powrocie do aplikacji
 * i co 60 s, dopóki Start jest na ekranie; po zakończeniu programu znika sam. Stuknięcie: adres tvml.pl przez trasę
 * aplikacji, każdy inny w systemie (aplikacja Facebook, jeśli przejmuje takie linki, inaczej przeglądarka).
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
    val etykieta = tn("app.liveStream.badge", "NA ŻYWO", "LIVE", "НАЖИВО")
    val ogladaj = tn("app.liveStream.watch", "Oglądaj", "Watch", "Дивитися")
    // czytnik ekranu jednym przyciskiem: „Na żywo: Jarmark świąteczny na Rynku. Oglądaj”
    val mowiony = tn("app.liveStream.spoken", "Na żywo", "Live", "Наживо")
    val opis = if (p.tytul.isEmpty()) "$mowiony. $ogladaj" else "$mowiony: ${p.tytul}. $ogladaj"
    // kropka pulsuje (przezroczystość 1 → 0,35 w 1 s i z powrotem w 1 s), a stoi przy wyłączonych animacjach w telefonie
    val bezRuchu = !ValueAnimator.areAnimatorsEnabled()
    val puls by rememberInfiniteTransition(label = "naZywo").animateFloat(
        initialValue = 1f,
        targetValue = 0.35f,
        animationSpec = infiniteRepeatable(tween(1000, easing = EaseInOut), RepeatMode.Reverse),
        label = "kropka",
    )
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 44.dp)
            .background(ProgramyNaZywo.CZERWIEN)
            .clickable { ProgramyNaZywo.otworz(m, kontekst, p.adres) }
            .clearAndSetSemantics {
                contentDescription = opis
                role = Role.Button
            }
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(8.dp).alpha(if (bezRuchu) 1f else puls).clip(CircleShape).background(Color.White))
        Spacer(Modifier.width(6.dp))
        Text(etykieta, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 1.sp, maxLines = 1)
        Spacer(Modifier.width(10.dp))
        // pusty tytuł: sama etykieta i „Oglądaj” (miejsce tytułu zostaje puste)
        Text(
            p.tytul,
            color = Color.White,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Spacer(Modifier.width(10.dp))
        Text(ogladaj, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1)
        // strzałka › z 4 odstępu: ikona 16 ma 4 pustego miejsca po lewej stronie znaku
        Icon(Ikony.dalej, null, tint = Color.White, modifier = Modifier.size(16.dp))
    }
}
