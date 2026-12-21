import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/features/import_export/data/excel_io.dart';

void main() {
  test('P2 E6 xlsx 导出再导入：中文 / 特殊字符 / 空单元格往返一致', () {
    final rows = <List<String>>[
      ['日期', '类型', '分类', '金额', '备注'],
      ['2026-12-01 12:30', '支出', '餐饮', '32.50', '午餐 <&> "引号"'],
      ['2026-12-02 08:00', '收入', '工资', '1000.00', ''],
      ['', '支出', '其他', '0.00', '含换行\n第二行'],
    ];
    final bytes = ExcelIo.writeXlsx(rows);
    expect(bytes.length, greaterThan(100));
    expect(utf8.decode(bytes, allowMalformed: true), isNot(contains('<worksheet')));

    final back = ExcelIo.readXlsx(bytes);
    expect(back.length, rows.length);
    for (var i = 0; i < rows.length; i++) {
      expect(back[i], rows[i], reason: '第 $i 行往返一致');
    }
  });

  test('P2 E6 读取共享字符串格式的 xlsx（Excel/WPS 常见格式）', () {
    final archive = Archive();
    void add(String name, String text) {
      final data = utf8.encode(text);
      archive.addFile(ArchiveFile(name, data.length, data));
    }

    add('xl/sharedStrings.xml', '''<?xml version="1.0" encoding="UTF-8"?>
<sst count="4" uniqueCount="4">
<si><t>日期</t></si><si><t>备注</t></si><si><t>2026-12-01</t></si><si><t>咖啡 &amp; 点心</t></si>
</sst>''');
    add('xl/worksheets/sheet1.xml', '''<?xml version="1.0" encoding="UTF-8"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>
<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>
<row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2" t="s"><v>3</v></c></row>
</sheetData></worksheet>''');
    final bytes = ZipEncoder().encode(archive);
    final rows = ExcelIo.readXlsx(bytes);
    expect(rows.length, 2);
    expect(rows[0], ['日期', '备注']);
    expect(rows[1], ['2026-12-01', '咖啡 & 点心']);
  });
}
