import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// 发布签名：凭据不进仓库。android/keystore.properties（已 gitignore）存在时读取，
// 缺失则 release 回退 debug 签名并打印警告，避免把泄露的旧密钥再打进安装包。
// 文件格式见 android/keystore.properties.example。
val keystorePropsFile = rootProject.file("keystore.properties")
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) {
        FileInputStream(keystorePropsFile).use { load(it) }
    }
}
val hasReleaseKey = keystoreProps.getProperty("storeFile")?.isNotBlank() == true

android {
    namespace = "com.icost.icost_flutter"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications 依赖 java.time，需要 core library desugaring
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            // 只有 keystore.properties 配置齐全时才装配发布签名
            if (hasReleaseKey) {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    // 在 android 作用域内先解析好签名配置，buildTypes 里只做赋值，
    // 避免嵌套 DSL 里再去解析 signingConfigs / logger。
    val releaseSigning = if (hasReleaseKey) {
        signingConfigs.getByName("release")
    } else {
        project.logger.warn("⚠ 未配置 android/keystore.properties，release 使用 debug 签名，仅供本地验证，不可分发。")
        signingConfigs.getByName("debug")
    }

    defaultConfig {
        applicationId = "com.youshu.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // 缺发布密钥时绝不能再拿泄露的旧 key 签包：回退 debug 签名，
            // 并在构建日志里明确提示，避免误把 debug 签名的包发出去。
            signingConfig = releaseSigning
        }
    }

    // AGP 的 lintVital 在本环境会因 JavaDocParser 兼容性崩溃（与业务代码无关），
    // release 构建关闭 lint 检查，避免阻断 APK 产物。
    lint {
        checkReleaseBuilds = false
        abortOnError = false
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // styles.xml 的 LaunchTheme/NormalTheme 以 Theme.AppCompat 为 parent
    // （FlutterFragmentActivity / local_auth 生物识别要求），
    // 但没有其它依赖传递引入 appcompat，AAPT 链接阶段会报资源找不到。
    implementation("androidx.appcompat:appcompat:1.7.0")
}
