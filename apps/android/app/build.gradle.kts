import java.security.MessageDigest
import java.util.zip.ZipInputStream
import java.net.URI
plugins {
    id("com.android.application") version "8.9.2"
    id("org.jetbrains.kotlin.android") version "2.1.20"
}
android {
    namespace = "app.withlogos.reader"
    compileSdk = 36
    testOptions.unitTests.isIncludeAndroidResources = true
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures.buildConfig = true
    val uploadStore = providers.environmentVariable("LOGOS_UPLOAD_STORE").orNull
    if (uploadStore != null) {
        signingConfigs.create("upload") {
            storeFile = file(uploadStore)
            storePassword = providers.environmentVariable("LOGOS_UPLOAD_STORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("LOGOS_UPLOAD_ALIAS").get()
            keyPassword = providers.environmentVariable("LOGOS_UPLOAD_KEY_PASSWORD").get()
        }
    }
    buildTypes {
        getByName("release") {
            if (uploadStore != null) signingConfig = signingConfigs.getByName("upload")
        }
        getByName("debug") {
            if (providers.gradleProperty("localApi").orNull == "true") {
                applicationIdSuffix = ".local"
                buildConfigField("String", "API_ORIGIN", "\"http://127.0.0.1:3901\"")
            }
        }
    }
    defaultConfig {
        buildConfigField("String", "API_ORIGIN", "\"https://app.withlogos.app\"")
        applicationId = "app.withlogos.mobile"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.14.1")
}

// Embed the same licensed Satoshi face as iOS. Keep the standalone font out of source control.
val fontAssets = layout.buildDirectory.dir("generated/fontAssets")
val embedSatoshi by tasks.registering {
    val target = fontAssets.map { it.file("Satoshi-Regular.otf") }
    outputs.file(target)
    doLast {
        val url = URI("https://api.fontshare.com/v2/fonts/download/satoshi").toURL()
        val conn = url.openConnection().apply { connectTimeout = 15000; readTimeout = 60000 }
        val bytes = ZipInputStream(conn.getInputStream()).use { zip ->
            requireNotNull(generateSequence { zip.nextEntry }.firstOrNull { it.name == "Satoshi_Complete/Fonts/OTF/Satoshi-Regular.otf" })
            zip.readBytes()
        }
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        check(digest == "711c6243cdc5431f9cc966e4de18bfb940365bad81acffd1e7948dbe3f254386") { "Unexpected Satoshi font version" }
        target.get().asFile.apply { parentFile.mkdirs(); writeBytes(bytes) }
    }
}
android.sourceSets.getByName("main").assets.srcDir(fontAssets)
tasks.named("preBuild") { dependsOn(embedSatoshi) }
