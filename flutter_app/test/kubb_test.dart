import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/kubb/kubb_models.dart';
import 'package:dtvsteams/kubb/kubb_service.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/kubb_screen.dart';

const String _sampleKubbHomeHtml = '''
<!DOCTYPE html><html><head>
<script>window.cfg={"pConfig":{"publicKey":"PUBKEY123","privateKey":["PRIVKEY456"]}};</script>
</head><body></body></html>
''';

final String _sampleKubbHomeJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'msg': '',
    'info': [
      {
        'tvList': [
          {
            'key': 'ELzUV7mDvy1',
            'title': '玫瑰战争',
            'image': 'https://static.kubb.tv/upload/video/rose.jpg',
            'score': '9.0',
            'lastName': '25集全',
            'regional': '香港',
            'cid': '剧情',
            'lang': '国语',
            'year': 2026,
            'starring': '杨茜尧,陈豪',
          }
        ],
        'filmList': [
          {
            'key': 'TJFErI2znN5',
            'title': '理智与情感',
            'image': 'https://static.kubb.tv/upload/video/sense.jpg',
            'score': '8.4',
            'lastName': '1080P',
            'regional': '欧美',
            'cid': '爱情',
            'lang': '英语',
            'year': 2026,
          }
        ],
      }
    ],
  },
});

final String _sampleKubbCategoryJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'msg': '',
    'info': [
      {
        'recordcount': 72,
        'result': [
          {
            'key': 'zjhdnnn2R8J',
            'title': '玫瑰战争(粤语)',
            'image': 'https://static.kubb.tv/upload/video/rose.jpg',
            'score': '8.5',
            'lastName': '25集全',
            'regional': '香港',
            'cid': '剧情',
            'lang': '粤语',
            'year': 2026,
          },
          {
            'key': 'JyZwRZOwpp2',
            'title': '璀璨之城(粤)',
            'image': 'https://static.kubb.tv/upload/video/city.jpg',
            'score': '8.1',
            'lastName': '20集全',
            'regional': '香港',
            'cid': '剧情',
            'lang': '粤语',
            'year': 2026,
          },
        ],
      }
    ],
  },
});

final String _sampleKubbConditionsJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'info': [
      {
        'conditions': {
          'region': [
            {'title': '香港', 'link': '香港'},
            {'title': '大陆', 'link': '大陆'},
          ],
          'language': [
            {'title': '粤语', 'link': '粤语'},
            {'title': '国语', 'link': '国语'},
          ],
          'year': [
            {'title': '2026', 'link': '2026'},
            {'title': '2025', 'link': '2025'},
          ],
        },
      }
    ],
  },
});

final String _sampleKubbSearchJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'info': [
      {
        'recordcount': 1,
        'result': [
          {
            'contxt': 'zjhdnnn2R8J',
            'title': '玫瑰战争(粤语)',
            'imgPath': 'https://static.kubb.tv/upload/video/rose.jpg',
            'score': '8.5',
            'lastName': '25集全',
            'regional': '香港',
            'cid': '剧情',
            'lang': '粤语',
          }
        ],
      }
    ],
  },
});

final String _sampleKubbDetailJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'info': [
      {
        'id': 51100,
        'key': 'ELzUV7mDvy1',
        'title': '玫瑰战争',
        'imgPath': 'https://static.kubb.tv/upload/video/rose.jpg',
        'score': '9.0',
        'channel': '电视剧',
        'regional': '香港',
        'post_Year': '2026',
        'add_date': '2026年11月06日',
        'stars': ['杨茜尧', '陈豪'],
        'directors': ['钟澍佳'],
        'contxt': '影后关子盈自杀真相追查。',
        'cid': '0,1,4,152',
        'lang': '国语',
        'languageList': [
          {'title': '粤语', 'link': 'zjhdnnn2R8J'},
        ],
      }
    ],
  },
});

String _samplePlaylistJson(String prefix) => jsonEncode({
      'ret': 200,
      'data': {
        'code': 0,
        'info': [
          {
            'playList': [
              {'key': '${prefix}_ep1', 'name': '01', 'updateDate': '2026-11-06'},
              {'key': '${prefix}_ep2', 'name': '02', 'updateDate': '2026-11-07'},
              {'key': '${prefix}_ep3', 'name': '03', 'updateDate': '2026-11-08'},
            ],
          }
        ],
      },
    });

final String _sampleRelatedJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'info': [
      {
        'key': 'JyZwRZOwpp2',
        'title': '璀璨之城(粤)',
        'image': 'https://static.kubb.tv/upload/video/city.jpg',
        'score': '8.1',
        'lastName': '20集全',
      }
    ],
  },
});

final String _samplePlayJson = jsonEncode({
  'ret': 200,
  'data': {
    'code': 0,
    'info': [
      {
        'flvPathList': [
          {
            'isHls': false,
            'link': 'https://ppt.kubb.tv/c/c?position%3dPI%26i%3d482',
            'bitrate': 0,
            'duration': 20,
            'result': 'https://s1-a1.global-cdn.me/vod/anon-preroll-ad.mp4',
          },
          {
            'isHls': true,
            'link': null,
            'bitrate': 576,
            'duration': 0,
            'result':
                'https://s111-e1.streampluxd.vip/video/chunklist.m3u8?vendtime=1796108040&lb=abc',
          }
        ],
      }
    ],
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('dtv_kubb_test_');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('KubbService API & Signing Tests', () {
    test('md5Hex and signUrl implement kubb.tv uriSignature algorithm', () {
      expect(KubbService.md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(KubbService.md5Hex('abc'), '900150983cd24fb0d6963f7d28e17f72');

      final service = KubbService(
        initialPublicKey: 'PUBKEY123',
        initialPrivateKey: 'PRIVKEY456',
      );
      final signed = service.signUrl('https://m10.kubb.tv/v3/video/play?cinema=1&id=ABC');
      final expectedVv = KubbService.md5Hex('PUBKEY123&cinema=1&id=abc&PRIVKEY456');
      expect(signed, contains('vv=$expectedVv'));
      expect(signed, contains('pub=PUBKEY123'));
    });

    test('fetches home, HK category, search, detail with languages, and signed m3u8', () async {
      http.Response jsonResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
      http.Response htmlResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'text/html; charset=utf-8'},
          );
      final requestedUrls = <String>[];
      final client = MockClient((req) async {
        final url = req.url.toString();
        requestedUrls.add(url);
        if (url == 'https://www.kubb.tv/') {
          return htmlResp(_sampleKubbHomeHtml);
        }
        if (url.contains('/v3/home/getAllVideo')) {
          return jsonResp(_sampleKubbHomeJson);
        }
        if (url.contains('/api/list/Search')) {
          return jsonResp(_sampleKubbCategoryJson);
        }
        if (url.contains('/v3/list/GetSearchCondition')) {
          return jsonResp(_sampleKubbConditionsJson);
        }
        if (url.contains('/v3/list/briefsearch')) {
          expect(req.method, 'POST');
          expect(req.body, contains('vv='));
          expect(req.body, contains('pub=PUBKEY123'));
          return jsonResp(_sampleKubbSearchJson);
        }
        if (url.contains('/v3/video/detail')) {
          expect(url, contains('vv='));
          expect(url, contains('pub=PUBKEY123'));
          return jsonResp(_sampleKubbDetailJson);
        }
        if (url.contains('/v3/video/languagesplaylist')) {
          final isCantonese = url.contains('vid=zjhdnnn2R8J');
          return jsonResp(
            _samplePlaylistJson(isCantonese ? 'cantonese' : 'mandarin'),
          );
        }
        if (url.contains('/api/home/getRelativeVideo')) {
          return jsonResp(_sampleRelatedJson);
        }
        if (url.contains('/v3/video/play')) {
          if (url.contains('a=0')) {
            return jsonResp(_samplePlayJson);
          }
          return jsonResp('{"ret":200,"data":{"code":1,"msg":"视频不存在","info":[null]}}');
        }
        return http.Response('not found', 404);
      });

      final service = KubbService(client: client);
      final home = await service.fetchHome();
      expect(home.length, 2);
      expect(home.first.title, '熱門電視劇');
      expect(home.first.items.first.title, '玫瑰战争');

      final hkPage = await service.fetchCategory(KubbCategories.defaultCategory, page: 1);
      expect(hkPage.totalPages, 2);
      expect(hkPage.items.length, 2);
      expect(
        requestedUrls.any((u) =>
            u.contains('/api/list/Search') &&
            u.contains('region=${Uri.encodeQueryComponent("香港")}')),
        isTrue,
      );

      final searchRes = await service.search('玫瑰战争');
      expect(searchRes.items.length, 1);
      expect(searchRes.items.first.key, 'zjhdnnn2R8J');
      expect(searchRes.items.first.title, '玫瑰战争(粤语)');

      final detail = await service.fetchDetail('ELzUV7mDvy1');
      expect(detail.title, '玫瑰战争');
      expect(detail.languageGroups.length, 2);
      expect(detail.languageGroups[0].name, '国语');
      expect(detail.languageGroups[1].name, '粤语');
      expect(detail.languageGroups[1].episodes.first.key, 'cantonese_ep1');
      expect(detail.relatedItems.first.title, '璀璨之城(粤)');

      final streamUrl = await service.fetchPlayStreamUrl('cantonese_ep1');
      expect(streamUrl, isNotNull);
      expect(streamUrl, startsWith('https://s111-e1.streampluxd.vip/video/chunklist.m3u8?'));
      expect(streamUrl, contains('vv='));
      expect(streamUrl, contains('pub=PUBKEY123'));
    });

    test('DownloadManager downloads Kubb HLS stream with kubb.tv Referer', () async {
      SettingsManager().resetForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);

      final segBytes = Uint8List.fromList([0x47, 0x01, 0x02, 0x03]);
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://www.kubb.tv/') {
          return http.Response(_sampleKubbHomeHtml, 200);
        }
        if (url.contains('/v3/video/play')) {
          return http.Response(_samplePlayJson, 200);
        }
        if (url.contains('streampluxd.vip/video/chunklist.m3u8')) {
          expect(req.headers['Referer'], 'https://www.kubb.tv/');
          expect(req.headers['Origin'], 'https://www.kubb.tv');
          return http.Response('#EXTM3U\n#EXTINF:5,\nseg0.ts\n', 200);
        }
        if (url.endsWith('seg0.ts')) {
          return http.Response.bytes(segBytes, 200);
        }
        return http.Response('not found', 404);
      });

      final episode = CatalogEpisode(
        id: 'kubb_ELzUV7mDvy1',
        title: '玫瑰战争',
        date: '2026',
        url: 'https://www.kubb.tv/play/ELzUV7mDvy1',
        showId: 'kubb',
        showName: '酷播',
        parts: [
          CatalogPart(
            label: '01',
            url: 'https://www.kubb.tv/play/cantonese_ep1',
            title: '玫瑰战争 - 01',
          ),
        ],
      );

      final ok = await DownloadManager().startDownload(
        episode,
        episode.parts.first,
        client: client,
      );
      expect(ok, isTrue);
      expect(
        DownloadManager().isDownloaded('kubb_ELzUV7mDvy1', '01', showId: 'kubb', title: '玫瑰战争'),
        isTrue,
      );
    });
  });

  group('KubbScreen & Scoped Library UI Tests', () {
    testWidgets('HomeScreen lists Kubb TV in channel switcher and navigates to KubbScreen',
        (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: HomeScreen(autoRefresh: false)));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('dTV').evaluate().isNotEmpty) break;
      }

      await tester.tap(find.text('綜藝玩很大').first);
      await tester.pumpAndSettle();
      expect(find.text('切換節目頻道 (Channels)'), findsOneWidget);
      expect(find.byKey(const Key('kubb_entry_button')), findsOneWidget);
      expect(find.text('酷播'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('kubb_entry_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('kubb_entry_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(KubbScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('KubbScreen browses Home, 港劇, Detail, Favorite & Scoped Library',
        (WidgetTester tester) async {
      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);
      KubbScreen.clearRecentSearchesForTesting();

      http.Response jsonResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
      http.Response htmlResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'text/html; charset=utf-8'},
          );
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://www.kubb.tv/') {
          return htmlResp(_sampleKubbHomeHtml);
        }
        if (url.contains('/v3/home/getAllVideo')) {
          return jsonResp(_sampleKubbHomeJson);
        }
        if (url.contains('/api/list/Search')) {
          return jsonResp(_sampleKubbCategoryJson);
        }
        if (url.contains('/v3/list/GetSearchCondition')) {
          return jsonResp(_sampleKubbConditionsJson);
        }
        if (url.contains('/v3/list/briefsearch')) {
          return jsonResp(_sampleKubbSearchJson);
        }
        if (url.contains('/v3/video/detail')) {
          return jsonResp(_sampleKubbDetailJson);
        }
        if (url.contains('/v3/video/languagesplaylist')) {
          return jsonResp(_samplePlaylistJson('ep'));
        }
        if (url.contains('/api/home/getRelativeVideo')) {
          return jsonResp(_sampleRelatedJson);
        }
        return http.Response('not found', 404);
      });

      final service = KubbService(client: client);
      await tester.pumpWidget(MaterialApp(home: KubbScreen(service: service)));
      await tester.pumpAndSettle();

      expect(find.text('酷播'), findsOneWidget);
      expect(find.text('熱門電視劇'), findsOneWidget);
      expect(find.text('玫瑰战争'), findsOneWidget);

      // Tap 港劇 tab
      await tester.tap(find.widgetWithText(FilterChip, '港劇'));
      await tester.pumpAndSettle();
      expect(find.text('玫瑰战争(粤语)'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);

      // Open Detail
      await tester.tap(find.text('玫瑰战争(粤语)'));
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
      expect(find.text('01'), findsOneWidget);

      // Open Batch Download sheet & verify quick-select chips
      await tester.tap(find.byKey(const Key('kubb_batch_download_btn')));
      await tester.pumpAndSettle();
      expect(find.text('選擇下載集數'), findsOneWidget);
      expect(find.text('前 10 集'), findsOneWidget);
      expect(find.text('區間選擇'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Favorite & check scoped library
      await tester.tap(find.byTooltip('加入收藏'));
      await tester.pumpAndSettle();
      expect(FavoritesManager().isFavorite('kubb_zjhdnnn2R8J'), isTrue);

      await tester.tap(find.byTooltip('酷播下載庫'));
      await tester.pumpAndSettle();
      expect(find.text('下載資料夾 (Downloads)'), findsOneWidget);

      await tester.tap(find.text('收藏 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('我的收藏 (Favorites)'), findsOneWidget);
      expect(find.text('玫瑰战争'), findsOneWidget);

      await tester.tap(find.text('觀看紀錄'));
      await tester.pumpAndSettle();
      expect(find.text('觀看紀錄'), findsWidgets);
    });

    testWidgets('KubbScreen searches via kubb_search_nav_btn and shows results',
        (WidgetTester tester) async {
      http.Response jsonResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
      http.Response htmlResp(String body) => http.Response(
            body,
            200,
            headers: const {'content-type': 'text/html; charset=utf-8'},
          );
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url == 'https://www.kubb.tv/') {
          return htmlResp(_sampleKubbHomeHtml);
        }
        if (url.contains('/v3/home/getAllVideo')) {
          return jsonResp(_sampleKubbHomeJson);
        }
        if (url.contains('/v3/list/briefsearch')) {
          return jsonResp(_sampleKubbSearchJson);
        }
        return http.Response('not found', 404);
      });

      final service = KubbService(client: client);
      await tester.pumpWidget(MaterialApp(home: KubbScreen(service: service)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('kubb_search_nav_btn')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '玫瑰战争');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('玫瑰战争(粤语)'), findsOneWidget);

      // Verify Kubb left navbar matches HomeScreen (`[dTV] STEAMS` + channel selector pill)
      expect(find.text('dTV'), findsOneWidget);
      await tester.tap(find.text('酷播'));
      await tester.pumpAndSettle();
      expect(find.text('切換節目頻道 (Channels)'), findsOneWidget);
    });
  });
}
