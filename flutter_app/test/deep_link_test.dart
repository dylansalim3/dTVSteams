import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/services/deep_link_service.dart';
import 'package:dtvsteams/services/global_search_service.dart';
import 'package:dtvsteams/services/tv_cast_service.dart';
import 'package:dtvsteams/ui/share_dialog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeepLinkRoute.parseUrl', () {
    test('parses TV watch URLs and channel URLs', () {
      final watch = DeepLinkRoute.parseUrl(
        'https://dtvsteams.pages.dev/shows/mr_player/watch?ep=https%3A%2F%2Fsrgoideas.com%2Fep1%2F&part=2',
      );
      expect(watch, isNotNull);
      expect(watch!.kind, DeepLinkKind.payload);
      expect(watch.payload!.source, GlobalSearchSourceId.tv);
      expect(watch.payload!.showId, 'mr_player');
      expect(watch.payload!.id, 'https://srgoideas.com/ep1/');
      expect(watch.payload!.partIndex, 1);

      final channel = DeepLinkRoute.parseUrl(
        'https://dtvsteams.pages.dev/shows/all_stars?q=%E7%B4%85%E9%9A%8A',
      );
      expect(channel, isNotNull);
      expect(channel!.kind, DeepLinkKind.tvChannel);
      expect(channel.channelId, 'all_stars');
      expect(channel.searchQuery, '紅隊');
    });

    test('parses all 9 VOD portal detail, home, and search URLs', () {
      final portals = GlobalSearchSourceId.values
          .where((s) => s != GlobalSearchSourceId.tv);
      for (final src in portals) {
        final detail = DeepLinkRoute.parseUrl(
          'https://dtvsteams.pages.dev/${src.id}/v/vid-99?g=1&part=3',
        );
        expect(detail, isNotNull, reason: 'detail failed for ${src.id}');
        expect(detail!.kind, DeepLinkKind.payload);
        expect(detail.payload!.source, src);
        expect(detail.payload!.id, 'vid-99');
        expect(detail.payload!.groupIndex, 1);
        expect(detail.payload!.partIndex, 2);

        final search = DeepLinkRoute.parseUrl(
          'https://dtvsteams.pages.dev/${src.id}/search?q=%E7%B9%81%E8%8A%B1',
        );
        expect(search, isNotNull, reason: 'search failed for ${src.id}');
        expect(search!.kind, DeepLinkKind.portal);
        expect(search.portalSource, src);
        expect(search.searchQuery, '繁花');
      }
    });

    test('parses legacy root ?ep= links for both TV shows and VOD portals', () {
      final legacyPortal = DeepLinkRoute.parseUrl(
        'https://dtvsteams.pages.dev/?ep=dbku_12345&part=2',
      );
      expect(legacyPortal, isNotNull);
      expect(legacyPortal!.kind, DeepLinkKind.payload);
      expect(legacyPortal.payload!.source, GlobalSearchSourceId.duboku);
      expect(legacyPortal.payload!.id, '12345');
      expect(legacyPortal.payload!.partIndex, 1);

      final legacyTv = DeepLinkRoute.parseUrl(
        'https://dtvsteams.pages.dev/?ep=https%3A%2F%2Fsrgoideas.com%2Fmr-player-1%2F&part=3',
      );
      expect(legacyTv, isNotNull);
      expect(legacyTv!.kind, DeepLinkKind.payload);
      expect(legacyTv.payload!.source, GlobalSearchSourceId.tv);
      expect(legacyTv.payload!.partIndex, 2);
    });

    test('normalizes dtvsteams:// custom scheme URLs and library routes', () {
      final hostStyle = DeepLinkRoute.parseUrl(
        'dtvsteams://dtvsteams.pages.dev/duboku/v/5566?part=2',
      );
      expect(hostStyle, isNotNull);
      expect(hostStyle!.kind, DeepLinkKind.payload);
      expect(hostStyle.payload!.source, GlobalSearchSourceId.duboku);
      expect(hostStyle.payload!.id, '5566');
      expect(hostStyle.payload!.partIndex, 1);

      final shortScheme = DeepLinkRoute.parseUrl('dtvsteams://kubb/v/abc');
      expect(shortScheme, isNotNull);
      expect(shortScheme!.kind, DeepLinkKind.payload);
      expect(shortScheme.payload!.source, GlobalSearchSourceId.kubb);
      expect(shortScheme.payload!.id, 'abc');

      final wrapped = DeepLinkRoute.parseUrl(
        'dtvsteams://open?url=https%3A%2F%2Fdtvsteams.pages.dev%2Fshows%2Fsuper_ent',
      );
      expect(wrapped, isNotNull);
      expect(wrapped!.kind, DeepLinkKind.tvChannel);
      expect(wrapped.channelId, 'super_ent');

      final lib = DeepLinkRoute.parseUrl('https://dtvsteams.pages.dev/library/downloads');
      expect(lib, isNotNull);
      expect(lib!.kind, DeepLinkKind.library);
      expect(lib.libraryTab, 'downloads');
    });
  });

  group('TvCastPayload portal detection & share URL', () {
    test('fromCatalogEpisode builds canonical portal URLs for portal episodes', () {
      final dubokuEp = CatalogEpisode(
        id: 'dbku_12345',
        title: '繁花',
        date: '2024',
        url: 'https://www.dbku.tv/voddetail/12345.html',
        showId: 'duboku',
        showName: '獨播庫',
      );
      final payload = TvCastPayload.fromCatalogEpisode(
        dubokuEp,
        partIndex: 2,
        groupIndex: 1,
      );
      expect(payload.source, GlobalSearchSourceId.duboku);
      expect(payload.id, '12345');
      expect(
        payload.buildWebUrl(),
        'https://dtvsteams.pages.dev/duboku/v/12345?g=1&part=3',
      );
    });

    testWidgets('showSharePayloadDialog renders canonical portal share URL and QR code',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showSharePayloadDialog(
                  context,
                  const TvCastPayload(
                    source: GlobalSearchSourceId.duboku,
                    id: '12345',
                    title: '繁花',
                    groupIndex: 1,
                  ),
                ),
                child: const Text('Open Share'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pump();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(
        find.text('https://dtvsteams.pages.dev/duboku/v/12345?g=1'),
        findsOneWidget,
      );
    });
  });

  group('DeepLinkService MethodChannel', () {
    const channel = MethodChannel('com.dtvsteams.dtvsteams/deeplink');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      DeepLinkService().dispose();
    });

    test('delivers initial link on cold start and warm onDeepLink events', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getInitialLink') {
          return 'https://dtvsteams.pages.dev/duboku/v/101';
        }
        return null;
      });

      final received = <String>[];
      await DeepLinkService().init(received.add);
      expect(received, ['https://dtvsteams.pages.dev/duboku/v/101']);

      final msg = const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onDeepLink', 'https://dtvsteams.pages.dev/shows/mr_player'),
      );
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage('com.dtvsteams.dtvsteams/deeplink', msg, (_) {});
      expect(received, [
        'https://dtvsteams.pages.dev/duboku/v/101',
        'https://dtvsteams.pages.dev/shows/mr_player',
      ]);
    });
  });
}
