package pl.tvml

import org.json.JSONObject

/**
 * Wyłączniki funkcji z panelu (config.features, API 1.11.0, TVML 2.4): dla każdej funkcji
 * {"ios": {...}, "android": {"enabled": true, "minVersion": "2.4"}}. Funkcja działa, gdy enabled i wersja aplikacji
 * ≥ minVersion (pusty = bez progu). Brak klucza (także brak całego features w starszym config) = jak dotąd.
 * Alerty i sondy muszą też być włączone w config.modules (oba muszą pozwalać). Tak samo na iOS.
 *
 * Od 2.5 (API 1.12.0) funkcje [SPOLECZNOSC] i [BLOKI_TRESCI] działają odwrotnie: tylko po jawnym włączeniu
 * dla Androida ([wlaczonaJawnie]); brak nazwy albo ustawienie tylko dla iOS = wyłączone. Tak samo na iOS (77925a3).
 */
class Funkcje(private val stan: Map<String, Boolean>, private val jawne: Set<String> = emptySet()) {
    fun wlaczona(nazwa: String): Boolean = stan[nazwa] ?: true

    /** Funkcje od 2.5: włączone tylko wtedy, gdy config.features włącza je dla Androida i tej wersji. */
    fun wlaczonaJawnie(nazwa: String): Boolean = nazwa in jawne

    override fun equals(other: Any?) = other is Funkcje && other.stan == stan && other.jawne == jawne
    override fun hashCode() = 31 * stan.hashCode() + jawne.hashCode()

    companion object {
        /** TVML 2.5: linki społecznościowe z panelu (config.social); wyłączone = wbudowane cztery. */
        const val SPOLECZNOSC = "socialFromConfig"
        /** TVML 2.5: treść artykułu i podstrony w blokach (pole blocks); wyłączone = dotychczasowy contentHtml. */
        const val BLOKI_TRESCI = "articleBlocks"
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
        /** TVML 2.6: zakładki pogody (/api/v1/weather/details), tylko po jawnym włączeniu; wyłączone = ekran pogody jak w 2.5. */
        const val ZAKLADKI_POGODY = "weatherTabs"
        /** TVML 2.7: pasek ostrzeżeń IMGW nad pogodą na Starcie, tylko po jawnym włączeniu; niezależny od weatherTabs. */
        const val OSTRZEZENIA_START = "homeWarnings"

        val wszystkie = Funkcje(emptyMap())

        fun z(j: JSONObject?): Funkcje {
            if (j == null) return wszystkie
            val stan = mutableMapOf<String, Boolean>()
            val jawne = mutableSetOf<String>()
            for (k in j.keys()) {
                val v = j.opt(k)
                // null: brak ustawienia dla Androida (tylko iOS albo nieczytelne)
                val android: Boolean? = when (v) {
                    is Boolean -> v
                    is JSONObject -> when (val a = v.opt("android")) {
                        is Boolean -> a
                        is JSONObject -> wlaczonaNaAndroidzie(a)
                        // wspólne enabled/minVersion bez podziału na platformy
                        else -> if (v.has("enabled") || v.has("minVersion")) wlaczonaNaAndroidzie(v) else null
                    }
                    else -> null
                }
                // 2.4: bez ustawienia dla Androida jak dotąd (włączona); od 2.5 tylko jawne włączenie
                stan[k] = android ?: true
                if (android == true) jawne += k
            }
            return Funkcje(stan, jawne)
        }

        private fun wlaczonaNaAndroidzie(a: JSONObject): Boolean =
            (!a.ma("enabled") || a.b("enabled")) && Wersja.conajmniej(Wersja.minimalna(a.opt("minVersion")))
    }
}
