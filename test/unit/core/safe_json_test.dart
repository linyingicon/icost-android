import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/utils/safe_json.dart';

void main() {
  group('safe_json 统一解析', () {
    test('非法数值回落为 0，不产生 NaN / Infinity', () {
      expect(jsonNum('NaN'), 0);
      expect(jsonNum('Infinity'), 0);
      expect(jsonNum(double.nan), 0);
      expect(jsonNum(double.infinity), 0);
      expect(jsonNum(null), 0);
      expect(jsonNum('abc'), 0);
      expect(jsonNum('12.5'), 12.5);
      expect(jsonNum(7), 7);
      expect(jsonDouble('x'), 0);
    });

    test('整数解析与兜底', () {
      expect(jsonInt('12'), 12);
      expect(jsonInt(3.9), 3);
      expect(jsonInt('NaN', 5), 5);
      expect(jsonInt(null), 0);
      expect(jsonInt(double.nan, 9), 9);
    });

    test('字符串 / 布尔 / 集合类型不符时安全回退', () {
      expect(jsonString(null, '默认'), '默认');
      expect(jsonString(123), '123');
      expect(jsonStringOrNull(null), isNull);
      expect(jsonStringOrNull(''), '');
      expect(jsonBool('true'), isFalse);
      expect(jsonBool(true), isTrue);
      expect(jsonStringList('not-list'), isEmpty);
      expect(jsonStringList([1, 'a']), ['1', 'a']);
      expect(jsonMap('x'), isEmpty);
      expect(jsonMap({'a': 1}), {'a': 1});
      expect(
          jsonMapList([
            {'a': 1},
            'skip',
            {'b': 2}
          ]),
          [
            {'a': 1},
            {'b': 2}
          ]);
    });

    test('顶层 JSON 容错解码：未知字段保留', () {
      final obj =
          decodeJsonObjectOrNull('{"records":[],"futureField":{"x":1}}');
      expect(obj, isNotNull);
      expect(obj!['futureField'], {'x': 1});
      expect(decodeJsonObjectOrNull('not json'), isNull);
      expect(decodeJsonObjectOrNull('[1,2]'), isNull);
      expect(decodeJsonObjectOrNull('  '), isNull);
    });
  });
}
