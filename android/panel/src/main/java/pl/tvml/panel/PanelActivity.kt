package pl.tvml.panel

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlertDialog
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.PermissionRequest
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_WEAK
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.lifecycleScope
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.UpdateAvailability
import kotlinx.coroutines.launch

/**
 * Panel TVML: panel tvml.pl/app/panel/ w WebView na cały ekran (jak PanelWidok.swift na iPhonie).
 * - blokada odciskiem palca, twarzą albo blokadą ekranu przy starcie i po 3 minutach w tle,
 * - FLAG_SECURE: panel nie trafia na zrzuty ekranu ani do podglądu ostatnich aplikacji,
 * - pola „Wybierz plik” (zdjęcia, filmy, aparat), aparat i mikrofon dla stron tvml.pl,
 * - linki do innych stron w przeglądarce telefonu, pobrane pliki do folderu Pobrane,
 * - ekran „Przerwa w nadawaniu”, gdy nie ma sieci.
 */
class PanelActivity : FragmentActivity() {

    private lateinit var web: WebView
    private lateinit var odswiez: SwipeRefreshLayout
    private lateinit var blokada: View
    private lateinit var komunikatBlokady: TextView
    private lateinit var bladSieci: View
    private lateinit var opisBledu: TextView
    private lateinit var korzen: FrameLayout
    // Natywny start dokładany dopiero po zalogowaniu — ekran logowania zostaje taki jak w wersji 88.
    private var powloka: androidx.compose.ui.platform.ComposeView? = null
    private var pasekPanelu: androidx.compose.ui.platform.ComposeView? = null
    private val start by lazy { pl.tvml.panel.start.StartStan(this) }

    private var zablokowany = true
    private var pytamy = false
    private var wTleOd = 0L
    // Telefon nadaje na żywo: cisza, pełny ekran i pytanie przed wyjściem (Karol 15.12)
    private var naZywo = false
    private val cisza by lazy { Cisza(applicationContext) }
    // Wybrane powiadomienie (widok, rozmowa) czeka na zalogowanie, odblokowanie i koniec nadawania
    private var zPowiadomienia: Pair<String, Int?>? = null
    private val zgodaPowiadomien = registerForActivityResult(ActivityResultContracts.RequestPermission()) { Powiadomienia.ustaw(this, start.sesja) }
    private var plikiZwrot: ValueCallback<Array<Uri>>? = null
    private var czekajacaZgoda: PermissionRequest? = null

    private val wyborPlikow = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { wynik ->
        val dane = wynik.data
        val uri: Array<Uri>? = if (wynik.resultCode == RESULT_OK && dane != null) {
            val klip = dane.clipData
            when {
                klip != null -> Array(klip.itemCount) { klip.getItemAt(it).uri }
                dane.data != null -> arrayOf(dane.data!!)
                else -> null
            }
        } else null
        plikiZwrot?.onReceiveValue(uri)
        plikiZwrot = null
    }

    private val zgodyMediow = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { wynik ->
        val prosba = czekajacaZgoda ?: return@registerForActivityResult
        czekajacaZgoda = null
        val dozwolone = prosba.resources.filter { zasob ->
            when (zasob) {
                PermissionRequest.RESOURCE_VIDEO_CAPTURE -> wynik[Manifest.permission.CAMERA] ?: maZgode(Manifest.permission.CAMERA)
                PermissionRequest.RESOURCE_AUDIO_CAPTURE -> wynik[Manifest.permission.RECORD_AUDIO] ?: maZgode(Manifest.permission.RECORD_AUDIO)
                else -> false
            }
        }
        if (dozwolone.isEmpty()) prosba.deny() else prosba.grant(dozwolone.toTypedArray())
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // wersja debug bez FLAG_SECURE, żeby emulator w CI mógł zrobić zrzut
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE == 0) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        }
        cisza.oddaj() // po nagłym zamknięciu w trakcie nadawania
        zbudujWidok()
        if (savedInstanceState != null) {
            web.restoreState(savedInstanceState)
            zablokowany = savedInstanceState.getBoolean("zablokowany", true)
        } else {
            val zLinku = adresZLinku(intent)
            if (zLinku != null) { start.otwarty = tytulZLinku(zLinku); zLinku_czeka = true }
            web.loadUrl(zLinku ?: START)
            czytajPowiadomienie(intent)
        }
        Powiadomienia.odswiez = { start.sesja?.let { s -> lifecycleScope.launch { start.wiadomosci.odswiez(s) } } }
        pokazBlokade(zablokowany)
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                // okno „Na pewno wyjść?” pokazuje panel-studio-teren.js; „true” znaczy, że strona zajęła się przyciskiem
                web.evaluateJavascript("!!(window.PanelStudioLive&&PanelStudioLive.trWstecz&&PanelStudioLive.trWstecz())") { zajete -> if (zajete != "true") cofnij() }
            }

            private fun cofnij() {
                if (start.sesja != null && start.otwarty != null) wrocDoStartu()
                else if (web.canGoBack()) web.goBack() else {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            }
        })
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        web.saveState(outState)
        outState.putBoolean("zablokowany", zablokowany)
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) wTleOd = SystemClock.elapsedRealtime()
        CookieManager.getInstance().flush()
    }

    override fun onStart() {
        super.onStart()
        if (wTleOd != 0L && SystemClock.elapsedRealtime() - wTleOd > LIMIT_W_TLE_MS) zablokowany = true
        wTleOd = 0L
        pokazBlokade(zablokowany)
    }

    // Automatyczna aktualizacja ze Sklepu Play: gdy jest nowsza wersja (także w teście wewnętrznym),
    // Play pobiera ją od razu i uruchamia Panel ponownie.
    private val aktualizacje by lazy { AppUpdateManagerFactory.create(this) }
    private val oknoAktualizacji = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { }

    // Natywne Studio Rolek: po zamknięciu odśwież listę rolek albo otwórz rolkę w edytorze panelu
    private val studioRolek = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { wynik ->
        val d = wynik.data ?: return@registerForActivityResult
        val id = d.getStringExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_ID)?.replace(Regex("[^\\w-]"), "") ?: return@registerForActivityResult
        start.rolkiWersja++
        val wPanelu = d.getBooleanExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_WEB, false)
        // rolka otwarta z „Ostatnie” na starcie: najpierw pokaż Studio w panelu, potem tę rolkę
        if (wPanelu && start.otwarty == null) {
            start.otworz("studio-rolek", "Studio")
            web.postDelayed({ web.evaluateJavascript("window.PanelStudioRolek&&PanelStudioRolek.otworzWPrzegladarce&&PanelStudioRolek.otworzWPrzegladarce('$id')", null) }, 800)
            return@registerForActivityResult
        }
        val js = if (wPanelu)
            "window.PanelStudioRolek&&PanelStudioRolek.otworzWPrzegladarce&&PanelStudioRolek.otworzWPrzegladarce('$id')"
        else "window.PanelStudioRolek&&PanelStudioRolek.poNatywnym&&PanelStudioRolek.poNatywnym('$id')"
        web.evaluateJavascript(js, null)
    }

    // MARK: natywny start (kafle, poddziały, Powiadomienia, Skróty — pl.tvml.panel.start)

    private fun pokazStart() {
        val zalogowany = start.sesja != null
        val naStarcie = zalogowany && start.otwarty == null
        val wys = (48 * resources.displayMetrics.density).toInt()
        if (zalogowany && powloka == null) {
            val p = androidx.compose.ui.platform.ComposeView(this).apply {
                setContent { start.otwarty?.let { t -> pl.tvml.panel.start.PasekPanelu(t, zglos = { start.zglosProblem() }) { wrocDoStartu() } } }
            }
            val w = androidx.compose.ui.platform.ComposeView(this).apply {
                setBackgroundColor(Color.BLACK)
                setContent { pl.tvml.panel.start.Powloka(start) }
            }
            val i = korzen.indexOfChild(odswiez) + 1
            korzen.addView(p, i, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, wys, android.view.Gravity.TOP))
            korzen.addView(w, i + 1, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            pasekPanelu = p; powloka = w
        }
        val zPaskiem = zalogowany && start.otwarty != null && !naZywo
        powloka?.visibility = if (naStarcie && bladSieci.visibility != View.VISIBLE) View.VISIBLE else View.GONE
        pasekPanelu?.visibility = if (zPaskiem) View.VISIBLE else View.GONE
        val lp = odswiez.layoutParams as FrameLayout.LayoutParams
        val gora = if (zPaskiem) wys else 0
        if (lp.topMargin != gora) { lp.topMargin = gora; odswiez.layoutParams = lp }
    }

    private fun otworzWPanelu(js: String, tytul: String) {
        start.otwarty = tytul
        pokazStart()
        web.evaluateJavascript(js, null)
    }

    private var zLinku_czeka = false

    private fun tytulZLinku(adres: String) = if (adres.contains("lektor")) "Lektor" else "Studio — Na żywo"

    /** tvmlpanel://live?id=… (kod QR z reżyserki) → panel od razu na transmisji: dołącz jako kamera. */
    private fun adresZLinku(i: Intent?): String? {
        val u = i?.data ?: return null
        if (u.scheme != "tvmlpanel") return null
        if (u.host == "lektor") { // kod QR z Montażu: nagranie lektora
            val mat = u.getQueryParameter("mat") ?: return null
            if (!Regex("^p[0-9a-f]{12}$").matches(mat)) return null
            val t = u.getQueryParameter("t")?.toDoubleOrNull()?.takeIf { it in 0.0..86400.0 } ?: 0.0
            return START + "?view=studio-rolek&lektor=" + mat + "&t=" + t
        }
        if (u.host != "live") return null
        val id = u.getQueryParameter("id") ?: return null
        if (!Regex("^[A-Za-z0-9_-]{1,63}$").matches(id)) return null
        return START + "?view=studio-rolek&live=" + Uri.encode(id)
    }

    private fun czytajPowiadomienie(i: Intent?) {
        val widok = i?.getStringExtra("widok") ?: return
        if (widok != "wiadomosci" && widok != "uwagi") return
        zPowiadomienia = widok to i.getStringExtra("rozmowa")?.toIntOrNull()
        otworzZPowiadomienia()
    }

    private fun otworzZPowiadomienia() {
        val (widok, rozmowa) = zPowiadomienia ?: return
        if (start.sesja == null || zablokowany || naZywo) return
        zPowiadomienia = null
        if (widok == "uwagi") return start.otworz("uwagi", "Uwagi dla redakcji")
        if (start.pokazWiadomosci(rozmowa)) wrocDoStartu()
        else if (!start.aplikacja.wolno("wiadomosci")) start.otworz("wiadomosci", "Wiadomości")
    }

    /** Android 13+: pytanie o zgodę raz, po zalogowaniu i odblokowaniu, nigdy w trakcie nadawania. */
    private fun zapytajOPowiadomienia() {
        if (start.sesja == null || zablokowany || naZywo || android.os.Build.VERSION.SDK_INT < 33) return
        if (Powiadomienia.trzebaZapytac(this)) zgodaPowiadomien.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        czytajPowiadomienie(intent)
        adresZLinku(intent)?.takeIf { !naZywo }?.let { start.otwarty = tytulZLinku(it); zLinku_czeka = true; pokazStart(); web.loadUrl(it) }
    }

    private fun ustawNaZywo(wl: Boolean) {
        if (wl == naZywo) return
        naZywo = wl
        Powiadomienia.naZywo = wl
        zaslonOkienka()
        if (wl) cisza.wlacz() else cisza.oddaj()
        // pociągnięcie w dół przeładowałoby stronę w środku transmisji
        odswiez.isEnabled = !wl
        WindowInsetsControllerCompat(window, korzen).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (wl) hide(WindowInsetsCompat.Type.systemBars()) else show(WindowInsetsCompat.Type.systemBars())
        }
        pokazStart()
        if (!wl) otworzZPowiadomienia()
    }

    private fun wrocDoStartu() {
        start.otwarty = null
        pokazStart()
    }

    /** Most panel → natywne moduły: panel w aplikacji woła window.PanelTVMLNatywnie.studioRolek(id, token). */
    inner class Most {
        @android.webkit.JavascriptInterface
        fun panelSesja(json: String?) {
            val s = pl.tvml.panel.start.Sesja.z(json ?: "")
            runOnUiThread {
                if (android.net.Uri.parse(web.url ?: "").host?.endsWith("tvml.pl") != true) return@runOnUiThread
                val inna = s?.token != start.sesja?.token || s?.id != start.sesja?.id
                if (inna) { start.otwarty = null; start.wiadomosci.wyczysc(); start.zamknijNatywne(); start.artykulyStan = pl.tvml.panel.start.ArtykulyStan() }
                // otwarte z kodu QR: zostań na transmisji, także po pierwszym meldunku sesji
                if (zLinku_czeka && s != null) { start.otwarty = tytulZLinku(intent?.dataString.orEmpty()); zLinku_czeka = false }
                start.sesja = s
                pokazStart()
                if (inna) {
                    Powiadomienia.ustaw(this@PanelActivity, s)
                    zapytajOPowiadomienia()
                }
                otworzZPowiadomienia()
            }
        }

        /** Na żywo w panelu: telefon nadaje albo reżyseruje — ekran nie gaśnie (wywołuje panel-studio-live.js). */
        @android.webkit.JavascriptInterface
        fun ekranWlaczony(wl: Boolean) {
            runOnUiThread {
                if (android.net.Uri.parse(web.url ?: "").host?.endsWith("tvml.pl") != true) return@runOnUiThread
                if (wl) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }

        /** Telefon zaczął albo skończył nadawać (panel-studio-teren.js). */
        @android.webkit.JavascriptInterface
        fun naZywo(wl: Boolean) {
            runOnUiThread {
                if (wl && android.net.Uri.parse(web.url ?: "").host?.let { it == "tvml.pl" || it.endsWith(".tvml.pl") } != true) return@runOnUiThread
                ustawNaZywo(wl)
            }
        }

        @android.webkit.JavascriptInterface
        fun ciszaStan(): String = if (cisza.zgoda) "jest" else "brak"

        @android.webkit.JavascriptInterface
        fun ciszaZgoda() {
            runOnUiThread {
                if (android.net.Uri.parse(web.url ?: "").host?.let { it == "tvml.pl" || it.endsWith(".tvml.pl") } != true) return@runOnUiThread
                try {
                    startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                } catch (_: ActivityNotFoundException) {
                    Toast.makeText(this@PanelActivity, "Ten telefon nie ma takiego ustawienia. Włącz „Nie przeszkadzać” ręcznie.", Toast.LENGTH_LONG).show()
                }
            }
        }

        /** Bateria w procentach i ładowanie; nic nie wychodzi poza telefon. */
        @android.webkit.JavascriptInterface
        fun telefon(): String {
            val b = registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val poziom = b?.getIntExtra(android.os.BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val skala = b?.getIntExtra(android.os.BatteryManager.EXTRA_SCALE, 100) ?: 100
            val laduje = (b?.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
            return "{\"bat\":${if (poziom < 0 || skala <= 0) -1 else poziom * 100 / skala},\"laduje\":$laduje}"
        }

        @android.webkit.JavascriptInterface
        fun studioRolek(id: String?, token: String?) {
            if (id.isNullOrBlank() || token.isNullOrBlank()) return
            runOnUiThread {
                // tylko z panelu na tvml.pl
                if (android.net.Uri.parse(web.url ?: "").host?.endsWith("tvml.pl") != true) return@runOnUiThread
                if (!start.aplikacja.wolno("studio-rolek")) return@runOnUiThread rolkaWPanelu(id)
                studioRolek.launch(android.content.Intent(this@PanelActivity, pl.tvml.panel.rolki.RolkaActivity::class.java)
                    .putExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_ID, id)
                    .putExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_TOKEN, token))
            }
        }
    }

    /** Wyłącznik „Studio” w panelu: rolka otwiera się w edytorze panelu zamiast w natywnym. */
    private fun rolkaWPanelu(id: String) {
        val czyste = id.replace(Regex("[^\\w-]"), "")
        web.evaluateJavascript("window.PanelStudioRolek&&PanelStudioRolek.otworzWPrzegladarce&&PanelStudioRolek.otworzWPrzegladarce('$czyste')", null)
    }

    /** Okienka aplikacji nie mogą zasłonić blokady ani transmisji. */
    private fun zaslonOkienka() { start.aplikacja.zaslon = naZywo || blokada.visibility == View.VISIBLE }

    /** To, co widać na ekranie, do zgłoszenia problemu; zostaje w pamięci, dopóki ktoś nie stuknie „Wyślij”. */
    private fun zglosZeZrzutem() {
        if (korzen.width == 0 || korzen.height == 0) return start.aplikacja.zglos(null)
        val obraz = android.graphics.Bitmap.createBitmap(korzen.width, korzen.height, android.graphics.Bitmap.Config.ARGB_8888)
        val miejsce = IntArray(2).also { korzen.getLocationInWindow(it) }
        val okno = android.graphics.Rect(miejsce[0], miejsce[1], miejsce[0] + korzen.width, miejsce[1] + korzen.height)
        runCatching {
            android.view.PixelCopy.request(window, okno, obraz, { wynik ->
                start.aplikacja.zglos(obraz.takeIf { wynik == android.view.PixelCopy.SUCCESS })
            }, android.os.Handler(mainLooper))
        }.onFailure { start.aplikacja.zglos(null) }
    }

    /** „Zaktualizuj” w okienku: aktualizacja w aplikacji, a gdy Google Play jeszcze jej nie widzi, strona w sklepie. */
    private fun zaktualizuj() {
        val sklep = {
            runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=pl.tvml.panel"))) }
                .onFailure { Toast.makeText(this, "Otwórz Google Play i zaktualizuj Panel TVML.", Toast.LENGTH_LONG).show() }
        }
        aktualizacje.appUpdateInfo.addOnSuccessListener { info ->
            if (info.updateAvailability() != UpdateAvailability.UPDATE_AVAILABLE || !info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE)) sklep()
            else runCatching {
                aktualizacje.startUpdateFlowForResult(info, oknoAktualizacji, AppUpdateOptions.defaultOptions(AppUpdateType.IMMEDIATE))
            }.onFailure { sklep() }
        }.addOnFailureListener { sklep() }
    }

    /** Dokańcza rozpoczętą aktualizację. O nowej wersji mówi panel (StanAplikacji.kt): najpierw próba, potem wszyscy. */
    private fun sprawdzAktualizacje() {
        if (naZywo) return // aktualizacja nie może przerwać transmisji
        start.sesja?.let { s -> lifecycleScope.launch { start.aplikacja.odswiez(s) } }
        aktualizacje.appUpdateInfo.addOnSuccessListener { info ->
            if (info.updateAvailability() == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS) {
                runCatching {
                    aktualizacje.startUpdateFlowForResult(info, oknoAktualizacji, AppUpdateOptions.defaultOptions(AppUpdateType.IMMEDIATE))
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        sprawdzAktualizacje()
        start.widoczny = true
        start.sesja?.let { Powiadomienia.ustaw(this, it) } // zgoda mogła się zmienić w ustawieniach
        // samo okno odcisku palca też wstrzymuje aktywność; po „Anuluj” nie pytamy w kółko, jest przycisk „Odblokuj”
        if (zablokowany && !pytamy && komunikatBlokady.text.isNullOrEmpty()) odblokuj()
    }

    override fun onPause() {
        super.onPause()
        start.widoczny = false
    }

    override fun onDestroy() {
        if (naZywo) cisza.oddaj()
        Powiadomienia.naZywo = false
        Powiadomienia.odswiez = null
        web.destroy()
        super.onDestroy()
    }

    // MARK: blokada

    private fun pokazBlokade(tak: Boolean) {
        blokada.visibility = if (tak) View.VISIBLE else View.GONE
        zaslonOkienka()
        if (!tak) komunikatBlokady.text = ""
    }

    private fun odblokuj() {
        val bm = BiometricManager.from(this)
        val sposoby = BIOMETRIC_WEAK or DEVICE_CREDENTIAL
        if (bm.canAuthenticate(sposoby) != BiometricManager.BIOMETRIC_SUCCESS) {
            // telefon bez żadnej blokady ekranu: nie ma czym sprawdzić, więc wpuszczamy (jak na iPhonie)
            zablokowany = false
            pokazBlokade(false)
            otworzZPowiadomienia()
            zapytajOPowiadomienia()
            return
        }
        pytamy = true
        val pytanie = BiometricPrompt(this, ContextCompat.getMainExecutor(this), object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                pytamy = false
                zablokowany = false
                pokazBlokade(false)
                otworzZPowiadomienia()
                zapytajOPowiadomienia()
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                pytamy = false
                komunikatBlokady.text = if (errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
                    errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON || errorCode == BiometricPrompt.ERROR_CANCELED
                ) "Panel jest zablokowany." else errString
            }
        })
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Odblokuj Panel TVML")
            .setSubtitle("Panel redakcji")
            .setAllowedAuthenticators(sposoby)
            .build()
        pytanie.authenticate(info)
    }

    // MARK: widok

    @SuppressLint("SetJavaScriptEnabled")
    private fun zbudujWidok() {
        val granat = ContextCompat.getColor(this, R.color.granat)
        val braz = ContextCompat.getColor(this, R.color.braz)
        val gestosc = resources.displayMetrics.density
        fun dp(v: Int) = (v * gestosc).toInt()

        web = WebView(this).apply {
            setBackgroundColor(granat)
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.allowFileAccess = false
            settings.setSupportMultipleWindows(true)
            settings.javaScriptCanOpenWindowsAutomatically = true
            val pakiet = packageManager.getPackageInfo(packageName, 0)
            val wersja = pakiet.versionName ?: "0"
            // „PanelTVML/1.0 (68)” — panel pokazuje numer budowy przy logo
            settings.userAgentString = settings.userAgentString + " PanelTVML/" + wersja + " (" + androidx.core.content.pm.PackageInfoCompat.getLongVersionCode(pakiet) + ")"
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
            webViewClient = Klient()
            webChromeClient = Chrome()
            addJavascriptInterface(Most(), "PanelTVMLNatywnie")
            setDownloadListener { url, userAgent, opis, typ, _ -> pobierz(url, userAgent, opis, typ) }
        }

        odswiez = SwipeRefreshLayout(this).apply {
            setColorSchemeColors(braz)
            addView(web, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            setOnRefreshListener {
                if (bladSieci.visibility == View.VISIBLE) sprobujPonownie() else web.reload()
            }
            // tylko gdy strona jest na samej górze, żeby nie przeszkadzać w przewijanych listach panelu
            setOnChildScrollUpCallback { _, _ -> web.scrollY > 0 }
        }

        // ekran „Przerwa w nadawaniu”
        opisBledu = TextView(this).apply {
            setTextColor(Color.argb(220, 255, 255, 255))
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(dp(32), 0, dp(32), dp(20))
        }
        bladSieci = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(granat)
            visibility = View.GONE
            isClickable = true
            addView(TextView(context).apply {
                text = "Przerwa w nadawaniu"
                setTextColor(Color.WHITE)
                textSize = 22f
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, dp(12))
            })
            addView(opisBledu)
            addView(przycisk("Spróbuj ponownie", braz) { sprobujPonownie() })
        }

        // ekran blokady
        komunikatBlokady = TextView(this).apply {
            setTextColor(Color.argb(220, 255, 255, 255))
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(dp(32), dp(8), dp(32), dp(24))
        }
        blokada = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(granat)
            isClickable = true
            addView(ImageView(context).apply {
                setImageResource(R.drawable.logo_startu)
                adjustViewBounds = true
            }, LinearLayout.LayoutParams(dp(220), ViewGroup.LayoutParams.WRAP_CONTENT))
            addView(TextView(context).apply {
                text = "Panel redakcji"
                setTextColor(Color.WHITE)
                textSize = 20f
                gravity = Gravity.CENTER
                setPadding(0, dp(20), 0, 0)
            })
            addView(komunikatBlokady)
            addView(przycisk("Odblokuj", braz) { odblokuj() })
        }

        start.otworz = { v, tytul ->
            val w = v.replace(Regex("[^\\w-]"), "")
            if (!start.otworzNatywnie(w)) otworzWPanelu("(function(){var b=document.querySelector('.nav-item[data-view=\"$w\"]');if(b)b.click();else if(window.Router)Router.go('$w');})();", tytul)
        }
        start.zaktualizuj = { zaktualizuj() }
        start.zglosProblem = { zglosZeZrzutem() }
        start.otworzRolke = { id ->
            if (!start.aplikacja.wolno("studio-rolek")) {
                start.otworz("studio-rolek", "Studio")
                web.postDelayed({ rolkaWPanelu(id) }, 800)
            } else start.sesja?.token?.let { t ->
                studioRolek.launch(Intent(this, pl.tvml.panel.rolki.RolkaActivity::class.java)
                    .putExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_ID, id)
                    .putExtra(pl.tvml.panel.rolki.RolkaActivity.EXTRA_TOKEN, t))
            }
        }
        start.otworzGo = { go, tytul ->
            val v = go.optString("view")
            if (v == "articles" || go.optBoolean("web") || !start.otworzNatywnie(v, go.optString(if (v == "editor") "postId" else "event").ifEmpty { null })) otworzWPanelu("(function(g){if(window.DashboardTodo&&DashboardTodo.go)DashboardTodo.go(g);else if(window.Router&&g.view)Router.go(g.view);})($go);", tytul)
        }
        korzen = FrameLayout(this).apply {
            setBackgroundColor(granat)
            addView(odswiez, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            addView(bladSieci, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            addView(blokada, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        }
        // Android 15+: aplikacja rysuje pod paskami systemu, więc panel dostaje odstęp od paska stanu i nawigacji
        ViewCompat.setOnApplyWindowInsetsListener(korzen) { v, wstawki ->
            val s = wstawki.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val ime = wstawki.getInsets(WindowInsetsCompat.Type.ime())
            v.setPadding(s.left, s.top, s.right, maxOf(s.bottom, ime.bottom))
            WindowInsetsCompat.CONSUMED
        }
        setContentView(korzen)
    }

    private fun przycisk(tekst: String, kolor: Int, akcja: () -> Unit): Button {
        val gestosc = resources.displayMetrics.density
        return Button(this).apply {
            text = tekst
            isAllCaps = false
            textSize = 17f
            setTextColor(Color.WHITE)
            background = android.graphics.drawable.GradientDrawable().apply {
                setColor(kolor)
                cornerRadius = 28 * gestosc
            }
            setPadding((28 * gestosc).toInt(), (12 * gestosc).toInt(), (28 * gestosc).toInt(), (12 * gestosc).toInt())
            setOnClickListener { akcja() }
        }
    }

    private fun sprobujPonownie() {
        bladSieci.visibility = View.GONE
        if (web.url.isNullOrEmpty() || web.url == "about:blank") web.loadUrl(START) else web.reload()
    }

    private fun maZgode(p: String) = ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    private fun otworzNaZewnatrz(uri: Uri) {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
        } catch (_: ActivityNotFoundException) {
            Toast.makeText(this, "Nie ma aplikacji, która otworzy ten adres.", Toast.LENGTH_SHORT).show()
        }
    }

    private fun pobierz(url: String, userAgent: String, opis: String?, typ: String?) {
        val uri = Uri.parse(url)
        if (uri.scheme != "https") {
            Toast.makeText(this, "Tego pliku nie da się pobrać w aplikacji.", Toast.LENGTH_SHORT).show()
            return
        }
        val nazwa = URLUtil.guessFileName(url, opis, typ)
        val prosba = DownloadManager.Request(uri).apply {
            setMimeType(typ)
            addRequestHeader("User-Agent", userAgent)
            CookieManager.getInstance().getCookie(url)?.let { addRequestHeader("Cookie", it) }
            setTitle(nazwa)
            setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, nazwa)
        }
        (getSystemService(DOWNLOAD_SERVICE) as DownloadManager).enqueue(prosba)
        Toast.makeText(this, "Pobieranie: $nazwa", Toast.LENGTH_SHORT).show()
    }

    private inner class Klient : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
            val uri = request.url
            val schemat = uri.scheme?.lowercase()
            if (schemat != "http" && schemat != "https") {
                otworzNaZewnatrz(uri)
                return true
            }
            // linki do innych stron w przeglądarce telefonu; przekierowania (np. logowanie) zostają w panelu
            if (request.isForMainFrame && !nasz(uri) && request.hasGesture()) {
                otworzNaZewnatrz(uri)
                return true
            }
            return false
        }

        // przeładowana strona już nie nadaje
        override fun onPageStarted(view: WebView, url: String?, ikona: android.graphics.Bitmap?) = ustawNaZywo(false)

        override fun onPageFinished(view: WebView, url: String?) {
            odswiez.isRefreshing = false
            view.evaluateJavascript(pl.tvml.panel.start.StartStan.MOST, null)
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            if (!request.isForMainFrame) return
            odswiez.isRefreshing = false
            opisBledu.text = when (error.errorCode) {
                ERROR_HOST_LOOKUP, ERROR_CONNECT -> "Brak połączenia z internetem albo z tvml.pl. Sprawdź Wi-Fi lub dane komórkowe."
                ERROR_TIMEOUT -> "Panel nie odpowiada. Spróbuj za chwilę."
                else -> error.description?.toString() ?: "Nie udało się otworzyć panelu."
            }
            bladSieci.visibility = View.VISIBLE
        }
    }

    private inner class Chrome : WebChromeClient() {
        override fun onShowFileChooser(view: WebView, zwrot: ValueCallback<Array<Uri>>, opcje: FileChooserParams): Boolean {
            plikiZwrot?.onReceiveValue(null)
            plikiZwrot = zwrot
            return try {
                val wybor = opcje.createIntent().apply {
                    if (opcje.mode == FileChooserParams.MODE_OPEN_MULTIPLE) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                }
                wyborPlikow.launch(Intent.createChooser(wybor, "Wybierz plik"))
                true
            } catch (_: ActivityNotFoundException) {
                plikiZwrot = null
                false
            }
        }

        override fun onPermissionRequest(prosba: PermissionRequest) {
            val host = prosba.origin.host?.lowercase() ?: ""
            if (host != "tvml.pl" && !host.endsWith(".tvml.pl")) {
                prosba.deny()
                return
            }
            runOnUiThread {
                val potrzebne = buildList {
                    if (PermissionRequest.RESOURCE_VIDEO_CAPTURE in prosba.resources) add(Manifest.permission.CAMERA)
                    if (PermissionRequest.RESOURCE_AUDIO_CAPTURE in prosba.resources) add(Manifest.permission.RECORD_AUDIO)
                }
                if (potrzebne.isEmpty()) {
                    prosba.deny()
                } else {
                    czekajacaZgoda?.deny()
                    czekajacaZgoda = prosba
                    zgodyMediow.launch(potrzebne.toTypedArray())
                }
            }
        }

        // okna otwierane przez panel (target=_blank): tvml.pl w tym samym widoku, reszta w przeglądarce
        override fun onCreateWindow(view: WebView, dialog: Boolean, gest: Boolean, wynik: android.os.Message): Boolean {
            val tymczasowy = WebView(this@PanelActivity)
            tymczasowy.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(v: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    if (nasz(uri)) web.loadUrl(uri.toString()) else otworzNaZewnatrz(uri)
                    v.destroy()
                    return true
                }
            }
            (wynik.obj as WebView.WebViewTransport).webView = tymczasowy
            wynik.sendToTarget()
            return true
        }

        override fun onJsAlert(view: WebView, url: String?, tresc: String?, wynik: android.webkit.JsResult): Boolean {
            AlertDialog.Builder(this@PanelActivity)
                .setTitle("Panel TVML")
                .setMessage(tresc)
                .setPositiveButton("OK") { _, _ -> wynik.confirm() }
                .setOnCancelListener { wynik.cancel() }
                .show()
            return true
        }

        override fun onJsConfirm(view: WebView, url: String?, tresc: String?, wynik: android.webkit.JsResult): Boolean {
            AlertDialog.Builder(this@PanelActivity)
                .setTitle("Panel TVML")
                .setMessage(tresc)
                .setPositiveButton("OK") { _, _ -> wynik.confirm() }
                .setNegativeButton("Anuluj") { _, _ -> wynik.cancel() }
                .setOnCancelListener { wynik.cancel() }
                .show()
            return true
        }
    }

    companion object {
        const val START = "https://tvml.pl/app/panel/"
        const val LIMIT_W_TLE_MS = 3 * 60 * 1000L

        fun nasz(uri: Uri): Boolean {
            val host = uri.host?.lowercase() ?: return false
            return host == "tvml.pl" || host.endsWith(".tvml.pl")
        }
    }
}
