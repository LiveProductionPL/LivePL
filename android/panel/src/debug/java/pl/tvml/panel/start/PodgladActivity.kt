package pl.tvml.panel.start

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.ui.Modifier
import org.json.JSONArray
import org.json.JSONObject

/** Tylko wersja debug: powłoka panelu z przykładową sesją i rolkami, bez logowania (zrzuty-panel.sh). */
class PodgladActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.decorView.setBackgroundColor(android.graphics.Color.BLACK)
        podgladRolek = JSONArray("""[
            {"id":"p1","tytul":"Jarmark na Rynku","stan":"gotowa","zmieniono":"2","dlugosc":42,"format":"9x16","plakat":"https://tvml.pl/assets/img/logo-dzien.png"},
            {"id":"p2","tytul":"Skrót meczu Unii Leszno","stan":"robocza","zmieniono":"1","dlugosc":190,"format":"16x9","plakat":""}]""")
        podgladArtykulow = JSONObject("""{"posts":[{"id":1,"title":"Jarmark na Rynku w Lesznie potrwa do niedzieli","status":"publish","categories":["Leszno"],"author":"Redakcja","date":"2026-12-16 09:30:00","views":1240,"link":"https://tvml.pl/","featured_image":"https://tvml.pl/assets/img/logo-dzien.png"},{"id":2,"title":"Skrót meczu Unii Leszno","status":"draft","categories":["Sport"],"author":"Redakcja","date":"2026-12-15 18:05:00","views":0,"link":"","featured_image":""},{"id":3,"title":"Nowy rozkład jazdy autobusów od stycznia. Sprawdzamy, co się zmieni dla pasażerów","status":"pending","categories":["Region"],"author":"Redakcja","date":"2026-12-15 12:00:00","views":0,"link":"","featured_image":""}]}""")
        podgladEdytora = JSONObject().put("id", 1).put("title", "Jarmark na Rynku w Lesznie potrwa do niedzieli").put("status", "draft")
            .put("author", "redakcja").put("authorDisplayName", "Redakcja").put("tags", "Leszno, jarmark").put("categories", JSONArray(listOf("Leszno")))
            .put("content", """<p><strong>Na leszczyńskim Rynku stanęło kilkadziesiąt stoisk.</strong> Jarmark potrwa do niedzieli.</p>
                <h2>Co w programie</h2><ul><li>występy szkół</li><li>warsztaty <a href="https://tvml.pl/">dla dzieci</a></li></ul>
                <figure><img src="https://tvml.pl/assets/img/logo-dzien.png" alt="Logo TVML"></figure><p>1.&nbsp;stycznia stoiska znikną.<br>Wstęp jest <b>wolny <i>dla</i></b> wszystkich.</p><ol><li>parking</li><li>dojazd</li></ol>
<p></p>""")
        val ekran = intent.getStringExtra("ekran")
        podgladRozmow = JSONObject("""{"nowe":3,"osoby":[{"id":4,"nazwa":"Ala Nowak","asystent":false}],"rozmowy":[{"z":4,"nazwa":"Ala Nowak","asystent":false,"ostatnia":"Masz zdjęcia z sesji?","kiedy":"2026-12-16 10:42:00","nowe":2},{"z":57,"nazwa":"Łukasz Nowak","asystent":true,"ostatnia":"Szkic o jarmarku jest gotowy do sprawdzenia.","kiedy":"2026-12-16 09:15:00","nowe":1},{"z":0,"nazwa":"Cała redakcja","asystent":false,"ostatnia":"Ty: Kolegium o 10","kiedy":"2026-12-15 18:02:00","nowe":0}]}""")
        podgladRozmowy = JSONObject("""{"nowe":0,"mozna":true,"asystent":false,"widziana":2,"wiecej":false,"wiadomosci":[{"id":1,"moja":false,"kto":"Ala Nowak","tresc":"Jadę na sesję rady. Kto robi zdjęcia?","kiedy":"2026-12-15 12:10:00"},{"id":2,"moja":true,"kto":"Ja","tresc":"Ja będę z aparatem, wyślę po 15.","kiedy":"2026-12-15 12:12:00"},{"id":3,"moja":false,"kto":"Ala Nowak","tresc":"Masz zdjęcia z sesji? Plan jest tu: https://tvml.pl/","kiedy":"2026-12-16 10:42:00"}]}""")
        val stan = StartStan(this).apply {
            if (ekran == "wiadomosci") pokazWiadomosci()
            if (ekran == "rozmowa") pokazWiadomosci(4)
            artykuly = intent.getStringExtra("ekran") == "artykuly"
            if (intent.getStringExtra("ekran") == "edytor") edytuj(1)
            if (intent.getStringExtra("ekran") == "wersja") aplikacja.nowa = WersjaAplikacji(999, "1.3", "Szybszy edytor.\nKomentarze akceptujesz jednym dotknięciem.\nPoprawiona ostrość kamery.", false)
            if (intent.getStringExtra("ekran") == "zglos") aplikacja.zglos(android.graphics.BitmapFactory.decodeResource(resources, android.R.drawable.ic_menu_gallery))
            sesja = Sesja("podglad", "Redakcja TVML", "0", listOf(
                WidokPanelu("editor", "redakcja", "Edytor", 0), WidokPanelu("wiadomosci", "redakcja", "Wiadomości", 0), WidokPanelu("studio-rolek", "wideo", "Studio", 0),
                WidokPanelu("tydzien", "wideo", "Tydzień w regionie", 0), WidokPanelu("karuzela", "wideo", "Dziś w Lesznie", 0)))
        }
        // Kontrola edytora na prawdziwym polu tekstu: nietknięty artykuł ma wrócić co do znaku (zrzuty-panel.sh czyta ten wpis).
        if (stan.edytor != null) window.decorView.postDelayed({
            val bylo = podgladEdytora!!.optString("content")
            val jest = stan.edytor?.html?.invoke().orEmpty()
            android.util.Log.i("pl.tvml.panel.edytor", if (jest == bylo) "TRESC-BEZ-ZMIAN" else "TRESC-ZMIENIONA $jest")
        }, 6000)
        setContent { Box(Modifier.safeDrawingPadding()) { Powloka(stan) } }
    }
}
