import 'package:dtvsteams/catalog/parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

const _dailymotionPage = '''
<div id="playerdiv"><span class="embed-dailymotion"><span data-iframe="&lt;iframe src=&quot;https://geo.dailymotion.com/player/xtv3w.html?video=k38AeJsGmWKi5NCAS84&quot;&gt;&lt;/iframe&gt;">
<img src="https://www.dailymotion.com/thumbnail/video/k38AeJsGmWKi5NCAS84"></span></span></div>
''';

const _youtubePage = '''
<div id="playerdiv"><div class="youtube-player">
<iframe src="https://www.youtube.com/embed/aV3ojhw0Cn0?autoplay=1&#038;rel=0"></iframe></div></div>
''';

void main() {
  group('CatalogParser.parseEmbed', () {
    test('finds a click-to-load Dailymotion player', () {
      final embed = CatalogParser.parseEmbed(_dailymotionPage);
      expect(embed?.provider, CatalogEmbed.dailymotion);
      expect(embed?.videoId, 'k38AeJsGmWKi5NCAS84');
    });

    test('finds a YouTube iframe and builds its watch URL', () {
      final embed = CatalogParser.parseEmbed(_youtubePage);
      expect(embed?.provider, CatalogEmbed.youtube);
      expect(embed?.watchUrl, 'https://www.youtube.com/watch?v=aV3ojhw0Cn0');
    });

    test('ignores embeds outside the player area', () {
      const html = '<div id="playerdiv"><video src="a.mp4"></video></div>'
          '<aside><iframe src="https://www.youtube.com/embed/aV3ojhw0Cn0"></iframe></aside>';
      expect(CatalogParser.parseEmbed(html), isNull);
    });
  });

  group('resolveStreamFromHtml with embeds', () {
    for (final (name, page) in [('YouTube', _youtubePage), ('Dailymotion', _dailymotionPage)]) {
      test('returns null for a $name-only part without any network call', () async {
        final client = MockClient((_) async => fail('unexpected request'));
        final url = await CatalogParser.resolveStreamFromHtml(
          page,
          'https://srgoideas.com/show-2026-12-16/',
          client: client,
        );
        expect(url, isNull);
        expect(CatalogParser.parseEmbed(page)?.providerName, name);
      });
    }
  });
}
