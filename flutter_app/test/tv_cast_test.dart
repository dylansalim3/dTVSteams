import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/services/global_search_service.dart';
import 'package:dtvsteams/services/tv_cast_service.dart';
import 'package:dtvsteams/ui/send_to_tv_sheet.dart';
import 'package:dtvsteams/ui/share_dialog.dart';

void main() {
  group('TvCastParser & TvCastPayload Unit Tests', () {
    test('parseCastLink handles all 9 VOD portals and TV watch routes', () {
      final portalSources = GlobalSearchSourceId.values
          .where((s) => s != GlobalSearchSourceId.tv)
          .toList();
      for (final src in portalSources) {
        final parsed = TvCastParser.parseCastLink(
          'https://dtvsteams.pages.dev/${src.id}/v/vid-101?part=2',
          titleOverride: '測試節目',
        );
        expect(parsed, isNotNull, reason: 'Failed for ${src.id}');
        expect(parsed!.source, src);
        expect(parsed.id, 'vid-101');
        expect(parsed.title, '測試節目');
      }

      final tvParsed = TvCastParser.parseCastLink(
        'https://dtvsteams.pages.dev/shows/kangxi/watch?ep=https%3A%2F%2Fsrgoideas.com%2Fkangxi-1%2F&part=3',
        titleOverride: '康熙來了',
      );
      expect(tvParsed, isNotNull);
      expect(tvParsed!.source, GlobalSearchSourceId.tv);
      expect(tvParsed.showId, 'kangxi');
      expect(tvParsed.id, 'https://srgoideas.com/kangxi-1/');
      expect(tvParsed.partIndex, 2);

      expect(TvCastParser.parseCastLink(''), isNull);
    });

    test('buildWebUrl formats canonical web links cleanly', () {
      const vod = TvCastPayload(
        source: GlobalSearchSourceId.duboku,
        id: '12345',
        title: '繁花',
      );
      expect(vod.buildWebUrl(), 'https://dtvsteams.pages.dev/duboku/v/12345');

      const tv = TvCastPayload(
        source: GlobalSearchSourceId.tv,
        id: 'https://srgoideas.com/ep1/',
        showId: 'mr_player',
        partIndex: 1,
      );
      expect(
        tv.buildWebUrl(),
        'https://dtvsteams.pages.dev/shows/mr_player/watch?ep=https%3A%2F%2Fsrgoideas.com%2Fep1%2F&part=2',
      );
    });

    test('parseManualAddress normalizes host and default port', () {
      final t1 = TvCastSenderService.parseManualAddress('192.168.1.88');
      expect(t1, isNotNull);
      expect(t1!.host, '192.168.1.88');
      expect(t1.port, TvCastReceiverService.defaultHttpPort);

      final t2 = TvCastSenderService.parseManualAddress('http://10.0.0.5:9001');
      expect(t2, isNotNull);
      expect(t2!.host, '10.0.0.5');
      expect(t2.port, 9001);

      expect(TvCastSenderService.parseManualAddress('   '), isNull);
    });

    test('TvCastSenderService pingTarget and sendToTv use HTTP client correctly', () async {
      String? postedUrl;
      String? postedBody;
      final mockClient = MockClient((req) async {
        if (req.url.path == '/ping') {
          return http.Response(
            jsonEncode({'ok': true, 'app': 'dtvsteams-tv', 'name': '客廳電視', 'port': 8788}),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path == '/cast' && req.method == 'POST') {
          postedUrl = req.url.toString();
          postedBody = req.body;
          return http.Response(
            jsonEncode({'ok': true}),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not found', 404);
      });

      final sender = TvCastSenderService(httpClient: mockClient);
      const target = TvCastTarget(host: '192.168.1.50', port: 8788);
      final pinged = await sender.pingTarget(target);
      expect(pinged, isNotNull);
      expect(pinged!.name, '客廳電視');

      final err = await sender.sendToTv(
        pinged,
        const TvCastPayload(
          source: GlobalSearchSourceId.girigiri,
          id: 'g99',
          title: '葬送的芙莉蓮',
        ),
      );
      expect(err, isNull);
      expect(postedUrl, 'http://192.168.1.50:8788/cast');
      final decoded = jsonDecode(postedBody!) as Map<String, dynamic>;
      expect(decoded['source'], 'girigiri');
      expect(decoded['id'], 'g99');
    });

    test('TvCastSenderService sendViaPairingCode posts to Cloudflare relay', () async {
      String? relayUrl;
      String? relayBody;
      final mockClient = MockClient((req) async {
        relayUrl = req.url.toString();
        relayBody = req.body;
        return http.Response(
          jsonEncode({'ok': true, 'code': 'A8K2MP', 'seq': 10}),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final sender = TvCastSenderService(httpClient: mockClient);
      expect(TvCastSenderService.normalizePairingCode(' ab-8k2m '), 'AB8K2M');
      expect(TvCastSenderService.normalizePairingCode('12'), isNull);

      final err = await sender.sendViaPairingCode(
        'a8k2mp',
        const TvCastPayload(
          source: GlobalSearchSourceId.duboku,
          id: 'd77',
          title: '繁花',
        ),
      );
      expect(err, isNull);
      expect(relayUrl, TvCastSenderService.cloudRelayUrl);
      final decoded = jsonDecode(relayBody!) as Map<String, dynamic>;
      expect(decoded['action'], 'send');
      expect(decoded['code'], 'A8K2MP');
      expect(decoded['payload']['source'], 'duboku');
      expect(decoded['payload']['id'], 'd77');
    });
  });

  group('TvCastReceiverService Loopback HTTP Tests', () {
    test('receiver handles GET /ping and POST /cast over loopback socket', () async {
      final receiver = TvCastReceiverService();
      final completer = Completer<TvCastPayload>();
      receiver.setOnCastReceived((payload) {
        if (!completer.isCompleted) completer.complete(payload);
      });
      await receiver.start(preferredHttpPort: 0, discoveryPort: 0);
      addTearDown(() async {
        receiver.setOnCastReceived(null);
        await receiver.stop();
      });

      expect(receiver.isRunning, isTrue);
      expect(receiver.port, greaterThan(0));

      Future<String> sendRawHttp(String rawReq) async {
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, receiver.port);
        socket.write(rawReq);
        await socket.flush();
        final chunks = <int>[];
        await socket.forEach(chunks.addAll);
        await socket.close();
        return utf8.decode(chunks);
      }

      final pingResp = await sendRawHttp(
        'GET /ping HTTP/1.1\r\nHost: 127.0.0.1:${receiver.port}\r\nConnection: close\r\n\r\n',
      );
      expect(pingResp, contains('200 OK'));
      expect(pingResp, contains('dtvsteams-tv'));

      final body = jsonEncode({'source': 'kubb', 'id': 'k55', 'title': '慶餘年'});
      final castResp = await sendRawHttp(
        'POST /cast HTTP/1.1\r\n'
        'Host: 127.0.0.1:${receiver.port}\r\n'
        'Content-Type: application/json\r\n'
        'Content-Length: ${utf8.encode(body).length}\r\n'
        'Connection: close\r\n\r\n'
        '$body',
      );
      expect(castResp, contains('200 OK'));
      final captured = await completer.future.timeout(const Duration(seconds: 3));
      expect(captured.source, GlobalSearchSourceId.kubb);
      expect(captured.id, 'k55');
      expect(captured.title, '慶餘年');
    });
  });

  group('Send to TV Widget Tests', () {
    testWidgets('ShareDialog exposes 傳送到電視 button and SendToTvSheet sends via MockClient',
        (tester) async {
      var castCalls = 0;
      final mockClient = MockClient((req) async {
        if (req.url.path == '/cast' && req.method == 'POST') {
          castCalls++;
          return http.Response(
            jsonEncode({'ok': true}),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('error', 404);
      });
      final sender = TvCastSenderService(httpClient: mockClient);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showSendToTvSheet(
                  context,
                  const TvCastPayload(
                    source: GlobalSearchSourceId.duboku,
                    id: 'v-12',
                    title: '測試劇集',
                  ),
                  senderService: sender,
                ),
                child: const Text('Open Cast'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Cast'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('傳送到電視 (Send to TV)'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('send_to_tv_host_input')));
      await tester.enterText(find.byKey(const Key('send_to_tv_host_input')), '192.168.1.42');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('send_to_tv_manual_btn')));
      await tester.tap(find.byKey(const Key('send_to_tv_manual_btn')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(castCalls, 1);
      expect(find.textContaining('已傳送到 192.168.1.42'), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShareDialog(
              episode: CatalogEpisode(
                id: 'https://srgoideas.com/mr-player-1/',
                title: '分享測試',
                date: '2026-11-08',
                url: 'https://srgoideas.com/mr-player-1/',
                showId: 'mr_player',
                showName: '綜藝玩很大',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('share_dialog_send_to_tv_btn')), findsOneWidget);
      expect(find.text('傳送到電視'), findsOneWidget);
    });
  });
}
