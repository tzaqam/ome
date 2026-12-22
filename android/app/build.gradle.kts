plugins {
    id("com.android.application")
}

android {
    namespace = "dev.ome.companion"
    compileSdk = 36

    defaultConfig {
        applicationId = "dev.ome.companion"
        minSdk = 31
        targetSdk = 36
        versionCode = 12
        versionName = "11"
    }

    // Development builds share this public key so they can update each other. Published builds must use the private
    // key from the environment (scripts/make-release-key.sh), and the release build fails without one.
    signingConfigs {
        getByName("debug") {
            storeFile = file("ome-debug.keystore")
            storePassword = "android"
            keyAlias = "omedebug"
            keyPassword = "android"
        }
        create("release") {
            System.getenv("OME_KEYSTORE")?.let { storeFile = file(it) }
            storePassword = System.getenv("OME_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("OME_KEY_ALIAS") ?: "ome"
            keyPassword = System.getenv("OME_KEY_PASSWORD") ?: System.getenv("OME_KEYSTORE_PASSWORD")
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}
