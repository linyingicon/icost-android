import 'dart:async';

import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/core/network/network_client.dart';
import 'package:youshu_app/core/network/network_status.dart';
import 'package:youshu_app/core/sync/conflict_resolver.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/datasources/webdav.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 云开发 / WebDAV 同步控制器（P1-01，从 AppController 拆出）。
///
/// 涵盖：自动同步开关与定时调度、WebDAV 自动备份槽位、云端双向同步、
/// 「新胜旧」版本比较与冲突检测、退出登录前上传。
/// 所有同步只通过 [ControllerHost] 的受控出口读写状态与落盘，
/// 不在内部直接操作持久化实现。
class SyncController {
  SyncController(this._host);

  final ControllerHost _host;

  Timer? _autoSyncTimer;
  Timer? _timedSyncTimer;
  String? _lastTimedSyncDay;
  bool _autoSyncing = false;
  DateTime? _lastAutoSyncAt;
  bool _webdavSyncing = false;
  DateTime? _lastWebdavAutoAt;

  /// P2 F5：同步进度（阶段文案 + 0~1 进度）与失败退避重试。
  String _progressStage = '';
  double _progress = 0;
  int _retryAttempt = 0;
  Timer? _retryTimer;
  DateTime? _nextRetryAt;

  /// 退避重试间隔：30 秒 → 2 分钟 → 10 分钟，最多 3 次。
  static const List<Duration> retryDelays = <Duration>[
    Duration(seconds: 30),
    Duration(minutes: 2),
    Duration(minutes: 10),
  ];

  /// 第 [attempt] 次（从 0 开始）失败后的等待时间。
  static Duration retryDelayFor(int attempt) {
    if (attempt < 0) return retryDelays.first;
    if (attempt >= retryDelays.length) return retryDelays.last;
    return retryDelays[attempt];
  }

  bool get syncInProgress => _autoSyncing || _webdavSyncing;
  double get syncProgress => _progress;
  String get syncStage => _progressStage;
  bool get retryScheduled => _retryTimer?.isActive == true;
  int get retryAttemptCount => _retryAttempt;
  DateTime? get nextRetryAt => _nextRetryAt;

  /// P2 F4：待处理的同步冲突（云端与本机都有对方不知道的改动）。
  String? _conflictRemoteText;
  String? _conflictChannel;
  int _conflictLocalRecords = 0;
  int _conflictRemoteRecords = 0;
  String _conflictLocalUpdatedAt = '';
  String _conflictRemoteUpdatedAt = '';

  bool get hasPendingSyncConflict => _conflictRemoteText != null;

  Map<String, dynamic>? get pendingSyncConflict {
    if (_conflictRemoteText == null) return null;
    return <String, dynamic>{
      'channel': _conflictChannel ?? 'cloud',
      'localRecords': _conflictLocalRecords,
      'remoteRecords': _conflictRemoteRecords,
      'localUpdatedAt': _conflictLocalUpdatedAt,
      'remoteUpdatedAt': _conflictRemoteUpdatedAt,
    };
  }

  void _setProgress(String stage, double value) {
    _progressStage = stage;
    _progress = value < 0 ? 0 : (value > 1 ? 1 : value);
    _notify();
  }

  void _reportRetry(String channel, String reason) {
    if (_retryAttempt >= retryDelays.length) {
      _retryTimer?.cancel();
      _retryTimer = null;
      _nextRetryAt = null;
      _recordLog(channel, '$reason（已重试 ${retryDelays.length} 次仍未成功，请稍后手动同步）', null);
      _notify();
      return;
    }
    final delay = retryDelayFor(_retryAttempt);
    final attempt = _retryAttempt + 1;
    _retryAttempt = attempt;
    _retryTimer?.cancel();
    _nextRetryAt = DateTime.now().add(delay);
    final wait = delay.inSeconds < 60
        ? '${delay.inSeconds} 秒'
        : '${delay.inMinutes} 分钟';
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      _nextRetryAt = null;
      if (_host.store == null) return;
      if (channel == 'webdav') {
        unawaited(webdavAutoSyncNow(force: true, isRetry: true));
      } else {
        unawaited(autoSyncNow(force: true, isRetry: true));
      }
    });
    _recordLog(channel, '$reason，将在 $wait 后自动重试（第 $attempt/${retryDelays.length} 次）', null);
    _notify();
  }

  void _clearRetry({bool resetAttempt = false}) {
    _retryTimer?.cancel();
    _retryTimer = null;
    _nextRetryAt = null;
    if (resetAttempt) _retryAttempt = 0;
  }

  void _clearPendingConflict() {
    _conflictRemoteText = null;
    _conflictChannel = null;
    _conflictLocalRecords = 0;
    _conflictRemoteRecords = 0;
    _conflictLocalUpdatedAt = '';
    _conflictRemoteUpdatedAt = '';
    lastSyncConflict = false;
  }

  /// 最近一次同步请求推断出的网络状态（诊断用）。
  NetworkStatus _networkStatus = NetworkStatus.unknown;
  NetworkStatus get networkStatus => _networkStatus;

  /// 同步日志（P0-07）：仅保留最近 50 条，避免长期运行占用内存。
  final List<({DateTime at, String channel, String message})> _syncLogs = [];
  List<({DateTime at, String channel, String message})> get recentSyncLogs =>
      List.unmodifiable(_syncLogs);

  void _recordLog(String channel, String message, List<String>? log) {
    log?.add(message);
    _syncLogs.add((at: DateTime.now(), channel: channel, message: message));
    if (_syncLogs.length > 50) _syncLogs.removeAt(0);
  }

  /// 上一次 [applyRemoteIfNewer] 是否因「两边都有对方不知道的改动」而放弃覆盖。
  bool lastSyncConflict = false;

  /// 远端备份存在但无法解密 / 解析（密码不一致、密文损坏）。
  /// 此时绝不能把「读不出来」当成「远端没有更新」而上传覆盖云端可用备份。
  bool lastRemoteUnreadable = false;

  IcostState? get _state => _host.state;
  Store? get _store => _host.store;

  void _notify() => _host.notify();

  void _saveNow(IcostState st) => _host.saveNow(st);

  void _commit() => _host.commit();

  /// 释放定时器（AppController.dispose 调用）。
  void dispose() {
    _autoSyncTimer?.cancel();
    _timedSyncTimer?.cancel();
    _retryTimer?.cancel();
    _autoSyncTimer = null;
    _timedSyncTimer = null;
    _retryTimer = null;
  }

  /// 是否已在账号中心登录云开发。
  bool get cloudLoggedIn => _store?.cloudbaseMap()['loggedIn'] == true;

  /// 自动同步开关：需登录且已配置云开发环境。
  bool get autoSyncEnabled {
    // CloudBase 暂时停用：不自动上传、不自动拉取、不做定时同步
    if (!kCloudBaseEnabled) return false;
    final m = _store?.cloudbaseMap();
    if (m == null || m['loggedIn'] != true || m['autoSync'] != true) {
      return false;
    }
    return '${m['env'] ?? ''}'.trim().isNotEmpty;
  }

  /// WebDAV 自动同步开关：需配置服务器地址、账号、密码才真正启用。
  bool get webdavAutoSyncEnabled {
    final m = _store?.webdavMap();
    if (m == null || m['autoSync'] != true) return false;
    final configured = '${m['url'] ?? ''}'.trim().isNotEmpty &&
        '${m['user'] ?? ''}'.trim().isNotEmpty &&
        '${m['pass'] ?? ''}'.isNotEmpty;
    if (!configured) return false;
    // 非 HTTPS 的公众地址不自动同步，避免明文上传凭据与备份。
    return WebDavConfig.fromMap(m).securityError == null;
  }

  /// 首次手动上传成功后调用：自动拉起 WebDAV 自动同步。
  bool enableWebdavAutoSyncOnFirstUpload() {
    final st = _store;
    if (st == null) return false;
    if (st.webdavMap()['autoSync'] != null) return false;
    st.setWebDav({'autoSync': true});
    _commit();
    rescheduleAutoSync();
    return true;
  }

  /// 定时同步时间（HH:mm），默认每天 02:00。
  String get autoSyncTime {
    final v = '${_store?.cloudbaseMap()['autoSyncTime'] ?? ''}'.trim();
    final m = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch(v);
    if (m == null) return '02:00';
    return '${m.group(1)!.padLeft(2, '0')}:${m.group(2)}';
  }

  /// 每分钟检查一次是否到达设定时间，到点当天只触发一次。
  void ensureTimedSyncTimer() {
    _timedSyncTimer?.cancel();
    _timedSyncTimer = null;
    if (!autoSyncEnabled) return;
    final parts = autoSyncTime.split(':');
    final hour = int.parse(parts[0]);
    final minute = int.parse(parts[1]);
    _timedSyncTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!autoSyncEnabled) return;
      final now = DateTime.now();
      if (now.hour != hour || now.minute != minute) return;
      final day = '${now.year}-${now.month}-${now.day}';
      if (_lastTimedSyncDay == day) return;
      _lastTimedSyncDay = day;
      unawaited(autoSyncNow(force: true));
    });
  }

  /// 开关或时间变化后重建定时器（由云同步页调用）。
  void rescheduleAutoSync() => ensureTimedSyncTimer();

  /// 写盘合并后延迟上传，连续记账只会同步最后一次。
  void scheduleAutoSync() {
    if (!autoSyncEnabled && !webdavAutoSyncEnabled) return;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 45), () {
      unawaited(_autoSyncBoth());
    });
  }

  /// 防抖到点后同时触发两条已开启的自动同步通道。
  Future<void> _autoSyncBoth() async {
    if (autoSyncEnabled) await autoSyncNow();
    if (webdavAutoSyncEnabled) await webdavAutoSyncNow();
  }

  void _touchWebdavAutoAt() {
    _lastWebdavAutoAt = DateTime.now();
    final n = _lastWebdavAutoAt!;
    String p(int v) => v.toString().padLeft(2, '0');
    final stamp = '${n.year}-${p(n.month)}-${p(n.day)} '
        '${p(n.hour)}:${p(n.minute)}';
    // 同时更新 lastAt：冲突检测依赖「上次同步成功时间」，只写 lastAutoAt
    // 会让自动同步过的设备一直用旧时间判断，导致误判冲突或漏判冲突。
    _store?.setWebDav({'lastAutoAt': stamp, 'lastAt': stamp});
    _notify();
    try {
      _saveNow(_state!);
    } catch (e) {
      AppLogger.warn('记录 WebDAV 自动同步时间落盘失败', scope: 'sync', error: e);
    }
  }

  /// WebDAV 自动同步：先按服务器时间拉取最新一份备份，再按数据版本决定是否上传。
  Future<void> webdavAutoSyncNow(
      {bool force = false, List<String>? log, bool isRetry = false}) async {
    if (!webdavAutoSyncEnabled || _webdavSyncing) return;
    final last = _lastWebdavAutoAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30)) {
      return;
    }
    final st = _store;
    if (st == null) return;
    final cfg = WebDavConfig.fromMap(st.webdavMap());
    _webdavSyncing = true;
    _clearRetry();
    _setProgress('正在连接 WebDAV…', 0.1);
    try {
      final insecure = cfg.securityError;
      if (insecure != null) {
        _recordLog('webdav', insecure, log);
        return;
      }
      final client = WebDavClient(cfg);
      // 双向同步：先拉取云端最新一份（手动槽或 3 份自动槽中按服务器时间最新），
      // 再按数据版本"新胜旧"决定是否覆盖本机；本机更新才写入自动槽。
      String? remoteText;
      final got = await client
          .downloadNewest()
          .timeout(NetworkClientConfig.defaultTimeout);
      if (got.ok && got.body != null && got.body!.isNotEmpty) {
        remoteText = got.body;
      }
      _setProgress('已下载云端备份，解析中…', 0.5);
      final backupPass = _host.store?.backupPassword() ?? '';
      final remote = remoteText == null
          ? null
          : await Exporter.decodeAsync(remoteText, password: backupPass);
      final localV = _state?.syncUpdatedAt ?? '';
      final remoteV = remote?.syncUpdatedAt ?? '';
      if (remoteV.isNotEmpty && localV == remoteV) {
        // 云端最新一份与本机完全相同：不再重复上传，避免把 3 份备份轮换成同一份。
        _recordLog('webdav', 'WebDAV 已是最新，无需重复备份', log);
        _clearRetry(resetAttempt: true);
        _touchWebdavAutoAt();
        return;
      }
      final pulled = await applyRemoteIfNewer(remoteText, channel: 'webdav');
      if (!pulled) {
        if (lastRemoteUnreadable) {
          _recordLog('webdav', '云端备份无法解密（备份密码不一致或文件损坏），已跳过本次上传以免覆盖云端数据。', log);
          return;
        }
        if (lastSyncConflict || hasPendingSyncConflict) {
          _recordLog('webdav', '云端与本机都有改动，已跳过本次同步，请到同步页手动选择保留哪侧。', log);
          return;
        }
        _setProgress('正在上传本机数据…', 0.75);
        final known = <int, DateTime>{};
        final rawSlots = st.webdavMap()['autoSlots'];
        if (rawSlots is Map) {
          for (final entry in rawSlots.entries) {
            final slot = int.tryParse('${entry.key}');
            final at = DateTime.tryParse('${entry.value}');
            if (slot != null && slot >= 1 && slot <= 3 && at != null) {
              known[slot - 1] = at;
            }
          }
        }
        final r = await client
            .uploadAuto(await _host.exportJsonAsync(), knownAutoAt: known)
            .timeout(NetworkClientConfig.defaultTimeout);
        if (!r.ok) {
          if (isRetry || log == null) {
            _reportRetry('webdav', 'WebDAV 同步失败，请检查网络与配置');
          } else {
            _recordLog('webdav', 'WebDAV 同步失败，请检查网络与配置', log);
          }
          return;
        }
        if (r.slot != null) {
          final slots = <String, dynamic>{};
          if (st.webdavMap()['autoSlots'] is Map) {
            slots.addAll(
                Map<String, dynamic>.from(st.webdavMap()['autoSlots'] as Map));
          }
          slots['${r.slot! + 1}'] = DateTime.now().toUtc().toIso8601String();
          _store?.setWebDav({'autoSlots': slots});
        }
        _recordLog('webdav', r.message, log);
      } else {
        _recordLog('webdav', 'WebDAV 已拉取云端最新数据', log);
      }
      _networkStatus = NetworkStatus.online;
      _clearRetry(resetAttempt: true);
      _setProgress('WebDAV 同步完成', 1);
      _touchWebdavAutoAt();
    } catch (e) {
      _networkStatus = NetworkStatus.fromError(e);
      // 自动同步静默失败：不打断使用，按 30s/2m/10m 退避重试
      if (isRetry || log == null) {
        _reportRetry('webdav', 'WebDAV 同步失败，请检查网络与配置');
      } else {
        _recordLog('webdav', 'WebDAV 同步失败，请检查网络与配置', log);
      }
    } finally {
      _webdavSyncing = false;
      _progressStage = '';
      _progress = 0;
      _notify();
    }
  }

  /// 自动同步（云开发）：按版本「新胜旧」双向同步，只写自动槽位。
  Future<void> autoSyncNow(
      {bool force = false, List<String>? log, bool isRetry = false}) async {
    if (!kCloudBaseEnabled) {
      _recordLog('cloud', kCloudBaseDisabledMessage, log);
      return;
    }
    if (!autoSyncEnabled || _autoSyncing) return;
    final last = _lastAutoSyncAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30)) {
      return;
    }
    final st = _store;
    if (st == null) return;
    final m = st.cloudbaseMap();
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': m['env'] ?? '',
      'region': m['region'] ?? 'cn',
      'username': m['username'] ?? '',
      'password': m['password'] ?? '',
      'deviceId': st.cloudbaseDeviceId(),
    });
    _autoSyncing = true;
    _clearRetry();
    _setProgress('正在连接云端…', 0.1);
    try {
      final client = CloudBaseClient(cfg);
      String? remoteText;
      final list = await client
          .listBackups()
          .timeout(NetworkClientConfig.defaultTimeout);
      if (list.ok && list.backups.isNotEmpty) {
        final autoBk = list.backups.where((b) => b.auto).toList();
        remoteText =
            (autoBk.isNotEmpty ? autoBk.first : list.backups.first).payload;
      }
      _setProgress('已拉取云端备份，解析中…', 0.5);
      final pulled = await applyRemoteIfNewer(remoteText, channel: 'cloud');
      if (!pulled) {
        if (lastRemoteUnreadable) {
          client.close();
          _recordLog('cloud', '云端备份无法解密（备份密码不一致或文件损坏），已跳过本次上传以免覆盖云端数据。', log);
          return;
        }
        if (lastSyncConflict || hasPendingSyncConflict) {
          _recordLog('cloud', '云端与本机都有改动，已跳过本次同步，请到同步页手动选择保留哪侧。', log);
          return;
        }
        _setProgress('正在上传本机数据…', 0.75);
        final r = await client
            .upload(await _host.exportJsonAsync(), auto: true)
            .timeout(NetworkClientConfig.defaultTimeout);
        if (!r.ok) {
          client.close();
          if (isRetry || log == null) {
            _reportRetry('cloud', '云同步失败，请检查网络');
          } else {
            _recordLog('cloud', '云同步失败，请检查网络', log);
          }
          return;
        }
        _recordLog('cloud', '云端已上传本机数据', log);
      } else {
        _recordLog('cloud', '已拉取云端最新数据', log);
      }
      client.close();
      _networkStatus = NetworkStatus.online;
      _clearRetry(resetAttempt: true);
      _setProgress('云同步完成', 1);
      _lastAutoSyncAt = DateTime.now();
      final n = _lastAutoSyncAt!;
      String p(int v) => v.toString().padLeft(2, '0');
      // 用 getter 取最新 store：拉取覆盖后 st 可能已指向被替换的旧实例
      final stamp = '${n.year}-${p(n.month)}-${p(n.day)} '
          '${p(n.hour)}:${p(n.minute)}';
      _store?.setCloudBase({
        'lastAutoAt': stamp,
        // 与 WebDAV 一致：自动同步成功也推进 lastAt，保证冲突检测有效。
        'lastAt': stamp,
      });
      _notify();
      try {
        _saveNow(_state!);
      } catch (e) {
        AppLogger.warn('记录云自动同步时间落盘失败', scope: 'sync', error: e);
      }
    } catch (e) {
      _networkStatus = NetworkStatus.fromError(e);
      if (isRetry || log == null) {
        _reportRetry('cloud', '云同步失败，请检查网络');
      } else {
        _recordLog('cloud', '云同步失败，请检查网络', log);
      }
    } finally {
      _autoSyncing = false;
      _progressStage = '';
      _progress = 0;
      _notify();
    }
  }

  /// 首页下拉刷新触发的手动同步：两条已开启通道各执行一次强制双向同步。
  Future<String?> manualSyncNow() async {
    final parts = <String>[];
    if (autoSyncEnabled) {
      final cloudLog = <String>[];
      if (_autoSyncing) {
        parts.add('云同步进行中，请稍候');
      } else {
        await autoSyncNow(force: true, log: cloudLog);
        parts.add(cloudLog.isEmpty ? '云同步失败，请检查网络' : cloudLog.first);
      }
    }
    if (webdavAutoSyncEnabled) {
      final davLog = <String>[];
      if (_webdavSyncing) {
        parts.add('WebDAV 同步进行中，请稍候');
      } else {
        await webdavAutoSyncNow(force: true, log: davLog);
        parts.add(davLog.isEmpty ? 'WebDAV 同步失败，请检查网络' : davLog.first);
      }
    }
    if (parts.isEmpty) return null;
    return parts.join('；');
  }

  /// ISO8601 / 'yyyy-MM-dd HH:mm' 都按「绝对时刻」比较；解析失败返回 null。
  static DateTime? _syncInstant(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return DateTime.tryParse(t.replaceFirst(' ', 'T'))?.toUtc();
  }

  /// 本机上一次与该通道同步成功的时间（由同步页写入 lastAt）。
  DateTime? _lastSyncedAt(String channel) {
    final st = _store;
    if (st == null) return null;
    final map = channel == 'webdav' ? st.webdavMap() : st.cloudbaseMap();
    return _syncInstant('${map['lastAt'] ?? ''}');
  }

  /// 记录一次同步完成的时间与摘要（云同步 / WebDAV 共用一套时间格式）。
  void markSyncedNow({bool webdav = false, required String info}) {
    final st = _store;
    if (st == null) return;
    final at = minuteStamp(DateTime.now());
    if (webdav) {
      st.setWebDav({'lastAt': at, 'lastInfo': info});
    } else {
      st.setCloudBase({'lastAt': at, 'lastInfo': info});
    }
    _recordLog(webdav ? 'webdav' : 'cloud', info, null);
    _commit();
  }

  /// 多端双向同步的核心：比较云端整包与本机整包的数据版本时间。
  Future<bool> applyRemoteIfNewer(String? remoteText,
      {required String channel}) async {
    lastSyncConflict = false;
    lastRemoteUnreadable = false;
    if (remoteText == null || remoteText.isEmpty) return false;
    final remote = await Exporter.decodeAsync(remoteText,
        password: _host.store?.backupPassword() ?? '');
    if (remote == null) {
      // 远端有内容但读不出来：标记为「不可解析」，由调用方跳过上传。
      lastRemoteUnreadable = true;
      return false;
    }
    final local = _state;
    if (local == null) return false;
    final localV = local.syncUpdatedAt;
    final remoteV = remote.syncUpdatedAt;
    // 任一侧没有版本时间：以有数据的包为准，避免空版本误判
    if (remoteV.isEmpty) return false;
    final localAt = _syncInstant(localV);
    final remoteAt = _syncInstant(remoteV);
    final remoteIsNewer = ConflictResolver.isRemoteNewer(
      localVersion: localV,
      remoteVersion: remoteV,
      localAt: localAt,
      remoteAt: remoteAt,
    );
    if (!remoteIsNewer) return false;

    // 冲突检测：本机和云端都在「上次同步成功」之后改过，谁覆盖谁都可能丢数据
    final lastSync = _lastSyncedAt(channel);
    if (ConflictResolver.isConflict(
        localAt: localAt, remoteAt: remoteAt, lastSyncAt: lastSync)) {
      lastSyncConflict = true;
      // P2 F4：保留远端原文与两侧摘要，交给同步页冲突处理界面决策
      _conflictRemoteText = remoteText;
      _conflictChannel = channel;
      _conflictLocalRecords = local.records.length;
      _conflictRemoteRecords = remote.records.length;
      _conflictLocalUpdatedAt = localV;
      _conflictRemoteUpdatedAt = remoteV;
      _notify();
      return false;
    }

    // 云端确实更新：覆盖前留一份 .bak，防止误覆盖后无法找回
    try {
      _host.persistence?.snapshot();
    } catch (_) {}
    // 保留本机登录凭据（整包导出会清空密码）；锁屏凭据由 replaceState 保留。
    final auth = Map<String, dynamic>.from(_store?.cloudbaseMap() ?? {});
    final webdav = Map<String, dynamic>.from(_store?.webdavMap() ?? {});
    _host.replaceState(remote, keepSecurity: true);
    if (auth.isNotEmpty) _store?.setCloudBase(auth);
    if (webdav.isNotEmpty) _store?.setWebDav(webdav);
    _clearPendingConflict();
    return true;
  }

  Future<bool> _uploadForChannel(String channel, String text,
      Future<bool> Function(String channel, String text)? uploader) async {
    if (uploader != null) return uploader(channel, text);
    final st = _store;
    if (st == null) return false;
    if (channel == 'webdav') {
      final cfg = WebDavConfig.fromMap(st.webdavMap());
      if (cfg.securityError != null) return false;
      final r = await WebDavClient(cfg)
          .upload(text)
          .timeout(NetworkClientConfig.defaultTimeout);
      return r.ok;
    }
    if (!kCloudBaseEnabled) return false;
    final m = st.cloudbaseMap();
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': m['env'] ?? '',
      'region': m['region'] ?? 'cn',
      'username': m['username'] ?? '',
      'password': m['password'] ?? '',
      'deviceId': st.cloudbaseDeviceId(),
    });
    if (cfg.env.trim().isEmpty) return false;
    final client = CloudBaseClient(cfg);
    try {
      final r = await client
          .upload(text, auto: true)
          .timeout(NetworkClientConfig.defaultTimeout);
      return r.ok;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  /// P2 F4：处理同步冲突。
  /// [choice]：`local` 保留本机并上传覆盖云端 / `remote` 采用云端覆盖本机 /
  /// `merge` 合并双方（本机新增 + 云端新增，同 id 以本机为准）后上传。
  /// [uploader] 可注入（测试用），默认走真实 WebDAV / 云开发通道。
  Future<String> resolveSyncConflict(String choice,
      {Future<bool> Function(String channel, String text)? uploader}) async {
    final remoteText = _conflictRemoteText;
    if (remoteText == null) return '当前没有待处理的同步冲突';
    final channel = _conflictChannel ?? 'cloud';
    final local = _state;
    if (local == null) return '本地数据未就绪';
    final pass = _host.store?.backupPassword() ?? '';
    final remote =
        await Exporter.decodeAsync(remoteText, password: pass);
    if (remote == null) {
      return '云端备份无法解密（备份密码不一致或文件损坏），无法处理冲突';
    }
    final auth = Map<String, dynamic>.from(_store?.cloudbaseMap() ?? {});
    final webdav = Map<String, dynamic>.from(_store?.webdavMap() ?? {});

    if (choice == 'remote') {
      _host.replaceState(remote, keepSecurity: true);
      if (auth.isNotEmpty) _store?.setCloudBase(auth);
      if (webdav.isNotEmpty) _store?.setWebDav(webdav);
      _clearPendingConflict();
      markSyncedNow(
          webdav: channel == 'webdav',
          info: '已采用云端版本（${remote.records.length} 条）');
      return '已采用云端版本，本机更新为 ${remote.records.length} 条记录';
    }

    if (choice == 'merge') {
      final result = Exporter.merge(local.toJson(), remote.toJson());
      final merged = IcostState.fromJson(result.$3);
      _host.replaceState(merged, keepSecurity: true);
      if (auth.isNotEmpty) _store?.setCloudBase(auth);
      if (webdav.isNotEmpty) _store?.setWebDav(webdav);
      final text = await _host.exportJsonAsync();
      bool ok;
      try {
        ok = await _uploadForChannel(channel, text, uploader);
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        _recordLog(channel,
            '已合并双方数据到本机（新增 ${result.$1} 条，跳过 ${result.$2} 条），但上传云端失败，请检查网络后重试', null);
        _notify();
        return '已合并到本机（新增 ${result.$1} 条），但上传云端失败，请检查网络后重试';
      }
      _clearPendingConflict();
      markSyncedNow(
          webdav: channel == 'webdav',
          info: '已合并双方差异：新增 ${result.$1} 条，跳过 ${result.$2} 条');
      return '已合并双方数据：新增 ${result.$1} 条，跳过重复 ${result.$2} 条，并已上传云端';
    }

    if (choice == 'local') {
      final text = await _host.exportJsonAsync();
      bool ok;
      try {
        ok = await _uploadForChannel(channel, text, uploader);
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        _recordLog(channel, '保留本机版本上传失败，冲突尚未解决，请检查网络后重试', null);
        _notify();
        return '上传本机版本失败，冲突尚未解决：请检查网络后重试';
      }
      _clearPendingConflict();
      markSyncedNow(
          webdav: channel == 'webdav',
          info: '已保留本机版本（${local.records.length} 条）并覆盖云端');
      return '已保留本机版本并覆盖云端';
    }
    return '未知的冲突处理方式';
  }

  /// 退出登录前自动把本机整包数据上传到云端（best effort）。
  Future<CloudResult> syncAllBeforeLogout() async {
    if (!kCloudBaseEnabled) {
      return const CloudResult(false, kCloudBaseDisabledMessage);
    }
    final s = _store;
    if (s == null) return CloudResult(false, '本地数据未就绪');
    final m = s.cloudbaseMap();
    final cfg = CloudBaseConfig.fromMap(<String, dynamic>{
      'env': m['env'] ?? '',
      'region': m['region'] ?? 'cn',
      'username': m['username'] ?? '',
      'password': m['password'] ?? '',
      'deviceId': s.cloudbaseDeviceId(),
    });
    if (cfg.env.trim().isEmpty) return CloudResult(false, '云开发环境未配置');
    final client = CloudBaseClient(cfg);
    try {
      return await client.upload(await _host.exportJsonAsync());
    } finally {
      client.close();
    }
  }
}
