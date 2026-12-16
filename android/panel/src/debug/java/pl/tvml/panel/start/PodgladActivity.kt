package pl.tvml.panel.start

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.ui.Modifier
import org.json.JSONArray

/** Tylko wersja debug: powłoka panelu z przykładową sesją i rolkami, bez logowania (zrzuty-panel.sh). */
class PodgladActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.decorView.setBackgroundColor(android.graphics.Color.BLACK)
        podgladRolek = JSONArray("""[
            {"id":"p1","tytul":"Jarmark na Rynku","stan":"gotowa","zmieniono":"2","dlugosc":42,"format":"9x16","plakat":"https://tvml.pl/assets/img/logo-dzien.png"},
            {"id":"p2","tytul":"Skrót meczu Unii Leszno","stan":"robocza","zmieniono":"1","dlugosc":190,"format":"16x9","plakat":""}]""")
        val stan = StartStan(this).apply {
            sesja = Sesja("podglad", "Redakcja TVML", "0", listOf(
                WidokPanelu("editor", "redakcja", "Edytor", 0), WidokPanelu("studio-rolek", "wideo", "Studio", 0),
                WidokPanelu("tydzien", "wideo", "Tydzień w regionie", 0), WidokPanelu("karuzela", "wideo", "Dziś w Lesznie", 0)))
        }
        setContent { Box(Modifier.safeDrawingPadding()) { Powloka(stan) } }
    }
}
