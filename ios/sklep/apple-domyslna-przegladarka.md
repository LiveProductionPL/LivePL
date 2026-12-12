# LivePL jako domyślna przeglądarka iPhone'a: wniosek do Apple

Apple pozwala wybrać aplikację jako domyślną przeglądarkę tylko z uprawnieniem
`com.apple.developer.web-browser`. Wniosek składa Karol, zalogowany na swoim koncie Apple Developer:
formularz „Default browser entitlement request”, link jest w artykule Apple
„Preparing your app to be the default web browser”.

**Wniosek złożony 5.12.2026 ok. 11:00 (Karol, z telefonu). Request ID: RKTHJP69JB.**
**Apple przyznało uprawnienie 12.12.2026** (mail Apple Developer Relations: „The entitlement for Default Web Browser
has been assigned to your account… Associated app IDs: eu.livepl.przegladarka”).

Uprawnienia „Default Web Browser” nie da się włączyć przez App Store Connect API (to „managed capability”,
API zna tylko zwykłe typy, np. ASSOCIATED_DOMAINS). Włącza się je w portalu, w zakładce Additional Capabilities.

## Odpowiedzi do formularza (po angielsku)

- **App name:** LivePL
- **Bundle ID:** eu.livepl.przegladarka
- **Apple ID:** 6836674685
- **App Store:** https://apps.apple.com/pl/app/id6836674685
- **Team ID:** WHKQ7CW48T
- **Browser engine:** WebKit (WKWebView). No alternative browser engine.
- **Browser app installation entitlement (EU, alternative marketplaces):** No, not requested.

**How does your app meet the default browser requirements?**

> LivePL is a general-purpose web browser built on WKWebView (no UIWebView anywhere in the app).
>
> - The app declares the http and https URL schemes in its Info.plist (CFBundleURLTypes) and opens
>   every incoming http/https link with `onOpenURL` directly in a new tab, at exactly the requested address,
>   without redirects or changes to the page content.
> - On launch the Start screen shows an address/search field ("Adres albo szukaj") and the user's curated
>   bookmarks ("Moje strony"). Every open page has an address bar, back/forward, find on page, share and
>   "Open in Safari".
> - The app does not claim Universal Links for any domain and has no associated domains.
> - Privacy: only in-use permissions requested by websites (camera, microphone, location when in use)
>   and add-only photo library access for images the user saves. No full photo library, always-on location,
>   HomeKit, Health or background Bluetooth access. No tracking and no ads.
> - The only script added to pages is the optional on-device page translation (Apple Translation),
>   which runs only when the user taps "Translate".

## Po zgodzie Apple (kolejność)

1. W portalu Apple (developer.apple.com/account/resources/identifiers): Identifiers → LivePL (eu.livepl.przegladarka)
   → zakładka **Additional Capabilities** → zaznaczyć **Default Web Browser** → Save → Confirm. Robi to Karol.
2. Odnowić profil „LivePL App Store” (ios/narzedzia/apple-konfiguracja.mjs albo w portalu) i podmienić
   sekret APPLE_PROFIL. Profil musi mieć `com.apple.developer.web-browser`.
3. W ios/project.yml: `entitlements` celu LivePL z `com.apple.developer.web-browser: true`,
   `LivePLDomyslnaPrzegladarka: true`, wersja 1.2 (zrobione 12.12.2026).
4. Budowa z `[podpis: LivePL]`: archiwum i eksport z podpisem, bez wysyłki. Sprawdza, że podpis ma uprawnienie.
   Zrobione 12.12.2026: budowa 145 (e6353ed), podpisany LivePL ma web-browser.
5. Budowa z `[testflight: LivePL]`, test na iPhonie: Ustawienia → Aplikacje → LivePL → Domyślna przeglądarka → LivePL,
   potem link z innej aplikacji (np. Poczty) ma się otworzyć w nowej karcie LivePL.
6. Wysyłka do App Review tylko po zgodzie Karola. Karol 12.12.2026: „wypusc na produkcje juz”; 1.2 idzie razem
   z gałęzią ios-pasek-ikony (usuwanie ikon z dolnego paska). Propozycja „Co nowego” w 1.2:
   „LivePL możesz ustawić jako domyślną przeglądarkę: Ustawienia → Aplikacje → LivePL → Domyślna przeglądarka.
   Linki z innych aplikacji otworzą się wtedy w LivePL.”
