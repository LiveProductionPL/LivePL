package pl.tvml

import android.Manifest
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.app.ActivityCompat
import androidx.glance.appwidget.GlanceAppWidgetManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.ZonedDateTime

/**
 * TVML 2.8: miejsce widżetu pogody. TVML 2.13 (Karol 17.12.2026: „więcej opcji i funkcji, użytkownik może dowolnie sobie
 * go skonfigurować wyglądem i wielkością … opcja też tła przezroczystego”): pełne ustawienia każdego widżetu, jak
 * „Edytuj widżet” na iPhonie — miejsce, tło (też przezroczyste z jasnym albo ciemnym tekstem i krycie tła), układ,
 * prognoza, ostrzeżenia IMGW i logo. Na górze podgląd tego widżetu na prawdziwej tapecie telefonu (okno pokazuje
 * tapetę), zmiany widać od razu. Otwiera się przy dodawaniu widżetu (Android 11 i starsze) i z ustawień widżetu
 * (przytrzymanie → ołówek). „Gotowe” zapisuje, Wstecz i „Anuluj” zostawiają widżet jak był.
 * TVML 2.14: „Moje położenie” (WidzetPolozenie.kt) z wyjaśnieniem i prośbą o przybliżoną lokalizację; tu otwiera się
 * też widżet z „Moim położeniem” bez zgody (dopisek „Włącz lokalizację”).
 * Wersja debug do zrzutów: --ez podglad true [--es rozmiar maly|sredni|duzy|pasek] [--es tlo …] [--ez przewin true]
 * [--es miejsce moje].
 */
class WidzetMiejsce : ComponentActivity() {
    /** zgoda na lokalizację — sprawdzana przy każdym powrocie (okno zgody, ustawienia telefonu) */
    private val zgoda = mutableStateOf(false)

    override fun onResume() {
        super.onResume()
        zgoda.value = Lokalizator.maZgode(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val i = intent
        val id = i?.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        val demo = BuildConfig.DEBUG && i?.getBooleanExtra("podglad", false) == true
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID && !demo) {
            finish()
            return
        }
        if (!demo) setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
        // zrzuty po polsku niezależnie od języka emulatora (--es jezyk pl, jak w MainActivity)
        if (demo) i?.getStringExtra("jezyk")?.let {
            Jezyk.przygotujRaz(this)
            Jezyk.ustaw(it)
        }
        val jezyk = WzJezyk.aplikacji(this)
        var start = if (demo) WzOpcje() else WzUstawienia.wczytaj(this, id)
        if (demo) {
            i?.getStringExtra("tlo")?.let { start = start.copy(tlo = WzTlo.z(it)) }
            i?.getStringExtra("uklad")?.let { start = start.copy(uklad = WzUklad.z(it)) }
            i?.getStringExtra("miejsce")?.let { start = start.copy(miejsce = it) }
        }
        zgoda.value = Lokalizator.maZgode(this)
        val rozmiar = if (demo) rozmiarZNazwy(i?.getStringExtra("rozmiar")) else rozmiarWidzetu(id)
        val przewin = demo && i?.getBooleanExtra("przewin", false) == true
        // jasne ikony paska stanu: nad podglądem jest tapeta telefonu; ikony paska nawigacji jak tryb ciemny telefonu,
        // pod nimi systemowa belka (Theme.TVML.UstawieniaWidzetu), tak jak wcześniej enableEdgeToEdge() bez stylu nawigacji
        val nocTelefonu = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        paskiPrzezroczyste(jasneIkonyStanu = true, jasneIkonyNawigacji = nocTelefonu)
        setContent {
            val ciemny = isSystemInDarkTheme()
            val barwy = if (ciemny) Barwy.noc else Barwy.dzien
            val schemat = if (ciemny) {
                darkColorScheme(surface = barwy.karta, background = barwy.tlo, primary = barwy.link, onPrimary = Color(0xff0b1830))
            } else {
                lightColorScheme(surface = barwy.karta, background = barwy.tlo, primary = barwy.link, onPrimary = Color.White)
            }
            MaterialTheme(colorScheme = schemat) {
                CompositionLocalProvider(LocalBarwy provides barwy, LocalCiemny provides ciemny) {
                    UstawieniaWidzetu(jezyk, start, rozmiar, przewin, zgoda.value, { zgoda.value = it }, gotowe = { o ->
                        if (!demo) zapisz(id, o)
                        finish()
                    }, anuluj = { finish() })
                }
            }
        }
    }

    private fun rozmiarZNazwy(n: String?): DpSize = when (n) {
        "maly" -> PODGLAD_MALY
        "duzy" -> PODGLAD_DUZY
        "pasek" -> PODGLAD_PASEK
        else -> PODGLAD_SREDNI
    }

    /** Rozmiar tego widżetu na ekranie (pion: najmniejsza szerokość i największa wysokość), a bez niego — z galerii. */
    private fun rozmiarWidzetu(id: Int): DpSize {
        val m = AppWidgetManager.getInstance(this)
        val o = runCatching { m.getAppWidgetOptions(id) }.getOrNull()
        val w = o?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0
        val h = o?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0
        if (w > 0 && h > 0) return DpSize(w.coerceIn(100, 420).dp, h.coerceIn(48, 480).dp)
        val klasa = runCatching { m.getAppWidgetInfo(id)?.provider?.className }.getOrNull().orEmpty()
        return when {
            klasa.endsWith("PasekOdbiornik") -> PODGLAD_PASEK
            klasa.endsWith("MalyOdbiornik") -> PODGLAD_MALY
            klasa.endsWith("DuzyOdbiornik") -> PODGLAD_DUZY
            else -> PODGLAD_SREDNI
        }
    }

    private fun zapisz(id: Int, o: WzOpcje) {
        WzUstawienia.zapisz(this, id, o)
        val k = applicationContext
        zakresWidzetow.launch {
            runCatching { WidzetPogody().update(k, GlanceAppWidgetManager(k).getGlanceIdBy(id)) }
        }
    }
}

@Composable
private fun UstawieniaWidzetu(
    jezyk: String,
    start: WzOpcje,
    rozmiar: DpSize,
    przewin: Boolean,
    zgoda: Boolean,
    ustawZgode: (Boolean) -> Unit,
    gotowe: (WzOpcje) -> Unit,
    anuluj: () -> Unit,
) {
    val k = LocalContext.current
    val b = LocalBarwy.current
    var o by remember { mutableStateOf(start) }
    val nazwaMiejsca = WzMiejsceOpis.wszystkie.firstOrNull { it.terc == o.miejsce }?.nazwa ?: "Leszno"
    // TVML 2.14: „Moje położenie” — położenie od razu po wyborze (aplikacja jest na ekranie), potem podgląd od nowa
    val zakres = rememberCoroutineScope()
    var odswiezenia by remember { mutableIntStateOf(0) }
    var szukam by remember { mutableStateOf(false) }
    var odmowa by remember { mutableStateOf(false) }
    val szukaj: () -> Unit = {
        szukam = true
        zakres.launch {
            withContext(Dispatchers.IO) { runCatching { WzPunkt.odswiez(k.applicationContext, wymus = true) } }
            szukam = false
            odswiezenia++
        }
    }
    val prosba = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { dana ->
        // drugi raz system już nie pyta: wtedy przycisk otwiera ustawienia aplikacji w telefonie
        if (!dana) odmowa = (k as? Activity)?.let { !ActivityCompat.shouldShowRequestPermissionRationale(it, Manifest.permission.ACCESS_COARSE_LOCATION) } ?: false
        ustawZgode(Lokalizator.maZgode(k))
    }
    LaunchedEffect(zgoda) { if (zgoda && o.miejsce == WzMiejsceOpis.MOJE) szukaj() }
    val punkt = remember(odswiezenia, zgoda) { WzPunkt.zapisany(k) }
    val s by produceState<WzStan?>(null, o.miejsce, jezyk, odswiezenia, zgoda) {
        value = withContext(Dispatchers.IO) {
            WzMagazyn.pogoda(k, o.miejsce)?.stan(ZonedDateTime.now(Daty.strefa), jezyk)
        } ?: WzPrzyklad.stan(jezyk, ostrzezenie = false).copy(nazwa = nazwaMiejsca)
    }
    val t = { pl: String, en: String, uk: String -> WzJezyk.t(jezyk, pl, en, uk) }
    val przewijanie = rememberScrollState()
    if (przewin) LaunchedEffect(przewijanie.maxValue) { przewijanie.scrollTo(przewijanie.maxValue) }

    Column(Modifier.fillMaxSize()) {
        // podgląd na tapecie telefonu (okno ją pokazuje), w skali mieszczącej się na ekranie
        BoxWithConstraints(
            Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 20.dp, vertical = 18.dp),
            contentAlignment = Alignment.Center,
        ) {
            val skala = minOf(1f, maxWidth / rozmiar.width, 250.dp / rozmiar.height)
            val st = s
            if (st != null) {
                PodgladWidzetu(st, rozmiar, skala, o)
            } else {
                Box(Modifier.size(rozmiar.width * skala, rozmiar.height * skala))
            }
        }
        Column(
            Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp)).background(b.tlo),
        ) {
            Column(
                Modifier.weight(1f).fillMaxWidth().verticalScroll(przewijanie).padding(horizontal = 20.dp, vertical = 18.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        t("Widżet pogody", "Weather widget", "Віджет погоди"), Modifier.semantics { heading() },
                        color = b.tekst, fontSize = 24.sp, lineHeight = 30.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
                    )
                    Text(
                        t(
                            "Ustawienia tylko tego widżetu. Zmiany widać od razu w podglądzie.",
                            "Settings for this widget only. You can see changes right away in the preview.",
                            "Налаштування лише цього віджета. Зміни видно одразу в попередньому перегляді.",
                        ),
                        color = b.slaby, fontSize = 15.sp, lineHeight = 20.sp,
                    )
                }
                Sekcja(t("MIEJSCE", "PLACE", "МІСЦЕ")) {
                    Kafelek(
                        WzPunkt.nazwaZapasowa(jezyk), o.miejsce == WzMiejsceOpis.MOJE,
                        probka = { Icon(Ikony.polozenie, null, tint = b.link, modifier = Modifier.size(16.dp)) },
                    ) {
                        o = o.copy(miejsce = WzMiejsceOpis.MOJE)
                        if (zgoda) szukaj()
                    }
                    WzMiejsceOpis.wszystkie.forEach { mo ->
                        Kafelek(mo.nazwa, o.miejsce == mo.terc) { o = o.copy(miejsce = mo.terc) }
                    }
                }
                if (o.miejsce == WzMiejsceOpis.MOJE) {
                    KartaPolozenia(jezyk, zgoda, szukam, punkt, odmowa) {
                        if (odmowa) {
                            runCatching { k.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", k.packageName, null))) }
                        } else {
                            prosba.launch(Manifest.permission.ACCESS_COARSE_LOCATION)
                        }
                    }
                }
                Sekcja(t("TŁO", "BACKGROUND", "ТЛО")) {
                    WzTlo.entries.forEach { tl ->
                        val nazwa = when (tl) {
                            WzTlo.AUTOMATYCZNE -> t("Jak w telefonie", "Like the phone", "Як у телефоні")
                            WzTlo.JASNE -> t("Jasne", "Light", "Світле")
                            WzTlo.CIEMNE -> t("Ciemne", "Dark", "Темне")
                            WzTlo.GRANAT -> t("Granat TVML", "TVML navy", "Синій TVML")
                            WzTlo.POGODA -> t("Kolor pogody", "Weather colour", "Колір погоди")
                            WzTlo.PRZEZROCZYSTE -> t("Przezroczyste", "Transparent", "Прозоре")
                        }
                        Kafelek(nazwa, o.tlo == tl, probka = { Probka(tl, s) }) { o = o.copy(tlo = tl) }
                    }
                }
                if (o.tlo == WzTlo.PRZEZROCZYSTE) {
                    Sekcja(
                        t("TEKST NA TAPECIE", "TEXT ON WALLPAPER", "ТЕКСТ НА ШПАЛЕРАХ"),
                        t(
                            "Jasny tekst na ciemną tapetę, ciemny na jasną.", "Light text for a dark wallpaper, dark for a light one.",
                            "Світлий текст для темних шпалер, темний — для світлих.",
                        ),
                    ) {
                        Kafelek(t("Jasny", "Light", "Світлий"), o.jasnyTekst) { o = o.copy(jasnyTekst = true) }
                        Kafelek(t("Ciemny", "Dark", "Темний"), !o.jasnyTekst) { o = o.copy(jasnyTekst = false) }
                    }
                } else if (Build.VERSION.SDK_INT >= 31) {
                    Sekcja(
                        t("KRYCIE TŁA", "BACKGROUND OPACITY", "НЕПРОЗОРІСТЬ ТЛА"),
                        t("Mniej — widać przez tło tapetę.", "Less lets the wallpaper show through.", "Менше — крізь тло видно шпалери."),
                    ) {
                        WzOpcje.KRYCIA.forEach { kr -> Kafelek("$kr%", o.krycie == kr) { o = o.copy(krycie = kr) } }
                    }
                }
                Sekcja(t("UKŁAD", "LAYOUT", "МАКЕТ")) {
                    Kafelek(t("Standardowy", "Standard", "Стандартний"), o.uklad == WzUklad.STANDARDOWY) { o = o.copy(uklad = WzUklad.STANDARDOWY) }
                    Kafelek(t("Ze szczegółami", "With details", "З деталями"), o.uklad == WzUklad.SZCZEGOLY) { o = o.copy(uklad = WzUklad.SZCZEGOLY) }
                    Kafelek(t("Duża temperatura", "Large temperature", "Велика температура"), o.uklad == WzUklad.DUZA_TEMPERATURA) {
                        o = o.copy(uklad = WzUklad.DUZA_TEMPERATURA)
                    }
                }
                Sekcja(t("PROGNOZA", "FORECAST", "ПРОГНОЗ")) {
                    Kafelek(t("Kolejne godziny", "Next hours", "Наступні години"), o.prognoza == WzPrognoza.GODZINY) { o = o.copy(prognoza = WzPrognoza.GODZINY) }
                    Kafelek(t("Kolejne dni", "Next days", "Наступні дні"), o.prognoza == WzPrognoza.DNI) { o = o.copy(prognoza = WzPrognoza.DNI) }
                }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    NaglowekSekcji(t("POKAŻ", "SHOW", "ПОКАЗУВАТИ"))
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))) {
                        Przelacznik(t("Ostrzeżenia IMGW", "IMGW warnings", "Попередження IMGW"), o.ostrzezenia) { o = o.copy(ostrzezenia = it) }
                        Box(Modifier.padding(start = 16.dp).fillMaxWidth().height(1.dp).background(b.ramka))
                        Przelacznik(t("Logo TVML", "TVML logo", "Логотип TVML"), o.logo) { o = o.copy(logo = it) }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
            Row(
                Modifier.fillMaxWidth().background(b.tlo).navigationBarsPadding().padding(horizontal = 20.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Przycisk(t("Anuluj", "Cancel", "Скасувати"), glowny = false, Modifier.weight(1f), anuluj)
                Przycisk(t("Gotowe", "Done", "Готово"), glowny = true, Modifier.weight(1f)) { gotowe(o) }
            }
        }
    }
}

/**
 * TVML 2.14: wyjaśnienie „Mojego położenia” przed oknem zgody systemu (tylko przybliżona lokalizacja, podczas używania
 * aplikacji) i stan: szukanie, znaleziona miejscowość albo brak położenia.
 */
@Composable
private fun KartaPolozenia(jezyk: String, zgoda: Boolean, szukam: Boolean, punkt: WzPunktZapisany?, odmowa: Boolean, zezwol: () -> Unit) {
    val b = LocalBarwy.current
    val t = { pl: String, en: String, uk: String -> WzJezyk.t(jezyk, pl, en, uk) }
    val ksztalt = RoundedCornerShape(14.dp)
    Column(
        Modifier.fillMaxWidth().clip(ksztalt).background(b.karta).border(1.dp, b.ramka, ksztalt).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Ikony.polozenie, null, tint = b.link, modifier = Modifier.size(18.dp))
            Text(
                WzPunkt.nazwaZapasowa(jezyk), Modifier.semantics { heading() },
                color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.Bold,
            )
        }
        Text(
            if (zgoda) {
                t(
                    "Gdy pojedziesz np. do Wrocławia, widżet pokaże temperaturę i ostrzeżenia IMGW dla Wrocławia. Położenie odświeża się, gdy otwierasz TVML albo stukasz w widżet.",
                    "When you travel to e.g. Wrocław, the widget will show the temperature and IMGW warnings for Wrocław. The location updates when you open TVML or tap the widget.",
                    "Коли ви поїдете, напр., до Вроцлава, віджет покаже температуру й попередження IMGW для Вроцлава. Місцезнаходження оновлюється, коли ви відкриваєте TVML або торкаєтеся віджета.",
                )
            } else {
                t(
                    "Gdy pojedziesz np. do Wrocławia, widżet pokaże temperaturę i ostrzeżenia IMGW dla Wrocławia. TVML potrzebuje do tego przybliżonego położenia telefonu. Bez zgody widżet pokazuje Leszno.",
                    "When you travel to e.g. Wrocław, the widget will show the temperature and IMGW warnings for Wrocław. TVML needs your phone's approximate location for this. Without permission, the widget shows Leszno.",
                    "Коли ви поїдете, напр., до Вроцлава, віджет покаже температуру й попередження IMGW для Вроцлава. Для цього TVML потрібне приблизне місцезнаходження телефону. Без дозволу віджет показує Лешно.",
                )
            },
            color = b.tekst, fontSize = 15.sp, lineHeight = 21.sp,
        )
        Text(
            t(
                "Na serwer TVML trafia tylko przybliżone położenie (ok. 5 km) i nie jest zapisywane.",
                "Only an approximate location (about 5 km) is sent to the TVML server, and it is not stored.",
                "На сервер TVML надсилається лише приблизне місцезнаходження (близько 5 км), і воно не зберігається.",
            ),
            color = b.slaby, fontSize = 13.sp, lineHeight = 18.sp,
        )
        if (zgoda) {
            val stan = when {
                szukam -> t("Szukam położenia…", "Finding your location…", "Шукаю місцезнаходження…")
                punkt != null -> (punkt.nazwa ?: WzPunkt.nazwaZapasowa(jezyk)).let { t("Teraz: $it", "Now: $it", "Зараз: $it") }
                else -> t(
                    "Nie udało się ustalić położenia. Sprawdź, czy lokalizacja w telefonie jest włączona.",
                    "Could not find your location. Check that location is turned on in your phone.",
                    "Не вдалося визначити місцезнаходження. Перевірте, чи увімкнена геолокація в телефоні.",
                )
            }
            Text(stan, color = b.slaby, fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold)
        } else {
            Przycisk(
                if (odmowa) t("Otwórz ustawienia telefonu", "Open phone settings", "Відкрити налаштування телефону") else t("Zezwól", "Allow", "Дозволити"),
                glowny = true, Modifier.fillMaxWidth(), zezwol,
            )
            if (odmowa) {
                Text(
                    t(
                        "Uprawnienia → Lokalizacja → „Zezwalaj tylko podczas używania aplikacji”.",
                        "Permissions → Location → “Allow only while using the app”.",
                        "Дозволи → Місцезнаходження → «Дозволити лише під час використання застосунку».",
                    ),
                    color = b.slaby, fontSize = 13.sp, lineHeight = 18.sp,
                )
            }
        }
    }
}

@Composable
private fun NaglowekSekcji(tekst: String) {
    Text(tekst, Modifier.semantics { heading() }, color = LocalBarwy.current.slaby, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Sekcja(tytul: String, opis: String? = null, tresc: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        NaglowekSekcji(tytul)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { tresc() }
        if (opis != null) Text(opis, color = LocalBarwy.current.slaby, fontSize = 13.sp, lineHeight = 18.sp)
    }
}

/** Wybór jak przycisk-pigułka (jeden z kilku, z odczytem „zaznaczone” dla czytnika ekranu). */
@Composable
private fun Kafelek(tekst: String, wybrany: Boolean, probka: (@Composable () -> Unit)? = null, wybierz: () -> Unit) {
    val b = LocalBarwy.current
    val ksztalt = CircleShape
    Row(
        Modifier.heightIn(min = 44.dp).clip(ksztalt)
            .background(if (wybrany) b.link.copy(alpha = 0.14f) else b.karta)
            .border(if (wybrany) 2.dp else 1.dp, if (wybrany) b.link else b.ramka, ksztalt)
            .semantics { selected = wybrany }
            .clickable(role = Role.RadioButton, onClick = wybierz)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        probka?.invoke()
        Text(tekst, color = b.tekst, fontSize = 15.sp, fontWeight = if (wybrany) FontWeight.SemiBold else FontWeight.Normal)
        if (wybrany) Icon(Ikony.zaznaczone, null, tint = b.link, modifier = Modifier.size(16.dp))
    }
}

/** Kółko z kolorem tła (przezroczyste: szachownica, jak w programach graficznych). */
@Composable
private fun Probka(tl: WzTlo, s: WzStan?) {
    val b = LocalBarwy.current
    val m = Modifier.size(18.dp).clip(CircleShape).border(1.dp, b.ramka, CircleShape).clearAndSetSemantics { }
    when (tl) {
        WzTlo.AUTOMATYCZNE -> Row(m) {
            Box(Modifier.weight(1f).height(18.dp).background(Color.White))
            Box(Modifier.weight(1f).height(18.dp).background(Color(0xff131c2e)))
        }
        WzTlo.PRZEZROCZYSTE -> Canvas(m) {
            val p = size.width / 4
            for (x in 0 until 4) for (y in 0 until 4) {
                drawRect(if ((x + y) % 2 == 0) Color(0xffd5dae3) else Color.White, Offset(x * p, y * p), Size(p, p))
            }
        }
        else -> {
            val c = when (tl) {
                WzTlo.JASNE -> Color.White
                WzTlo.CIEMNE -> Color(0xff131c2e)
                WzTlo.GRANAT -> Barwy.granat
                else -> Color(0xff000000 or WzNiebo.kolor(s?.stan.orEmpty(), s?.noc ?: false))
            }
            Box(m.background(c))
        }
    }
}

@Composable
private fun Przelacznik(tekst: String, wlaczony: Boolean, zmien: (Boolean) -> Unit) {
    val b = LocalBarwy.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).toggleable(wlaczony, role = Role.Switch, onValueChange = zmien)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(tekst, Modifier.weight(1f), color = b.tekst, fontSize = 16.sp)
        Switch(checked = wlaczony, onCheckedChange = null)
    }
}

@Composable
private fun Przycisk(tekst: String, glowny: Boolean, modifier: Modifier, klik: () -> Unit) {
    val b = LocalBarwy.current
    val ciemny = LocalCiemny.current
    val ksztalt = RoundedCornerShape(14.dp)
    // główny: granat w dzień, w nocy kolor akcentu (granat zlewał się z ciemnym panelem)
    val tlo = if (glowny) (if (ciemny) b.link else Barwy.granat) else b.karta
    Box(
        modifier.heightIn(min = 50.dp).clip(ksztalt)
            .background(tlo)
            .border(1.dp, if (glowny) tlo else b.ramka, ksztalt)
            .clickable(role = Role.Button, onClick = klik)
            .padding(horizontal = 12.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            tekst, color = if (glowny) (if (ciemny) Color(0xff0b1830) else Color.White) else b.tekst, fontSize = 16.sp, fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center, maxLines = 1,
        )
    }
}
