package pl.tvml

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import org.json.JSONObject

/*
 * TVML 2.10: blok Startu „Tydzień w regionie” (type „tydzien”, Panel-TVML#391, GET /api/v1/week). 1:1 z iOS
 * (TydzienWRegionie.swift, ios-tvml-29 1eef67d + e9c5384).
 * Karol 13.12: „Dojdzie też na stronie głównej nowy segment tydzień w regionie”, „daj tydzień w regionie przed wideo
 * wyróżnione”, „Ale tylko w telefonach”. Miejsce bloku ustawia serwer (home[]), aplikacja pokazuje go tam, gdzie przyjdzie.
 * Na Starcie tylko najnowszy odcinek (duży, z plakietką „Najnowszy”), starsze po stuknięciu „Poprzednie odcinki” w oknie
 * od dołu, jeden pod drugim (Karol 13.12: „Tylko ostatni odcinek chce by byl na startowej stronie ale jak ktos kilknie na
 * poprzednie odcinki to pokaze reszte”, iOS 9e7a781). Nad tytułem daty tygodnia, wielkość pliku w rogu kadru. Film (MP4 ok. 60 MB) rusza dopiero po stuknięciu, na pełnym ekranie w poziomie.
 */

/** Jeden odcinek z /api/v1/week: {id, tytul, dzien, od, do, url, plakat, rozmiar}. */
class OdcinekTygodnia private constructor(
    val id: String,
    /** tylko po polsku (wpisuje redakcja), np. „Tydzień w regionie. 7–13 grudnia 2026” */
    val tytul: String,
    val od: String,
    val koniec: String,
    val url: String,
    /** kadr z 15. sekundy; null, gdy serwer go jeszcze nie zrobił (wtedy klatka z filmu) */
    val plakat: String?,
    /** bajty pliku (0, gdy brak) */
    val rozmiar: Long,
) {
    /** Daty tygodnia w języku aplikacji: „7–13 grudnia 2026”, „30 listopada – 6 grudnia 2026”, „7–13 December 2026”. */
    val daty: String
        get() = runCatching {
            val a = java.time.LocalDate.parse(od)
            val b = java.time.LocalDate.parse(koniec)
            if (a.isAfter(b)) return@runCatching ""
            val f = android.icu.text.DateIntervalFormat.getInstance("dMMMMy", android.icu.util.ULocale.forLocale(Jezyk.locale))
            f.timeZone = android.icu.util.TimeZone.getTimeZone(Daty.strefa.id)
            val ms = { d: java.time.LocalDate -> d.atStartOfDay(Daty.strefa).toInstant().toEpochMilli() }
            f.format(android.icu.util.DateInterval(ms(a), ms(b)), StringBuffer(), java.text.FieldPosition(0)).toString()
        }.getOrDefault("")

    /** Wielkość pliku, żeby było widać, ile danych zużyje film: „57 MB”. */
    val megabajty: String?
        get() = if (rozmiar <= 0) null
        else "${maxOf(1L, Math.round(rozmiar / 1_000_000.0))} " + tw("app.week.mb", "MB", "MB", "МБ")

    /** Tytuł do pokazania: po polsku z serwera; w en i uk nazwa bloku w tym języku (daty są wiersz wyżej). */
    val tytulWJezyku: String
        get() = if (Jezyk.biezacy == "pl" && tytul.isNotEmpty()) tytul else nazwaTygodnia()

    companion object {
        /** Odcinek bez https w url jest pomijany; plakat "" = brak; rozmiar jako liczba albo tekst. */
        fun z(j: JSONObject): OdcinekTygodnia? {
            val url = j.s("url").trim().takeIf { it.startsWith("https://") } ?: return null
            val rozmiar = when (val r = j.opt("rozmiar")) {
                is Number -> r.toLong()
                is String -> r.trim().toLongOrNull() ?: 0L
                else -> 0L
            }
            return OdcinekTygodnia(
                j.s("id").ifEmpty { url }, Html.tekst(j.s("tytul")).trim(), j.s("od"), j.s("do"), url,
                j.s("plakat").trim().takeIf { it.startsWith("https://") }, rozmiar,
            )
        }
    }
}

/** Nazwa bloku w języku aplikacji (serwer nie tłumaczy tytułu bloku ani odcinków). */
private fun nazwaTygodnia() = tw("app.week.title", "Tydzień w regionie", "Week in the region", "Тиждень у регіоні")

/** Liczba odcinków z props.limit: domyślnie 7, przycinane do 1–30 (jak serwer). */
private fun limitTygodnia(limit: Int) = (if (limit > 0) limit else 7).coerceIn(1, 30)

/** Odcinki do bloku „tydzien” (najnowszy pierwszy). Błąd sieci zostawia to, co już było. */
suspend fun Magazyn.wczytajTydzien(limit: Int) {
    val j = Siec.v1Obiekt("week", mapOf("limit" to limitTygodnia(limit).toString())) ?: return
    tydzien = j.lista("odcinki").mapNotNull(OdcinekTygodnia::z)
}

/**
 * Zawartość bloku: nagłówek, duży kafel najnowszego odcinka i przycisk „Poprzednie odcinki”. Film i okno poprzednich
 * odcinków są nad całą aplikacją (m.plikFilmu i m.arkuszTygodnia w Glowny), a nie w bloku: Start leży w LazyColumn i po
 * obróceniu do poziomu blok wypadałby z ekranu razem z nimi (jak przy filmach YouTube, Karol 3.12).
 */
@Composable
fun BlokTygodnia(m: Magazyn, blok: BlokStartu) {
    LaunchedEffect(blok.id) { if (m.tydzien.isEmpty()) m.wczytajTydzien(blok.limit) }
    val lista = m.tydzien.take(limitTygodnia(blok.limit))
    val pierwszy = lista.firstOrNull() ?: return
    // domyślny polski tytuł bloku zamieniamy na nazwę w języku aplikacji
    val nazwa = if (blok.tytul.isEmpty() || blok.tytul == "Tydzień w regionie") nazwaTygodnia() else blok.tytul
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (!blok.ukryjTytul) Naglowek(nazwa)
        key(pierwszy.id) { KafelTygodnia(m, pierwszy, true, Modifier.fillMaxWidth()) }
        if (lista.size > 1) {
            Text(
                poprzednieOdcinki(),
                Modifier.clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button) { m.arkuszTygodnia = true }.padding(vertical = 6.dp),
                color = LocalBarwy.current.link, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
            )
        }
    }
}

private fun poprzednieOdcinki() = tw("app.week.previous", "Poprzednie odcinki", "Previous episodes", "Попередні випуски")

/**
 * Okno „Poprzednie odcinki”: starsze odcinki jeden pod drugim (jak na tvml.pl w telefonie), film po stuknięciu.
 * Ile ich jest, ustawia panel (props.limit bloku, domyślnie 7 razem z najnowszym), bo tyle pobiera [wczytajTydzien].
 */
@Composable
fun PoprzednieOdcinkiArkusz(m: Magazyn) {
    Arkusz(poprzednieOdcinki(), { m.arkuszTygodnia = false }) {
        Column(Modifier.fillMaxWidth().widthIn(max = 760.dp).padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(22.dp)) {
            m.tydzien.drop(1).forEach { o -> key(o.id) { KafelTygodnia(m, o, false, Modifier.fillMaxWidth()) } }
        }
    }
}

/** Kafel odcinka: kadr 16:9 z ▶ (plakietka „Najnowszy” w lewym górnym rogu, wielkość pliku w prawym dolnym), pod nim daty i tytuł. */
@Composable
private fun KafelTygodnia(m: Magazyn, o: OdcinekTygodnia, najnowszy: Boolean, modifier: Modifier) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val najnowszyNapis = tw("app.week.latest", "Najnowszy", "Latest", "Найновіший")
    val podpowiedz = tw("app.week.playHint", "Odtwarza film", "Plays the video", "Відтворює відео")
    val opis = listOfNotNull(najnowszyNapis.takeIf { najnowszy }, o.tytulWJezyku, o.daty.ifEmpty { null }, o.megabajty).joinToString(", ")
    val odtworz = { m.plikFilmu = o.url }
    Column(
        modifier.clickable(role = Role.Button, onClickLabel = podpowiedz) { odtworz() }
            .clearAndSetSemantics {
                contentDescription = opis
                role = Role.Button
                onClick(podpowiedz) { odtworz(); true }
            },
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        val rogi = RoundedCornerShape(if (najnowszy) 14.dp else 12.dp)
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(rogi).background(kolor(0x1c2840)), contentAlignment = Alignment.Center) {
            PlakatTygodnia(o, Modifier.matchParentSize())
            Box(
                Modifier.size(if (najnowszy) 52.dp else 40.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.55f)),
                contentAlignment = Alignment.Center,
            ) { Icon(Ikony.odtworz, null, tint = Color.White, modifier = Modifier.size(if (najnowszy) 22.dp else 18.dp)) }
            if (najnowszy) {
                Text(
                    najnowszyNapis.uppercase(Jezyk.locale),
                    Modifier.align(Alignment.TopStart).padding(10.dp).clip(RoundedCornerShape(50)).background(m.motyw.akcent.w(ciemny))
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                    color = m.motyw.napisNaAkcencie.w(ciemny), fontSize = 11.sp, fontWeight = FontWeight.Black, maxLines = 1,
                )
            }
            // wielkość pliku w rogu kadru (na małych kafelkach nie mieściła się obok dat; iOS e9c5384)
            o.megabajty?.let { mb ->
                Text(
                    mb,
                    Modifier.align(Alignment.BottomEnd).padding(8.dp).clip(RoundedCornerShape(5.dp)).background(Color.Black.copy(alpha = 0.6f))
                        .padding(horizontal = 7.dp, vertical = 2.dp),
                    color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold, maxLines = 1,
                )
            }
        }
        val daty = o.daty
        if (daty.isNotEmpty()) {
            Text(
                daty, Modifier.padding(top = 2.dp), color = b.slaby, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            o.tytulWJezyku, color = b.tekst, fontSize = if (najnowszy) 16.sp else 13.sp, lineHeight = if (najnowszy) 21.sp else 17.sp,
            fontWeight = if (najnowszy) FontWeight.Bold else FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Plakat z serwera, a bez niego klatka z 1. sekundy filmu (pobierana raz i pamiętana do końca działania aplikacji). */
@Composable
private fun PlakatTygodnia(o: OdcinekTygodnia, modifier: Modifier) {
    val plakat = o.plakat
    if (plakat != null) {
        AsyncImage(plakat, null, modifier, contentScale = ContentScale.Crop)
        return
    }
    val klatka by produceState<android.graphics.Bitmap?>(KlatkiTygodnia.klatki.get(o.url), o.url) {
        if (value == null) value = KlatkiTygodnia.wczytaj(o.url)
    }
    klatka?.let { androidx.compose.foundation.Image(it.asImageBitmap(), null, modifier, contentScale = ContentScale.Crop) }
}

/** Klatki z 1. sekundy filmów bez plakatu (najwyżej 8 w pamięci); null = błąd albo brak sieci. */
private object KlatkiTygodnia {
    val klatki = android.util.LruCache<String, android.graphics.Bitmap>(8)

    suspend fun wczytaj(adres: String): android.graphics.Bitmap? = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
        klatki.get(adres)?.let { return@withContext it }
        val r = android.media.MediaMetadataRetriever()
        try {
            r.setDataSource(adres, HashMap())
            val k = if (android.os.Build.VERSION.SDK_INT >= 27)
                r.getScaledFrameAtTime(1_000_000L, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 960, 540)
            else r.getFrameAtTime(1_000_000L, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            k?.also { klatki.put(adres, it) }
        } catch (e: Exception) {
            null
        } finally {
            runCatching { r.release() }
        }
    }
}
