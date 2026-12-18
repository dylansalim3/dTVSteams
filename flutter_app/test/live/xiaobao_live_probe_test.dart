// ignore_for_file: avoid_print
@TestOn('vm')
library;

import 'dart:io';

import 'package:dtvsteams/xiaobao/xiaobao_models.dart';
import 'package:dtvsteams/xiaobao/xiaobao_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opt-in live check: LIVE_PROBE=1 flutter test test/live/xiaobao_live_probe_test.dart
void main() {
  final enabled = Platform.environment['LIVE_PROBE'] == '1';
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('xiaobao home → categories → search → detail → stream', () async {
    final s = XiaobaoService();
    final home = await s.fetchHome();
    final homeItems = home.expand((e) => e.items).toList();
    print('PROBE home sections=${home.length} items=${homeItems.length}');
    expect(homeItems, isNotEmpty);

    for (final c in XiaobaoCategories.all) {
      final page = await s.fetchCategory(c.typeId);
      print('PROBE category ${c.name}(${c.typeId}) items=${page.items.length}');
      expect(page.items, isNotEmpty, reason: c.name);
    }

    final recent = await s.fetchRecentUpdates();
    print('PROBE recent items=${recent.expand((e) => e.items).length}');

    final search = await s.search(homeItems.first.title);
    print('PROBE search "${homeItems.first.title}" items=${search.items.length}');
    expect(search.items, isNotEmpty);

    final detail = await s.fetchDetail(homeItems.first.id);
    final eps = detail.sourceGroups.expand((g) => g.episodes).toList();
    print('PROBE detail ${detail.title} sources=${detail.sourceGroups.length} eps=${eps.length}');
    expect(eps, isNotEmpty);

    final stream = await s.fetchPlayStreamUrl(eps.first.playPath);
    print('PROBE stream $stream');
    expect(stream, isNotNull);
  }, skip: enabled ? false : 'set LIVE_PROBE=1', timeout: const Timeout(Duration(minutes: 3)));
}
