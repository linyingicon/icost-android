import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/shared/widgets/record_photo_image.dart';
import 'package:youshu_app/shared/widgets/record_photo_viewer.dart';

/// 1×1 透明 PNG，用作最小可用图片。
const _tinyPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
    'YPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  testWidgets('凭证查看器：文件丢失时给出提示而不是纯黑', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: RecordPhotoViewer(photo: '/tmp/__not_exists_photo__.jpg'),
    ));
    await tester.pump();
    expect(find.text('图片无法加载，文件可能已丢失'), findsOneWidget);
  });

  testWidgets('凭证查看器：data URL 通过后台解码后正常显示', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: RecordPhotoViewer(photo: 'data:image/png;base64,$_tinyPngBase64'),
    ));
    // 首帧应是加载态（旧实现这里是整屏纯黑）
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  test('凭证缩略图按目标尺寸限幅解码', () {
    final dir = Directory.systemTemp.createTempSync('photo_thumb');
    final file = File('${dir.path}/a.png')
      ..writeAsBytesSync(base64Decode(_tinyPngBase64));
    addTearDown(() => dir.deleteSync(recursive: true));

    final img = recordPhotoImage(file.path, cacheWidth: 216);
    expect(img, isNotNull);
    final provider = (img! as Image).image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, 216);
  });

}
