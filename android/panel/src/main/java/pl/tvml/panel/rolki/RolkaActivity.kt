// Natywne Studio Rolek (Android) — osobny ekran nad panelem. Panel podaje id rolki i token sesji; po zamknięciu
// odświeża listę rolek albo (na życzenie) otwiera tę rolkę w przeglądarkowym edytorze panelu.
package pl.tvml.panel.rolki

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels

class RolkaActivity : ComponentActivity() {
    private val stan: EdytorStan by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val id = intent.getStringExtra(EXTRA_ID).orEmpty()
        val token = intent.getStringExtra(EXTRA_TOKEN).orEmpty()
        if (id.isEmpty() || token.isEmpty()) { finish(); return }
        stan.start(id, token)
        setContent {
            EdytorRolki(stan,
                zamknij = { zakoncz(id, false) },
                wPrzegladarce = { stan.zapiszIZamknij { zakoncz(id, true) } })
        }
    }

    private fun zakoncz(id: String, wPrzegladarce: Boolean) {
        setResult(RESULT_OK, Intent().putExtra(EXTRA_ID, id).putExtra(EXTRA_WEB, wPrzegladarce))
        finish()
    }

    companion object {
        const val EXTRA_ID = "id"
        const val EXTRA_TOKEN = "token"
        const val EXTRA_WEB = "wPrzegladarce"
    }
}
