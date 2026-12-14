# Keep ZXing Embedded Scanner Activities & Views
-keep class com.journeyapps.barcodescanner.** { *; }
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**

# Keep Kotlin Coroutines & Metadata
-keepclassmembers class kotlinx.coroutines.** { volatile <fields>; }

# Keep Android WebView / Activity entry points
-keep public class ing.yushu.f50pro.MainActivity { *; }
