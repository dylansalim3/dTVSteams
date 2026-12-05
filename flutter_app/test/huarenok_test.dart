import 'package:flutter_test/flutter_test.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/catalog/show_channel.dart';
import 'package:dtvsteams/huarenok/huarenok_models.dart';
import 'package:dtvsteams/huarenok/huarenok_service.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/media_library_row.dart';

void main() {
  test('HuarenokService parses IDs, home, category, search, detail, and player config', () {
    expect(HuarenokService.extractVodId('hrok_205646'), '205646');
    expect(
      HuarenokService.extractVodId('https://huarenok.com/voddetail/205646.html'),
      '205646',
    );
    expect(HuarenokService.normalizeEpisodePath('/vodplay/205646-3-1.html'), '205646-3-1');

    expect(
      HuarenokService.buildCategoryUrl(
        '2',
        page: 2,
        filter: const HuarenokFilterState(
          subtype: '14',
          area: '大陆',
          year: '2026',
          lang: '国语',
          sortBy: 'hits',
        ),
      ),
      'https://huarenok.com/vodshow/14/area/%E5%A4%A7%E9%99%86/year/2026/lang/%E5%9B%BD%E8%AF%AD/by/hits/page/2.html',
    );

    const catHtml = '''
      <div class="ec-casc-list box-width">
        <div class="nav-swiper rel"><div class="filter-text"><span>分类</span></div><ul><li><a href="/vodshow/14.html">大陆剧</a></li></ul></div>
        <div class="nav-swiper rel"><div class="filter-text"><span>地区</span></div><ul><li><a href="/vodshow/2/area/%E5%A4%A7%E9%99%86.html">大陆</a></li></ul></div>
        <div class="nav-swiper rel"><div class="filter-text"><span>年份</span></div><ul><li><a href="/vodshow/2/year/2026.html">2026</a></li></ul></div>
      </div>
      <div class="public-list-box">
        <div class="public-list-div"><a class="public-list-exp" href="/voddetail/205646.html" title="此刻的生活"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /><span class="public-list-prb">06</span></a></div>
        <div class="public-list-button"><a class="time-title" href="/voddetail/205646.html" title="此刻的生活">此刻的生活</a></div>
      </div>
      <div class="page-tip">共80条数据,当前1/2页</div>
    ''';
    final cat = HuarenokService.parseCategoryHtml(catHtml, currentPage: 1);
    expect(cat.items.length, 1);
    expect(cat.items.first.id, '205646');
    expect(cat.items.first.title, '此刻的生活');
    expect(cat.totalPages, 2);
    expect(cat.filterGroups.map((g) => g.key), ['subtype', 'area', 'year']);

    const searchHtml = '''
      <div class="search-box">
        <div class="left"><a href="/voddetail/35865.html"><img data-src="/pic/35865.jpg" /><span class="public-list-prb">40集全</span></a></div>
        <div class="right"><div class="thumb-txt"><a href="/voddetail/35865.html">玫瑰之战</a></div><div class="thumb-else">2022 大陆</div></div>
      </div>
      <div class="page-tip">共10条数据,当前1/1页</div>
    ''';
    final search = HuarenokService.parseSearchHtml(searchHtml);
    expect(search.items.length, 1);
    expect(search.items.first.id, '35865');
    expect(search.items.first.title, '玫瑰之战');
    expect(search.items.first.posterUrl, 'https://huarenok.com/pic/35865.jpg');

    const detailHtml = '''
      <html><head><title>此刻的生活_豆瓣6.3-华人OK影院</title></head><body>
      <div class="detail-pic"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /></div>
      <h1 class="slide-info-title">此刻的生活</h1>
      <div class="slide-info"><a href="/vodsearch/year/2026.html">2026</a><a href="/vodsearch/area/%E5%A4%A7%E9%99%86.html">大陆</a><a href="/vodshow/14/class/%E9%83%BD%E5%B8%82.html">都市</a></div>
      <div class="slide-info"><strong>导演 :</strong><a>胡坤</a></div>
      <div class="slide-info"><strong>演员 :</strong><a>唐嫣</a><a>俞飞鸿</a></div>
      <div id="height_limit">测试剧情</div>
      <div class="anthology-tab"><a class="swiper-slide">官方📱</a></div>
      <ul class="anthology-list-play"><li><a href="/vodplay/205646-1-1.html">01</a></li></ul>
      <h2 class="this-name">相关影片</h2>
      <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/204755.html" title="今天是太阳雨"><img src="https://static.huarenlivewebsite.top/piccdn/olo/tv/204755_image.jpg" /></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/204755.html" title="今天是太阳雨">今天是太阳雨</a></div></div>
      </body></html>
    ''';
    final detail = HuarenokService.parseDetailHtml(detailHtml, 'hrok_205646');
    expect(detail.id, '205646');
    expect(detail.score, '6.3');
    expect(detail.region, '大陆');
    expect(detail.sourceGroups.first.episodes.first.playPath, '205646-1-1');
    expect(detail.relatedItems.first.id, '204755');

    const ecHtml = '''
      <script>let ConFig={"MesData":{"episodeList":{"url":[{"from":"高性能","sid":1,"url":[{"nid":1}]},{"from":"超清4K[限免]","sid":3,"url":[{"nid":1}]}]}},"mt":"tok99","ad_duration_ms":22000,"url":""},box=\$("#player");</script>
    ''';
    final cfg = HuarenokService.extractPlayerConfig(ecHtml, '205646-1-1');
    expect(cfg.mt, 'tok99');
    expect(cfg.adDurationMs, 22000);
    expect(cfg.lines.length, 2);
    expect(cfg.lines[1].playPath, '205646-3-1');

    expect(CatalogParser.detectShowId('hrok_205646'), 'huarenok');
    expect(ShowChannels.getEmoji('huarenok'), '🏮');
    expect(ShowChannels.getShowName('huarenok'), '華人影院');
    expect(DefaultHomePage.fromKey('huarenok'), DefaultHomePage.huarenok);
    expect(detectMediaSource(episodeId: 'hrok_205646'), MediaSourceKind.huarenok);
  });
}
