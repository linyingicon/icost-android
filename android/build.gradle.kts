allprojects {
    repositories {
        maven { url = uri("https://storage.flutter-io.cn/download.flutter.io") }
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        google()
        mavenCentral()
    }
}

// 将 Android 构建产物目录统一重定向到项目根 build/app 下。
// Flutter 工具从 <项目根>/build/app/outputs/flutter-apk 查找 APK；
// 若缺失此重定向，Gradle 会把 APK 输出到 android/app/build/...，
// 导致工具报 "failed to produce an .apk" 误报（APK 其实已生成）。
val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

val clean by tasks.registering(Delete::class) {
    delete(rootProject.layout.buildDirectory)
}
