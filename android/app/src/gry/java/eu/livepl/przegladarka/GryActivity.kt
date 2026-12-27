package eu.livepl.przegladarka

/**
 * Pracownia Gier: portal gier tworzonych przez szkolne zespoły (pracowniagier.eu) na cały ekran, bez paska adresu.
 * Gry działają w ramkach strony, więc przeciągnięcie w dół nie odświeża strony, a przytrzymanie nie zaznacza tekstu.
 * Ekran nie gaśnie, gdy gra o to prosi (navigator.wakeLock). Pełny ekran gry obsługuje silnik LivePL.
 *
 * Logowanie przez Microsoft idzie przez login.microsoftonline.com i wraca na games.egzamin.info.pl
 * (tam portal ma dziś adres powrotu), więc oba adresy portalu i strony logowania Microsoftu otwierają się w aplikacji.
 * Całe logowanie (PKCE i ciasteczko stanu) musi przejść w tym samym WebView. Inne linki otwiera przeglądarka.
 */
class GryActivity : JednaStronaActivity() {
    /** Jasny fiolet tła portalu (--tlo), więc ciemne ikony na paskach systemu. */
    override val kolorGory = 0xFFF3F0FFL
    override val jasnaGora = true
    override val dozwoloneHosty = setOf(
        "pracowniagier.eu",
        "www.pracowniagier.eu",
        "games.egzamin.info.pl",
        "login.microsoftonline.com",
        "login.microsoft.com",
        "login.live.com",
        "account.live.com",
    )
    override val adres = "https://pracowniagier.eu/"
    override val odswiezanie = false
    override val dlugieDotkniecie = false
    override val mostEkranu = true
}
