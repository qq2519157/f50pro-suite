package ing.yushu.f50pro

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.JsResult
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import ing.yushu.f50pro.ui.QrHelper
import org.json.JSONObject
import java.util.concurrent.Executors

class MainActivity : ComponentActivity() {
    private lateinit var rootContainer: FrameLayout
    private lateinit var webView: WebView
    private lateinit var proxyServer: LocalF50ProxyServer

    private val bgExecutor = Executors.newSingleThreadExecutor()
    private var pageReady = false
    private var pendingIncomingText: String? = null
    private var fileChooserCallback: ValueCallback<Array<Uri>>? = null

    @Volatile
    private var safeTopDp = 0

    @Volatile
    private var safeBottomDp = 0

    @Volatile
    private var safeLeftDp = 0

    @Volatile
    private var safeRightDp = 0

    private var mainFrameRetryCount = 0

    private val qrCameraLauncher = registerForActivityResult(ScanContract()) { result ->
        val raw = result.contents
        if (!raw.isNullOrBlank()) {
            handleScannedQrTexts(listOf(raw))
        }
    }

    private val qrGalleryLauncher = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri == null) return@registerForActivityResult
        bgExecutor.execute {
            val decoded = QrHelper.decodeQrFromUri(applicationContext, uri)
            runOnUiThread {
                if (decoded.isEmpty()) {
                    Toast.makeText(this, "未在图片中识别到二维码", Toast.LENGTH_SHORT).show()
                } else {
                    handleScannedQrTexts(decoded)
                }
            }
        }
    }

    private val webFilePickerLauncher = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
        val cb = fileChooserCallback
        fileChooserCallback = null
        if (cb == null) return@registerForActivityResult
        val uris: Array<Uri>? = if (res.resultCode == Activity.RESULT_OK) {
            val data = res.data
            when {
                data?.clipData != null -> {
                    val clip = data.clipData!!
                    Array(clip.itemCount) { i -> clip.getItemAt(i).uri }
                }
                data?.data != null -> arrayOf(data.data!!)
                else -> null
            }
        } else {
            null
        }
        cb.onReceiveValue(uris)
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            }
        }

        val nightUi = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val initialBg = if (nightUi) Color.parseColor("#0A101D") else Color.parseColor("#EAF2FF")

        proxyServer = LocalF50ProxyServer(applicationContext)
        proxyServer.start()

        rootContainer = FrameLayout(this).apply {
            setBackgroundColor(initialBg)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }

        webView = WebView(this).apply {
            setBackgroundColor(initialBg)
            overScrollMode = View.OVER_SCROLL_NEVER
            isVerticalScrollBarEnabled = false
            isHorizontalScrollBarEnabled = false
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                databaseEnabled = true
                allowFileAccess = false
                allowContentAccess = true
                mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                mediaPlaybackRequiresUserGesture = false
                setSupportZoom(false)
                builtInZoomControls = false
                displayZoomControls = false
                useWideViewPort = true
                loadWithOverviewMode = true
                cacheMode = WebSettings.LOAD_DEFAULT
            }

            addJavascriptInterface(
                F50NativeBridge(this@MainActivity) { intArrayOf(safeTopDp, safeBottomDp, safeLeftDp, safeRightDp) },
                "F50Native"
            )

            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                    val uri = request?.url ?: return false
                    if (uri.host == "127.0.0.1" && uri.port == proxyServer.port) {
                        return false
                    }
                    if (uri.scheme.equals("http", true) || uri.scheme.equals("https", true)) {
                        runCatching { startActivity(Intent(Intent.ACTION_VIEW, uri)) }
                        return true
                    }
                    return false
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    pageReady = true
                    mainFrameRetryCount = 0
                    pushSafeInsetsToWeb()
                    flushPendingIncomingText()
                }

                override fun onReceivedError(
                    view: WebView?,
                    request: WebResourceRequest?,
                    error: WebResourceError?
                ) {
                    super.onReceivedError(view, request, error)
                    if (request?.isForMainFrame != true) return
                    if (mainFrameRetryCount < 1) {
                        mainFrameRetryCount++
                        runCatching { proxyServer.start() }
                        view?.postDelayed({ view.loadUrl("${proxyServer.baseUrl}/") }, 350)
                        return
                    }
                    val reason = (error?.description?.toString()?.take(160) ?: "本地控制台服务暂未响应")
                        .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                    val fallbackHtml = """
                        <!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"/>
                        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"/>
                        <style>body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px;
                        font-family:-apple-system,sans-serif;background:#0a101d;color:#f1f5f9;text-align:center;}
                        .box{max-width:340px;padding:24px;border-radius:20px;background:#121b2e;border:1px solid rgba(255,255,255,.1);}
                        h3{margin:0 0 8px;font-size:17px;}p{margin:0 0 16px;font-size:13px;color:#94a3b8;line-height:1.5;}
                        button{border:none;border-radius:12px;padding:11px 22px;background:#3b82f6;color:#fff;font-size:14px;font-weight:700;}</style>
                        </head><body><div class="box"><h3>控制台加载中断</h3><p>${reason}</p>
                        <button onclick="location.replace('${proxyServer.baseUrl}/')">重新加载 3D 控制台</button></div></body></html>
                    """.trimIndent()
                    view?.loadDataWithBaseURL(proxyServer.baseUrl, fallbackHtml, "text/html", "utf-8", null)
                }

                override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
                    pageReady = false
                    runCatching {
                        rootContainer.removeView(webView)
                        webView.destroy()
                    }
                    recreate()
                    return true
                }
            }

            webChromeClient = object : WebChromeClient() {
                // Without these the WebView answers every JS dialog with "cancel": window.confirm()
                // returns false and alert() is swallowed, so the console's confirmations (switch to
                // an out-of-range profile, forget a profile, single-uplink route modes, Tailscale
                // logout) would silently do nothing on Android.
                override fun onJsConfirm(
                    webView: WebView?,
                    url: String?,
                    message: String?,
                    result: JsResult
                ): Boolean {
                    AlertDialog.Builder(this@MainActivity)
                        .setMessage(message)
                        .setPositiveButton("确定") { _, _ -> result.confirm() }
                        .setNegativeButton("取消") { _, _ -> result.cancel() }
                        .setOnCancelListener { result.cancel() }
                        .show()
                    return true
                }

                override fun onJsAlert(
                    webView: WebView?,
                    url: String?,
                    message: String?,
                    result: JsResult
                ): Boolean {
                    AlertDialog.Builder(this@MainActivity)
                        .setMessage(message)
                        .setPositiveButton("确定") { _, _ -> result.confirm() }
                        .setOnCancelListener { result.confirm() }
                        .show()
                    return true
                }

                override fun onShowFileChooser(
                    webView: WebView?,
                    filePathCallback: ValueCallback<Array<Uri>>?,
                    fileChooserParams: FileChooserParams?
                ): Boolean {
                    fileChooserCallback?.onReceiveValue(null)
                    fileChooserCallback = filePathCallback
                    return try {
                        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        webFilePickerLauncher.launch(Intent.createChooser(intent, "选择配置文件"))
                        true
                    } catch (_: Exception) {
                        fileChooserCallback = null
                        false
                    }
                }
            }
        }

        rootContainer.addView(webView)
        setContentView(rootContainer)
        updateSystemBarTheme(nightUi)

        ViewCompat.setOnApplyWindowInsetsListener(rootContainer) { v, insets ->
            val density = resources.displayMetrics.density.coerceAtLeast(1f)
            val sysBars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
            val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
            val imeVisible = insets.isVisible(WindowInsetsCompat.Type.ime())

            safeTopDp = (sysBars.top / density).toInt()
            safeBottomDp = if (imeVisible) 0 else (sysBars.bottom / density).toInt()
            safeLeftDp = (sysBars.left / density).toInt()
            safeRightDp = (sysBars.right / density).toInt()
            v.setPadding(0, 0, 0, if (imeVisible) ime.bottom else 0)
            pushSafeInsetsToWeb()
            insets
        }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                if (!pageReady) {
                    finish()
                    return
                }
                webView.evaluateJavascript("window.__f50HandleBack ? window.__f50HandleBack() : false") { res ->
                    if (res != "true") {
                        finish()
                    }
                }
            }
        })

        pendingIncomingText = extractSharedText(intent)
        webView.loadUrl("${proxyServer.baseUrl}/")
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val nightUi = (newConfig.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        updateSystemBarTheme(nightUi)
        ViewCompat.requestApplyInsets(rootContainer)
        if (pageReady) {
            webView.evaluateJavascript("if (typeof app !== 'undefined' && app.theme === 'auto' && typeof applyTheme === 'function') applyTheme();", null)
        }
    }

    override fun onResume() {
        super.onResume()
        if (::webView.isInitialized) webView.onResume()
    }

    override fun onPause() {
        if (::webView.isInitialized) webView.onPause()
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractSharedText(intent)?.let {
            pendingIncomingText = it
            if (pageReady) flushPendingIncomingText()
        }
    }

    override fun onDestroy() {
        fileChooserCallback?.onReceiveValue(null)
        fileChooserCallback = null
        runCatching {
            rootContainer.removeView(webView)
            webView.destroy()
        }
        runCatching { proxyServer.stop() }
        bgExecutor.shutdownNow()
        super.onDestroy()
    }

    fun updateSystemBarTheme(isDark: Boolean) {
        val bg = if (isDark) Color.parseColor("#0A101D") else Color.parseColor("#EAF2FF")
        rootContainer.setBackgroundColor(bg)
        webView.setBackgroundColor(bg)
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.isAppearanceLightStatusBars = !isDark
        controller.isAppearanceLightNavigationBars = !isDark
    }

    fun performNativeHaptic(kind: String) {
        val code = when (kind) {
            "medium", "confirm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                HapticFeedbackConstants.CONFIRM
            } else {
                HapticFeedbackConstants.CONTEXT_CLICK
            }
            else -> HapticFeedbackConstants.KEYBOARD_TAP
        }
        webView.performHapticFeedback(code)
    }

    fun launchQrCameraScanner() {
        val opts = ScanOptions().apply {
            setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            setPrompt("扫描 F50 Pro 配对码或交付说明书二维码")
            setBeepEnabled(false)
            setOrientationLocked(false)
        }
        qrCameraLauncher.launch(opts)
    }

    fun launchQrGalleryPicker() {
        qrGalleryLauncher.launch("image/*")
    }

    private fun pushSafeInsetsToWeb() {
        if (!pageReady) return
        webView.evaluateJavascript(
            "window.__f50ApplyInsets && window.__f50ApplyInsets($safeTopDp, $safeBottomDp, $safeLeftDp, $safeRightDp);",
            null
        )
    }

    private fun handleScannedQrTexts(texts: List<String>) {
        // Priority 1: F50 Pro pairing payload (f50pro://connect?... or openwrt-credentials.json)
        for (raw in texts) {
            val pair = PairingParser.parse(raw)
            if (pair != null) {
                val h = JSONObject.quote(pair.host)
                val p = JSONObject.quote(pair.password)
                webView.evaluateJavascript("window.__f50OnPairingPayload && window.__f50OnPairingPayload($h, $p);", null)
                return
            }
        }
        // Priority 2: Wi-Fi QR code
        for (raw in texts) {
            val wifi = PairingParser.parseWifiQr(raw)
            if (wifi != null) {
                val s = JSONObject.quote(wifi.ssid)
                val p = JSONObject.quote(wifi.password)
                webView.evaluateJavascript("window.__f50OnWifiQr && window.__f50OnWifiQr($s, $p);", null)
                return
            }
        }
        // Fallback: treat scanned text as subscription / config share
        val first = texts.firstOrNull()?.trim().orEmpty()
        if (first.isNotEmpty()) {
            val q = JSONObject.quote(first)
            webView.evaluateJavascript("window.__f50OnSharedText && window.__f50OnSharedText($q);", null)
        }
    }

    private fun flushPendingIncomingText() {
        val incoming = pendingIncomingText ?: return
        pendingIncomingText = null
        val pair = PairingParser.parse(incoming)
        if (pair != null) {
            val h = JSONObject.quote(pair.host)
            val p = JSONObject.quote(pair.password)
            webView.evaluateJavascript("window.__f50OnPairingPayload && window.__f50OnPairingPayload($h, $p);", null)
        } else {
            val q = JSONObject.quote(incoming)
            webView.evaluateJavascript("window.__f50OnSharedText && window.__f50OnSharedText($q);", null)
        }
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
