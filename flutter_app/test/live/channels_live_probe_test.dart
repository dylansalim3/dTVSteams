// ignore_for_file: avoid_print
@TestOn('vm')
library;

import 'dart:io';

import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Opt-in live check of the srgoideas channels:
/// LIVE_PROBE=1 flutter test test/live/channels_live_probe_test.dart
/// PROBE_EPISODES (default 3) sets how many recent episodes per channel.
void main() {
  final enabled = Platform.environment['LIVE_PROBE'] == '1';
  final perChannel = int.tryParse(Platform.environment['PROBE_EPISODES'] ?? '') ?? 3;
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  const ua = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  test('every channel lists episodes whose parts resolve to a playable stream', () async {
    final client = http.Client();
    final failures = <String>[];
    for (final ch in ShowChannels.all) {
      final res = await client.get(Uri.parse(ch.categoryUrl), headers: {'User-Agent': ua}).timeout(const Duration(seconds: 15));
      final eps = res.statusCode == 200
          ? (CatalogParser.parseList(res.body, showId: ch.id, defaultShowName: ch.name)..sort(CatalogParser.compareDateDescending))
          : <CatalogEpisode>[];
      print('PROBE ${ch.id} list=${res.statusCode} episodes=${eps.length}');
      if (eps.isEmpty) failures.add('${ch.id}: no episodes (${res.statusCode})');
      for (final ep in eps.take(perChannel)) {
        final page = await client.get(Uri.parse(ep.url), headers: {'User-Agent': ua}).timeout(const Duration(seconds: 15));
        // Use the parts the app itself builds for a listed episode.
        final parts = ep.parts;
        for (final part in parts) {
          final html = part.url == ep.url ? page.body : (await client.get(Uri.parse(part.url), headers: {'User-Agent': ua})).body;
          String? stream;
          String verdict;
          try {
            stream = await CatalogParser.resolveStreamFromHtml(html, part.url, client: client);
            if (stream == null) {
              verdict = 'NO_STREAM';
            } else {
              final req = http.Request('GET', Uri.parse(stream))
                ..headers.addAll({
                  'User-Agent': ua,
                  'Referer': part.url,
                  'Range': 'bytes=0-1023',
                });
              final r = await client.send(req).timeout(const Duration(seconds: 15));
              final head = String.fromCharCodes((await r.stream.toBytes()).take(16));
              verdict = (r.statusCode == 200 || r.statusCode == 206) ? 'OK ${r.statusCode} ${head.replaceAll('\n', ' ')}' : 'HTTP ${r.statusCode}';
            }
          } catch (e) {
            verdict = 'ERR $e';
          }
          final embed = stream == null ? CatalogParser.parseEmbed(html) : null;
          if (embed != null) verdict = 'EXTERNAL ${embed.watchUrl}';
          print('PROBE   ${ep.date} ${part.label} $verdict ${stream ?? part.url}');
          if (!verdict.startsWith('OK') && !verdict.startsWith('EXTERNAL')) failures.add('${ch.id} ${ep.title} ${part.label}: $verdict ${stream ?? part.url}');
        }
      }
    }
    print('PROBE FAILURES ${failures.length}\n${failures.join('\n')}');
    expect(failures, isEmpty);
  }, skip: enabled ? false : 'set LIVE_PROBE=1', timeout: const Timeout(Duration(minutes: 15)));
}
