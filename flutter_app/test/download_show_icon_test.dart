import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/services/download_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late Directory dlDir;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('dtv_show_icon');
    dlDir = Directory('${tmp.path}/dTVSteams_Downloads')..createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    tmp.deleteSync(recursive: true);
  });

  test('detectShowId/detectShowName recognise every TV show channel', () {
    for (final c in ShowChannels.all) {
      expect(CatalogParser.detectShowId('${c.name} 2026-11-08 台北'), c.id, reason: c.name);
      expect(CatalogParser.detectShowName('${c.name} 2026-11-08 台北'), c.name, reason: c.name);
      expect(CatalogParser.detectShowId('${c.id}_2026-11-08_x_Part 1.ts'), c.id, reason: c.id);
    }
  });

  test('re-scanned downloads keep their show id, so the show icon resolves', () async {
    for (final c in ShowChannels.all) {
      final title = '${c.name}_2026-11-08_台北';
      File('${dlDir.path}/${c.id}_2026-11-08_${title}_Part 1.mp4').writeAsBytesSync([1, 2, 3]);
    }
    final m = DownloadManager()..resetInitializedForTesting();
    await m.init();
    final ids = m.items.values.map((e) => e.showId).toSet();
    for (final c in ShowChannels.all) {
      expect(ids, contains(c.id));
      expect(ShowChannels.getShowAsset(c.id), isNotNull);
    }
  });

  test('stale iOS container paths in the manifest are rebased, keeping metadata', () async {
    const name = 'queen_2026-11-08_女人我最大_2026-11-08_Part 1.mp4';
    File('${dlDir.path}/$name').writeAsBytesSync([1, 2, 3]);
    File('${dlDir.path}/manifest.json').writeAsStringSync(jsonEncode([
      {
        'episodeId': 'https://example.com/ep1',
        'episodeTitle': '女人我最大 2026-11-08',
        'showId': 'queen',
        'showName': '女人我最大',
        'partLabel': 'Part 1',
        'partUrl': 'https://example.com/ep1',
        'localFilePath': '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/dTVSteams_Downloads/$name',
        'poster': 'https://example.com/p.jpg',
        'date': '2026-11-08',
        'status': 'completed',
      }
    ]));
    final m = DownloadManager()..resetInitializedForTesting();
    await m.init();
    final items = m.items.values.where((e) => e.localFilePath.endsWith(name)).toList();
    expect(items, hasLength(1));
    expect(items.single.localFilePath, '${dlDir.path}/$name');
    expect(items.single.episodeId, 'https://example.com/ep1');
    expect(items.single.poster, 'https://example.com/p.jpg');
    expect(items.single.status, DownloadStatus.completed);
  });
}
