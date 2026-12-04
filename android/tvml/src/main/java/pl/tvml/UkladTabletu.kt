package pl.tvml

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * TVML na tablecie (Karol 4.12.2026: „ekran na iPad musi być szerokość 100% a nie jak na tel w powiększeniu”; Android
 * 1:1 z UkladIPada.swift). Telefon (także obrócony) zostaje jak dotąd. Na szerokim ekranie treść zajmuje całą szerokość:
 * Start w dwóch kolumnach jak tvml.pl na komputerze, wpisy i filmy w siatce, artykuł z panelem najnowszych.
 */
object UkladTabletu {
    /**
     * Szeroki ekran: tablet (najmniejsza szerokość ekranu co najmniej 600 dp, jak klasa regular na iPadzie) i co
     * najmniej 700 dp miejsca na ten widok. Telefon obrócony poziomo i wąskie okno (podział ekranu) zostają jak telefon.
     */
    @Composable
    fun szeroki(szerokosc: Dp): Boolean = LocalConfiguration.current.smallestScreenWidthDp >= 600 && szerokosc >= 700.dp

    /** Kolumny siatki wpisów i filmów dla danej szerokości: 3 od 1000 dp, 2 od 600 dp, inaczej 1. */
    fun kolumny(szerokosc: Dp): Int = if (szerokosc >= 1000.dp) 3 else if (szerokosc >= 600.dp) 2 else 1

    /** Margines z boków ekranu: 24 dp na tablecie, 16 dp na telefonie. */
    fun margines(szeroki: Boolean): Dp = if (szeroki) 24.dp else 16.dp

    /** Szerokość prawej kolumny (Start, artykuł): 32% ekranu, od 320 do 400 dp. */
    fun boczna(szerokosc: Dp): Dp = (szerokosc * 0.32f).coerceIn(320.dp, 400.dp)

    /** Bloki Startu w prawej kolumnie na tablecie (krótkie i „boczne” jak na tvml.pl); reszta w lewej, szerszej. */
    val blokiBoczne = setOf("weather", "alert", "poll", "events", "mostread", "social", "counties", "classifieds")
}

/** Szerokość kolumny Startu, w której leży blok (bez marginesów ekranu). 0 = telefon: blok rysuje się jak dotąd. */
val LocalSzerokoscKolumny = staticCompositionLocalOf { 0.dp }

/** Wpisy jako wiersze: na telefonie jeden pod drugim, w szerokiej kolumnie w siatce po 2 albo 3, równej wysokości w rzędzie. */
@Composable
fun SiatkaWpisow(lista: List<Artykul>, szerokosc: Dp) {
    val n = UkladTabletu.kolumny(szerokosc)
    if (n <= 1) {
        lista.forEach { a -> key(a.id) { WierszArtykulu(a) } }
    } else {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            lista.chunked(n).forEach { rzad -> key(rzad.first().id) { RzadWpisow(rzad, n) } }
        }
    }
}

/** To samo w leniwej liście (lista działu, gminy): rząd siatki to jeden element listy. */
fun LazyListScope.siatkaWpisow(lista: List<Artykul>, szerokosc: Dp, klucz: (Artykul) -> Any) {
    val n = UkladTabletu.kolumny(szerokosc)
    if (n <= 1) items(lista, key = klucz) { WierszArtykulu(it) }
    else lista.chunked(n).forEach { rzad -> item(key = "rzad-" + klucz(rzad.first())) { RzadWpisow(rzad, n) } }
}

/** Rząd siatki: karty tej samej wysokości (co najmniej 96 dp), w niepełnym rzędzie puste miejsca tej samej szerokości. */
@Composable
private fun RzadWpisow(rzad: List<Artykul>, n: Int) {
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        rzad.forEach { a -> key(a.id) { WierszArtykulu(a, Modifier.weight(1f).fillMaxHeight().heightIn(min = 96.dp)) } }
        repeat(n - rzad.size) { Spacer(Modifier.weight(1f)) }
    }
}

/** Prawa kolumna artykułu na tablecie: najnowsze wiadomości (bez tej, którą czytasz), jak boczna kolumna tvml.pl. */
@Composable
fun PanelNajnowszych(m: Magazyn, biezacy: Int, modifier: Modifier = Modifier) {
    val lista = m.najnowsze.filter { it.id != biezacy }.take(8)
    if (lista.isEmpty()) return
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Naglowek(tl("app.latest", "Najnowsze"))
        lista.forEach { a -> key(a.id) { WierszArtykulu(a) } }
    }
}

/**
 * Tekst do czytania (podstrona, wydarzenie, sonda, zakładka-strona): na tablecie wygodna szerokość wiersza (do 820 dp)
 * pośrodku ekranu, tło na całą szerokość. Na telefonie bez zmian.
 */
@Composable
fun KolumnaCzytania(tresc: @Composable () -> Unit) {
    Box(Modifier.fillMaxSize().background(LocalBarwy.current.tlo), contentAlignment = Alignment.TopCenter) {
        Box(Modifier.widthIn(max = 820.dp).fillMaxHeight()) { tresc() }
    }
}
