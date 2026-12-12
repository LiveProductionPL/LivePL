package pl.tvml

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.appwidget.GlanceAppWidgetManager
import kotlinx.coroutines.launch

/**
 * TVML 2.8: miejsce widżetu pogody (jak „Edytuj widżet” na iPhonie): Leszno albo gmina powiatu, w każdym widżecie
 * osobno (np. dom i praca). Otwiera się przy dodawaniu widżetu (Android 11 i starsze) i z ustawień widżetu
 * (przytrzymanie → ołówek). Wstecz zostawia widżet z dotychczasowym miejscem (domyślnie Leszno).
 */
class WidzetMiejsce : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent?.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
        val jezyk = WzJezyk.aplikacji(this)
        val obecne = WzMagazyn.miejsce(this, id)
        enableEdgeToEdge()
        setContent {
            val ciemny = isSystemInDarkTheme()
            val barwy = if (ciemny) Barwy.noc else Barwy.dzien
            MaterialTheme(colorScheme = if (ciemny) darkColorScheme(surface = barwy.karta, background = barwy.tlo) else lightColorScheme(surface = barwy.karta, background = barwy.tlo)) {
                CompositionLocalProvider(LocalBarwy provides barwy, LocalCiemny provides ciemny) {
                    ListaMiejsc(jezyk, obecne) { wybierz(id, it) }
                }
            }
        }
    }

    private fun wybierz(id: Int, terc: String) {
        WzMagazyn.ustawMiejsce(this, id, terc)
        val k = applicationContext
        zakresWidzetow.launch {
            runCatching { WidzetPogody().update(k, GlanceAppWidgetManager(k).getGlanceIdBy(id)) }
        }
        finish()
    }
}

@androidx.compose.runtime.Composable
private fun ListaMiejsc(jezyk: String, obecne: String, wybierz: (String) -> Unit) {
    val b = LocalBarwy.current
    Box(Modifier.fillMaxSize().background(b.tlo), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 560.dp).fillMaxWidth().verticalScroll(rememberScrollState()).safeDrawingPadding().padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                WzJezyk.t(jezyk, "Miejsce", "Place", "Місце"), Modifier.semantics { heading() },
                color = b.tekst, fontSize = 26.sp, fontWeight = FontWeight.Black, fontFamily = KrojNaglowkow,
            )
            Text(
                WzJezyk.t(
                    jezyk, "Każdy widżet może mieć inne miejsce, np. dom i praca.",
                    "Each widget can have a different place, e.g. home and work.",
                    "Кожен віджет може мати інше місце, наприклад дім і робота.",
                ),
                color = b.slaby, fontSize = 15.sp, lineHeight = 20.sp,
            )
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(b.karta).border(1.dp, b.ramka, RoundedCornerShape(14.dp))) {
                WzMiejsceOpis.wszystkie.forEachIndexed { i, mo ->
                    if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(b.ramka))
                    val wybrane = mo.terc == obecne
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 56.dp).semantics { selected = wybrane }
                            .clickable(role = Role.RadioButton) { wybierz(mo.terc) }.padding(horizontal = 16.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(mo.nazwa, color = b.tekst, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                            Text(mo.podpis(jezyk), color = b.slaby, fontSize = 13.sp)
                        }
                        if (wybrane) Icon(Ikony.zaznaczone, null, tint = b.link, modifier = Modifier.size(22.dp))
                    }
                }
            }
        }
    }
}
