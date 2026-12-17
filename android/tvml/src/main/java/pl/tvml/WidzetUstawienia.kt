package pl.tvml

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import org.json.JSONObject

/**
 * TVML 2.13: ustawienia widżetu pogody (Karol 17.12.2026: „Popracuj nad tym widgetem, więcej opcji i funkcji, użytkownik
 * może dowolnie sobie go skonfigurować wyglądem i wielkością. Powinna być opcja też tła przezroczystego”), jak „Edytuj
 * widżet” na iPhonie (ios/WidzetPogody/WidzetUstawienia.swift). Każdy widżet ma własne: miejsce, tło, układ, prognozę,
 * ostrzeżenia i logo. Android pozwala na naprawdę przezroczyste tło (z jasnym albo ciemnym tekstem, zależnie od tapety)
 * i na krycie tła — tego iPhone nie daje aplikacji.
 */
enum class WzTlo(val klucz: String) {
    /** białe w dzień telefonu, granatowe w nocy (jak dotąd) */
    AUTOMATYCZNE("automatyczne"),
    JASNE("jasne"),
    CIEMNE("ciemne"),
    /** granat TVML z jasnym tekstem */
    GRANAT("granat"),
    /** kolor nieba według pogody i pory dnia (jednolity, bez gradientu) */
    POGODA("pogoda"),
    /** bez tła: widać tapetę */
    PRZEZROCZYSTE("przezroczyste");

    companion object {
        fun z(k: String?) = entries.firstOrNull { it.klucz == k } ?: AUTOMATYCZNE
    }
}

enum class WzUklad(val klucz: String) {
    STANDARDOWY("standardowy"),
    /** odczuwalna, wiatr, wilgotność, ciśnienie (duży: też opad dziś, wschód i zachód) */
    SZCZEGOLY("szczegoly"),
    DUZA_TEMPERATURA("duzaTemperatura");

    companion object {
        fun z(k: String?) = entries.firstOrNull { it.klucz == k } ?: STANDARDOWY
    }
}

enum class WzPrognoza(val klucz: String) {
    GODZINY("godziny"),
    DNI("dni");

    companion object {
        fun z(k: String?) = entries.firstOrNull { it.klucz == k } ?: GODZINY
    }
}

data class WzOpcje(
    val miejsce: String = WzMiejsceOpis.LESZNO,
    val tlo: WzTlo = WzTlo.AUTOMATYCZNE,
    val uklad: WzUklad = WzUklad.STANDARDOWY,
    val prognoza: WzPrognoza = WzPrognoza.GODZINY,
    val ostrzezenia: Boolean = true,
    val logo: Boolean = true,
    /** przezroczyste tło: jasny tekst (ciemna tapeta) albo ciemny (jasna tapeta) */
    val jasnyTekst: Boolean = true,
    /** krycie tła w procentach: 100, 75 albo 50 (Android 12+; starsze zawsze 100) */
    val krycie: Int = 100,
) {
    fun json(): String = JSONObject()
        .put("tlo", tlo.klucz).put("uklad", uklad.klucz).put("prognoza", prognoza.klucz)
        .put("ostrzezenia", ostrzezenia).put("logo", logo).put("jasnyTekst", jasnyTekst).put("krycie", krycie)
        .toString()

    companion object {
        val KRYCIA = listOf(100, 75, 50)

        fun zJson(s: String?, miejsce: String): WzOpcje {
            val j = runCatching { JSONObject(s ?: "") }.getOrNull() ?: return WzOpcje(miejsce = miejsce)
            return WzOpcje(
                miejsce = miejsce, tlo = WzTlo.z(j.optString("tlo")), uklad = WzUklad.z(j.optString("uklad")),
                prognoza = WzPrognoza.z(j.optString("prognoza")), ostrzezenia = j.optBoolean("ostrzezenia", true),
                logo = j.optBoolean("logo", true), jasnyTekst = j.optBoolean("jasnyTekst", true),
                krycie = j.optInt("krycie", 100).takeIf { it in KRYCIA } ?: 100,
            )
        }
    }
}

/** Ustawienia każdego widżetu w „tvml” (miejsce pod starym kluczem z TVML 2.8, reszta jako JSON). */
object WzUstawienia {
    private fun kluczWygladu(id: Int) = "widzet-wyglad-$id"

    fun wczytaj(k: Context, id: Int): WzOpcje {
        val p = k.getSharedPreferences("tvml", Context.MODE_PRIVATE)
        return WzOpcje.zJson(p.getString(kluczWygladu(id), null), WzMagazyn.miejsce(k, id))
    }

    fun zapisz(k: Context, id: Int, o: WzOpcje) {
        k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit()
            .putString(WzMagazyn.kluczMiejsca(id), o.miejsce)
            .putString(kluczWygladu(id), o.json())
            .apply()
        WzZmiany.zglos()
    }

    fun usun(k: Context, id: IntArray) {
        val e = k.getSharedPreferences("tvml", Context.MODE_PRIVATE).edit()
        id.forEach { e.remove(kluczWygladu(it)) }
        e.apply()
    }
}

/**
 * Sygnał dla otwartych sesji Glance: po zmianie ustawień albo nowej pogodzie widżet, który już działa, czyta dane od nowa
 * (update() samo tylko przerysowuje to, co sesja wczytała na początku).
 */
object WzZmiany {
    val wersja = MutableStateFlow(0)
    fun zglos() {
        wersja.value = wersja.value + 1
    }
}

/** Jednolity kolor nieba (jak na iPhonie): niebieski przy słońcu, szaroniebieski przy chmurach i opadach, granat w nocy. */
object WzNiebo {
    fun kolor(stan: String, noc: Boolean): Long {
        val z = WzOpis.zestaw(stan)
        if (noc) {
            return when (z) {
                "clear", "mostly-clear" -> 0x14224a
                "partly-cloudy" -> 0x1a2747
                else -> 0x1e2636
            }
        }
        return when (z) {
            "clear" -> 0x2a6cc0
            "mostly-clear" -> 0x2f6db5
            "partly-cloudy" -> 0x3d679c
            "fog" -> 0x5c6676
            "storm" -> 0x373a57
            "snow", "sleet", "hail", "freezing-rain" -> 0x4b6584
            "drizzle", "rain-light", "rain", "rain-heavy" -> 0x3e4f66
            "wind" -> 0x45617f
            else -> 0x4d5d75
        }
    }
}
