package pl.tvml.panel.start

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * Natywny start Panelu TVML (jak ios/PanelTVML/Start/Katalog.swift; projekt: Figma „Panel TVML — aplikacja natywna”, v4).
 * Działy i narzędzia: nazwy, kolory ikon, ikony (kształty jak w Figmie, rysowane kreską). Które narzędzia widzi
 * dana osoba, mówi panel (most „panelSesja”) — te same uprawnienia i „Dostosuj menu” co w przeglądarce.
 */
object Kolory {
    val tlo = Color.Black
    val karta = Color(0xFF1C1C1E)
    val karta2 = Color(0xFF2C2C2E)
    val zloty = Color(0xFFD4AF37)
    val naZlotym = Color(0xFF1C1606)
    val tekst = Color(0xFFF5F5F7)
    val tekst2 = Color(0xFF8E8E93)
    val czerwony = Color(0xFFFF453A)
    val zielony = Color(0xFF30D158)
    val linia = Color(0xFF38383A)
}

data class Dzial(val id: String, val nazwa: String, val tytul: String, val ikona: String, val kolor: Color)
data class Narzedzie(val ikona: String, val kolor: Color, val nazwa: String? = null)

object Katalog {
    val dzialy = listOf(
        Dzial("redakcja", "Redakcja", "Redakcja", "news", Color(0xFFFF9F0A)),
        Dzial("wideo", "Studio", "Wideo i social", "video", Color(0xFFFF375F)),
        Dzial("pogoda", "Pogoda", "Pogoda", "cloud", Color(0xFF0A84FF)),
        Dzial("kontakt", "Kontakt", "Kontakt", "mail", Color(0xFF30D158)),
        Dzial("strona", "Strona", "Strona", "world", Color(0xFF5E5CE6)),
        Dzial("ai", "Łukasz AI", "Łukasz AI", "sparkles", Color(0xFFBF5AF2)),
        Dzial("statystyki", "Statystyki", "Statystyki", "chart", Color(0xFF64D2FF)),
        Dzial("system", "System", "System", "gear", Color(0xFF8E8E93)),
    )

    fun dzial(id: String) = dzialy.firstOrNull { it.id == id }

    val narzedzia = mapOf(
        "editor" to Narzedzie("pencil", Color(0xFFD4AF37), "Nowy artykuł"),
        "articles" to Narzedzie("files", Color(0xFFFF9F0A)),
        "categories" to Narzedzie("category", Color(0xFF5E5CE6)),
        "tags" to Narzedzie("tag", Color(0xFF30D158)),
        "images" to Narzedzie("photo", Color(0xFF0A84FF)),
        "zrodla" to Narzedzie("books", Color(0xFFAC8E68)),
        "wiadomosci" to Narzedzie("chat", Color(0xFF30D158)),
        "uwagi" to Narzedzie("msg", Color(0xFFFF453A)),
        "zlecenia-ai" to Narzedzie("sparkles", Color(0xFFBF5AF2)),
        "pogoda" to Narzedzie("photo", Color(0xFF0A84FF)),
        "pogoda-kasia" to Narzedzie("cloud", Color(0xFF64D2FF)),
        "pogoda-nagrania" to Narzedzie("video", Color(0xFF5E5CE6)),
        "studio-rolek" to Narzedzie("video", Color(0xFFFF375F), "Studio"),
        "tydzien" to Narzedzie("cal", Color(0xFF5E5CE6)),
        "karuzela" to Narzedzie("slides", Color(0xFF0A84FF)),
        "classifieds" to Narzedzie("speaker", Color(0xFFFF9F0A)),
        "polls" to Narzedzie("bars", Color(0xFF30D158)),
        "comments" to Narzedzie("msg", Color(0xFF0A84FF)),
        "events" to Narzedzie("cal", Color(0xFFFF375F)),
        "ads" to Narzedzie("slides", Color(0xFFAC8E68)),
        "alerts" to Narzedzie("alert", Color(0xFFFF453A)),
        "contact" to Narzedzie("inbox", Color(0xFF30D158)),
        "sms" to Narzedzie("msg", Color(0xFF30D158)),
        "heatmap" to Narzedzie("click", Color(0xFFFF9F0A)),
        "analytics" to Narzedzie("chart", Color(0xFF64D2FF)),
        "mobile-app" to Narzedzie("phone", Color(0xFF8E8E93)),
        "serwery-prognoz" to Narzedzie("server", Color(0xFF0A84FF)),
        "help" to Narzedzie("book", Color(0xFFAC8E68)),
        "settings" to Narzedzie("gear", Color(0xFF8E8E93)),
    )

    fun ikona(v: String) = narzedzia[v]?.ikona ?: "grid"
    fun kolor(v: String) = narzedzia[v]?.kolor ?: Kolory.karta2
    fun nazwa(w: WidokPanelu) = narzedzia[w.v]?.nazwa ?: w.n

    val domyslneSkroty = listOf("editor", "studio-rolek", "pogoda-kasia", "contact", "zlecenia-ai", "articles")

    // Kształty ikon 24×24 (kreska), te same co w projekcie w Figmie.
    private val sciezki = mapOf(
        "news" to listOf("M16 6h3a1 1 0 0 1 1 1v11a2 2 0 0 1-4 0V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v12a3 3 0 0 0 3 3h11", "M8 8h4", "M8 12h4", "M8 16h4"),
        "pencil" to listOf("M4 20h4l10.5-10.5a2.828 2.828 0 1 0-4-4L4 16v4", "M13.5 6.5l4 4"),
        "cloud" to listOf("M6.657 18c-2.572 0-4.657-2.007-4.657-4.483s2.085-4.482 4.657-4.482c.393-1.762 1.794-3.2 3.675-3.773 1.88-.572 3.956-.193 5.444 1 1.488 1.19 2.162 3.007 1.77 4.769h.99c1.913 0 3.464 1.56 3.464 3.486 0 1.927-1.551 3.487-3.465 3.487h-11.878"),
        "video" to listOf("M15 10l4.553-2.276A1 1 0 0 1 21 8.618v6.764a1 1 0 0 1-1.447.894L15 14v-4z", "M3 8a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"),
        "world" to listOf("M3 12a9 9 0 1 0 18 0a9 9 0 0 0-18 0", "M3.6 9h16.8", "M3.6 15h16.8", "M11.5 3a17 17 0 0 0 0 18", "M12.5 3a17 17 0 0 1 0 18"),
        "mail" to listOf("M3 7a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z", "M3 7l9 6 9-6"),
        "sparkles" to listOf("M16 18a2 2 0 0 1 2 2a2 2 0 0 1 2-2a2 2 0 0 1-2-2a2 2 0 0 1-2 2z", "M16 6a2 2 0 0 1 2 2a2 2 0 0 1 2-2a2 2 0 0 1-2-2a2 2 0 0 1-2 2z", "M9 18a6 6 0 0 1 6-6a6 6 0 0 1-6-6a6 6 0 0 1-6 6a6 6 0 0 1 6 6z"),
        "chart" to listOf("M4 19h16", "M4 15l4-6 4 2 4-5 4 4"),
        "gear" to listOf("M10.325 4.317c.426-1.756 2.924-1.756 3.35 0a1.724 1.724 0 0 0 2.573 1.066c1.543-.94 3.31.826 2.37 2.37a1.724 1.724 0 0 0 1.065 2.572c1.756.426 1.756 2.924 0 3.35a1.724 1.724 0 0 0-1.066 2.573c.94 1.543-.826 3.31-2.37 2.37a1.724 1.724 0 0 0-2.572 1.065c-.426 1.756-2.924 1.756-3.35 0a1.724 1.724 0 0 0-2.573-1.066c-1.543.94-3.31-.826-2.37-2.37a1.724 1.724 0 0 0-1.065-2.572c-1.756-.426-1.756-2.924 0-3.35a1.724 1.724 0 0 0 1.066-2.573c-.94-1.543.826-3.31 2.37-2.37c1 .608 2.296.07 2.572-1.065z", "M9 12a3 3 0 1 0 6 0a3 3 0 0 0-6 0"),
        "home" to listOf("M5 12H3l9-9 9 9h-2", "M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7", "M9 21v-6a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v6"),
        "bell" to listOf("M10 5a2 2 0 1 1 4 0a7 7 0 0 1 4 6v3a4 4 0 0 0 2 3h-16a4 4 0 0 0 2-3v-3a7 7 0 0 1 4-6", "M9 17v1a3 3 0 0 0 6 0v-1"),
        "grid" to listOf("M4 4h6v6h-6z", "M14 4h6v6h-6z", "M4 14h6v6h-6z", "M14 14h6v6h-6z"),
        "chevR" to listOf("M9 6l6 6-6 6"),
        "chevL" to listOf("M15 6l-6 6 6 6"),
        "search" to listOf("M3 10a7 7 0 1 0 14 0a7 7 0 1 0-14 0", "M21 21l-6-6"),
        "files" to listOf("M15 3v4a1 1 0 0 0 1 1h4", "M18 17h-7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4l5 5v7a2 2 0 0 1-2 2z", "M16 17v2a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2h2"),
        "category" to listOf("M4 4h6v6h-6z", "M14 4h6v6h-6z", "M4 14h6v6h-6z", "M14 17a3 3 0 1 0 6 0a3 3 0 1 0-6 0"),
        "tag" to listOf("M6.5 7.5a1 1 0 1 0 2 0a1 1 0 1 0-2 0", "M3 6v5.172a2 2 0 0 0 .586 1.414l7.71 7.71a2.41 2.41 0 0 0 3.408 0l5.592-5.592a2.41 2.41 0 0 0 0-3.408l-7.71-7.71A2 2 0 0 0 11.172 3H6a3 3 0 0 0-3 3z"),
        "photo" to listOf("M15 8h.01", "M3 6a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v12a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z", "M3 16l5-5c.928-.893 2.072-.893 3 0l5 5", "M14 14l1-1c.928-.893 2.072-.893 3 0l3 3"),
        "books" to listOf("M5 5a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-2a1 1 0 0 1-1-1z", "M9 5a1 1 0 0 1 1-1h2a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-2a1 1 0 0 1-1-1z", "M13.8 4.56l2.18-.53c.56-.14 1.13.19 1.28.73l3.7 13.42a1 1 0 0 1-.64 1.22l-2.31.57c-.56.14-1.13-.19-1.28-.73l-3.7-13.42a1 1 0 0 1 .77-1.26z"),
        "zglos" to listOf("M18 4a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3h-5l-5 3v-3h-2a3 3 0 0 1-3-3v-8a3 3 0 0 1 3-3h12z", "M12 7.5v4", "M12 14.5v.01"),
        "msg" to listOf("M8 9h8", "M8 13h6", "M18 4a3 3 0 0 1 3 3v8a3 3 0 0 1-3 3h-5l-5 3v-3h-2a3 3 0 0 1-3-3v-8a3 3 0 0 1 3-3h12z"),
        "chat" to listOf("M21 14l-3-3h-7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v10", "M14 15v2a1 1 0 0 1-1 1h-7l-3 3v-10a1 1 0 0 1 1-1h2"),
        "users" to listOf("M5 7a4 4 0 1 0 8 0a4 4 0 1 0-8 0", "M3 21v-2a4 4 0 0 1 4-4h4a4 4 0 0 1 4 4v2", "M16 3.13a4 4 0 0 1 0 7.75", "M21 21v-2a4 4 0 0 0-3-3.85"),
        "wyslij" to listOf("M12 5v14", "M18 11l-6-6", "M6 11l6-6"),
        "cal" to listOf("M4 7a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z", "M16 3v4", "M8 3v4", "M4 11h16"),
        "slides" to listOf("M7 5h10v14H7z", "M3 7v10", "M21 7v10"),
        "speaker" to listOf("M18 8a3 3 0 0 1 0 6", "M10 8v11a1 1 0 0 1-1 1h-1a1 1 0 0 1-1-1v-5", "M12 8l4.524-3.77a.9.9 0 0 1 1.476.692v12.156a.9.9 0 0 1-1.476.692l-4.524-3.77h-8a1 1 0 0 1-1-1v-4a1 1 0 0 1 1-1h8"),
        "bars" to listOf("M3 13a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1z", "M15 9a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1z", "M9 5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1z", "M4 20h14"),
        "alert" to listOf("M12 9v4", "M10.363 3.591l-8.106 13.534a1.914 1.914 0 0 0 1.636 2.871h16.214a1.914 1.914 0 0 0 1.636-2.87l-8.106-13.536a1.914 1.914 0 0 0-3.274 0z", "M12 16h.01"),
        "inbox" to listOf("M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z", "M4 13h3l3 3h4l3-3h3"),
        "click" to listOf("M3 12l3 0", "M12 3l0 3", "M7.8 7.8l-2.2-2.2", "M16.2 7.8l2.2-2.2", "M7.8 16.2l-2.2 2.2", "M12 12l9 3-4 2-2 4-3-9"),
        "phone" to listOf("M6 5a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2z", "M11 4h2", "M12 17v.01"),
        "server" to listOf("M3 4a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v2a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z", "M3 15a3 3 0 0 1 3-3h12a3 3 0 0 1 3 3v2a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3z", "M7 5v.01", "M7 16v.01"),
        "book" to listOf("M3 19a9 9 0 0 1 9 0a9 9 0 0 1 9 0", "M3 6a9 9 0 0 1 9 0a9 9 0 0 1 9 0", "M3 6v13", "M12 6v13", "M21 6v13"),
        "check" to listOf("M5 12l5 5l10-10"),
        "plus" to listOf("M12 5v14", "M5 12h14"),
        "minus" to listOf("M5 12h14"),
        "x" to listOf("M18 6l-12 12", "M6 6l12 12"),
        "refresh" to listOf("M20 11a8.1 8.1 0 0 0-15.5-2m-.5-4v4h4", "M4 13a8.1 8.1 0 0 0 15.5 2m.5 4v-4h-4"),
        "pin" to listOf("M9 11a3 3 0 1 0 6 0a3 3 0 0 0-6 0", "M17.657 16.657l-4.243 4.243a2 2 0 0 1-2.827 0l-4.244-4.243a8 8 0 1 1 11.314 0z"),
        "live" to listOf("M6.7 17.3a8 8 0 0 1 0-10.6", "M17.3 6.7a8 8 0 0 1 0 10.6", "M9.5 14.5a4 4 0 0 1 0-5", "M14.5 9.5a4 4 0 0 1 0 5", "M11 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0"),
    )

    private val pamiec = HashMap<String, ImageVector>()

    /** Ikona kreską, w kolorze podanym przez Icon(tint = …). */
    fun wektor(nazwa: String): ImageVector = pamiec.getOrPut(nazwa) {
        val b = ImageVector.Builder(nazwa, 24.dp, 24.dp, 24f, 24f)
        for (d in sciezki[nazwa] ?: sciezki.getValue("grid")) {
            b.addPath(
                pathData = addPathNodes(d), fill = null, stroke = SolidColor(Color.White), strokeLineWidth = 2f,
                strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round,
            )
        }
        b.build()
    }
}
