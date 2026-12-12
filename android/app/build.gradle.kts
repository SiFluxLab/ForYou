import java.security.KeyStore
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing is entirely environment driven so CI never stores a keystore
// in the repository: FORYOU_KEYSTORE_FILE / _PASSWORD / KEY_ALIAS / KEY_PASSWORD.
val localTestSigning = providers.environmentVariable("FORYOU_LOCAL_TEST_SIGNING").orNull == "true"
val signingEnvironment = mapOf(
    "storeFile" to providers.environmentVariable("FORYOU_KEYSTORE_FILE").orNull,
    "storePassword" to providers.environmentVariable("FORYOU_KEYSTORE_PASSWORD").orNull,
    "keyAlias" to providers.environmentVariable("FORYOU_KEY_ALIAS").orNull,
    "keyPassword" to providers.environmentVariable("FORYOU_KEY_PASSWORD").orNull,
)
val signingProperties = rootProject.file("key.properties")
val signingValues = when {
    localTestSigning -> null
    signingEnvironment.values.any { it != null } -> signingEnvironment
    signingProperties.isFile -> Properties().apply {
        signingProperties.inputStream().use { load(it) }
    }.let { properties -> signingEnvironment.keys.associateWith(properties::getProperty) }
    else -> null
}
require(signingValues == null || signingValues.values.none { it.isNullOrBlank() }) {
    "Set all four ForYou release signing values in the environment or android/key.properties."
}
val compactApk = providers.environmentVariable("FORYOU_COMPACT_APK")
    .orElse(providers.gradleProperty("foryouCompactApk"))
    .map { it == "true" }
    .orElse(false)

android {
    namespace = "com.foryou.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.foryou.app"
        manifestPlaceholders["foryouAppLabel"] = "ForYou"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val releaseSigning = signingValues?.let { values ->
        val keystoreFile = rootProject.file(values.getValue("storeFile")!!)
        val alias = values.getValue("keyAlias")!!
        if (!keystoreFile.isFile) {
            throw GradleException("ForYou keystore not found: ${keystoreFile.absolutePath}")
        }
        val password = values.getValue("storePassword")!!.toCharArray()
        try {
            val keystore = KeyStore.getInstance(keystoreFile, password)
            require(keystore.isKeyEntry(alias)) { "The ForYou signing alias must contain a private key." }
            requireNotNull(keystore.getCertificate(alias)) { "The ForYou signing certificate is missing." }
        } finally {
            password.fill('\u0000')
        }
        signingConfigs.create("foryouRelease") {
            storeFile = keystoreFile
            storePassword = values.getValue("storePassword")
            keyAlias = alias
            keyPassword = values.getValue("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = releaseSigning ?: if (localTestSigning) {
                signingConfigs.getByName("debug")
            } else {
                null
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    packaging {
        jniLibs {
            // Compact direct-download APKs extract libraries during install.
            // The default keeps page-aligned libraries for in-place loading.
            useLegacyPackaging = compactApk.get()
        }
        resources {
            excludes += setOf(
                "/META-INF/{AL2.0,LGPL2.1}",
                "/META-INF/*.kotlin_module",
                "/kotlin/**",
                "/DebugProbesKt.bin",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.work:work-runtime:2.9.1")
}

flutter {
    source = "../.."
}
