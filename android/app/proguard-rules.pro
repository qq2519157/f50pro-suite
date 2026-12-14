# Keep JavaScript Bridge Annotations & Methods for Android WebView
-keepattributes JavascriptInterface
-keepclassmembers class ing.yushu.f50pro.F50NativeBridge {
    @android.webkit.JavascriptInterface <methods>;
}

# Keep Activity entry point
-keep public class ing.yushu.f50pro.MainActivity { *; }

# Keep ZXing Embedded Scanner Activities & Views
-keep class com.journeyapps.barcodescanner.** { *; }
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**
