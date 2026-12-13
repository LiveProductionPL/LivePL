# TVML nie używa refleksji; R8 może skracać wszystko. Numery linii zostają do zgłoszeń błędów.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
# Widżety (Glance) używają WorkManagera, a on bazy Room. Room tworzy WorkDatabase_Impl przez refleksję
# (konstruktor bez argumentów). Bez tej reguły R8 robił klasę abstrakcyjną i TVML 2.9 (budowa 60)
# padało przy każdym starcie: „Failed to create an instance of androidx.work.impl.WorkDatabase”.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
