import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/xifanacg/xifanacg_models.dart';
import 'package:dtvsteams/xifanacg/xifanacg_service.dart';

void main() {
  test('XifanacgService maps anime rows and extracts identifiers', () {
    expect(XifanacgService.extractAnimeId('xfan_3252'), '3252');
    expect(
      XifanacgService.extractAnimeId('https://next.xifanacg.com/anime/3252'),
      '3252',
    );
    expect(XifanacgService.playPathUrl('47463:4'), 'xifan:47463:4');

    final mapped = XifanacgService.mapAnimeRow({
      'id': 3252,
      'title': '葬送的芙莉莲 第二季',
      'cover_url': 'https://cdn.example.com/3252.jpg',
      'bangumi_score': 8.7,
      'is_finished': false,
      'current_episodes': 10,
      'total_episodes': 12,
      'release_year': 2026,
      'actors': ['种崎敦美', '市之濑加那'],
      'anime_type': {'id': 1, 'name': '连载新番'},
      'description': '魔王倒下之後的旅程。',
    });
    expect(mapped, isNotNull);
    expect(mapped!.vodKey, 'xfan_3252');
    expect(mapped.score, '8.7');
    expect(mapped.status, '更新至第10話');
    expect(mapped.categoryName, '连载新番');
    expect(mapped.actors, '种崎敦美 / 市之濑加那');
  });

  test('Xifanacg detects catalog metadata and filter states', () {
    expect(CatalogParser.detectShowId('xfan_3252'), 'xifanacg');
    expect(CatalogParser.detectShowName('xfan_3252'), '稀飯動漫');
    expect(ShowChannels.getShowName('xifanacg'), '稀飯動漫');
    expect(ShowChannels.getEmoji('xifanacg'), '🍜');
    expect(
      const XifanacgFilterState(tag: '奇幻', format: 'tv', year: '2025')
          .activeFilterCount,
      3,
    );

    final sorted = XifanacgService.sortSources([
      {'id': 4, 'code': 'xfxf1', 'name': '稀饭新番主线-1'},
      {'id': 1, 'code': 'AL', 'name': '稀饭新番主线-2'},
      {'id': 2, 'code': 'CS', 'name': '稀饭备用-1'},
    ]);
    expect(sorted.map((s) => s['code']).toList(), ['AL', 'CS', 'xfxf1']);
  });
}
