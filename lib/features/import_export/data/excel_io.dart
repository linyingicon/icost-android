/// P2 E6：Excel（.xlsx）导入导出适配。
///
/// 不引入额外第三方依赖，直接使用已有的 `archive` 生成 / 读取最小 OOXML
/// 工作簿（单工作表、UTF-8 内联字符串 / 共享字符串）。中文不乱码，
/// 导出 → 导入往返内容一致；可读取本应用导出的 .xlsx，也兼容
/// Excel / WPS 使用共享字符串保存的普通表格。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class ExcelIo {
  ExcelIo._();

  static const String _xmlHead =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

  static String _esc(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      // 去除 XML 1.0 非法控制字符（保留 \t \n \r）
      if (r < 0x20 && r != 0x09 && r != 0x0A && r != 0x0D) continue;
      switch (r) {
        case 0x26:
          b.write('&amp;');
          break;
        case 0x3C:
          b.write('&lt;');
          break;
        case 0x3E:
          b.write('&gt;');
          break;
        case 0x22:
          b.write('&quot;');
          break;
        case 0x27:
          b.write('&apos;');
          break;
        default:
          b.writeCharCode(r);
      }
    }
    return b.toString();
  }

  static String _unesc(String s) {
    if (!s.contains('&')) return s;
    return s
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&#39;', "'")
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'),
            (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)))
        .replaceAllMapped(RegExp(r'&#(\d+);'),
            (m) => String.fromCharCode(int.parse(m.group(1)!)))
        .replaceAll('&amp;', '&');
  }

  static String _colName(int index) {
    var n = index + 1;
    final out = StringBuffer();
    while (n > 0) {
      final rem = (n - 1) % 26;
      out.write(String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    return out.toString().split('').reversed.join();
  }

  static int _colIndex(String ref) {
    final m = RegExp(r'^([A-Za-z]+)').firstMatch(ref);
    if (m == null) return 0;
    var n = 0;
    for (final ch in m.group(1)!.toUpperCase().codeUnits) {
      n = n * 26 + (ch - 64);
    }
    return n - 1;
  }

  /// 把二维表格写入 .xlsx 字节。空字符串保留为空单元格。
  static Uint8List writeXlsx(List<List<String>> rows,
      {String sheetName = '账单'}) {
    final sheet = StringBuffer()
      ..write(_xmlHead)
      ..write(
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>');
    for (var r = 0; r < rows.length; r++) {
      sheet.write('<row r="${r + 1}">');
      final row = rows[r];
      for (var c = 0; c < row.length; c++) {
        final ref = '${_colName(c)}${r + 1}';
        final value = row[c];
        if (value.isEmpty) {
          sheet.write('<c r="$ref"/>');
        } else {
          sheet.write(
              '<c r="$ref" t="inlineStr"><is><t xml:space="preserve">${_esc(value)}</t></is></c>');
        }
      }
      sheet.write('</row>');
    }
    sheet.write('</sheetData></worksheet>');

    final contentTypes = '$_xmlHead'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>';
    final rootRels = '$_xmlHead'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';
    final workbook = '$_xmlHead'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${_esc(sheetName)}" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>';
    final wbRels = '$_xmlHead'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>';

    final archive = Archive();
    void add(String name, String text) {
      final data = utf8.encode(text);
      archive.addFile(ArchiveFile(name, data.length, data));
    }

    add('[Content_Types].xml', contentTypes);
    add('_rels/.rels', rootRels);
    add('xl/workbook.xml', workbook);
    add('xl/_rels/workbook.xml.rels', wbRels);
    add('xl/worksheets/sheet1.xml', sheet.toString());
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// 读取 .xlsx 中的第一张工作表，返回二维字符串表格（保留空单元格占位）。
  static List<List<String>> readXlsx(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    String? find(String name) {
      for (final f in archive.files) {
        if (f.name == name || f.name.endsWith('/$name')) {
          final data = f.readBytes();
          if (data == null) return null;
          return utf8.decode(data, allowMalformed: true);
        }
      }
      return null;
    }

    // 共享字符串表（Excel / WPS 默认以此保存文本）
    final shared = <String>[];
    final sharedXml = find('xl/sharedStrings.xml');
    if (sharedXml != null) {
      for (final m in RegExp(r'<si\b[^>]*>([\s\S]*?)</si>')
          .allMatches(sharedXml)) {
        final inner = m.group(1) ?? '';
        final texts = RegExp(r'<t\b[^>]*>([\s\S]*?)</t>')
            .allMatches(inner)
            .map((t) => _unesc(t.group(1) ?? ''))
            .join();
        shared.add(texts);
      }
    }

    String? sheetXml;
    for (final f in archive.files) {
      if (RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name)) {
        final data = f.readBytes();
        if (data != null) {
          sheetXml = utf8.decode(data, allowMalformed: true);
          if (f.name.endsWith('sheet1.xml')) break;
        }
      }
    }
    if (sheetXml == null) return const [];

    final rows = <List<String>>[];
    for (final rm in RegExp(r'<row\b[^>]*>([\s\S]*?)</row>')
        .allMatches(sheetXml)) {
      final rowXml = rm.group(1) ?? '';
      final cells = <int, String>{};
      var maxCol = -1;
      for (final cm in RegExp(r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)')
          .allMatches(rowXml)) {
        final attrs = cm.group(1) ?? '';
        final body = cm.group(2) ?? '';
        final ref = RegExp(r'r="([A-Za-z]+\d+)"').firstMatch(attrs)?.group(1) ??
            '';
        final type = RegExp(r't="([^"]+)"').firstMatch(attrs)?.group(1) ?? '';
        final col = ref.isEmpty ? (maxCol + 1) : _colIndex(ref);
        String value = '';
        if (type == 'inlineStr') {
          value = RegExp(r'<t\b[^>]*>([\s\S]*?)</t>')
              .allMatches(body)
              .map((m) => _unesc(m.group(1) ?? ''))
              .join();
        } else {
          final v = RegExp(r'<v\b[^>]*>([\s\S]*?)</v>').firstMatch(body)?.group(1) ??
              '';
          if (type == 's') {
            final idx = int.tryParse(v.trim());
            value = (idx != null && idx >= 0 && idx < shared.length)
                ? shared[idx]
                : '';
          } else {
            value = _unesc(v);
          }
        }
        cells[col] = value;
        if (col > maxCol) maxCol = col;
      }
      if (maxCol < 0) continue;
      final row = List<String>.filled(maxCol + 1, '');
      for (final e in cells.entries) {
        if (e.key >= 0 && e.key < row.length) row[e.key] = e.value;
      }
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
    }
    return rows;
  }
}
