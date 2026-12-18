plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Panel TVML: prywatna aplikacja redakcji (Karol 14.12.2026), panel tvml.pl/app/panel/ w WebView na cały ekran
// z blokadą odciskiem palca, twarzą albo blokadą ekranu. Tylko test wewnętrzny w Google Play (nie ma jej w Sklepie
// dla wszystkich). Jak na iPhonie (ios/PanelTVML na gałęzi ios-panel-tvml). Firebase tylko do powiadomień, bez Analytics.
// AAB podpisuje wspólny klucz przesyłania (PANEL_KLUCZ_* w android.yml); klucz aplikacji trzyma Google Play.
val numerBudowy = providers.environmentVariable("LIVEPL_BUDOWA").orNull?.toIntOrNull() ?: 1
val plikKlucza = providers.environmentVariable("PANEL_KLUCZ_PLIK").orNull?.takeIf { it.isNotBlank() }
val hasloKlucza = providers.environmentVariable("PANEL_KLUCZ_HASLO").orNull
val aliasKlucza = providers.environmentVariable("PANEL_KLUCZ_ALIAS").orNull ?: "przesylanie"

// Powiadomienia o wiadomościach w redakcji: Firebase Cloud Messaging (projekt tvml-3f2b5), ten sam sekret TVML_FIREBASE
// co TVML (android/tvml/build.gradle.kts). Gdy plik nie ma jeszcze aplikacji pl.tvml.panel, budowa idzie bez powiadomień.
val firebase: Map<String, String> = run {
    val tekst = file("google-services.json").takeIf { it.isFile }?.readText()
        ?: providers.environmentVariable("TVML_FIREBASE").orNull?.takeIf { it.isNotBlank() }
        ?: return@run emptyMap()
    @Suppress("UNCHECKED_CAST")
    val j = groovy.json.JsonSlurper().parseText(tekst) as Map<String, Any?>
    val projekt = j["project_info"] as Map<String, Any?>
    val klient = (j["client"] as List<Map<String, Any?>>).firstOrNull {
        ((it["client_info"] as Map<String, Any?>)["android_client_info"] as Map<String, Any?>)["package_name"] == "pl.tvml.panel"
    }
    if (klient == null) {
        logger.warn("Panel TVML: w google-services.json nie ma aplikacji pl.tvml.panel, więc budowa bez powiadomień push.")
        return@run emptyMap()
    }
    mapOf(
        "google_app_id" to (klient["client_info"] as Map<String, Any?>)["mobilesdk_app_id"].toString(),
        "google_api_key" to ((klient["api_key"] as List<Map<String, Any?>>).first()["current_key"]).toString(),
        "gcm_defaultSenderId" to projekt["project_number"].toString(),
        "project_id" to projekt["project_id"].toString(),
    )
}

android {
    namespace = "pl.tvml.panel"
    compileSdk = 37

    defaultConfig {
        // po pierwszej wersji w Google Play nazwy pakietu nie da się zmienić
        applicationId = "pl.tvml.panel"
        minSdk = 26
        targetSdk = 36
        versionCode = numerBudowy
        versionName = "1.6"
        firebase.forEach { (nazwa, wartosc) -> resValue("string", nazwa, wartosc) }
        buildConfigField("boolean", "PUSH", firebase.isNotEmpty().toString())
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

    // natywne moduły panelu (od 14.12.2026 Studio Rolek) w Compose
    buildFeatures {
        compose = true
        buildConfig = true
        resValues = true
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("com.google.android.play:app-update:2.1.0")
    implementation("androidx.activity:activity-ktx:1.13.0")
    implementation("androidx.fragment:fragment-ktx:1.8.6")
    // blokada: odcisk palca, twarz albo PIN/wzór ekranu blokady
    implementation("androidx.biometric:biometric:1.1.0")
    // przeciągnięcie w dół odświeża panel
    implementation("androidx.swiperefreshlayout:swiperefreshlayout:1.1.0")
    // natywne Studio Rolek: Compose, podgląd montażu (Media3), zdjęcia (Coil)
    val compose = platform("androidx.compose:compose-bom:2026.09.00")
    implementation(compose)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.4")
    implementation("androidx.media3:media3-exoplayer:1.11.1")
    implementation("androidx.media3:media3-ui:1.11.1")
    implementation("io.coil-kt.coil3:coil-compose:3.3.0")
    implementation("io.coil-kt.coil3:coil-network-okhttp:3.3.0")
    // powiadomienia push: samo Firebase Cloud Messaging, bez firebase-analytics
    implementation(platform("com.google.firebase:firebase-bom:35.2.0"))
    implementation("com.google.firebase:firebase-messaging")
    testImplementation("junit:junit:4.13.2")
}
