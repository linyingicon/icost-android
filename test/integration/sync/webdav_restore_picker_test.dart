import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/data/datasources/webdav.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_picker.dart';

WebDavConfig _cfg() => WebDavConfig(
      url: 'https://dav.example.com/dav/',
      user: 'u',
      pass: 'p',
      path: 'icost-sync.json',
    );

void main() {
  group('WebDAV 恢复时可选备份文件', () {
    test('备份列表按服务器修改时间从新到旧，第一条最新，非备份文件不展示', () async {
      final mock = MockClient((req) async {
        if (req.method == 'PROPFIND') {
          return http.Response(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
            '<d:response><d:href>/dav/iCost/</d:href></d:response>'
            '<d:response><d:href>/dav/iCost/icost-sync.json</d:href>'
            '<d:getlastmodified>Sun, 06 Dec 2026 08:00:00 GMT</d:getlastmodified>'
            '<d:getcontentlength>100</d:getcontentlength></d:response>'
            '<d:response><d:href>/dav/iCost/icost-sync-auto-2.json</d:href>'
            '<d:getlastmodified>Tue, 08 Dec 2026 09:00:00 GMT</d:getlastmodified>'
            '<d:getcontentlength>200</d:getcontentlength></d:response>'
            '<d:response><d:href>/dav/iCost/notes.txt</d:href>'
            '<d:getlastmodified>Wed, 09 Dec 2026 09:00:00 GMT</d:getlastmodified>'
            '</d:response>'
            '</d:multistatus>',
            207,
          );
        }
        return http.Response('', 404);
      });
      final files =
          await WebDavClient(_cfg(), client: mock).listRestoreCandidates();
      expect(files.map((f) => f.name).toList(), [
        'icost-sync-auto-2.json',
        'icost-sync.json',
      ]);
      expect(files.first.modified, DateTime.utc(2026, 12, 8, 9, 0, 0));
      expect(files.first.bytes, 200);
    });

    test('没有服务器时间的备份排在有时间的之后', () {
      final sorted = sortDavFilesNewestFirst([
        const DavFileInfo(name: 'no-time.json'),
        DavFileInfo(name: 'old.json', modified: DateTime.utc(2026, 12, 6)),
        DavFileInfo(name: 'new.json', modified: DateTime.utc(2026, 12, 8)),
      ]);
      expect(sorted.map((f) => f.name).toList(), [
        'new.json',
        'old.json',
        'no-time.json',
      ]);
    });

    test('downloadNamed 读取用户选中的那一份，而不是最新一份', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add(req.url.toString());
        if (req.url.path.contains('auto-2')) {
          return http.Response('{"records":[{"id":"new"}]}', 200);
        }
        return http.Response('{"records":[{"id":"picked"}]}', 200);
      });
      final r = await WebDavClient(_cfg(), client: mock)
          .downloadNamed('icost-sync.json');
      expect(r.ok, isTrue, reason: r.message);
      expect(r.body, contains('picked'));
      expect(calls, [
        'https://dav.example.com/dav/iCost/icost-sync.json',
      ]);
    });

    testWidgets('恢复弹层按传入顺序展示，最新在第一条，可点选旧备份', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());

      final files = <DavFileInfo>[
        DavFileInfo(name: 'new.json', modified: DateTime.utc(2026, 12, 8, 9)),
        DavFileInfo(name: 'old.json', modified: DateTime.utc(2026, 12, 6, 8)),
      ];
      DavFileInfo? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
                builder: (context) => ElevatedButton(
                      onPressed: () async {
                        picked = await showDavBackupPicker(context, files);
                      },
                      child: const Text('打开恢复弹层'),
                    )),
          ),
        ),
      ));
      await tester.tap(find.text('打开恢复弹层'));
      await tester.pumpAndSettle();

      expect(find.text('选择要恢复的备份'), findsOneWidget);
      expect(find.text('最新'), findsOneWidget);
      expect(tester.getCenter(find.text('new.json')).dy,
          lessThan(tester.getCenter(find.text('old.json')).dy));

      await tester.tap(find.text('old.json'));
      await tester.pumpAndSettle();
      expect(picked?.name, 'old.json');
    });
  });
}
