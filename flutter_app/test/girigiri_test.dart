import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/girigiri/girigiri_models.dart';
import 'package:dtvsteams/girigiri/girigiri_service.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/girigiri_screen.dart';
import 'package:dtvsteams/ui/media_library_row.dart';

const Map<String, dynamic> _sampleListPayload = {
  'code': 1,
  'msg': '获取成功',
  'info': {
    'offset': 0,
    'limit': 24,
    'total': 48,
    'rows': [
      {
        'vod_id': 27117,
        'vod_pic': 'upload/vod/20260702-1/cover.webp',
        'vod_name': '我家的弟弟们 &amp; 日常',
        'vod_actor': '大空直美 / 增田俊树',
        'vod_score': '9.0',
        'vod_remarks': '更新至22集',
        'vod_area': '七月',
        'vod_year': '2026',
        'vod_blurb': '溫馨家庭戀愛喜劇',
      },
      {
        'vod_id': 27186,
        'vod_pic': 'https://jpg.girigirilove.net/upload/vod/2026/apoth.webp',
        'vod_name': '药屋少女的呢喃 第三季',
        'vod_score': '7.3',
        'vod_remarks': '更新至10集',
        'vod_year': '2026',
      },
    ],
  },
};

const Map<String, dynamic> _sampleDetailPayload = {
  'code': 1,
  'msg': '获取成功',
  'info': {
    'vod_id': 27117,
    'type_id': 2,
    'vod_name': '我家的弟弟们真是让您费心了',
    'vod_pic': 'upload/vod/20260702-1/cover.webp',
    'vod_score': '9.0',
    'vod_area': '七月',
    'vod_year': '2026',
    'vod_remarks': '更新至22集',
    'vod_actor': '大空直美 / 增田俊树',
    'vod_content': '<p>一切從同一個屋簷下開始。</p>',
    'vod_play_from': 'cht\$\$\$chs',
    'vod_play_url':
        '01\$https://akua.girigirilove.com/cht/01/playlist.m3u8#02\$https://akua.girigirilove.com/cht/02/playlist.m3u8\$\$\$01\$https://akua.girigirilove.com/chs/01/playlist.m3u8',
  },
};

void main() {
  test('extractVodId and normalizeImageUrl normalize GiriGiri identifiers and CDN hosts', () {
    expect(GirigiriService.extractVodId('giri_27117'), '27117');
    expect(GirigiriService.extractVodId('https://ani.girigirilove.com/detail/27117'), '27117');
    expect(GirigiriService.extractVodId('27117-0-2'), '27117');

    expect(
      GirigiriService.normalizeImageUrl('upload/vod/20260702-1/cover.webp'),
      'https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp',
    );
    expect(
      GirigiriService.normalizeImageUrl('https://jpg.girigirilove.net/upload/a.webp'),
      'https://jpg.girigirilove.com/upload/a.webp',
    );
  });

  test('parseListPayload and parseDetailPayload parse items, HTML entities, and play sources', () {
    final page = GirigiriService.parseListPayload(
      _sampleListPayload,
      page: 1,
      limit: 24,
      fallbackCategory: '日番',
    );
    expect(page.totalPages, 2);
    expect(page.items.length, 2);
    expect(page.items[0].id, '27117');
    expect(page.items[0].vodKey, 'giri_27117');
    expect(page.items[0].title, '我家的弟弟们 & 日常');
    expect(page.items[0].posterUrl, 'https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp');
    expect(page.items[1].posterUrl, 'https://jpg.girigirilove.com/upload/vod/2026/apoth.webp');
    expect(page.items[0].categoryName, '日番');

    final detail = GirigiriService.parseDetailPayload(_sampleDetailPayload, fallbackId: 'giri_27117');
    expect(detail.id, '27117');
    expect(detail.category, '日番');
    expect(detail.blurb, '一切從同一個屋簷下開始。');
    expect(detail.sourceGroups.length, 2);
    expect(detail.sourceGroups[0].name, 'cht');
    expect(detail.sourceGroups[0].episodes.length, 2);
    expect(detail.sourceGroups[0].episodes[0].playPath, 'https://akua.girigirilove.com/cht/01/playlist.m3u8');
    expect(detail.sourceGroups[1].name, 'chs');
    expect(detail.sourceGroups[1].episodes.length, 1);
  });

  test('GirigiriService fetches home, category with filters, search, and detail over HTTP', () async {
    final requestedUrls = <String>[];
    final mockClient = MockClient((req) async {
      requestedUrls.add(req.url.toString());
      final path = req.url.path;
      if (path.endsWith('/Vod/get_list')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode(_sampleListPayload)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/Vod/get_detail')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode(_sampleDetailPayload)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/Vod/get_class') ||
          path.endsWith('/Vod/get_area') ||
          path.endsWith('/Vod/get_year')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'code': 1, 'info': {'rows': ['2026', '2025']}})),
          200,
        );
      }
      if (path.endsWith('/Vod/getAllTagOption')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 1,
            'info': {
              'vod_version': ['TV番'],
              'vod_state': ['漫画改'],
              'vod_lang': ['日语'],
            },
          })),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = GirigiriService(client: mockClient);
    final home = await service.fetchHome();
    expect(home.length, 5);
    expect(home.first.title, '日番更新');

    final cat = await service.fetchCategory(
      typeId: '2',
      page: 1,
      filter: const GirigiriFilterState(vodClass: '喜剧', sortBy: 'hits'),
    );
    expect(cat.items.length, 2);
    expect(cat.filterGroups.length, 6);
    expect(requestedUrls.any((u) => u.contains('orderby=hits') && u.contains('vod_class=')), isTrue);

    final search = await service.search('鬼灭', page: 1);
    expect(search.items.length, 2);

    final detail = await service.fetchDetail('giri_27117');
    expect(detail.title, '我家的弟弟们真是让您费心了');
  });

  test('CatalogParser, ShowChannels, MediaSourceKind, and DefaultHomePage recognize GiriGiri愛', () {
    expect(CatalogParser.detectShowId('giri_27117'), 'girigiri');
    expect(CatalogParser.detectShowName('https://ani.girigirilove.com/detail/27117'), 'GiriGiri愛');
    expect(ShowChannels.getEmoji('girigiri'), '🌸');
    expect(ShowChannels.getShowName('girigiri'), 'GiriGiri愛');
    expect(detectMediaSource(showId: 'girigiri').label, 'GiriGiri愛');
    expect(DefaultHomePage.fromKey('girigiri'), DefaultHomePage.girigiri);
  });

  group('GirigiriScreen widget tests', () {
    late Directory tmpDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tmpDir = await Directory.systemTemp.createTemp('girigiri_widget_test_');
      DownloadManager().setDirectoryForTesting(tmpDir.path);
    });

    tearDownAll(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    setUp(() {
      GirigiriScreen.clearRecentSearchesForTesting();
      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tmpDir.path);
      SettingsManager().setDefaultHomePage(DefaultHomePage.tvShows);
    });

    testWidgets('GirigiriScreen renders home sections and navigates to GirigiriDetailScreen', (tester) async {

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/Vod/get_list')) {
        return http.Response.bytes(utf8.encode(jsonEncode(_sampleListPayload)), 200);
      }
      if (path.endsWith('/Vod/get_detail')) {
        return http.Response.bytes(utf8.encode(jsonEncode(_sampleDetailPayload)), 200);
      }
      return http.Response.bytes(utf8.encode(jsonEncode({'code': 1, 'info': {}})), 200);
    });

    final service = GirigiriService(client: mockClient);

    await tester.pumpWidget(
      MaterialApp(
        home: GirigiriScreen(service: service),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('GiriGiri愛'), findsOneWidget);
    expect(find.text('日番更新'), findsOneWidget);

    await tester.tap(find.text('我家的弟弟们 & 日常').first);
    await tester.pumpAndSettle();

    expect(find.text('我家的弟弟们真是让您费心了'), findsWidgets);
    expect(find.text('播放線路'), findsOneWidget);
    expect(find.text('01'), findsWidgets);
    });
  });
}
