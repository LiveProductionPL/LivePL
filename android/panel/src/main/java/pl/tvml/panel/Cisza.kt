package pl.tvml.panel

import android.app.NotificationManager
import android.app.NotificationManager.Policy
import android.content.Context
import android.os.Build

/**
 * Cisza na czas nadawania (Karol 15.12: „jak nadaje, musi być odcięcie telefonów, SMS-ów i innych powiadomień”).
 * Włącza „Nie przeszkadzać” bez wyjątków i bez wyskakujących okienek, a po transmisji oddaje poprzednie ustawienie.
 * Przepuszcza tylko dźwięk multimediów: muzyka i głos reżysera dalej grają. Wymaga jednorazowej zgody w ustawieniach telefonu.
 */
class Cisza(context: Context) {
    private val nm = context.getSystemService(NotificationManager::class.java)
    private val pamiec = context.getSharedPreferences("cisza", Context.MODE_PRIVATE)

    val zgoda: Boolean get() = nm.isNotificationPolicyAccessGranted

    @Suppress("DEPRECATION")
    fun wlacz() {
        if (!zgoda || pamiec.contains("filtr")) return
        runCatching {
            val p = nm.notificationPolicy
            // Zapis od razu na dysk: gdyby telefon zamknął aplikację, następny start odda poprzednie ustawienie.
            pamiec.edit().putInt("filtr", nm.currentInterruptionFilter)
                .putInt("kat", p.priorityCategories).putInt("dzw", p.priorityCallSenders).putInt("wiad", p.priorityMessageSenders).putInt("efekty", p.suppressedVisualEffects)
                .commit()
            nm.notificationPolicy = if (Build.VERSION.SDK_INT >= 28) {
                Policy(
                    Policy.PRIORITY_CATEGORY_MEDIA, Policy.PRIORITY_SENDERS_STARRED, Policy.PRIORITY_SENDERS_STARRED,
                    Policy.SUPPRESSED_EFFECT_FULL_SCREEN_INTENT or Policy.SUPPRESSED_EFFECT_LIGHTS or Policy.SUPPRESSED_EFFECT_PEEK or
                        Policy.SUPPRESSED_EFFECT_STATUS_BAR or Policy.SUPPRESSED_EFFECT_BADGE or Policy.SUPPRESSED_EFFECT_AMBIENT,
                )
            } else {
                Policy(0, Policy.PRIORITY_SENDERS_STARRED, Policy.PRIORITY_SENDERS_STARRED, Policy.SUPPRESSED_EFFECT_SCREEN_ON or Policy.SUPPRESSED_EFFECT_SCREEN_OFF)
            }
            nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
        }.onFailure { oddaj() }
    }

    fun oddaj() {
        if (!pamiec.contains("filtr")) return
        if (zgoda) {
            val ok = runCatching {
                // Od Androida 15 aplikacja ma własną regułę ciszy i nie rusza ustawień telefonu, więc wystarczy ją wyłączyć.
                if (Build.VERSION.SDK_INT >= 35) {
                    nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
                } else {
                    nm.notificationPolicy = Policy(pamiec.getInt("kat", 0), pamiec.getInt("dzw", 0), pamiec.getInt("wiad", 0), pamiec.getInt("efekty", 0))
                    val byl = pamiec.getInt("filtr", 0)
                    nm.setInterruptionFilter(if (byl == NotificationManager.INTERRUPTION_FILTER_UNKNOWN) NotificationManager.INTERRUPTION_FILTER_ALL else byl)
                }
            }.isSuccess
            if (!ok) return
        }
        pamiec.edit().clear().commit()
    }
}
