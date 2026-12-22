plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// TVML: serwis informacyjny tvml.pl natywnie, jak TVML na iPhonie (ios/TVML na gałęzi ios).
// Numer budowy jak w LivePL. Klucz podpisu jest osobny (tvml.keystore w %USERPROFILE%\LivePL-klucze\android,
// opis w README.md); AAB do Google Play podpisuje wspólny klucz przesyłania. Na GitHubie oba z sekretów.
val numerBudowy = providers.environmentVariable("LIVEPL_BUDOWA").orNull?.toIntOrNull() ?: 1
val plikKlucza = providers.environmentVariable("TVML_KLUCZ_PLIK").orNull?.takeIf { it.isNotBlank() }
val hasloKlucza = providers.environmentVariable("TVML_KLUCZ_HASLO").orNull
val aliasKlucza = providers.environmentVariable("TVML_KLUCZ_ALIAS").orNull ?: "tvml"
// paczka do testów wewnętrznych w Google Play ([tvml-test] w opisie zmiany na GitHubie): „Podgląd dnia” w Więcej,
// jak wersja TestFlight na iPhonie. W wersji do sklepu (bez znacznika) go nie ma.
val testy = providers.environmentVariable("TVML_TESTY").orNull == "1"

// Powiadomienia push przez Firebase Cloud Messaging (projekt tvml-3f2b5, bez Analytics).
// google-services.json jest poza gitem (repo jest publiczne): lokalnie leży obok tego pliku, na GitHubie przychodzi
// z sekretu TVML_FIREBASE (wpisuje go Karol: narzedzia/ustaw-sekrety.mjs --firebase <plik>). Zamiast wtyczki
// com.google.gms.google-services te same zasoby tworzy resValue niżej, więc działa też wersja testowa pl.tvml.debug,
// a bez pliku aplikacja buduje się normalnie, tylko bez powiadomień (Powiadomienia.kt to sprawdza).
val firebase: Map<String, String> = run {
    val tekst = file("google-services.json").takeIf { it.isFile }?.readText()
        ?: providers.environmentVariable("TVML_FIREBASE").orNull?.takeIf { it.isNotBlank() }
        ?: return@run emptyMap()
    @Suppress("UNCHECKED_CAST")
    val j = groovy.json.JsonSlurper().parseText(tekst) as Map<String, Any?>
    val projekt = j["project_info"] as Map<String, Any?>
    val klient = (j["client"] as List<Map<String, Any?>>).first {
        ((it["client_info"] as Map<String, Any?>)["android_client_info"] as Map<String, Any?>)["package_name"] == "pl.tvml"
    }
    mapOf(
        "google_app_id" to (klient["client_info"] as Map<String, Any?>)["mobilesdk_app_id"].toString(),
        "google_api_key" to ((klient["api_key"] as List<Map<String, Any?>>).first()["current_key"]).toString(),
        "gcm_defaultSenderId" to projekt["project_number"].toString(),
        "project_id" to projekt["project_id"].toString(),
    )
}

android {
    namespace = "pl.tvml"
    compileSdk = 37
    // NDK z obrazu GitHuba (zmienne obrazu albo najnowszy $ANDROID_HOME/ndk/*), na wypadek bibliotek z symbolami.
    // Ostrzeżenie Google Play o symbolach zostaje (budowy 27–29: androidx.graphics.path i datastore są już odarte).
    val ndk = listOf("ANDROID_NDK_LATEST_HOME", "ANDROID_NDK_HOME", "ANDROID_NDK_ROOT", "ANDROID_NDK")
        .firstNotNullOfOrNull { providers.environmentVariable(it).orNull?.takeIf { p -> file(p).isDirectory } }
        ?: providers.environmentVariable("ANDROID_HOME").orNull?.let { file("$it/ndk") }
            ?.listFiles { f -> f.isDirectory }?.maxByOrNull { it.name }?.path
    if (ndk != null) ndkPath = ndk

    defaultConfig {
        // nazwa pakietu w Google Play (wybór Karola 19.11.2026; na iPhonie com.LiveProduction.TVML).
        // Po pierwszej wersji w Sklepie nie da się jej zmienić.
        applicationId = "pl.tvml"
        minSdk = 26
        targetSdk = 36
        versionCode = numerBudowy
        // jak na iPhonie i w API (minAppVersion.android); pod ikoną i w Sklepie samo „TVML”
        // wersja testowa z numerem budowy („2.5-test39”), żeby testy dało się odróżnić w telefonie; aplikacja i serwer
        // czytają tylko część przed „-”
        versionName = "2.15" + if (testy) "-test$numerBudowy" else ""
        // zasoby, z których FirebaseInitProvider sam uruchamia Firebase (jak z wtyczki google-services)
        firebase.forEach { (nazwa, wartosc) -> resValue("string", nazwa, wartosc) }
        buildConfigField("boolean", "PUSH", firebase.isNotEmpty().toString())
        buildConfigField("boolean", "TESTY", testy.toString())
    }

    signingConfigs {
        if (plikKlucza != null) {
            create("wydanie") {
                storeFile = file(plikKlucza)
                storePassword = hasloKlucza
                keyAlias = aliasKlucza
                keyPassword = hasloKlucza
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("wydanie")
            // tablica symboli kodu natywnego bibliotek (androidx.graphics.path, datastore) w AAB: Google Play przestaje
            // ostrzegać o braku symboli do debugowania, a raporty awarii są czytelniejsze (Karol 25.11: „Blad App
            // Budle jakos naprawimy ?”). Potrzebne NDK (llvm-objcopy): ścieżka ndkPath niżej; lokalnie budujemy tylko debug.
            ndk { debugSymbolLevel = "SYMBOL_TABLE" }
        }
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
        // zasoby Firebase z google-services.json (resValue w defaultConfig)
        resValues = true
    }

    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }

    // TVML 2.8: po angielsku i ukraińsku tylko nazwa i opis widżetu w galerii (values-en, values-uk); reszta napisów
    // przychodzi z serwera (config.i18n), a zasoby Firebase nie mają tłumaczeń
    lint {
        disable += "MissingTranslation"
    }
}

dependencies {
    val compose = platform("androidx.compose:compose-bom:2026.09.00")
    implementation(compose)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.0")
    // TVML 2.16: Google Play zgłaszał wycofaną androidx.fragment 1.1.0, którą dociąga play-services-basement
    // (Firebase Cloud Messaging); aplikacja sama fragmentów nie używa, a tu wybiera nowszą wersję dla całej budowy
    implementation("androidx.fragment:fragment:1.9.2")
    implementation("androidx.core:core-ktx:1.19.1")
    // strony tvml.pl (formularze, ogłoszenia, regulamin) w karcie przeglądarki, jak Safari na iPhonie
    implementation("androidx.browser:browser:1.8.0")
    // zdjęcia z pamięcią podręczną (WebP z img-webp-v2.php)
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
    // sceny pogody SVG motywów ze Studia motywów (config.theme.weatherSceneSvgUrl)
    implementation("io.coil-kt.coil3:coil-svg:3.3.0")
    // sanie przy logo w Wigilię: rysunek SVG ze strony (panel-special-themes.js), ta sama biblioteka co w coil-svg
    implementation("com.caverock:androidsvg-aar:1.4")
    // „Nowa wersja TVML” pod paskiem: czy w Google Play jest nowsza wersja (Play In-App Updates, bez danych czytelnika)
    implementation("com.google.android.play:app-update:2.1.0")
    // TVML 2.8: widżety pogody na ekranie głównym (WidzetWidoki.kt), ten sam układ w podglądzie w aplikacji
    implementation("androidx.glance:glance-appwidget:1.2.0")
    // Alert TVML (AlertPliki.kt): film przed wysyłką do MP4 720p H.264/AAC bez położenia w metadanych,
    // zdjęcie obrócone według EXIF na starszych Androidach (od 9 robi to ImageDecoder).
    // media3-container: rodzaje metadanych MP4, żeby do filmu przeszedł tylko obrót i czas (Transformer kopiuje resztę)
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("androidx.media3:media3-common:1.11.1")
    implementation("androidx.media3:media3-container:1.11.1")
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    // TVML 2.15 na telewizory (TvActivity.kt): „Tydzień w regionie” i prognozy pogody (mp4 z tvml.pl) w odtwarzaczu
    // Media3 z obsługą pilota, kody QR do telefonu (transmisja z Facebooka, filmy YouTube, artykuły)
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-ui:1.11.1")
    implementation("com.google.zxing:core:3.5.3")
    // powiadomienia push: samo Firebase Cloud Messaging, bez firebase-analytics
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-messaging")
}
