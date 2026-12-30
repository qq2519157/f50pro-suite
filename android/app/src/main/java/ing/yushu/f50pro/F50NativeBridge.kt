package ing.yushu.f50pro

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.webkit.JavascriptInterface
import org.json.JSONObject

class F50NativeBridge(
    private val activity: MainActivity,
    private val getInsetsProvider: () -> IntArray
) {
    private val appPrefs by lazy {
        activity.applicationContext.getSharedPreferences("f50_android_v17", Context.MODE_PRIVATE)
    }

    // Legacy v1.6.0 SharedPreferences for seamless upgrade migration
    private val legacyPrefs by lazy {
        activity.applicationContext.getSharedPreferences("f50_prefs", Context.MODE_PRIVATE)
    }

    @JavascriptInterface
    fun getSafeInsetsJson(): String {
        val arr = getInsetsProvider()
        val top = arr.getOrElse(0) { 0 }
        val bottom = arr.getOrElse(1) { 0 }
        val left = arr.getOrElse(2) { 0 }
        val right = arr.getOrElse(3) { 0 }
        return JSONObject()
            .put("top", top)
            .put("bottom", bottom)
            .put("left", left)
            .put("right", right)
            .toString()
    }

    @JavascriptInterface
    fun getLegacyCredentialsJson(): String {
        val host = legacyPrefs.getString("router_host", "") ?: ""
        val pass = legacyPrefs.getString("router_password", "") ?: ""
        return JSONObject().put("host", host).put("password", pass).toString()
    }

    @JavascriptInterface
    fun setSystemBarTheme(isDark: Boolean) {
        activity.runOnUiThread {
            activity.updateSystemBarTheme(isDark)
        }
    }

    @JavascriptInterface
    fun haptic(kind: String) {
        activity.runOnUiThread {
            activity.performNativeHaptic(kind)
        }
    }

    @JavascriptInterface
    fun copyToClipboard(text: String): Boolean {
        return runCatching {
            val cm = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("F50 Pro", text))
            true
        }.getOrDefault(false)
    }

    @JavascriptInterface
    fun scanQrCamera() {
        activity.runOnUiThread {
            activity.launchQrCameraScanner()
        }
    }

    @JavascriptInterface
    fun scanQrGallery() {
        activity.runOnUiThread {
            activity.launchQrGalleryPicker()
        }
    }

    @JavascriptInterface
    fun openExternalUrl(url: String) {
        activity.runOnUiThread {
            val clean = url.trim()
            if (clean.startsWith("http://", true) || clean.startsWith("https://", true)) {
                runCatching {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(clean)))
                }
            }
        }
    }

    @JavascriptInterface
    fun shareJsonExport(filename: String, content: String) {
        activity.runOnUiThread {
            runCatching {
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "application/json"
                    putExtra(Intent.EXTRA_SUBJECT, filename)
                    putExtra(Intent.EXTRA_TEXT, content)
                }
                activity.startActivity(Intent.createChooser(intent, "导出偏好配置（已脱敏）"))
            }
        }
    }

    @JavascriptInterface
    fun saveStagedConfig(name: String, yaml: String, summary: String) {
        val obj = JSONObject()
            .put("name", name)
            .put("yaml", yaml)
            .put("summary", summary)
            .put("savedAt", System.currentTimeMillis())
        appPrefs.edit().putString("staged_config", obj.toString()).apply()
    }

    @JavascriptInterface
    fun getStagedConfigJson(): String {
        return appPrefs.getString("staged_config", "") ?: ""
    }

    @JavascriptInterface
    fun clearStagedConfig() {
        appPrefs.edit().remove("staged_config").apply()
    }

    @JavascriptInterface
    fun getAppVersionName(): String {
        return runCatching {
            @Suppress("DEPRECATION")
            val pkg = activity.packageManager.getPackageInfo(activity.packageName, 0)
            pkg.versionName?.takeIf { it.isNotBlank() } ?: "1.9.0"
        }.getOrDefault("1.9.0")
    }

    @JavascriptInterface
    fun getUpdateMirror(): String {
        return appPrefs.getString("update_mirror", "") ?: ""
    }

    @JavascriptInterface
    fun setUpdateMirror(mirror: String) {
        val validated = UpdateChecker.validateAndNormalizeMirror(mirror)
        if (validated.error == null) {
            appPrefs.edit().putString("update_mirror", validated.prefix).apply()
        }
    }
}
