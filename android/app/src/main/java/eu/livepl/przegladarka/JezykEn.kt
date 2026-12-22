package eu.livepl.przegladarka

/**
 * Słownik angielski LivePL na Androida, czytany przez Jezyk.kt.
 * Jedna linia: tekst po polsku dokładnie jak w tr() w kodzie, tabulator, tłumaczenie.
 * Wartości ze zmiennych (host, nazwa pliku) zapisujemy jako {1}, {2}; \n to nowa linia, # zaczyna komentarz.
 * Nowy tekst w tr() bez linii tutaj zostaje po polsku.
 */
internal const val SLOWNIK_EN = """
Udostępnij	Share
Gotowe	Done
Wybierz plik	Choose a file
Brak połączenia z internetem. Sprawdź Wi-Fi albo dane komórkowe.	No internet connection. Check Wi-Fi or mobile data.
Nie ma takiej strony. Sprawdź, czy adres jest dobrze wpisany.	This site does not exist. Check that the address is typed correctly.
Strona nie odpowiada. Spróbuj za chwilę.	The site is not responding. Try again in a moment.
Serwer strony nie przyjmuje połączeń.	The site's server is not accepting connections.
Połączenie nie jest bezpieczne: certyfikat strony się nie zgadza. LivePL jej nie otworzy.	The connection is not secure: the site certificate does not match. LivePL will not open it.
Strona przekierowuje w kółko i nie da się jej otworzyć.	The site keeps redirecting and cannot be opened.
Tego adresu nie da się otworzyć.	This address cannot be opened.
Strona dostała za dużo zapytań. Spróbuj za chwilę.	The site got too many requests. Try again in a moment.
Coś poszło nie tak przy otwieraniu strony.	Something went wrong while opening the site.
Tego pliku nie da się pobrać w LivePL.	This file cannot be downloaded in LivePL.
Nie udało się pobrać pliku.	Could not download the file.
Opuścić tę stronę? Zmiany, których nie zapisano, mogą przepaść.	Leave this page? Unsaved changes may be lost.
Opuść	Leave
Bez zgody na zapis LivePL nie pobierze pliku.	Without permission to save, LivePL cannot download the file.
Pobieram: {1}	Downloading: {1}
Zapisano w Pobranych: {1}	Saved to Downloads: {1}
Nie udało się zapisać pliku.	Could not save the file.
Na tym telefonie nie ma aplikacji, która to otworzy.	There is no app on this phone that can open this.
Android nie pozwolił otworzyć tego adresu.	Android did not allow this address to be opened.
aparatu i mikrofonu	the camera and microphone
aparatu	the camera
mikrofonu	the microphone
Dostęp do {1}	Access to {1}
{1} prosi o dostęp do {2}. Zezwolić?	{1} asks for access to {2}. Allow?
Bez zgody Androida strona nie dostanie aparatu ani mikrofonu.	Without Android's permission the site will not get the camera or microphone.
Twoja lokalizacja	Your location
{1} prosi o Twoją lokalizację. Zezwolić?	{1} asks for your location. Allow?
To nie wygląda na adres strony (np. livepl.eu).	This does not look like a web address (e.g. livepl.eu).
Ta strona już jest na liście.	This site is already on the list.
Wyczyszczono dane przeglądania.	Browsing data cleared.
Nie udało się rozpoznać języka tej strony.	Could not recognise the language of this page.
Ta strona już jest po polsku.	This page is already in English.
Nie udało się pobrać słownika. Sprawdź internet i spróbuj jeszcze raz.	Could not download the dictionary. Check the internet connection and try again.
Urząd nie przyjął wniosku ({1}).	The authority did not accept the request ({1}).
Kod z urzędu nie zgadza się z kluczem tego telefonu.	The code from the authority does not match this phone's key.
Urząd odpowiedział {1}.	The authority answered {1}.
Urząd przysłał uszkodzony certyfikat.	The authority sent a damaged certificate.
Certyfikat z urzędu nie pasuje do klucza tego telefonu.	The certificate from the authority does not match this phone's key.
Certyfikat z urzędu jest nieważny.	The certificate from the authority is not valid.
Brak certyfikatów urzędu w aplikacji.	The authority certificates are missing in the app.
Certyfikat nie pochodzi z urzędu LivePL.	The certificate is not from the LivePL authority.
Brak połączenia z urzędem LivePL. Spróbuj za chwilę.	No connection to the LivePL authority. Try again in a moment.
Dodaj stronę	Add a site
Adres	Address
Nazwa	Name
np. Strona firmy	e.g. Company website
Strona pojawi się na ekranie Start, w „Moich stronach”. Lista zostaje tylko w tym telefonie.	The site will appear on the Home screen, in “My sites”. The list stays only on this phone.
Dodaj	Add
Anuluj	Cancel
Start	Home
Usuń „{1}” z paska	Remove “{1}” from the bar
Dodaj „{1}” do paska	Add “{1}” to the bar
Karty	Tabs
Zamknij wszystkie	Close all
Otwarte	Open
Programy	Apps
Brak otwartych kart.	No open tabs.
Nowa karta	New tab
Otwarta teraz	Open now
Menu przeglądarki	Browser menu
Otwarte karty	Open tabs
Dodaj stronę do Moich stron	Add the site to My sites
Ikony na dolnym pasku	Icons on the bottom bar
Wygląd	Appearance
Ustaw jako domyślną przeglądarkę	Set as default browser
Certyfikat LivePL dla telefonu	LivePL certificate for the phone
Urządzenie LivePL	LivePL device
O programie	About
Wyczyść dane przeglądania…	Clear browsing data…
Odznacz programy, których nie chcesz na pasku. Zostaną na ekranie Start.	Untick the apps you do not want on the bar. They will stay on the Home screen.
Certyfikat dla całego telefonu	Certificate for the whole phone
LivePL ufa certyfikatom LivePL sam i niczego nie trzeba instalować. Certyfikat w telefonie przyda się tylko innym aplikacjom, np. programowi pocztowemu przy podpisanych mailach.\n\nAndroid pozwala go dodać w Ustawieniach (zwykle: Bezpieczeństwo → Szyfrowanie i dane logowania → Zainstaluj certyfikat → Certyfikat CA). Instrukcja krok po kroku jest na cert.livepl.eu.	LivePL trusts LivePL certificates on its own, so there is nothing to install. A certificate on the phone is only useful for other apps, for example a mail app with signed emails.\n\nAndroid lets you add it in Settings (usually: Security → Encryption and credentials → Install a certificate → CA certificate). Step-by-step instructions are at cert.livepl.eu.
Otwórz instrukcję	Open the instructions
Wyczyścić dane przeglądania?	Clear browsing data?
Wylogujesz się ze wszystkich stron, także z Poczty, a otwarte karty się zamkną. Moje strony i wygląd zostają.	You will be signed out of all sites, including Mail, and open tabs will close. My sites and the appearance stay.
Wyczyść i zamknij karty	Clear and close tabs
Zarejestrowany w urzędzie LivePL	Registered with the LivePL authority
Ten telefon ma certyfikat „Urządzenie LivePL”, a jego klucz jest w sprzęcie telefonu, jak TPM w komputerze.	This phone has a “LivePL device” certificate, and its key is in the phone's hardware, like a TPM in a computer.
Wniosek wysłany	Request sent
Urząd jeszcze nie wystawił certyfikatu. LivePL sprawdzi to sam przy następnym otwarciu.	The authority has not issued the certificate yet. LivePL will check again the next time it opens.
Urząd odrzucił wniosek	The authority rejected the request
Ten telefon nie jest zaufanym urządzeniem LivePL. Możesz zarejestrować go od nowa, z nowym kluczem.	This phone is not a trusted LivePL device. You can register it again with a new key.
Rejestracja unieważniona	Registration revoked
Ten telefon nie jest już zaufanym urządzeniem LivePL. Możesz zarejestrować go od nowa, z nowym kluczem.	This phone is no longer a trusted LivePL device. You can register it again with a new key.
Niezarejestrowany	Not registered
LivePL rejestruje ten telefon sam przy uruchomieniu. Klucz powstaje w Android Keystore i nigdy go nie opuszcza. Urząd dostaje nazwę urządzenia, model, wersję Androida i wersję LivePL.	LivePL registers this phone on its own when it starts. The key is created in the Android Keystore and never leaves it. The authority receives the device name, model, Android version and LivePL version.
Kod	Code
Klucz	Key
StrongBox, nie do skopiowania	StrongBox, cannot be copied
w sprzęcie telefonu (TEE), nie do skopiowania	in the phone's hardware (TEE), cannot be copied
programowy (bez sprzętowego magazynu)	software (no hardware storage)
Ważny do	Valid until
Ostatni kontakt	Last contact
Połączenie	Connection
Ten sam kod widać w urzędzie LivePL, w „Urządzenia LivePL”.	The same code is shown in the LivePL authority, under “LivePL devices”.
Rejestruję w urzędzie LivePL…	Registering with the LivePL authority…
Zarejestruj teraz	Register now
Zarejestruj ponownie	Register again
Sprawdź	Check
Zamknij	Close
Przeglądarka · wersja {1} ({2})	Browser · version {1} ({2})
Twoje dane (Moje strony, logowania, karty) zostają w tym telefonie. Strony tłumaczy Tłumacz Google w telefonie, bez wysyłania ich tekstu. LivePL ufa certyfikatom urzędu LivePL tylko na naszych stronach.	Your data (My sites, sign-ins, tabs) stays on this phone. Pages are translated by Google Translate on the phone, without sending their text anywhere. LivePL trusts LivePL authority certificates only on our own sites.
Strona LivePL	LivePL website
Kod źródłowy (licencja MIT)	Source code (MIT licence)
Tłumacz Google (ML Kit)	Google Translate (ML Kit)
Zezwól	Allow
Nie zezwalaj	Don't allow
Usunąć stronę z Moich stron?	Remove the site from My sites?
„{1}” zniknie z ekranu Start.	“{1}” will disappear from the Home screen.
Usuń	Remove
Przeglądarka	Browser
Adres albo szukaj	Address or search
Wyczyść	Clear
Mniej programów	Fewer apps
Więcej programów	More apps
Usuń z dolnego paska	Remove from the bottom bar
Dodaj do dolnego paska	Add to the bottom bar
Zamknij kartę {1}	Close tab {1}
Moje strony	My sites
Dodaj dowolną stronę, a pojawi się tutaj.	Add any site and it will appear here.
Kopiuj adres	Copy address
Usuń {1}	Remove {1}
Skopiowano adres	Address copied
Wstecz	Back
wpisz inny adres	type another address
Zatrzymaj	Stop
Odśwież	Reload
Menu	Menu
Wróć do menu strony	Back to the site menu
Dalej	Forward
Znajdź na stronie	Find on page
Pokaż oryginał	Show original
Przetłumacz z Google	Translate with Google
Otwórz w aplikacji Poczta	Open in the Mail app
Dodaj do Moich stron	Add to My sites
Otwórz w przeglądarce	Open in browser
Zamknij kartę	Close tab
Zamknij program	Close app
Na tym telefonie nie ma innej przeglądarki.	There is no other browser on this phone.
Poprzedni	Previous
Następny	Next
Zamknij szukanie	Close search
Poczta ma własną aplikację	Mail has its own app
Poczta LivePL: osobna ikona i poczta na cały ekran	LivePL Mail: its own icon and full-screen mail
Zainstaluj	Install
Nie teraz	Not now
Język strony: {1}	Page language: {1}
Sprawdzam język strony…	Checking the page language…
Pobieram słownik Google: {1} → polski (ok. 30 MB, tylko raz)…	Downloading the Google dictionary: {1} → English (about 30 MB, only once)…
Tłumacz Google: {1} → polski	Google Translate: {1} → English
Przetłumaczono przez Google: {1} → polski	Translated by Google: {1} → English
Ponów	Retry
Oryginał	Original
Zamknij pasek tłumaczenia	Close the translation bar
Nie udało się otworzyć strony	Could not open the page
Spróbuj ponownie	Try again
automatycznie, jak telefon	automatic, like the phone
Automatycznie, jak telefon	Automatic, like the phone
dzień	day
Dzień	Day
noc	night
Noc	Night
# programy.json: nazwy i opisy programów
Poczta	Mail
Poczta firmowa	Company mail
Strona firmy Live Production	Live Production company website
Telewizja: wiadomości, wideo, sport	Television: news, video, sport
Urząd certyfikacji	Certificate authority
Certyfikaty LivePL, logowanie YubiKey	LivePL certificates, YubiKey sign-in
Strefa klienta	Client zone
Strefa klienta LivePL	LivePL client zone
Egzamin	Exam
Panel serwera	Server panel
DirectAdmin: domeny, poczta, pliki	DirectAdmin: domains, mail, files
Zamknij {1}	Close {1}
Tryb: {1}. Stuknij: {2}	Mode: {1}. Tap: {2}
Adres: {1}	Address: {1}
Urząd	Authority
Klient	Client
Serwer	Server
otwarty	open
np. livepl.eu	e.g. livepl.eu
"""
