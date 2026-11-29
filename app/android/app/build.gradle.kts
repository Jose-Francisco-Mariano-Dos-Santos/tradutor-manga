plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.tradutormanga.tradutor_manga"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.tradutormanga.tradutor_manga"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(flutter.minSdkVersion, 24) // ML Kit e OpenCV
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["nomeApp"] = "Tradutor de Mangá"
    }

    // As bibliotecas nativas do ML Kit e de plugins vêm prontas para todas as
    // arquiteturas; o APK leva só as pedidas no build (--target-platform).
    // Sem pedido (ex.: flutter build apk): só celulares ARM.
    packaging {
        val abiDe = mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
        val pedidas = (project.findProperty("target-platform") as String?)
            ?.split(",")?.mapNotNull { abiDe[it.trim()] }?.takeIf { it.isNotEmpty() }
            ?: listOf("armeabi-v7a", "arm64-v8a")
        jniLibs {
            for (abi in listOf("armeabi-v7a", "arm64-v8a", "x86_64", "x86") - pedidas.toSet()) {
                excludes += "lib/$abi/**"
            }
        }
    }

    buildTypes {
        release {
            // TODO: chave de assinatura própria antes de publicar (hoje: chave de debug).
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
        // profile = release com ferramentas de medição: também passa pelo R8,
        // para o teste de integração (flutter drive --profile) pegar classe
        // removida pelo encolhimento, como aconteceu com o ML Kit.
        getByName("profile") {
            // app de teste separado: os testes automáticos instalam e desinstalam
            // este, sem tocar nos capítulos do app normal no mesmo celular
            applicationIdSuffix = ".teste"
            manifestPlaceholders["nomeApp"] = "Tradutor (teste)"
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // modelos de OCR no aparelho para as escritas asiáticas (o latino já vem no plugin)
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    // tema AppCompat (exigido pelo local_auth no Android 7-8)
    implementation("androidx.appcompat:appcompat:1.7.0")
}
