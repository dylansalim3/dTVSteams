import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/kazumi/kazumi_models.dart';
import 'package:dtvsteams/kazumi/kazumi_service.dart';

void main() {
  test('KazumiService parses Bangumi subject items and upgrades posters', () {
    expect(KazumiService.extractSubjectId('kzmi_400602'), '400602');
    expect(KazumiService.extractSubjectId('kzmi_giri_27204'), 'giri_27204');
    expect(KazumiService.detailUrl('giri_27204'), 'https://ani.girigirilove.com/detail/27204');
    expect(KazumiService.detailUrl('xifan_3476'), 'https://next.xifanacg.com/anime/3476');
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

  test('KazumiService falls back to GiriGiri + XifanACG when Bangumi returns MySQL HTML', () async {
    final mockClient = MockClient((req) async {
      final u = req.url.toString();
      if (u.contains('api.bgm.tv/calendar')) {
        return http.Response('<b>Chobits Said</b>: Can not connect to MySQL server', 200);
      }
      if (u.contains('api.bgm.tv')) {
        return http.Response('error', 502);
      }
      if (u.contains('m3u8.girigirilove.com/api.php/Vod/get_list')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 1,
            'info': {
              'total': 1,
              'rows': [
                {
                  'vod_id': 27204,
                  'vod_name': '新 乱马1/2 第三季',
                  'vod_pic': '/upload/ranma.jpg',
                  'vod_remarks': '更新至第1集',
                }
              ],
            },
          })),
          200,
        );
      }
      if (u.contains('m3u8.girigirilove.com/api.php/Vod/get_detail')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'code': 1,
            'info': {
              'vod_id': 27204,
              'type_id': 2,
              'vod_name': '新 乱马1/2 第三季',
              'vod_pic': '/upload/ranma.jpg',
              'vod_play_from': 'chs',
              'vod_play_url': r'第01集$https://akua.girigirilove.com/ranma/01/playlist.m3u8',
            },
          })),
          200,
        );
      }
      if (u.contains('rest/v1/rpc/search_animes')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'id': 3476,
              'title': '借出去的魔力要用【分期还款】强制收回',
              'cover_url': 'https://cdn.example.com/3476.jpg',
              'bangumi_score': 7.5,
              'is_finished': false,
              'current_episodes': 1,
              'total_episodes': 12,
            }
          ])),
          200,
        );
      }
      return http.Response('[]', 200);
    });

    final svc = KazumiService(client: mockClient);
    final home = await svc.fetchHome();
    expect(home, isNotEmpty);
    expect(home.first.items.first.id, 'xifan_3476');

    final cat = await svc.fetchCategory(typeId: 'movie', page: 1);
    expect(cat.items, isNotEmpty);
    expect(cat.items.first.id, 'giri_27204');

    final searched = await svc.search('乱马');
    expect(searched.items.any((it) => it.id == 'giri_27204'), isTrue);

    final detail = await svc.fetchDetail('giri_27204');
    expect(detail.id, 'giri_27204');
    expect(detail.sourceGroups.first.name, '[GiriGiri] chs');
    expect(
      detail.sourceGroups.first.episodes.first.playPath,
      'https://akua.girigirilove.com/ranma/01/playlist.m3u8',
    );
  });
}
