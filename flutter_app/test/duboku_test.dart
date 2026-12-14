import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dtvsteams/catalog/parser.dart';
import 'package:dtvsteams/duboku/duboku_models.dart';
import 'package:dtvsteams/duboku/duboku_service.dart';
import 'package:dtvsteams/main.dart';
import 'package:dtvsteams/services/download_manager.dart';
import 'package:dtvsteams/services/favorites_manager.dart';
import 'package:dtvsteams/services/playback_history_manager.dart';
import 'package:dtvsteams/services/settings_manager.dart';
import 'package:dtvsteams/ui/downloads_screen.dart';
import 'package:dtvsteams/ui/duboku_screen.dart';

const String _sampleHomeHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-panel">
  <div class="myui-panel__head">
    <h3 class="title">热剧推荐</h3>
  </div>
  <ul class="myui-vodlist">
    <li>
      <a class="myui-vodlist__thumb" href="/voddetail/149953.html" title="兰香如故" data-original="https://image.tmdb.org/t/p/w300/test1.jpg">
        <span class="pic-tag"><span class="tag">8.3分</span></span>
        <span class="pic-text">全47集</span>
      </a>
      <h4 class="title"><a href="/voddetail/149953.html" title="兰香如故">兰香如故</a></h4>
      <p class="text">刘学义,谭松韵</p>
    </li>
  </ul>
</div>
<div class="myui-panel">
  <div class="myui-panel__head">
    <h3 class="title">综艺</h3>
    <a class="more text-muted" href="/vodtype/3.html">更多</a>
  </div>
  <ul class="myui-vodlist">
    <li>
      <a class="myui-vodlist__thumb" href="/voddetail/151696.html" title="奔跑吧大湾区篇" data-original="https://image.tmdb.org/t/p/w300/test2.jpg">
        <span class="pic-tag"><span class="tag">8.4分</span></span>
        <span class="pic-text">更至20261128(第2期)</span>
      </a>
      <h4 class="title"><a href="/voddetail/151696.html" title="奔跑吧大湾区篇">奔跑吧大湾区篇</a></h4>
      <p class="text">李晨,郑恺</p>
    </li>
  </ul>
</div>
</body></html>
''';

const String _sampleUpdatesHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-panel">
  <div class="myui-panel-box">
    <div class="col-xs-1">
      <div class="myui-panel_hd"><div class="myui-panel__head"><h3 class="title">综艺最近更新</h3><a class="more" href="/vodtype/3.html">更多</a></div></div>
      <div class="myui-panel_bd">
        <ul class="myui-vodlist__media">
          <li>
            <a class="myui-vodlist__thumb" href="/voddetail/151696.html" title="奔跑吧大湾区篇" data-original="https://image.tmdb.org/t/p/w300/test2.jpg"></a>
            <div class="detail">
              <h4 class="title"><a href="/voddetail/151696.html">奔跑吧大湾区篇</a></h4>
              <p>类型：综艺，地区：大陆</p>
              <p>主演：李晨,郑恺</p>
            </div>
          </li>
        </ul>
      </div>
    </div>
  </div>
</div>
</body></html>
''';

const String _sampleCategoryHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">地区</a></li>
  <li><a class="btn btn-warm" href="/vodshow/3-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/3-%E5%A4%A7%E9%99%86----------.html">大陆</a></li>
  <li><a class="btn" href="/vodshow/3-%E9%9F%A9%E5%9B%BD----------.html">韩国</a></li>
</ul>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">年份</a></li>
  <li><a class="btn btn-warm" href="/vodshow/3-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/3-----------2026.html">2026</a></li>
</ul>
<div class="myui-panel_bd"><ul class="myui-vodlist clearfix">
  <li class="col-lg-8">
    <div class="myui-vodlist__box">
      <a class="myui-vodlist__thumb lazyload" href="/voddetail/151696.html" title="奔跑吧大湾区篇" data-original="https://image.tmdb.org/t/p/w300/hvecmOqaHl0q7VBu7AJw8ieFAz3.jpg">
        <span class="pic-tag pic-tag-top"><span class="tag">8.4分</span></span>
        <span class="pic-text text-right">更至20261128(第2期)</span>
      </a>
      <div class="myui-vodlist__detail">
        <h4 class="title"><a href="/voddetail/151696.html" title="奔跑吧大湾区篇">奔跑吧大湾区篇</a></h4>
        <p class="text">李晨,郑恺,沙溢,白鹿</p>
      </div>
    </div>
  </li>
</ul></div>
<ul class="myui-page text-center clearfix">
  <li class="visible-xs"><a class="btn btn-warm">1/6</a></li>
  <li class="hidden-xs"><a class="btn btn-default" href="/vodshow/3--------6---.html">尾页</a></li>
</ul>
</body></html>
''';

const String _sampleSearchHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-vodlist__media clearfix">
  <li class="clearfix">
    <div class="thumb">
      <a class="myui-vodlist__thumb" href="/voddetail/5120.html" title="奔跑吧 医生" data-original="https://static.dbokutv.com/image/20241231/test.jpg">
        <span class="pic-tag"><span class="tag">7.6分</span></span>
        <span class="pic-text text-right">全30集</span>
      </a>
    </div>
    <div class="detail">
      <h4 class="title"><a class="searchkey" href="/voddetail/5120.html">奔跑吧 医生</a></h4>
      <p><span class="text-muted">导演：</span>王涛涛</p>
      <p><span class="text-muted">主演：</span>佟大为,任素汐</p>
      <p><span class="text-muted">分类：</span>陆剧<span class="split-line"></span><span class="text-muted">地区：</span>大陆<span class="split-line"></span><span class="text-muted">年份：</span>2024</p>
      <p class="hidden-xs"><span class="text-muted">简介：</span>《奔跑吧，医生》线上看。<a href="/voddetail/5120.html">详情 &gt;</a></p>
    </div>
  </li>
</ul>
</body></html>
''';

const String _sampleDetailHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-content__thumb">
  <a class="myui-vodlist__thumb picture" href="/vodplay/151696-1-1.html" title="奔跑吧大湾区篇">
    <img class="lazyload" src="/static/img/loading.png" data-original="https://image.tmdb.org/t/p/w300/hvecmOqaHl0q7VBu7AJw8ieFAz3.jpg" />
  </a>
</div>
<div class="myui-content__detail">
  <h1 class="title">奔跑吧大湾区篇</h1>
  <div id="rating" class="score"><span class="branch">8.4</span></div>
  <p class="data"><span class="text-muted">分类：</span><a href="/vodshow/3-----------.html">综艺</a><span class="text-muted">地区：</span><a href="#">大陆</a><span class="text-muted">年份：</span><a href="#">2026</a></p>
  <p class="data"><span class="text-muted">更新：</span><span class="text-red">2026-11-28 21:27:00</span></p>
  <p class="data"><span class="text-muted">主演：</span><a>李晨</a> <a>白鹿</a></p>
  <p class="data"><span class="text-muted">导演：</span><a>姚译添</a></p>
</div>
<div id="desc"><div class="myui-panel_bd"><span class="data">《奔跑吧大湾区篇》精彩启程！</span></div></div>
<ul class="nav nav-tabs">
  <li class="active"><a href="#playlist1" data-toggle="tab">主線高清</a></li>
  <li><a href="#playlist2" data-toggle="tab">備用線路</a></li>
</ul>
<div class="tab-content">
  <div id="playlist1" class="tab-pane active">
    <ul class="myui-content__list">
      <li><a href="/vodplay/151696-1-1.html">20261121(第1期)</a></li>
      <li><a href="/vodplay/151696-1-2.html">20261128(第2期)</a></li>
    </ul>
  </div>
  <div id="playlist2" class="tab-pane">
    <ul class="myui-content__list">
      <li><a href="/vodplay/151696-2-1.html">第1期備用</a></li>
    </ul>
  </div>
</div>
</body></html>
''';

String _buildPlayHtml(String rawStreamUrl, {int encrypt = 2}) {
  String encoded = rawStreamUrl;
  if (encrypt == 1) {
    encoded = Uri.encodeComponent(rawStreamUrl);
  } else if (encrypt == 2) {
    final esc = rawStreamUrl.replaceAll(':', '%3A');
    encoded = base64Encode(utf8.encode(esc));
  }
  return '''
<!DOCTYPE html><html><body>
<script type="text/javascript">var player_data = {"flag":"play","encrypt":$encrypt,"trysee":5,"link":"/vodplay/151696-1-1.html","url":"$encoded","from":"vidjs25"}</script>
</body></html>
''';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('dtv_duboku_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      return tempDir.path;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.dtvsteams.dtvsteams/storage'), (call) async {
      if (call.method == 'getPublicStorageLocations') {
        return <String, String>{
          'downloads': '${tempDir.path}/Downloads',
          'movies': '${tempDir.path}/Movies',
        };
      }
      if (call.method == 'hasStoragePermission') return true;
      return null;
    });
  });

  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.dtvsteams.dtvsteams/storage'), null);
    try {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('DubokuService HTML, Filter & HLS Parsing', () {
    test('parseHomeHtml and parseRecentUpdatesHtml extract sections', () {
      final homeSections = DubokuService.parseHomeHtml(_sampleHomeHtml);
      expect(homeSections.length, 2);
      expect(homeSections[0].title, '热剧推荐');
      expect(homeSections[0].typeId, isNull);
      expect(homeSections[1].title, '综艺');
      expect(homeSections[1].typeId, 3);
      expect(homeSections[1].items.first.id, '151696');

      final updateSections = DubokuService.parseRecentUpdatesHtml(_sampleUpdatesHtml);
      expect(updateSections.length, 1);
      expect(updateSections.first.title, '综艺最近更新');
      expect(updateSections.first.items.first.region, '大陆');
    });

    test('categoryUrl builds MacCMS filter URL and parseCategoryHtml extracts filters', () {
      final url = DubokuService.categoryUrl(
        3,
        page: 2,
        filter: const DubokuFilterState(sortBy: '人气', area: '大陆', year: '2026'),
      );
      expect(
        url,
        'https://www.dbku.tv/vodshow/3-${Uri.encodeComponent('大陆')}-${Uri.encodeComponent('人气')}------2---2026.html',
      );

      final result = DubokuService.parseCategoryHtml(_sampleCategoryHtml, currentPage: 1);
      expect(result.currentPage, 1);
      expect(result.totalPages, 6);
      expect(result.items.first.id, '151696');
      expect(result.filterGroups.length, 2);
      expect(result.filterGroups[0].key, 'area');
      expect(result.filterGroups[0].options.map((o) => o.value), ['', '大陆', '韩国']);
      expect(result.filterGroups[1].key, 'year');
    });

    test('parseSearchHtml and parseDetailHtml extract full metadata and playlists', () {
      final search = DubokuService.parseSearchHtml(_sampleSearchHtml);
      expect(search.items.first.id, '5120');
      expect(search.items.first.director, '王涛涛');

      final detail = DubokuService.parseDetailHtml(_sampleDetailHtml, '151696');
      expect(detail.title, '奔跑吧大湾区篇');
      expect(detail.sourceGroups.length, 2);
      expect(detail.sourceGroups[0].episodes[1].playPath, '/vodplay/151696-1-2.html');
    });

    test('parseCategoryHtml separates 类型 (type) from 剧情 (class) and parseDetailHtml extracts related panel', () {
      const dramaHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">类型</a></li>
  <li><a class="btn btn-warm" href="/vodshow/2-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/13-----------.html">陆剧</a></li>
  <li><a class="btn" href="/vodshow/15-----------.html">日韩剧</a></li>
</ul>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">剧情</a></li>
  <li><a class="btn btn-warm" href="/vodshow/2-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/2---%E6%82%AC%E7%96%91--------.html">悬疑</a></li>
</ul>
<ul class="myui-vodlist"><li><a class="myui-vodlist__thumb" href="/voddetail/149953.html" title="兰香如故"></a><h4 class="title"><a href="/voddetail/149953.html">兰香如故</a></h4></li></ul>
</body></html>
''';
      final catRes = DubokuService.parseCategoryHtml(dramaHtml);
      expect(catRes.filterGroups.length, 2);
      expect(catRes.filterGroups[0].key, 'type');
      expect(catRes.filterGroups[0].options.map((o) => o.value), ['2', '13', '15']);
      expect(catRes.filterGroups[1].key, 'class');
      expect(catRes.filterGroups[1].options.map((o) => o.value), ['', '悬疑']);

      const detailWithRelated = '''
<!DOCTYPE html><html><body>
<div class="myui-content__detail"><h1 class="title">奔跑吧大湾区篇</h1></div>
<ul class="myui-content__list">
  <li><a href="/vodplay/151696-1-1.html">第1期</a></li>
  <li><a href="/vodplay/151696-1-2.html">第2期</a></li>
  <li><a href="/vodplay/151696-1-3.html">第3期</a></li>
</ul>
<div class="myui-panel-box">
  <div class="myui-panel_hd"><div class="myui-panel__head"><h3 class="title">综艺热播</h3></div></div>
  <div class="myui-panel_bd">
    <ul class="myui-vodlist__media">
      <li><a class="myui-vodlist__thumb" href="/voddetail/151696.html" title="奔跑吧大湾区篇"></a></li>
    </ul>
    <ul class="myui-vodlist__text">
      <li><a href="/voddetail/151696.html" title="奔跑吧大湾区篇"><span class="badge">1</span>奔跑吧大湾区篇</a></li>
      <li><a href="/voddetail/150610.html" title="后会友期"><span class="badge">2</span>后会友期</a></li>
      <li><a href="/voddetail/150210.html" title="现在就出发第4季"><span class="badge">3</span>现在就出发第4季</a></li>
    </ul>
  </div>
</div>
</body></html>
''';
      final parsed = DubokuService.parseDetailHtml(detailWithRelated, '151696');
      expect(parsed.relatedTitle, '综艺热播');
      expect(parsed.relatedItems.map((e) => e.id), ['150610', '150210']);
      expect(parsed.relatedItems.first.title, '后会友期');
    });

    test('decodePlayerUrl handles encrypt 0, 1, and 2', () {
      const m3u8 = 'https://vid.dbokutv.com/20261122/abc/chunklist.m3u8';
      expect(DubokuService.decodePlayerUrl(m3u8, encrypt: 0), m3u8);
      expect(DubokuService.decodePlayerUrl(Uri.encodeComponent(m3u8), encrypt: 1), m3u8);

      final playHtml = _buildPlayHtml(m3u8, encrypt: 2);
      expect(DubokuService.parsePlayStreamUrl(playHtml), m3u8);
      expect(CatalogParser.parseStreamUrl(playHtml), m3u8);
    });

    test('parseHlsPlaylist handles master playlists, media segments, and encryption flag', () {
      const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=800000
low/chunklist.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2400000
high/chunklist.m3u8
''';
      final masterInfo = DubokuService.parseHlsPlaylist(
        master,
        Uri.parse('https://vid.dbokutv.com/20261122/abc/playlist.m3u8'),
      );
      expect(masterInfo.isMaster, isTrue);
      expect(masterInfo.variants.first.bandwidth, 2400000);
      expect(masterInfo.variants.first.url, 'https://vid.dbokutv.com/20261122/abc/high/chunklist.m3u8');

      const media = '''
#EXTM3U
#EXT-X-VERSION:3
#EXTINF:10.0,
/20261122/abc/media_0.ts
#EXTINF:10.0,
media_1.ts
''';
      final mediaInfo = DubokuService.parseHlsPlaylist(
        media,
        Uri.parse('https://vid.dbokutv.com/20261122/abc/high/chunklist.m3u8'),
      );
      expect(mediaInfo.isMaster, isFalse);
      expect(mediaInfo.segmentUrls, [
        'https://vid.dbokutv.com/20261122/abc/media_0.ts',
        'https://vid.dbokutv.com/20261122/abc/high/media_1.ts',
      ]);

      const encrypted = '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\nmedia_0.ts';
      final encInfo = DubokuService.parseHlsPlaylist(encrypted, Uri.parse('https://vid.dbokutv.com/chunklist.m3u8'));
      expect(encInfo.hasUnsupportedEncryption, isTrue);
    });

    test('dbkk.cc HK drama catalog, search (玫瑰战争), detail & /dbkp/ Cantonese stream parsing', () async {
      const dbkkHkHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">年份</a></li>
  <li><a class="btn" href="/vtype/tv.html?country=hk">全部</a></li>
  <li><a class="btn" href="/vtype/tv.html?year=2026&amp;country=hk">2026</a></li>
</ul>
<ul class="myui-vodlist">
  <li>
    <div class="myui-vodlist__box">
      <a class="myui-vodlist__thumb" href="/detail/202673828" title="玫瑰战争" data-original="/lp/s/202673828.jpg">
        <span class="pic-text text-right">第25集</span>
      </a>
      <div class="myui-vodlist__detail">
        <h4 class="title"><a href="/detail/202673828" title="玫瑰战争">玫瑰战争</a></h4>
      </div>
    </div>
  </li>
</ul>
<ul class="myui-page">
  <li><a href="/vtype/tv.html?country=hk&amp;page=2">2</a></li>
  <li><a href="/vtype/tv.html?country=hk&amp;page=4">4</a></li>
</ul>
</body></html>
''';
      const dbkkSearchHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-vodlist__media" id="searchList">
  <li>
    <div class="thumb">
      <a class="myui-vodlist__thumb" href="/detail/202673828" title="玫瑰战争" data-original="/lp/s/202673828.jpg">
        <span class="pic-tag pic-tag-top"><span class="tag">7.0分</span></span>
        <span class="pic-text text-right">第25集</span>
      </a>
    </div>
    <div class="detail">
      <h4 class="title"><a href="/detail/202673828">玫瑰战争</a></h4>
      <p><span class="text-muted">导演：</span>钟澍佳</p>
      <p><span class="text-muted">主演：</span>杨茜尧, 陈豪, 林夏薇</p>
      <p><span class="text-muted">分类：</span>港台剧 地区：香港 年份：2026</p>
    </div>
  </li>
</ul>
</body></html>
''';
      const dbkkDetailHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-content__thumb"><a class="myui-vodlist__thumb"><img data-original="/lp/s/202673828.jpg"/></a></div>
<div class="myui-content__detail">
  <h1 class="title">玫瑰战争</h1>
  <p class="data"><span class="text-muted">分类：</span><a>港台剧</a><span class="text-muted">地区：</span><a>香港</a><span class="text-muted">年份：</span><a>2026</a></p>
  <p class="data"><span class="text-muted">主演：</span><a>杨茜尧, 陈豪</a></p>
</div>
<ul class="nav nav-tabs"><li><a href="#playlist1">列表</a></li></ul>
<div class="tab-content">
  <div id="playlist1" class="tab-pane active">
    <ul class="myui-content__list">
      <li><a href="/play/202673828-ep25">第25集</a></li>
      <li><a href="/play/202673828-ep1">第1集</a></li>
    </ul>
  </div>
</div>
</body></html>
''';
      const dbkpHtml = '''
<ul class="myui-content__list" id="plays-panel">
  <li><a class="xpbtn" url="https://v.lzcdn27.com/mandarin/index.m3u8">线路LZ 国语</a></li>
  <li><a class="xpbtn" url="https://v.lzcdn27.com/cantonese/index.m3u8">线路LZ 粤语</a></li>
</ul>
''';

      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url.startsWith('https://www.dbkk.cc/vtype/tv.html')) {
          return http.Response(dbkkHkHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.startsWith('https://www.dbkk.cc/vodsearch')) {
          return http.Response(dbkkSearchHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url == 'https://www.dbkk.cc/detail/202673828') {
          return http.Response(dbkkDetailHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url == 'https://www.dbkk.cc/dbkp/202673828/ep1') {
          return http.Response(dbkpHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/vodshow/20-')) {
          return http.Response(_sampleCategoryHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/vodsearch/')) {
          return http.Response('<html><body></body></html>', 200);
        }
        return http.Response('not found', 404);
      });

      final service = DubokuService(client: client);
      final hkResult = await service.fetchCategory(20, page: 1);
      expect(hkResult.totalPages, 4);
      expect(hkResult.items.any((e) => e.title == '玫瑰战争' && e.id == 'cc_202673828'), isTrue);
      expect(hkResult.items.first.posterUrl, 'https://www.dbkk.cc/lp/s/202673828.jpg');
      expect(hkResult.items.any((e) => e.title == '奔跑吧大湾区篇'), isTrue);

      final searchRes = await service.search('玫瑰战争');
      expect(searchRes.items.length, 1);
      expect(searchRes.items.first.title, '玫瑰战争');
      expect(searchRes.items.first.detailUrl, 'https://www.dbkk.cc/detail/202673828');

      expect(DubokuService.extractVodId('dbku_cc_202673828'), 'cc_202673828');
      expect(DubokuService.detailUrl('cc_202673828'), 'https://www.dbkk.cc/detail/202673828');

      final detail = await service.fetchDetail(searchRes.items.first.detailUrl);
      expect(detail.title, '玫瑰战争');
      expect(detail.sourceGroups.first.episodes.first.label, '第1集');
      expect(detail.sourceGroups.first.episodes.first.playPath, '/dbkp/202673828/ep1');

      final streamUrl = await service.fetchPlayStreamUrl(detail.sourceGroups.first.episodes.first.playPath);
      expect(streamUrl, 'https://v.lzcdn27.com/cantonese/index.m3u8');
    });
  });

  group('DownloadManager HLS .ts Download & Unified Library', () {
    late Directory dlDir;

    setUp(() {
      dlDir = Directory.systemTemp.createTempSync('dtv_hls_dl_');
      SettingsManager().resetForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(dlDir.path);
    });

    tearDown(() {
      try {
        if (dlDir.existsSync()) dlDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('downloads HLS m3u8 segments into playable .ts file with Duboku Referer and segment resume', () async {
      final fetchedUrls = <String>[];
      final seg0Bytes = Uint8List.fromList([0x47, 0x01, 0x02, 0x03]);
      final seg1Bytes = Uint8List.fromList([0x47, 0x04, 0x05, 0x06, 0x07]);
      final seg2Bytes = Uint8List.fromList([0x47, 0x08, 0x09]);

      final client = MockClient((req) async {
        final url = req.url.toString();
        fetchedUrls.add(url);
        if (url.contains('/vodplay/')) {
          return http.Response(
            _buildPlayHtml('https://vid.dbokutv.com/ep1/chunklist.m3u8', encrypt: 2),
            200,
          );
        }
        if (url == 'https://vid.dbokutv.com/ep1/chunklist.m3u8') {
          expect(req.headers['Referer'], 'https://www.dbku.tv/');
          return http.Response(
            '#EXTM3U\n#EXTINF:10,\nseg0.ts\n#EXTINF:10,\nseg1.ts\n#EXTINF:10,\nseg2.ts\n',
            200,
          );
        }
        if (url.endsWith('seg0.ts')) return http.Response.bytes(seg0Bytes, 200);
        if (url.endsWith('seg1.ts')) return http.Response.bytes(seg1Bytes, 200);
        if (url.endsWith('seg2.ts')) return http.Response.bytes(seg2Bytes, 200);
        return http.Response('not found', 404);
      });

      final episode = CatalogEpisode(
        id: 'dbku_151696',
        title: '奔跑吧大湾区篇',
        date: '2026',
        url: 'https://www.dbku.tv/voddetail/151696.html',
        showId: 'dbku',
        showName: '獨播庫',
        parts: [
          CatalogPart(label: '第1期', url: 'https://www.dbku.tv/vodplay/151696-1-1.html'),
        ],
      );

      // Pre-seed seg_00000.ts to test segment-level resume!
      final expectedPath = '${dlDir.path}/dbku_2026_奔跑吧大湾区篇_第1期.ts';
      final partsDir = Directory('$expectedPath.hls_parts')..createSync(recursive: true);
      File('${partsDir.path}/seg_00000.ts').writeAsBytesSync(seg0Bytes);

      final ok = await DownloadManager().startDownload(
        episode,
        episode.parts.first,
        client: client,
      );

      expect(ok, isTrue);
      // seg0.ts should NOT have been re-fetched because it was resumed from .hls_parts
      expect(fetchedUrls.any((u) => u.endsWith('seg0.ts')), isFalse);
      expect(fetchedUrls.any((u) => u.endsWith('seg1.ts')), isTrue);
      expect(fetchedUrls.any((u) => u.endsWith('seg2.ts')), isTrue);

      final outFile = File(expectedPath);
      expect(outFile.existsSync(), isTrue);
      expect(outFile.readAsBytesSync(), [...seg0Bytes, ...seg1Bytes, ...seg2Bytes]);
      expect(partsDir.existsSync(), isFalse);
      expect(DownloadManager().isDownloaded('dbku_151696', '第1期', showId: 'dbku', title: '奔跑吧大湾区篇'), isTrue);
    });

    test('startBatchPartsDownload downloads multiple Duboku episodes concurrently', () async {
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('151696-1-1')) {
          return http.Response(_buildPlayHtml('https://vid.dbokutv.com/ep1/chunklist.m3u8', encrypt: 2), 200);
        }
        if (url.contains('151696-1-2')) {
          return http.Response(_buildPlayHtml('https://vid.dbokutv.com/ep2/chunklist.m3u8', encrypt: 2), 200);
        }
        if (url.endsWith('chunklist.m3u8')) {
          return http.Response('#EXTM3U\n#EXTINF:5,\nmedia_0.ts\n', 200);
        }
        if (url.endsWith('media_0.ts')) {
          return http.Response.bytes([0x47, 0x10, 0x20], 200);
        }
        return http.Response('404', 404);
      });

      final episode = CatalogEpisode(
        id: 'dbku_151696',
        title: '奔跑吧大湾区篇',
        date: '2026',
        url: 'https://www.dbku.tv/voddetail/151696.html',
        showId: 'dbku',
        showName: '獨播庫',
        parts: [
          CatalogPart(label: '第1集', url: 'https://www.dbku.tv/vodplay/151696-1-1.html'),
          CatalogPart(label: '第2集', url: 'https://www.dbku.tv/vodplay/151696-1-2.html'),
        ],
      );

      await DownloadManager().startBatchPartsDownload(episode, episode.parts, concurrency: 2, client: client);
      expect(DownloadManager().isDownloaded('dbku_151696', '第1集', showId: 'dbku'), isTrue);
      expect(DownloadManager().isDownloaded('dbku_151696', '第2集', showId: 'dbku'), isTrue);
    });

    testWidgets('DownloadsScreen preserves Duboku episode labels instead of forcing Part 1..3', (tester) async {
      final f1 = File('${dlDir.path}/dbku_2026_奔跑吧大湾区篇_第1集.ts')..writeAsBytesSync([1, 2, 3]);
      final f2 = File('${dlDir.path}/dbku_2026_奔跑吧大湾区篇_第2集.ts')..writeAsBytesSync([4, 5, 6]);
      DownloadManager().addItemForTesting(DownloadItem(
        episodeId: 'dbku_151696',
        episodeTitle: '奔跑吧大湾区篇',
        showId: 'dbku',
        showName: '獨播庫',
        partLabel: '第1集',
        partUrl: 'https://www.dbku.tv/vodplay/151696-1-1.html',
        localFilePath: f1.path,
        date: '2026',
        totalBytes: 3,
        downloadedBytes: 3,
        status: DownloadStatus.completed,
      ));
      DownloadManager().addItemForTesting(DownloadItem(
        episodeId: 'dbku_151696',
        episodeTitle: '奔跑吧大湾区篇',
        showId: 'dbku',
        showName: '獨播庫',
        partLabel: '第2集',
        partUrl: 'https://www.dbku.tv/vodplay/151696-1-2.html',
        localFilePath: f2.path,
        date: '2026',
        totalBytes: 3,
        downloadedBytes: 3,
        status: DownloadStatus.completed,
      ));

      await tester.pumpWidget(const MaterialApp(home: DownloadsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('奔跑吧大湾区篇'), findsOneWidget);
      await tester.tap(find.text('奔跑吧大湾区篇'));
      await tester.pumpAndSettle();

      expect(find.text('第1集'), findsOneWidget);
      expect(find.text('第2集'), findsOneWidget);
      expect(find.text('Part 1'), findsNothing);
    });
  });

  group('Duboku UI Navigation & Screens', () {
    testWidgets('HomeScreen lists Duboku in channel switcher and navigates to DubokuScreen without altering layout', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: HomeScreen(autoRefresh: false)));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('dTV').evaluate().isNotEmpty) break;
      }

      expect(find.text('最新劇集與節目 (Episodes)'), findsOneWidget);
      // Duboku is inside the TV show selector instead of crowding the top-right bar
      expect(find.byKey(const Key('duboku_entry_button')), findsNothing);

      await tester.tap(find.text('綜藝玩很大').first);
      await tester.pumpAndSettle();
      expect(find.text('切換節目頻道 (Channels)'), findsOneWidget);
      expect(find.byKey(const Key('duboku_entry_button')), findsOneWidget);
      expect(find.text('獨播庫'), findsOneWidget);

      // Tapping 獨播庫 navigates to DubokuScreen
      await tester.ensureVisible(find.byKey(const Key('duboku_entry_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('duboku_entry_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DubokuScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DubokuScreen browses Home, Updates, Category with Filters, Detail, Favorite & Batch Download', (WidgetTester tester) async {
      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);

      final requestedUrls = <String>[];
      final client = MockClient((req) async {
        final url = req.url.toString();
        requestedUrls.add(url);
        if (url == 'https://www.dbku.tv/' || url == 'https://www.dbku.tv') {
          return http.Response(_sampleHomeHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/label/new.html')) {
          return http.Response(_sampleUpdatesHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/vodsearch/')) {
          return http.Response(_sampleSearchHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/voddetail/')) {
          return http.Response(_sampleDetailHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        return http.Response(_sampleCategoryHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
      });

      final service = DubokuService(client: client);
      await tester.pumpWidget(MaterialApp(home: DubokuScreen(service: service)));
      await tester.pumpAndSettle();

      // 1. Home view renders sections and 港劇 is the 3rd tab (after 精選, 最近更新)
      expect(find.text('獨播庫'), findsOneWidget);
      expect(find.text('热剧推荐'), findsOneWidget);
      expect(find.text('兰香如故'), findsOneWidget);

      final navChips = tester.widgetList<FilterChip>(find.byType(FilterChip)).toList();
      expect((navChips[0].label as Text).data, '精選');
      expect((navChips[1].label as Text).data, '最近更新');
      expect((navChips[2].label as Text).data, '港劇');

      // 2. Tap 港劇 (3rd tab) -> fetches category 20
      await tester.tap(find.widgetWithText(FilterChip, '港劇'));
      await tester.pumpAndSettle();
      expect(requestedUrls.any((u) => u.contains('/vodshow/20-')), isTrue);

      // 2b. Switch to 最近更新 tab
      await tester.tap(find.widgetWithText(FilterChip, '最近更新'));
      await tester.pumpAndSettle();
      expect(find.text('综艺最近更新'), findsOneWidget);

      // 3. Switch to 綜藝 category -> shows sort & filter bar + pagination
      await tester.tap(find.widgetWithText(FilterChip, '綜藝'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 6'), findsOneWidget);
      expect(find.text('人氣'), findsOneWidget);
      expect(find.text('篩選'), findsOneWidget);

      // 4. Open DubokuDetailScreen
      await tester.tap(find.text('奔跑吧大湾区篇'));
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
      expect(find.text('20261121(第1期)'), findsOneWidget);

      // 5. Toggle favorite
      await tester.tap(find.byTooltip('加入收藏'));
      await tester.pumpAndSettle();
      expect(FavoritesManager().isFavorite('dbku_151696'), isTrue);

      // 6. Open batch download sheet
      await tester.tap(find.byKey(const Key('duboku_batch_download_btn')));
      await tester.pumpAndSettle();
      expect(find.text('選擇下載集數'), findsOneWidget);
      expect(find.text('下載所選 (2 集)'), findsOneWidget);
    });

    testWidgets('Duboku upgrades: type vs class filter, page jump, recent search, episode sort, related shows & batch range', (WidgetTester tester) async {
      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);
      DubokuScreen.clearRecentSearchesForTesting();

      final requestedUrls = <String>[];
      const dramaFilterHtml = '''
<!DOCTYPE html><html><body>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">类型</a></li>
  <li><a class="btn" href="/vodshow/2-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/13-----------.html">陆剧</a></li>
</ul>
<ul class="myui-screen__list">
  <li><a class="text-muted btn">剧情</a></li>
  <li><a class="btn" href="/vodshow/2-----------.html">全部</a></li>
  <li><a class="btn" href="/vodshow/2---%E6%82%AC%E7%96%91--------.html">悬疑</a></li>
</ul>
<div class="myui-panel_bd"><ul class="myui-vodlist clearfix">
  <li><a class="myui-vodlist__thumb" href="/voddetail/149953.html" title="兰香如故"></a><h4 class="title"><a href="/voddetail/149953.html">兰香如故</a></h4></li>
</ul></div>
<ul class="myui-page text-center clearfix">
  <li class="visible-xs"><a class="btn btn-warm">1/6</a></li>
</ul>
</body></html>
''';
      const detailMultiEpHtml = '''
<!DOCTYPE html><html><body>
<div class="myui-content__detail">
  <h1 class="title">兰香如故</h1>
  <p class="data"><span class="text-muted">分类：</span><a>陆剧</a><span class="text-muted">地区：</span><a>大陆</a><span class="text-muted">年份：</span><a>2026</a></p>
  <p class="data"><span class="text-muted">主演：</span><a>谭松韵,刘学义</a></p>
</div>
<div class="myui-content__list"></div>
<ul class="nav nav-tabs"><li class="active"><a href="#p1">主線</a></li></ul>
<div class="tab-content"><div id="p1" class="tab-pane active"><ul class="myui-content__list">
  <li><a href="/vodplay/149953-1-1.html">第1集</a></li>
  <li><a href="/vodplay/149953-1-2.html">第2集</a></li>
  <li><a href="/vodplay/149953-1-3.html">第3集</a></li>
</ul></div></div>
<div class="myui-panel-box">
  <div class="myui-panel_hd"><div class="myui-panel__head"><h3 class="title">陆剧热播</h3></div></div>
  <div class="myui-panel_bd">
    <ul class="myui-vodlist__text">
      <li><a href="/voddetail/5120.html" title="奔跑吧 医生"><span class="badge">1</span>奔跑吧 医生</a></li>
      <li><a href="/voddetail/149953.html" title="兰香如故"><span class="badge">2</span>兰香如故</a></li>
    </ul>
  </div>
</div>
</body></html>
''';

      final client = MockClient((req) async {
        final url = req.url.toString();
        requestedUrls.add(url);
        if (url == 'https://www.dbku.tv/' || url == 'https://www.dbku.tv') {
          return http.Response(_sampleHomeHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/vodsearch/')) {
          return http.Response(_sampleSearchHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('/voddetail/')) {
          return http.Response(detailMultiEpHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (url.contains('---3---')) {
          return http.Response(
            dramaFilterHtml.replaceFirst('1/6', '3/6'),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        return http.Response(dramaFilterHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
      });

      final service = DubokuService(client: client);
      await tester.pumpWidget(MaterialApp(home: DubokuScreen(service: service)));
      await tester.pumpAndSettle();

      // Switch to 連續劇 & open Filter sheet -> pick 类型=陆剧 and 剧情=悬疑 together
      await tester.tap(find.widgetWithText(FilterChip, '連續劇'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('篩選'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '陆剧'));
      await tester.tap(find.widgetWithText(ChoiceChip, '悬疑'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('套用篩選'));
      await tester.pumpAndSettle();

      expect(
        requestedUrls.any((u) => u.contains('/vodshow/13---${Uri.encodeComponent('悬疑')}-----1---.html')),
        isTrue,
      );

      // Page jump dialog from indicator
      await tester.ensureVisible(find.byKey(const Key('duboku_page_indicator')));
      await tester.tap(find.byKey(const Key('duboku_page_indicator')));
      await tester.pumpAndSettle();
      expect(find.text('跳轉頁數 (1 - 6)'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '3');
      await tester.tap(find.text('跳轉'));
      await tester.pumpAndSettle();
      expect(find.text('3 / 6'), findsOneWidget);

      // Search & recent search chip
      await tester.tap(find.byTooltip('搜尋獨播庫'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '医生');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('奔跑吧 医生'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '医生'), findsOneWidget);

      // Open detail page -> verify episode sort toggle, related items, and batch range selector
      await tester.tap(find.text('奔跑吧 医生').first);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('陆剧热播'));
      expect(find.text('陆剧热播'), findsOneWidget);
      expect(find.widgetWithText(ListTile, '兰香如故'), findsOneWidget);
      expect(find.text('正序'), findsOneWidget);

      await tester.tap(find.byKey(const Key('duboku_episode_sort_btn')));
      await tester.pumpAndSettle();
      expect(find.text('倒序'), findsOneWidget);

      final dy1 = tester.getTopLeft(find.text('第1集')).dy;
      final dy3 = tester.getTopLeft(find.text('第3集')).dy;
      expect(dy3, lessThanOrEqualTo(dy1));

      await tester.tap(find.byKey(const Key('duboku_batch_download_btn')));
      await tester.pumpAndSettle();
      expect(find.text('前 10 集'), findsOneWidget);
      expect(find.text('後 10 集'), findsOneWidget);
      expect(find.text('區間選擇'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, '區間選擇'));
      await tester.pumpAndSettle();
      final dialogFields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
      await tester.enterText(dialogFields.at(0), '2');
      await tester.enterText(dialogFields.at(1), '3');
      await tester.tap(find.text('套用'));
      await tester.pumpAndSettle();
      expect(find.text('下載所選 (2 集)'), findsOneWidget);
    });

    testWidgets('Duboku has dedicated scoped History, Bookmark, and Download pages like normal TV shows', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      FavoritesManager().clearForTesting();
      PlaybackHistoryManager().clearForTesting();
      DownloadManager().clearForTesting();
      DownloadManager().setDirectoryForTesting(tempDir.path);

      // Seed 1 normal TV show and 1 Duboku show across Downloads, Favorites, and History
      final tvEp = CatalogEpisode(
        id: 'srgo_001',
        title: 'Normal TV Show Episode',
        date: '2026-11-28',
        url: 'https://srgoideas.com/ep1',
        showId: 'main_show',
        showName: '綜藝玩很大',
        parts: [CatalogPart(label: 'Part 1', url: 'https://srgoideas.com/p1.mp4')],
      );
      final dubokuEp = CatalogEpisode(
        id: 'dbku_151696',
        title: '奔跑吧大湾区篇',
        date: '2026',
        url: 'https://www.dbku.tv/voddetail/151696.html',
        showId: 'dbku',
        showName: '獨播庫',
        parts: [CatalogPart(label: '20261121(第1期)', url: 'https://www.dbku.tv/vodplay/151696-1-1.html')],
      );

      await FavoritesManager().addFavorite(tvEp);
      await FavoritesManager().addFavorite(dubokuEp);

      PlaybackHistoryManager().addRecordForTesting(
        PlaybackRecord(
          episodeId: tvEp.id,
          partLabel: 'Part 1',
          partIndex: 0,
          positionMs: 30000,
          durationMs: 600000,
          updatedAt: DateTime.now(),
          episode: tvEp,
          episodeTitle: tvEp.title,
          showName: tvEp.showName,
        ),
      );
      PlaybackHistoryManager().addRecordForTesting(
        PlaybackRecord(
          episodeId: dubokuEp.id,
          partLabel: '20261121(第1期)',
          partIndex: 0,
          positionMs: 45000,
          durationMs: 1800000,
          updatedAt: DateTime.now(),
          episode: dubokuEp,
          episodeTitle: dubokuEp.title,
          showName: dubokuEp.showName,
        ),
      );

      DownloadManager().addItemForTesting(
        DownloadItem(
          episodeId: tvEp.id,
          episodeTitle: tvEp.title,
          showId: tvEp.showId,
          showName: tvEp.showName,
          partLabel: 'Part 1',
          partUrl: 'https://srgoideas.com/p1.mp4',
          localFilePath: '${tempDir.path}/tv_p1.mp4',
          date: '2026-11-28',
          totalBytes: 1000,
          downloadedBytes: 1000,
          status: DownloadStatus.completed,
        ),
      );
      DownloadManager().addItemForTesting(
        DownloadItem(
          episodeId: dubokuEp.id,
          episodeTitle: dubokuEp.title,
          showId: 'dbku',
          showName: '獨播庫',
          partLabel: '20261121(第1期)',
          partUrl: 'https://www.dbku.tv/vodplay/151696-1-1.html',
          localFilePath: '${tempDir.path}/dbku_ep1.ts',
          date: '2026',
          totalBytes: 2048,
          downloadedBytes: 2048,
          status: DownloadStatus.completed,
        ),
      );

      int homeFetchCount = 0;
      final client = MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('/voddetail/')) {
          return http.Response(_sampleDetailHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
        }
        homeFetchCount++;
        return http.Response(_sampleHomeHtml, 200, headers: {'content-type': 'text/html; charset=utf-8'});
      });

      final service = DubokuService(client: client);
      await tester.pumpWidget(MaterialApp(home: DubokuScreen(service: service)));
      await tester.pumpAndSettle();

      // Top right matches normal TV shows screen spacing with 3 actions: Search, Library, Settings
      expect(find.byKey(const Key('duboku_search_nav_btn')), findsOneWidget);
      expect(find.byKey(const Key('duboku_downloads_nav_btn')), findsOneWidget);
      expect(find.byKey(const Key('duboku_settings_nav_btn')), findsOneWidget);
      expect(find.byKey(const Key('duboku_bookmarks_nav_btn')), findsNothing);
      expect(find.byKey(const Key('duboku_history_nav_btn')), findsNothing);
      expect(tester.takeException(), isNull);

      // 0. Drag-to-refresh triggers refresh on DubokuScreen; Settings has no Refresh button
      final beforeRefreshCount = homeFetchCount;
      await tester.fling(find.text('热剧推荐'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(homeFetchCount, greaterThan(beforeRefreshCount));

      await tester.tap(find.byKey(const Key('duboku_settings_nav_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings_refresh_button')), findsNothing);
      await tester.tap(find.byTooltip('關閉設定'));
      await tester.pumpAndSettle();

      // 1. Open Unified Library (Downloads / Bookmarks / History) -> Downloads tab shows all sources
      await tester.tap(find.byKey(const Key('duboku_downloads_nav_btn')));
      await tester.pumpAndSettle();
      expect(find.text('下載資料夾 (Downloads)'), findsOneWidget);
      expect(find.text('奔跑吧大湾区篇'), findsOneWidget);
      expect(find.text('Normal TV Show Episode'), findsOneWidget);

      // Tapping Download show item opens DownloadShowEpisodesScreen; "查看詳情與更多集數" opens DetailScreen
      await tester.tap(find.text('奔跑吧大湾区篇').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('download_view_more_episodes_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('download_view_more_episodes_btn')));
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
      Navigator.of(tester.element(find.text('劇情簡介'))).pop();
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byKey(const Key('download_view_more_episodes_btn')))).pop();
      await tester.pumpAndSettle();

      // 2. Switch to Bookmarks (收藏) via bottom bar
      await tester.tap(find.textContaining('收藏'));
      await tester.pumpAndSettle();
      expect(find.text('我的收藏 (Favorites)'), findsOneWidget);
      expect(find.text('奔跑吧大湾区篇'), findsOneWidget);
      expect(find.text('Normal TV Show Episode'), findsOneWidget);

      // Tapping Bookmark item navigates to source DetailScreen
      await tester.tap(find.text('奔跑吧大湾区篇').first);
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
      Navigator.of(tester.element(find.text('劇情簡介'))).pop();
      await tester.pumpAndSettle();

      // 3. Switch to History (觀看紀錄) via bottom bar
      await tester.tap(find.text('觀看紀錄'));
      await tester.pumpAndSettle();
      expect(find.text('觀看紀錄'), findsWidgets);
      expect(find.text('奔跑吧大湾区篇'), findsOneWidget);
      expect(find.text('Normal TV Show Episode'), findsOneWidget);

      // 4. Tap Duboku history item -> opens DubokuDetailScreen
      await tester.tap(find.text('奔跑吧大湾区篇').first);
      await tester.pumpAndSettle();
      expect(find.text('劇情簡介'), findsOneWidget);
    });
  });
}
