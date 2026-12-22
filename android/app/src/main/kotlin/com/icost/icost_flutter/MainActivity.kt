package com.icost.icost_flutter

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    // 通道名必须与 Dart 侧一致（Dart 用 applicationId 前缀 com.youshu.app）：
    // 不匹配会导致应用内更新与图片分享调用不到原生、静默失败。
    private val channel = "com.youshu.app/app_update"
    private val shareChannel = "com.youshu.app/share"
    private val secureKeyChannel = "com.youshu.app/secure_key"
    private val filePickChannel = "com.youshu.app/file_pick"
    // v1.5.22 桌面小组件通道：updateWidget / consumeInitialAction / 回调 widgetAction
    private val widgetChannelName = "com.youshu.app/widget"
    private val secureKeyAlias = "icost_data_key_wrap_v1"
    private var pendingFilePick: MethodChannel.Result? = null
    private var widgetChannel: MethodChannel? = null
    private var widgetBridgeReady: Boolean = false
    private var pendingWidgetAction: String? = null
    private val filePickerLauncher =
        registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val pending = pendingFilePick
            pendingFilePick = null
            if (pending == null) return@registerForActivityResult
            if (uri == null) {
                pending.success(null)
                return@registerForActivityResult
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                when {
                    bytes == null -> pending.error("READ_FAILED", "无法读取所选文件", null)
                    bytes.size > 15 * 1024 * 1024 -> pending.error("TOO_LARGE", "文件过大（最大 15MB）", null)
                    else -> pending.success(bytes)
                }
            } catch (e: Exception) {
                pending.error("READ_FAILED", e.message ?: "读取文件失败", null)
            }
        }
    // 微信一键登录暂时停用，改为手输微信号，相关原生通道代码保留备查：
    // private val wechatChannel = "com.youshu.app/wechat"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result -> handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannel)
            .setMethodCallHandler { call, result -> handleShare(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, secureKeyChannel)
            .setMethodCallHandler { call, result -> handleSecureKey(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, filePickChannel)
            .setMethodCallHandler { call, result -> handleFilePick(call, result) }
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannelName).also {
            it.setMethodCallHandler { call, result -> handleWidget(call, result) }
        }
        // 微信授权通道（暂时停用）：
        // MethodChannel(flutterEngine.dartExecutor.binaryMessenger, wechatChannel)
        //     .setMethodCallHandler { call, result -> handleWechat(call, result) }
    }


    /**
     * 微信授权通道（暂时停用，保留备查）。
     * 接入真实一键登录时：读取 AndroidManifest 中的微信 AppID，
     * 集成微信 SDK 的 IWXAPI 发起授权，并在 WXEntryActivity 回调里拿到 code 后 result.success(mapOf("code" to code))。
     */
    // private fun handleWechat(call: MethodCall, result: MethodChannel.Result) {
    //     when (call.method) {
    //         "login" -> result.error("SDK_MISSING", "微信 SDK 未集成或应用签名未登记", null)
    //         else -> result.notImplemented()
    //     }
    // }

    /**
     * Android Keystore 密钥封装通道：
     * 数据密钥不直接明文落盘，而是用 Keystore 中不可导出的 AES-256 密钥
     * 以 AES/GCM/NoPadding 封装后写入文件（格式：base64(ivLen(1) + iv + ciphertext+tag)）。
     * Keystore 别名在应用更新后保留、卸载/清除数据后随应用数据一并销毁。
     */
    private fun handleSecureKey(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "isAvailable" -> result.success(true)
                "wrap" -> {
                    val keyB64 = call.argument<String>("key")
                    if (keyB64.isNullOrEmpty()) {
                        result.error("BAD_KEY", "密钥为空", null)
                        return
                    }
                    val raw = Base64.decode(keyB64, Base64.NO_WRAP)
                    val key = loadOrCreateWrapKey()
                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.ENCRYPT_MODE, key)
                    val iv = cipher.iv
                    val enc = cipher.doFinal(raw)
                    val out = ByteArray(1 + iv.size + enc.size)
                    out[0] = iv.size.toByte()
                    System.arraycopy(iv, 0, out, 1, iv.size)
                    System.arraycopy(enc, 0, out, 1 + iv.size, enc.size)
                    result.success(Base64.encodeToString(out, Base64.NO_WRAP))
                }
                "unwrap" -> {
                    val wrapped = call.argument<String>("wrapped")
                    if (wrapped.isNullOrEmpty()) {
                        result.error("BAD_WRAPPED", "封装密文为空", null)
                        return
                    }
                    val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                    val entry = ks.getEntry(secureKeyAlias, null) as? KeyStore.SecretKeyEntry
                    if (entry == null) {
                        result.error("NO_KEY", "Keystore 封装密钥不存在", null)
                        return
                    }
                    val all = Base64.decode(wrapped, Base64.NO_WRAP)
                    if (all.size < 2) {
                        result.error("BAD_WRAPPED", "封装密文长度非法", null)
                        return
                    }
                    val ivLen = all[0].toInt() and 0xFF
                    if (ivLen < 12 || all.size <= 1 + ivLen) {
                        result.error("BAD_WRAPPED", "封装密文格式非法", null)
                        return
                    }
                    val iv = all.copyOfRange(1, 1 + ivLen)
                    val body = all.copyOfRange(1 + ivLen, all.size)
                    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                    cipher.init(Cipher.DECRYPT_MODE, entry.secretKey, GCMParameterSpec(128, iv))
                    val raw = cipher.doFinal(body)
                    result.success(Base64.encodeToString(raw, Base64.NO_WRAP))
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("KEYSTORE_ERROR", e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun loadOrCreateWrapKey(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getEntry(secureKeyAlias, null) as? KeyStore.SecretKeyEntry)?.let {
            return it.secretKey
        }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(
                secureKeyAlias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return gen.generateKey()
    }

    /**
     * v1.5.22 桌面小组件 / 快捷方式回调：
     * App 已在运行时点击小组件按钮或长按图标快捷方式，系统走 onNewIntent，
     * 这里把动作（quick_expense / quick_income / finance_center）转交给 Dart。
     * Dart 尚未初始化完成时先暂存，由 consumeInitialAction 取走。
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(YoushuWidgetProvider.EXTRA_ACTION) ?: return
        intent.removeExtra(YoushuWidgetProvider.EXTRA_ACTION)
        dispatchWidgetAction(action)
    }

    private fun dispatchWidgetAction(action: String) {
        val ch = widgetChannel
        if (ch != null && widgetBridgeReady) {
            ch.invokeMethod("widgetAction", action, object : MethodChannel.Result {
                override fun success(result: Any?) {}
                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {}
                override fun notImplemented() {}
            })
        } else {
            pendingWidgetAction = action
        }
    }

    /** Dart 侧 HomeWidgetBridge 通道：写入小组件快照并刷新、消费启动时的挂起动作。 */
    private fun handleWidget(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "updateWidget" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args != null) {
                        YoushuWidgetProvider.save(applicationContext, args)
                        YoushuWidgetProvider.updateAll(applicationContext)
                    }
                    result.success(true)
                }
                "consumeInitialAction" -> {
                    widgetBridgeReady = true
                    val fromIntent = intent?.getStringExtra(YoushuWidgetProvider.EXTRA_ACTION)
                    if (fromIntent != null) {
                        intent.removeExtra(YoushuWidgetProvider.EXTRA_ACTION)
                    }
                    val action = pendingWidgetAction ?: fromIntent
                    pendingWidgetAction = null
                    result.success(action)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("WIDGET_ERROR", e.message ?: e.javaClass.simpleName, null)
        }
    }

    /**
     * 分享图片：Dart 侧先把 PNG 写到 cacheDir，这里通过 FileProvider 授权给
     * 系统分享面板，微信 / 相册 / 云盘等都能直接接收。
     */
    private fun handleShare(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "shareImage") {
            result.notImplemented()
            return
        }
        val path = call.argument<String>("path")
        val text = call.argument<String>("text")
        if (path.isNullOrEmpty()) {
            result.error("NO_PATH", "图片路径为空", null)
            return
        }
        try {
            val file = File(path)
            if (!file.exists()) {
                result.error("NO_FILE", "图片不存在", null)
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (!text.isNullOrEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, "分享月度报告")
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(chooser)
            result.success(true)
        } catch (e: Exception) {
            result.error("SHARE_ERROR", e.message, null)
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getBaseApkPath" -> {
                // 返回本机已安装 APK 路径，作为增量更新的差分基准。
                // sourceDir 指向 /data/app/.../base.apk，文件本身可读。
                try {
                    val path = applicationInfo.sourceDir
                    if (path.isNotEmpty() && File(path).exists()) {
                        result.success(path)
                    } else {
                        result.error("NO_BASE_APK", "基准安装包不存在", null)
                    }
                } catch (e: Exception) {
                    result.error("BASE_APK_ERROR", e.message, null)
                }
            }
            "getAppVersion" -> {
                try {
                    val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        packageManager.getPackageInfo(
                            packageName,
                            PackageManager.PackageInfoFlags.of(0L)
                        )
                    } else {
                        @Suppress("DEPRECATION")
                        packageManager.getPackageInfo(packageName, 0)
                    }
                    val map = HashMap<String, Any>()
                    map["code"] = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        pi.longVersionCode.toInt()
                    } else {
                        @Suppress("DEPRECATION")
                        pi.versionCode
                    }
                    map["name"] = pi.versionName ?: ""
                    result.success(map)
                } catch (e: Exception) {
                    result.error("VERSION_ERROR", e.message, null)
                }
            }
            "canInstall" -> {
                result.success(packageManager.canRequestPackageInstalls())
            }
            "openInstallSettings" -> {
                try {
                    val uri = Uri.parse("package:$packageName")
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, uri)
                    } else {
                        Intent(Settings.ACTION_SECURITY_SETTINGS)
                    }
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SETTINGS_ERROR", e.message, null)
                }
            }
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty()) {
                    result.error("NO_PATH", "路径为空", null)
                    return
                }
                try {
                    val file = File(path)
                    if (!file.exists()) {
                        result.error("NO_FILE", "安装包不存在", null)
                        return
                    }
                    // 兜底：若文件不在 FileProvider 已配置目录内（如旧版本下载到
                    // app_flutter 目录），复制到 cacheDir 再授权，避免
                    // "Failed to find configured root that contains ..."。
                    var apkFile = file
                    try {
                        FileProvider.getUriForFile(this, "$packageName.fileprovider", apkFile)
                    } catch (e: IllegalArgumentException) {
                        val cached = File(cacheDir, "icost-update.apk")
                        file.inputStream().use { input ->
                            cached.outputStream().use { output -> input.copyTo(output) }
                        }
                        apkFile = cached
                    }
                    val uri: Uri = FileProvider.getUriForFile(
                        this,
                        "$packageName.fileprovider",
                        apkFile
                    )
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    if (intent.resolveActivity(packageManager) != null) {
                        startActivity(intent)
                        result.success(true)
                        // 安装器已经独立启动，这里主动结束旧进程与任务栈：
                        // 1) 装完后系统不会残留旧版本进程/后台任务；
                        // 2) 用户从安装器点「打开」或从桌面重进，一定是新版本代码。
                        // 延时 1.2 秒，确保安装器界面先起来再杀进程。
                        Handler(Looper.getMainLooper()).postDelayed({
                            finishAffinity()
                            android.os.Process.killProcess(android.os.Process.myPid())
                        }, 1200)
                    } else {
                        result.error("NO_INSTALLER", "没有可用的安装程序", null)
                    }
                } catch (e: Exception) {
                    result.error("INSTALL_ERROR", e.message, null)
                }
            }
            "restartApp" -> {
                // 安装完新版本后，旧进程里跑的仍是旧代码：先延时拉起 App 再结束进程，
                // 让用户直接进入新版本，不必手动杀掉后台。
                try {
                    val launch = packageManager.getLaunchIntentForPackage(packageName)
                    if (launch == null) {
                        result.error("NO_LAUNCH", "找不到启动入口", null)
                        return
                    }
                    launch.addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                    )
                    val pending = android.app.PendingIntent.getActivity(
                        this,
                        0,
                        launch,
                        android.app.PendingIntent.FLAG_CANCEL_CURRENT or
                            android.app.PendingIntent.FLAG_IMMUTABLE
                    )
                    val am = getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
                    am.set(android.app.AlarmManager.RTC, System.currentTimeMillis() + 200, pending)
                    result.success(true)
                    finishAffinity()
                    android.os.Process.killProcess(android.os.Process.myPid())
                } catch (e: Exception) {
                    result.error("RESTART_ERROR", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
    /** Excel 文件选择：系统文档选择器读取 .xlsx 字节返回给 Dart 解析。 */
    private fun handleFilePick(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "pickXlsx") {
            result.notImplemented()
            return
        }
        if (pendingFilePick != null) {
            result.error("BUSY", "正在选择文件，请稍候", null)
            return
        }
        pendingFilePick = result
        try {
            filePickerLauncher.launch(
                arrayOf(
                    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                    "application/vnd.ms-excel",
                    "application/octet-stream"
                )
            )
        } catch (e: Exception) {
            pendingFilePick = null
            result.error("PICK_FAILED", e.message ?: "无法打开文件选择器", null)
        }
    }

}
