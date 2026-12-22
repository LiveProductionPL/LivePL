import Foundation

// Słownik angielski LivePL na iPhone'a, czytany przez Jezyk.swift.
// Jedna linia: tekst po polsku dokładnie jak w tr() w kodzie, tabulator, tłumaczenie.
// Wartości wstawiane w tekst (\(host), \(nazwa)) zapisujemy jako {1}, {2}; \n to nowa linia, # zaczyna komentarz.
// Nowy tekst w tr() bez linii tutaj zostaje po polsku. Te same zdania co w Androidzie mają to samo tłumaczenie
// (android/app/src/main/java/eu/livepl/przegladarka/JezykEn.kt).
let SLOWNIK_EN = #"""
Adres	Address
np. Strona firmy	e.g. Company website
Nazwa	Name
Strona pojawi się na ekranie Start, w „Moich stronach”. Lista zostaje tylko w tym telefonie.	The site will appear on the Home screen, in “My sites”. The list stays only on this phone.
Dodaj stronę	Add a site
Anuluj	Cancel
Dodaj	Add
To nie wygląda na adres strony (np. livepl.eu).	This does not look like a web address (e.g. livepl.eu).
Start	Home
Zamknij {1}	Close {1}
Usuń z paska	Remove from the bar
Karty	Tabs
Programy	Apps
Brak otwartych kart.	No open tabs.
Otwarte	Open
Zamknij wszystkie	Close all
Gotowe	Done
Nowa karta	New tab
Otwarte karty	Open tabs
Dodaj stronę do Moich stron	Add the site to My sites
Automatycznie, jak telefon	Automatic, like the phone
Dzień	Day
Noc	Night
Wygląd	Appearance
Ikony na dolnym pasku	Icons on the bottom bar
Ustaw jako domyślną przeglądarkę	Set as default browser
Urządzenie LivePL	LivePL device
Certyfikat LivePL dla iPhone'a	LivePL certificate for the iPhone
Wyczyść dane przeglądania…	Clear browsing data…
Certyfikat dla całego iPhone'a	Certificate for the whole iPhone
Pobierz w Safari	Download in Safari
LivePL ufa certyfikatom LivePL sam i niczego nie trzeba instalować. Certyfikat w iPhonie przyda się tylko innym aplikacjom, np. Poczcie Apple przy podpisanych mailach.\n\niOS pozwala go dodać tylko przez Ustawienia: Safari pobierze certyfikat, potem Ustawienia → Pobrany profil → Instaluj, a na koniec Ogólne → To urządzenie → Ustawienia zaufania certyfikatów → włącz „LivePL Root CA R1”.	LivePL trusts LivePL certificates on its own, so there is nothing to install. A certificate on the iPhone is only useful for other apps, for example Apple Mail with signed emails.\n\niOS lets you add it only through Settings: Safari downloads the certificate, then Settings → Profile Downloaded → Install, and finally General → About → Certificate Trust Settings → turn on “LivePL Root CA R1”.
Domyślna przeglądarka	Default browser
Otwórz Ustawienia	Open Settings
W Ustawieniach stuknij „Domyślna przeglądarka” i wybierz LivePL. Linki z innych aplikacji, np. z poczty albo Messengera, otworzą się wtedy w LivePL.	In Settings, tap “Default Browser App” and choose LivePL. Links from other apps, for example from mail or Messenger, will then open in LivePL.
Wyczyścić dane przeglądania?	Clear browsing data?
Wyczyść i zamknij karty	Clear and close tabs
Wylogujesz się ze wszystkich stron, także z Poczty, a otwarte karty się zamkną. Moje strony i wygląd zostają.	You will be signed out of all sites, including Mail, and open tabs will close. My sites and the appearance stay.
Przeglądarka · wersja {1}	Browser · version {1}
Tłumaczenie stron i Twoje dane (Moje strony, logowania, karty) zostają w tym telefonie. LivePL ufa certyfikatom urzędu LivePL tylko na naszych stronach.	Page translation and your data (My sites, sign-ins, tabs) stay on this phone. LivePL trusts LivePL authority certificates only on our own sites.
Strona LivePL	LivePL website
Kod źródłowy (licencja MIT)	Source code (MIT licence)
Poczta ma własną aplikację	Mail has its own app
Poczta LivePL: osobna ikona i liczba nieprzeczytanych	LivePL Mail: its own icon and unread count
Zainstaluj	Install
Nie teraz	Not now
Usunąć stronę z Moich stron?	Remove the site from My sites?
Usuń „{1}”	Remove “{1}”
Przeglądarka	Browser
Menu przeglądarki	Browser menu
Adres albo szukaj	Address or search
Wyczyść	Clear
Mniej programów	Fewer apps
Więcej programów	More apps
Moje strony	My sites
Dodaj dowolną stronę, a pojawi się tutaj.	Add any site and it will appear here.
Tryb: {1}. Stuknij: {2}	Mode: {1}. Tap: {2}
Usuń z dolnego paska	Remove from the bottom bar
Dodaj do dolnego paska	Add to the bottom bar
Zamknij kartę {1}	Close tab {1}
Kopiuj adres	Copy address
Usuń	Remove
Usuń {1}	Remove {1}
Wstecz	Back
Adres: {1}	Address: {1}
Stuknij, żeby wpisać inny adres	Tap to type another address
Zatrzymaj	Stop
Odśwież	Reload
Dalej	Forward
Udostępnij	Share
Znajdź na stronie	Find on page
Pokaż oryginał	Show original
Przetłumacz na polski	Translate to English
Dodaj do Moich stron	Add to My sites
Otwórz w Safari	Open in Safari
Otwórz w aplikacji Poczta	Open in the Mail app
Zainstaluj aplikację Poczta LivePL	Install the LivePL Mail app
Zamknij kartę	Close tab
Zamknij program	Close app
Menu	Menu
Kod	Code
Klucz	Key
w Secure Enclave, nie do skopiowania	in the Secure Enclave, cannot be copied
programowy (bez Secure Enclave)	software (no Secure Enclave)
Ważny do	Valid until
Ostatni kontakt	Last contact
Połączenie	Connection
Ten sam kod widać w urzędzie LivePL, w „Urządzenia LivePL”.	The same code is shown in the LivePL authority, under “LivePL devices”.
Rejestruję w urzędzie LivePL…	Registering with the LivePL authority…
Zarejestruj ten iPhone	Register this iPhone
Zarejestruj ponownie	Register again
Sprawdź, czy urząd zatwierdził	Check whether the authority approved it
LivePL rejestruje ten iPhone sam przy uruchomieniu. Klucz powstaje w Secure Enclave i nigdy go nie opuszcza. Urząd dostaje nazwę urządzenia, wersję iOS i wersję LivePL.	LivePL registers this iPhone on its own when it starts. The key is created in the Secure Enclave and never leaves it. The authority receives the device name, the iOS version and the LivePL version.
Zarejestrowany w urzędzie LivePL	Registered with the LivePL authority
Wniosek wysłany	Request sent
Urząd odrzucił wniosek	The authority rejected the request
Rejestracja unieważniona	Registration revoked
Niezarejestrowany	Not registered
Ten iPhone ma certyfikat „Urządzenie LivePL”, a jego klucz jest w Secure Enclave, jak TPM w komputerze.	This iPhone has a “LivePL device” certificate, and its key is in the Secure Enclave, like a TPM in a computer.
Urząd jeszcze nie wystawił certyfikatu. LivePL sprawdzi to sam przy następnym otwarciu.	The authority has not issued the certificate yet. LivePL will check again the next time it opens.
Ten iPhone nie jest już zaufanym urządzeniem LivePL. Możesz zarejestrować go od nowa, z nowym kluczem.	This iPhone is no longer a trusted LivePL device. You can register it again with a new key.
Zarejestruj ten iPhone, żeby urząd LivePL go znał, tak jak przeglądarki LivePL na komputerach.	Register this iPhone so the LivePL authority knows it, just like LivePL browsers on computers.
Nie udało się przetłumaczyć strony. {1}	Could not translate the page. {1}
Brak połączenia z internetem. Sprawdź Wi-Fi albo dane komórkowe.	No internet connection. Check Wi-Fi or mobile data.
Nie ma takiej strony. Sprawdź, czy adres jest dobrze wpisany.	This site does not exist. Check that the address is typed correctly.
Strona nie odpowiada. Spróbuj za chwilę.	The site is not responding. Try again in a moment.
Serwer strony nie przyjmuje połączeń.	The site's server is not accepting connections.
Połączenie nie jest bezpieczne: certyfikat strony się nie zgadza. LivePL jej nie otworzy.	The connection is not secure: the site certificate does not match. LivePL will not open it.
Nie udało się pobrać pliku	Could not download the file
automatycznie, jak telefon	automatic, like the phone
dzień	day
noc	night
Ta strona już jest na liście.	This site is already on the list.
Tłumaczę na polski…	Translating to English…
Przetłumaczono na polski	Translated to English
Język strony: {1}	Page language: {1}
Przetłumacz	Translate
Zawsze tłumacz: {1}	Always translate: {1}
Nigdy na {1}	Never on {1}
Więcej opcji tłumaczenia	More translation options
Zamknij	Close
Urząd nie przyjął wniosku ({1}).	The authority did not accept the request ({1}).
Kod z urzędu nie zgadza się z kluczem tego iPhone'a.	The code from the authority does not match this iPhone's key.
Brak połączenia z urzędem LivePL. Spróbuj za chwilę.	No connection to the LivePL authority. Try again in a moment.
Zły adres urzędu.	Wrong authority address.
Urząd odpowiedział {1}.	The authority answered {1}.
Nie udało się przygotować klucza w Secure Enclave.	Could not prepare the key in the Secure Enclave.
Nie udało się utworzyć klucza: {1}.	Could not create the key: {1}.
nieznany błąd	unknown error
Nie udało się odczytać klucza publicznego.	Could not read the public key.
Nie udało się podpisać wniosku: {1}.	Could not sign the request: {1}.
Urząd przysłał uszkodzony certyfikat.	The authority sent a damaged certificate.
Certyfikat z urzędu nie pasuje do klucza tego iPhone'a.	The certificate from the authority does not match this iPhone's key.
Brak certyfikatów urzędu w aplikacji.	The authority certificates are missing in the app.
Nie udało się sprawdzić certyfikatu.	Could not check the certificate.
Certyfikat nie pochodzi z urzędu LivePL.	The certificate is not from the LivePL authority.
Nie udało się otworzyć strony	Could not open the page
Spróbuj ponownie	Try again
# programy.json i tryb dzień/noc: teksty z danych, nie z tr("…") w kodzie
Poczta	Mail
Poczta firmowa	Company mail
Strona firmy Live Production	Live Production company website
Telewizja: wiadomości, wideo, sport	Television: news, video, sport
Urząd certyfikacji	Certificate authority
Urząd	Authority
Certyfikaty LivePL, logowanie YubiKey	LivePL certificates, YubiKey sign-in
Strefa klienta	Client zone
Klient	Client
Strefa klienta LivePL	LivePL client zone
Egzamin	Exam
Panel serwera	Server panel
Serwer	Server
DirectAdmin: domeny, poczta, pliki	DirectAdmin: domains, mail, files
otwarty	open
np. livepl.eu	e.g. livepl.eu
O programie	About
"""#
