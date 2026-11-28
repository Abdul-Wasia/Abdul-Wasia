plugins {
    id("com.android.application")
}

android {
    namespace = "com.schoolsync.app"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.schoolsync.app"
        minSdk = 24
        targetSdk = 36
        versionCode = 3
        versionName = "3.0-wifi-lite"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }

    dependencies {
        implementation("androidx.activity:activity:1.13.0")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
