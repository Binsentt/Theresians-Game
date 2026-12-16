plugins {
    id("com.android.library")
}

android {
    namespace = "com.theresiansquest.updater"
    compileSdk = 35

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("org.godotengine:godot:4.6.1.stable")
}

val godotAddonDir = rootProject.projectDir.resolve("../../addons/AndroidUpdateBridge/bin")

tasks.register<Copy>("copyDebugAARToGodot") {
    dependsOn("assembleDebug")
    from(layout.buildDirectory.dir("outputs/aar"))
    include("plugin-debug.aar")
    into(godotAddonDir.resolve("debug"))
    rename { "AndroidUpdateBridge-debug.aar" }
}

tasks.register<Copy>("copyReleaseAARToGodot") {
    dependsOn("assembleRelease")
    from(layout.buildDirectory.dir("outputs/aar"))
    include("plugin-release.aar")
    into(godotAddonDir.resolve("release"))
    rename { "AndroidUpdateBridge-release.aar" }
}

