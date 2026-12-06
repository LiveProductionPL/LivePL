package eu.livepl.przegladarka

import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

/**
 * LivePL jako domyślna przeglądarka telefonu. Linki z innych aplikacji LivePL obsługuje od 1.0
 * (filtr VIEW http/https w manifeście przeglądarki, MainActivity.obsluz), tu jest tylko pytanie Androida
 * „Ustawić LivePL jako domyślną przeglądarkę?” i zapas: ekran Aplikacje domyślne w Ustawieniach.
 */
object DomyslnaPrzegladarka {
    /** Tylko przeglądarka LivePL (nie Poczta i nie Connect) może być domyślną przeglądarką. */
    val dotyczy: Boolean get() = BuildConfig.APLIKACJA == "przegladarka"

    fun jest(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val role = ctx.getSystemService(RoleManager::class.java)
            if (role != null && role.isRoleAvailable(RoleManager.ROLE_BROWSER)) {
                return role.isRoleHeld(RoleManager.ROLE_BROWSER)
            }
        }
        val link = Intent(Intent.ACTION_VIEW, Uri.parse("https://livepl.eu/"))
        val domyslna = ctx.packageManager.resolveActivity(link, PackageManager.MATCH_DEFAULT_ONLY)
        return domyslna?.activityInfo?.packageName == ctx.packageName
    }

    /** Okienko Androida z pytaniem (Android 10 i nowsze) albo null, gdy telefon go nie ma. */
    fun pytanie(ctx: Context): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val role = ctx.getSystemService(RoleManager::class.java) ?: return null
        if (!role.isRoleAvailable(RoleManager.ROLE_BROWSER) || role.isRoleHeld(RoleManager.ROLE_BROWSER)) return null
        return role.createRequestRoleIntent(RoleManager.ROLE_BROWSER)
    }

    /** Ustawienia → Aplikacje domyślne; gdy producent telefonu ich nie ma, zwykłe Ustawienia. */
    fun otworzUstawienia(ctx: Context) {
        val ekrany = listOf(
            Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (ekran in ekrany) {
            try {
                ctx.startActivity(ekran.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
    }
}
