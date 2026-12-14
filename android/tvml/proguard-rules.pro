# TVML nie używa refleksji; R8 może skracać wszystko. Numery linii zostają do zgłoszeń błędów.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
# Widżety (Glance) używają WorkManagera, a on bazy Room. Room tworzy WorkDatabase_Impl przez refleksję
# (konstruktor bez argumentów). Bez tej reguły R8 robił klasę abstrakcyjną i TVML 2.9 (budowa 60)
# padało przy każdym starcie: „Failed to create an instance of androidx.work.impl.WorkDatabase”.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
# WorkManager tworzy przez refleksję także łączenie danych zadania (OverwritingInputMerger, konstruktor bez argumentów)
# i samych pracowników, np. SessionWorker widżetów Glance (Context, WorkerParameters). R8 w trybie pełnym usuwał
# konstruktor OverwritingInputMerger („Could not create Input Merger”), sesja widżetu nie ruszała i w TVML 2.9–2.10
# (budowy 61–65) widżet na ekranie głównym tylko kręcił kółkiem (Karol 14.12.2026; test: narzedzia/widzet-wydania.sh).
-keep class * extends androidx.work.InputMerger { public <init>(); }
-keep class * extends androidx.work.ListenableWorker { public <init>(android.content.Context, androidx.work.WorkerParameters); }
