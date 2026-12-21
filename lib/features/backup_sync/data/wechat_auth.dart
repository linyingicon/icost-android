// ============================================================================
// 【暂时停用 · 保留备查】微信一键 OAuth 登录服务
// 当前产品改为「手输微信号且提交后不可修改」，本文件不在 UI 层接入（import 已注释）。
// 日后若要启用一键登录：恢复 account_page.dart / store.dart / MainActivity.kt 中的注释代码，
// 并按文件底部说明配置微信开放平台 AppID / AppSecret / 包名 / 签名 / 云函数。
// ============================================================================
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// 微信一键登录 / 绑定服务（配置驱动）。
///
/// 真实微信 OAuth 的硬性前提（缺一不可，属于微信开放平台资质，代码无法绕过）：
///  1. 在微信开放平台创建「移动应用」拿到 AppID / AppSecret；
///  2. 在开放平台登记本 App 的包名(com.youshu.app)与正式签名证书 MD5；
///  3. App 内集成微信 SDK 处理授权回调；
///  4. 服务端用 code + AppSecret 换取 openid（Secret 绝不能放客户端）。
///
/// 本类把这些步骤抽象成清晰契约：
///  - [appId] 为空（默认）时 bind() 直接返回 NOT_CONFIGURED，UI 给出明确启用指引，绝不会假成功；
///  - 授权经 [authorize] 交给原生微信 SDK（可注入以便测试）；
///  - code 交云函数 [loginUrl] 换 openid 并绑定当前账号。
class WechatAuthException implements Exception {
  final String code;
  final String message;
  const WechatAuthException(this.code, this.message);
}

/// 原生微信授权返回的结果
class WechatCode {
  final String code;
  const WechatCode(this.code);
}

class WechatBind {
  final String openid;
  final String nickname;
  final String boundAt;

  const WechatBind({
    required this.openid,
    this.nickname = '',
    this.boundAt = '',
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
        'openid': openid,
        'nickname': nickname,
        'boundAt': boundAt,
      };

  factory WechatBind.fromMap(Map<dynamic, dynamic> m) => WechatBind(
        openid: '${m['openid'] ?? ''}',
        nickname: '${m['nickname'] ?? ''}',
        boundAt: '${m['boundAt'] ?? ''}',
      );
}

class WechatAuthResult {
  final bool ok;
  final String code;
  final String message;
  final WechatBind? bind;

  const WechatAuthResult(
    this.ok,
    this.code,
    this.message, {
    this.bind,
  });
}

const String kWechatLoginUrl =
    'https://screeching-frog-d5fl0rxy356a5c9f-1251244144.ap-shanghai.app.tcloudbase.com/api/wxlogin';

class WechatAuth {
  static const MethodChannel _channel = MethodChannel('com.youshu.app/wechat');

  final String appId;
  final String loginUrl;
  final http.Client _client;
  final Future<WechatCode> Function() _authorize;

  WechatAuth({
    required this.appId,
    http.Client? client,
    String? loginUrl,
    Future<WechatCode> Function()? authorize,
  })  : _client = client ?? http.Client(),
        loginUrl = loginUrl ?? kWechatLoginUrl,
        _authorize = authorize ?? _nativeAuthorize;

  void close() => _client.close();

  /// 是否已配置微信开放平台 AppID（未配置则一键登录不可用）
  bool get configured => appId.trim().isNotEmpty;

  static Future<WechatCode> _nativeAuthorize() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('login');
      if (r == null || (r['code'] ?? '').toString().isEmpty) {
        throw WechatAuthException('NO_CODE', '微信授权未返回授权码');
      }
      return WechatCode('${r['code']}');
    } on WechatAuthException {
      rethrow;
    } on PlatformException catch (e) {
      switch (e.code) {
        case 'NOT_CONFIGURED':
          throw const WechatAuthException('NOT_CONFIGURED', '尚未配置微信开放平台 AppID');
        case 'SDK_MISSING':
          throw const WechatAuthException('SDK_MISSING', '微信 SDK 未集成或授权回调未配置');
        case 'CANCELLED':
          throw const WechatAuthException('CANCELLED', '已取消微信授权');
        default:
          throw WechatAuthException(e.code, e.message ?? '微信授权失败');
      }
    } catch (e) {
      throw WechatAuthException('EXCEPTION', '微信授权失败：$e');
    }
  }

  /// 一键登录/绑定：拉起微信授权 → 云函数用 code 换 openid → 返回绑定信息。
  Future<WechatAuthResult> bind() async {
    if (!configured) {
      return const WechatAuthResult(
        false,
        'NOT_CONFIGURED',
        '微信登录需在开放平台创建应用并配置 AppID/签名后启用。',
      );
    }

    WechatCode code;
    try {
      code = await _authorize();
    } on WechatAuthException catch (e) {
      return WechatAuthResult(false, e.code, e.message);
    }

    try {
      final res = await _client
          .post(
            Uri.parse(loginUrl),
            headers: <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(<String, dynamic>{
              'appId': appId.trim(),
              'code': code.code,
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return WechatAuthResult(false, 'HTTP_${res.statusCode}',
            '微信登录服务暂时不可用（${res.statusCode}），稍后重试');
      }

      dynamic decoded;
      try {
        decoded = jsonDecode(utf8.decode(res.bodyBytes));
      } catch (_) {
        return const WechatAuthResult(false, 'BAD_RESPONSE', '微信登录服务返回异常');
      }
      if (decoded is! Map) {
        return const WechatAuthResult(false, 'BAD_RESPONSE', '微信登录服务返回异常');
      }

      final ok = decoded['ok'] == true;
      if (!ok) {
        return WechatAuthResult(
          false,
          '${decoded['code'] ?? 'FAILED'}',
          '${decoded['message'] ?? '微信登录失败'}',
        );
      }

      final w = decoded['wechat'] is Map
          ? decoded['wechat'] as Map
          : <dynamic, dynamic>{};
      return WechatAuthResult(
        true,
        'OK',
        '${decoded['message'] ?? '微信绑定成功'}',
        bind: WechatBind.fromMap(w),
      );
    } on TimeoutException {
      return const WechatAuthResult(false, 'TIMEOUT', '连接超时，换个网络或稍后重试');
    } catch (e) {
      return WechatAuthResult(false, 'EXCEPTION', '微信登录失败：$e');
    }
  }
}
