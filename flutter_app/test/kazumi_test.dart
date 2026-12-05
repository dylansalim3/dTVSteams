import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/kazumi/kazumi_models.dart';
import 'package:dtvsteams/kazumi/kazumi_service.dart';

void main() {
  test('KazumiService parses Bangumi subject items and upgrades posters', () {
    expect(KazumiService.extractSubjectId('kzmi_400602'), '400602');
    expect(KazumiService.extractSubjectId('https://bgm.tv/subject/400602'), '400602');
    expect(
      KazumiService.upgradePosterUrl('http://lain.bgm.tv/pic/cover/l/a.jpg'),
      'https://lain.bgm.tv/pic/cover/l/a.jpg',
    );

    final mapped = KazumiService.mapBgmSubjectItem({
      'id': 400602,
      'name': '葬送のフリーレン',
      'name_cn': '葬送的芙莉莲',
      'date': '2023-09-29',
      'eps': 28,
      'platform': 'TV',
      'summary': '<p>冒險故事</p>',
      'rating': {'score': 8.6},
      'images': {'large': 'http://lain.bgm.tv/pic/cover/l/400602.jpg'},
    });
    expect(mapped, isNotNull);
    expect(mapped!.vodKey, 'kzmi_400602');
    expect(mapped.title, '葬送的芙莉莲');
    expect(mapped.score, '8.6');
    expect(mapped.status, '全28話');
    expect(mapped.posterUrl, 'https://lain.bgm.tv/pic/cover/l/400602.jpg');
    expect(mapped.overview, '冒險故事');
  });

  test('KazumiService scores candidate titles and detects catalog identifiers', () {
    final variants = KazumiService.titleVariants({
      'name_cn': '葬送的芙莉莲',
      'name': '葬送のフリーレン',
    });
    expect(KazumiService.scoreCandidateTitle('葬送的芙莉莲', variants), greaterThanOrEqualTo(1000));
    expect(KazumiService.scoreCandidateTitle('完全不相關的番劇', variants), lessThan(220));
    expect(CatalogParser.detectShowId('kzmi_400602'), 'kazumi');
    expect(CatalogParser.detectShowName('kzmi_400602'), 'Kazumi');
    expect(ShowChannels.getShowName('kazumi'), 'Kazumi');
    expect(ShowChannels.getEmoji('kazumi'), '🍙');
    expect(const KazumiFilterState(tag: '奇幻', year: '2024').activeFilterCount, 2);
  });
}
