package pl.tvml

import org.json.JSONObject

/**
 * Wyłączniki funkcji z panelu (config.features, API 1.11.0, TVML 2.4): dla każdej funkcji
 * {"ios": {...}, "android": {"enabled": true, "minVersion": "2.4"}}. Funkcja działa, gdy enabled i wersja aplikacji
 * ≥ minVersion (pusty = bez progu). Brak klucza (także brak całego features w starszym config) = jak dotąd.
 * Alerty i sondy muszą też być włączone w config.modules (oba muszą pozwalać). Tak samo na iOS.
 */
class Funkcje(private val stan: Map<String, Boolean>) {
    fun wlaczona(nazwa: String): Boolean = stan[nazwa] ?: true

    override fun equals(other: Any?) = other is Funkcje && other.stan == stan
    override fun hashCode() = stan.hashCode()

    companion object {
        const val LEKTOR = "tts"
        const val ALERTY = "alerts"
        const val SONDY = "polls"
        const val WIDEO = "video"
        const val SCENA_STRONY = "siteScene"
        const val BLOK_WEB = "blockWeb"
        const val BLOK_KAFELKI = "blockCards"
        const val ZAKLADKA_STRONA = "tabPage"
        /** Ikony pogody z serwera (config.weatherIcons); wyłączone = wbudowane. */
        const val IKONY_POGODY = "weatherIconsRemote"

        val wszystkie = Funkcje(emptyMap())

        fun z(j: JSONObject?): Funkcje {
            if (j == null) return wszystkie
            val stan = mutableMapOf<String, Boolean>()
            for (k in j.keys()) {
                val v = j.opt(k)
                stan[k] = when (v) {
                    is Boolean -> v
                    is JSONObject -> when (val a = v.opt("android")) {
                        is Boolean -> a
                        is JSONObject -> wlaczonaNaAndroidzie(a)
                        // tylko ustawienie dla iOS: na Androidzie jak dotąd; wspólne enabled/minVersion bez platform
                        else -> if (v.has("enabled") || v.has("minVersion")) wlaczonaNaAndroidzie(v) else true
                    }
                    else -> true
                }
            }
            return Funkcje(stan)
        }

        private fun wlaczonaNaAndroidzie(a: JSONObject): Boolean =
            (!a.ma("enabled") || a.b("enabled")) && Wersja.conajmniej(Wersja.minimalna(a.opt("minVersion")))
    }
}
