package pl.tvml.panel

import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.tasks.Task
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONArray
import org.json.JSONObject
import pl.tvml.panel.start.PanelApi
import pl.tvml.panel.start.Sesja
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** O czym telefon ma powiadamiać; klucze wspólne z serwerem (backend/lib/wiadomosci.php) i iPhonem. */
internal enum class RodzajPowiadomien(val klucz: String, val nazwa: String) {
    OSOBISTE("osobiste", "Wiadomości do mnie"),
    ASYSTENT("asystent", "Od Łukasza i Kasi (AI)"),
    REDAKCJA("redakcja", "Wiadomości do całej redakcji"),
    UWAGI("uwagi", "Uwagi dla redakcji"),
}

/**
 * Powiadomienia Panelu TVML (Karol 16.12.2026): nowa wiadomość od kogoś z ekipy, od Łukasza, do całej redakcji i uwagi.
 * Firebase Cloud Messaging bez Analytics. Token idzie na serwer tvml.pl dopiero po zalogowaniu i zgodzie,
 * a po wylogowaniu znika z serwera i z telefonu. Budowa bez wpisu pl.tvml.panel w google-services.json nie ma powiadomień.
 */
internal object Powiadomienia {
    const val KANAL = "wiadomosci"
    private const val ADRES = "tvml-db.php?action=wiadomosci"
    private val tlo = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val zamek = Mutex()
    private var sesja: Sesja? = null

    var rodzaje by mutableStateOf(RodzajPowiadomien.entries.toSet())
        private set
    var zgoda by mutableStateOf(true)
        private set
    var blad by mutableStateOf("")
        private set
    /** Rozmowa, która jest teraz na ekranie: o niej nie powiadamiamy. */
    @Volatile var otwarta: Int? = null
    /** Nadawanie na żywo: powiadomienie wchodzi na listę po cichu. */
    @Volatile var naZywo = false
    /** Ustawia PanelActivity: odświeżenie listy rozmów. */
    var odswiez: (() -> Unit)? = null

    private fun pamiec(ctx: Context) = ctx.applicationContext.getSharedPreferences("powiadomienia", Context.MODE_PRIVATE)

    fun dostepne(ctx: Context) = BuildConfig.PUSH && FirebaseApp.getApps(ctx.applicationContext).isNotEmpty()

    /** Czy zapytać o zgodę Androida 13+ (raz). */
    fun trzebaZapytac(ctx: Context): Boolean {
        if (!dostepne(ctx) || pamiec(ctx).getBoolean("zapytano", false)) return false
        pamiec(ctx).edit().putBoolean("zapytano", true).apply()
        return !NotificationManagerCompat.from(ctx).areNotificationsEnabled()
    }

    /** Po zalogowaniu, powrocie do aplikacji i zmianie zgody; null = wylogowanie. */
    fun ustaw(ctx: Context, s: Sesja?) {
        val app = ctx.applicationContext
        pamiec(app).getStringSet("rodzaje", null)?.let { z -> rodzaje = RodzajPowiadomien.entries.filter { it.klucz in z }.toSet() }
        zgoda = NotificationManagerCompat.from(app).areNotificationsEnabled()
        val stara = sesja
        sesja = s
        if (!dostepne(app)) return
        kanal(app)
        if (s != null) zglos(app)
        else if (stara != null) tlo.launch {
            zamek.withLock {
                NotificationManagerCompat.from(app).cancelAll()
                runCatching {
                    val t = FirebaseMessaging.getInstance().token.wynik()
                    runCatching { PanelApi.zapytaj(ADRES, stara, JSONObject().put("op", "telefon-usun").put("token", t)) }
                    // Nowy token powstanie przy następnym logowaniu; stary przestaje działać także u Google.
                    FirebaseMessaging.getInstance().deleteToken().wynik()
                }
            }
        }
    }

    fun przelacz(ctx: Context, r: RodzajPowiadomien) {
        rodzaje = if (r in rodzaje) rodzaje - r else rodzaje + r
        pamiec(ctx).edit().putStringSet("rodzaje", rodzaje.map { it.klucz }.toSet()).apply()
        zglos(ctx)
    }

    fun zglos(ctx: Context) {
        if (!dostepne(ctx) || !NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return
        tlo.launch {
            zamek.withLock {
                val s = sesja ?: return@withLock
                try {
                    val t = FirebaseMessaging.getInstance().token.wynik()
                    PanelApi.zapytaj(ADRES, s, JSONObject().put("op", "telefon").put("platforma", "android").put("token", t)
                        .put("rodzaje", JSONArray(rodzaje.map { it.klucz })))
                    blad = ""
                } catch (e: CancellationException) { throw e } catch (e: Exception) {
                    blad = "Nie udało się zapisać ustawień powiadomień. " + PanelApi.opis(e)
                }
            }
        }
    }

    fun otworzUstawieniaSystemu(ctx: Context) {
        runCatching {
            ctx.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    private fun kanal(ctx: Context) {
        ctx.getSystemService(NotificationManager::class.java)
            ?.createNotificationChannel(NotificationChannel(KANAL, "Wiadomości", NotificationManager.IMPORTANCE_HIGH))
    }

    /** Aplikacja jest na ekranie, więc system sam nic nie pokaże. */
    @SuppressLint("MissingPermission")
    fun pokaz(ctx: Context, tytul: String, tresc: String, dane: Map<String, String>) {
        tlo.launch { odswiez?.invoke() }
        if (!NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return
        val rozmowa = dane["rozmowa"]?.toIntOrNull()
        if (rozmowa != null && rozmowa == otwarta) return
        kanal(ctx)
        val znak = "panel-" + (dane["widok"] ?: "") + "-" + (dane["rozmowa"] ?: "")
        val i = Intent(ctx, PanelActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        dane.forEach { (k, v) -> i.putExtra(k, v) }
        val pi = PendingIntent.getActivity(ctx, znak.hashCode(), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        NotificationManagerCompat.from(ctx).notify(znak, 1, NotificationCompat.Builder(ctx, KANAL)
            .setSmallIcon(R.drawable.ikona_powiadomienia)
            .setColor(ContextCompat.getColor(ctx, R.color.granat))
            .setContentTitle(tytul)
            .setContentText(tresc)
            .setStyle(NotificationCompat.BigTextStyle().bigText(tresc))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setSilent(naZywo)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build())
    }
}

/** Wynik zadania Google Play Services w korutynie (bez dodatkowej biblioteki). */
private suspend fun <T> Task<T>.wynik(): T = suspendCancellableCoroutine { c ->
    addOnSuccessListener { c.resume(it) }
    addOnFailureListener { c.resumeWithException(it) }
    addOnCanceledListener { c.cancel() }
}

class UslugaPowiadomien : FirebaseMessagingService() {
    override fun onNewToken(token: String) = Powiadomienia.zglos(applicationContext)

    override fun onMessageReceived(message: RemoteMessage) {
        val tytul = message.notification?.title ?: return
        Powiadomienia.pokaz(applicationContext, tytul, message.notification?.body.orEmpty(), message.data)
    }
}
