import 'dart:typed_data';

import 'package:archive/archive.dart';

/// BSDIFF40 差分包合成器（bspatch 的 Dart 实现）。
///
/// 云端只存「旧版 → 新版」的补丁（通常只有完整包的 4%~10%），
/// 本机用已安装的旧版 APK 作为基准，合成出新版 APK，避免每次下载 60MB 整包。
///
/// 补丁格式（BSDIFF40）：
///   header(32B): "BSDIFF40" + ctrlLen(int64LE) + diffLen(int64LE) + newSize(int64LE)
///   ctrl 块(bzip2): 每 24B 一个三元组 (x, y, z)，各 8B，最高位表符号
///   diff 块(bzip2): new = old[x] + diff[x]
///   extra 块(bzip2): 直接拷贝 y 字节到 new
///   old 指针前进 x + z（extra 不消耗 old）
class BsPatch {
  /// 合成结果校验失败时抛出
  static const magic = 'BSDIFF40';

  /// 内存合成：[old] 为旧文件字节，[patch] 为补丁字节，返回新文件字节。
  static Uint8List patch(
    Uint8List old,
    Uint8List patch, {
    void Function(double progress)? onProgress,
  }) {
    if (patch.length < 32) throw BsPatchException('补丁文件太小');
    final magicBytes = String.fromCharCodes(patch.sublist(0, 8));
    if (magicBytes != magic) {
      throw BsPatchException('补丁格式不对（magic=$magicBytes）');
    }
    final bd = ByteData.sublistView(patch, 0, 32);
    final ctrlLen = bd.getInt64(8, Endian.little);
    final diffLen = bd.getInt64(16, Endian.little);
    final newSize = bd.getInt64(24, Endian.little);
    if (ctrlLen <= 0 || diffLen < 0 || newSize <= 0) {
      throw BsPatchException('补丁头损坏');
    }
    // 输出尺寸封顶 1GB：newSize 直接决定 Uint8List 分配，
    // 恶意补丁声明 10GB 会在分配时把进程打崩。
    if (newSize > 1024 * 1024 * 1024) {
      throw BsPatchException('补丁声明的输出过大（${newSize}B）');
    }
    // 三段压缩数据不能超出补丁文件本身，否则下面的 sublist 越界
    if (32 + ctrlLen + diffLen > patch.length) {
      throw BsPatchException('补丁长度与头部不符');
    }
    final header = 32;
    final ctrl =
        BZip2Decoder().decodeBytes(patch.sublist(header, header + ctrlLen));
    final diff = BZip2Decoder().decodeBytes(
        patch.sublist(header + ctrlLen, header + ctrlLen + diffLen));
    final extra =
        BZip2Decoder().decodeBytes(patch.sublist(header + ctrlLen + diffLen));

    final out = Uint8List(newSize);
    int oldPos = 0, newPos = 0, ctrlPos = 0, diffPos = 0, extraPos = 0;
    final controlCount = ctrl.length ~/ 24;
    int done = 0;
    while (ctrlPos + 24 <= ctrl.length) {
      final x = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;
      final y = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;
      final z = _offtin(ctrl, ctrlPos);
      ctrlPos += 8;
      if (x < 0 || y < 0) throw BsPatchException('控制块损坏');
      if (oldPos + x > old.length || newPos + x + y > newSize) {
        throw BsPatchException('合成越界，基准版本可能不匹配');
      }
      // diff: new = old + diff（逐字节相加 mod 256）
      for (int i = 0; i < x; i++) {
        out[newPos + i] = (old[oldPos + i] + diff[diffPos + i]) & 0xff;
      }
      // extra: 直接拷贝（写到 newPos+x，不消耗 old）
      for (int i = 0; i < y; i++) {
        out[newPos + x + i] = extra[extraPos + i];
      }
      oldPos += x + z;
      newPos += x + y;
      diffPos += x;
      extraPos += y;
      done++;
      if (onProgress != null && controlCount > 0 && done % 64 == 0) {
        onProgress((done / controlCount).clamp(0.0, 1.0));
      }
    }
    if (newPos != newSize) {
      throw BsPatchException('合成长度不符（$newPos != $newSize）');
    }
    onProgress?.call(1.0);
    return out;
  }

  /// offtin：8 字节 little-endian，byte[7] 的最高位为符号位，其余 7 字节为数值。
  static int _offtin(Uint8List buf, int o) {
    int y = buf[o + 7] & 0x7f;
    for (int i = 6; i >= 0; i--) {
      y = y * 256 + buf[o + i];
    }
    return (buf[o + 7] & 0x80) != 0 ? -y : y;
  }
}

class BsPatchException implements Exception {
  final String message;
  const BsPatchException(this.message);
  @override
  String toString() => message;
}
