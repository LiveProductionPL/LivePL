plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Panel TVML: prywatna aplikacja redakcji (Karol 14.12.2026), panel tvml.pl/app/panel/ w WebView na cały ekran
// z blokadą odciskiem palca, twarzą albo blokadą ekranu. Tylko test wewnętrzny w Google Play (nie ma jej w Sklepie
// dla wszystkich). Jak na iPhonie (ios/PanelTVML na gałęzi ios-panel-tvml). Bez Compose i bez Firebase.
// AAB podpisuje wspólny klucz przesyłania (PANEL_KLUCZ_* w android.yml); klucz aplikacji trzyma Google Play.
val numerBudowy = providers.environmentVariable("LIVEPL_BUDOWA").orNull?.toIntOrNull() ?: 1
val plikKlucza = providers.environmentVariable("PANEL_KLUCZ_PLIK").orNull?.takeIf { it.isNotBlank() }
val hasloKlucza = providers.environmentVariable("PANEL_KLUCZ_HASLO").orNull
val aliasKlucza = providers.environmentVariable("PANEL_KLUCZ_ALIAS").orNull ?: "przesylanie"

android {
    namespace = "pl.tvml.panel"
    compileSdk = 37

    defaultConfig {
        // po pierwszej wersji w Google Play nazwy pakietu nie da się zmienić
        applicationId = "pl.tvml.panel"
        minSdk = 26
        targetSdk = 36
        versionCode = numerBudowy
        versionName = "1.2"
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
    testImplementation("junit:junit:4.13.2")
}
