package pl.tvml

import android.app.Activity
import androidx.core.view.WindowCompat

/**
 * Treść pod paskiem stanu i paskiem nawigacji (od krawędzi do krawędzi) bez enableEdgeToEdge() z androidx.activity.
 * Ta funkcja na starszych Androidach woła setStatusBarColor, setNavigationBarColor i tryb wycięcia aparatu
 * LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES, wycofane w Androidzie 15, i przy 2.15 Google Play pokazywał przez to
 * dwa „Zalecane działania” o wyświetlaniu bez ramki. Przezroczyste paski, wycięcie aparatu i brak systemowej
 * półprzezroczystej belki pod paskiem nawigacji są teraz w stylach (themes.xml w values, values-v28, values-v29
 * i values-v30), a tu zostaje tylko układ pod paskami i kolor ikon.
 *
 * jasneIkony… = true: białe ikony na ciemnym tle (jak SystemBarStyle.dark), false: ciemne ikony na jasnym tle.
 */
fun Activity.paskiPrzezroczyste(jasneIkonyStanu: Boolean, jasneIkonyNawigacji: Boolean) {
    WindowCompat.setDecorFitsSystemWindows(window, false)
    WindowCompat.getInsetsController(window, window.decorView).apply {
        isAppearanceLightStatusBars = !jasneIkonyStanu
        isAppearanceLightNavigationBars = !jasneIkonyNawigacji
    }
}
