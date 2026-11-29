
// flutter_inappwebview_android still references proguard-android.txt, which AGP 9
// removed. Rewrite that line in the pub-cache copy before the project is evaluated.
run {
    val caches = mutableListOf<java.io.File>()
    System.getenv("PUB_CACHE")?.let { caches += java.io.File(it, "hosted/pub.dev") }
    caches += java.io.File(System.getProperty("user.home"), ".pub-cache/hosted/pub.dev")
    caches.filter { it.isDirectory }.forEach { cache ->
        cache.listFiles()?.filter { it.name.startsWith("flutter_inappwebview_android-") }?.forEach { dir ->
            val gradle = java.io.File(dir, "android/build.gradle")
            if (gradle.isFile) {
                val text = gradle.readText()
                if (text.contains("proguard-android.txt")) {
                    gradle.writeText(text.replace("proguard-android.txt", "proguard-android-optimize.txt"))
                }
            }
        }
    }
}

pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")
