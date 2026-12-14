package ing.yushu.f50pro

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import ing.yushu.f50pro.ui.ActiveSheet
import ing.yushu.f50pro.ui.F50ProRootScreen
import ing.yushu.f50pro.ui.F50State

class MainActivity : ComponentActivity() {
    private val pendingIntentText = mutableStateOf<String?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        pendingIntentText.value = extractSharedText(intent)

        setContent {
            val scope = rememberCoroutineScope()
            val state = remember { F50State(applicationContext, scope) }

            DisposableEffect(Unit) {
                state.start()
                onDispose { state.stop() }
            }

            val incoming = pendingIntentText.value
            LaunchedEffect(incoming) {
                if (!incoming.isNullOrBlank()) {
                    pendingIntentText.value = null
                    if (state.connectFromPairingPayload(incoming)) {
                        state.activeSheet = ActiveSheet.NONE
                    } else {
                        state.incomingImportText = incoming
                        state.activeSheet = ActiveSheet.SMART_IMPORT
                    }
                }
            }

            F50ProRootScreen(state = state)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractSharedText(intent)?.let { pendingIntentText.value = it }
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            return intent.getStringExtra(Intent.EXTRA_TEXT)
        }
        if (intent.action == Intent.ACTION_VIEW) {
            val uri = intent.data ?: return null
            if (uri.scheme.equals("f50pro", ignoreCase = true) && uri.host.equals("connect", ignoreCase = true)) {
                return uri.toString()
            }
            return uri.getQueryParameter("url") ?: intent.dataString
        }
        return null
    }
}
