import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:majlis/core/packs.dart';

void main() {
  const key = String.fromEnvironment('PACK_PUBLIC');
  test('resume, verify, install and remove nine archives', () async {
    final root = await Directory.systemTemp.createTemp();
    addTearDown(() => root.delete(recursive: true));
    final packs = Packs(root, key);
    final catalog =
        jsonDecode(await File('../../dist/manifest.json').readAsString());
    var installed = 0;
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final f = File('../../dist/${req.uri.pathSegments.last}');
      final start =
          int.parse(req.headers.value('range')!.split('=')[1].split('-')[0]);
      expect(start, 15);
      req.response.statusCode = 206;
      await req.response.addStream(f.openRead(start));
      await req.response.close();
    });
    for (final item in catalog) {
      if (item['sizeBytes'] == 0) {
        continue;
      }
      final name = "${item['gameId']}.mpak";
      final d = packs.dir(item);
      await d.parent.create(recursive: true);
      await File('${d.path}.part').writeAsBytes(
          (await File('../../dist/$name').readAsBytes()).take(15).toList());
      item['cdnUrl'] = 'http://127.0.0.1:${server.port}/$name';
      await packs.download(item, (_) {});
      expect(await File('${d.path}/meta.json').exists(), true);
      await packs.uninstall(item);
      expect(await d.exists(), false);
      installed++;
    }
    expect(installed, 9);
  }, skip: key.isEmpty);
}
