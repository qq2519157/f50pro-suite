plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "ing.yushu.f50pro"
    compileSdk = 35

    defaultConfig {
        applicationId = "ing.yushu.f50pro"
        minSdk = 29
        targetSdk = 35
        versionCode = 170
        versionName = "1.7.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

// Keep bundled 3D web console in sync with ../web/www whenever building inside the monorepo
val syncWebConsoleAssets by tasks.registering(Copy::class) {
    val webSourceDir = rootProject.file("../web/www")
    onlyIf { webSourceDir.exists() && webSourceDir.resolve("index.html").exists() }
    from(webSourceDir) {
        include("index.html", "icon.svg", "manifest.json", "apple-touch-icon.png")
    }
    into(layout.projectDirectory.dir("src/main/assets/web"))
}

tasks.named("preBuild") {
    dependsOn(syncWebConsoleAssets)
}

dependencies {
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    implementation("com.google.zxing:core:3.5.3")
}
