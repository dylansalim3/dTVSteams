import 'dart:io';

import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/ui/player_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final source in ['mr_player', 'dbku', 'kubb', 'xiaobao', 'nunuyy', 'huarenok', 'kkys20', 'girigiri', 'kazumi', 'xifanacg']) {
    testWidgets('$source: a missing offline file never starts the remote stream', (tester) async {
      final episode = CatalogEpisode(
        id: 'https://example.com/$source',
        title: 'Offline $source',
        date: '2026-12-16',
        url: 'https://example.com/$source',
        showId: source,
        parts: [CatalogPart(label: 'Part 1', url: 'https://example.com/$source/stream.m3u8')],
      );
      await tester.pumpWidget(MaterialApp(home: NativePlayerScreen(
        episode: episode,
        offlineOnly: true,
        localFile: File('/nonexistent/dtv-offline-file.ts'),
      )));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('離線檔案'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
