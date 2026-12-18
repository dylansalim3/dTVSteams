import { afterEach, describe, expect, it, vi } from "vitest";
import {
  convertMpdToHls,
  extractKubbVodKey,
  md5Hex,
  onRequestGet as kubbGet,
  selectKubbStreamUrl,
  signKubbUrl,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/kubb.js";
import {
  extractDubokuVodId,
  onRequestGet as dubokuGet,
  parseDubokuPlayStreamLines,
  parseDubokuPlayStreamUrl,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/duboku.js";
import {
  extractXiaobaoVodId,
  onRequestGet as xiaobaoGet,
  parseXiaobaoDetailHtml,
  parseXiaobaoHomeHtml,
  parseXiaobaoPlayStreamUrl,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/xiaobao.js";
import {
  extractNunuyyVodId,
  onRequestGet as nunuyyGet,
  parseNunuyyCategoryHtml,
  parseNunuyyDetailHtml,
  parseNunuyyHomeHtml,
  parseNunuyyPlayJson,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/nunuyy.js";
import {
  buildHuarenokCategoryUrl,
  extractHuarenokPlayerConfig,
  normalizeHuarenokEpisodePath,
  normalizeHuarenokId,
  onRequestGet as huarenokGet,
  parseHuarenokCategoryHtml,
  parseHuarenokDetailHtml,
  parseHuarenokHomeHtml,
  parseHuarenokSearchHtml,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/huarenok.js";
import {
  buildKkys20CategoryPath,
  extractKkys20VodId,
  onRequestGet as kkys20Get,
  parseKkys20CategoryHtml,
  parseKkys20DetailHtml,
  parseKkys20FilterGroups,
  parseKkys20HomeHtml,
  parseKkys20PlayStreamUrl,
  parseKkys20SearchHtml,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/kkys20.js";
import {
  buildGirigiriFilterGroups,
  extractGirigiriVodId,
  normalizeGirigiriImageUrl,
  onRequestGet as girigiriGet,
  parseGirigiriDetailPayload,
  parseGirigiriListPayload,
  parseGirigiriPlaySources,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/girigiri.js";
// @ts-expect-error Untyped Cloudflare Pages JS module
import { onRequestGet as kazumiGet } from "../functions/api/kazumi.js";
import {
  extractXifanId,
  mapXifanAnimeRow,
  onRequestGet as xifanacgGet,
  sortXifanSources,
// @ts-expect-error Untyped Cloudflare Pages JS module
} from "../functions/api/xifanacg.js";

describe("Duboku & Kubb Cloudflare Edge API Functions", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("computes RFC 1321 MD5 & signs Kubb URLs matching mobile signature format", () => {
    expect(md5Hex("")).toBe("d41d8cd98f00b204e9800998ecf8427e");
    expect(md5Hex("abc")).toBe("900150983cd24fb0d6963f7d28e17f72");
    const signed = signKubbUrl(
      "https://m10.kubb.tv/v3/video/play?cinema=1&id=5984&a=0",
      "PUBKEY",
      "PRIVKEY",
    );
    expect(signed).toContain("&vv=");
    expect(signed).toContain("&pub=PUBKEY");
    expect(extractKubbVodKey("kubb_5984")).toBe("5984");
    expect(extractKubbVodKey("https://www.kubb.tv/play/5984")).toBe("5984");
  });

  it("bypasses injected Kubb pre-roll ad bumpers in selectKubbStreamUrl", () => {
    const selected = selectKubbStreamUrl({
      flvPathList: [
        {
          result: "https://cdn.example.com/vod/anon-123.mp4",
          link: "https://sponsor.example.com",
          isHls: false,
          duration: 20,
          bitrate: 0,
        },
        {
          result: "https://cdn.example.com/vod/promo-0 bitrate.mp4",
          link: "",
          isHls: false,
          duration: 15,
          bitrate: 0,
        },
        {
          result: "https://cdn.example.com/hls/real-movie/index.m3u8",
          link: "",
          isHls: true,
          duration: 5400,
          bitrate: 1400,
        },
      ],
    });
    expect(selected).toBe("https://cdn.example.com/hls/real-movie/index.m3u8");
  });

  it("decodes Duboku MacCMS encrypted URLs and dbkk Cantonese streams", () => {
    expect(extractDubokuVodId("cc_901")).toBe("cc_901");
    expect(extractDubokuVodId("https://www.dbkk.cc/detail/901")).toBe("cc_901");
    expect(extractDubokuVodId("https://www.dbku.tv/voddetail/12345.html")).toBe("12345");

    const enc1Html = `<script>var player_data={"url":"https%3A%2F%2Fcdn.dbku.tv%2Fa.m3u8","encrypt":1}</script>`;
    expect(parseDubokuPlayStreamUrl(enc1Html)).toBe("https://cdn.dbku.tv/a.m3u8");

    const dbkpHtml = `<a class="xpbtn" url="https://cdn.dbkk.cc/mando.m3u8">國語路線</a><a class="xpbtn" url="https://cdn.dbkk.cc/canto.m3u8">粵語主線</a>`;
    expect(parseDubokuPlayStreamUrl(dbkpHtml)).toBe("https://cdn.dbkk.cc/canto.m3u8");
  });

  it("ranks Duboku multi-line CDNs fastest-first and skips known-slow mirrors", () => {
    const html = [
      `<a class="xpbtn" url="https://iqiyi.qqqrst.com/20211031/euruJnft/index.m3u8">线路iqiyi</a>`,
      `<a class="xpbtn" url="https://v.lzcdn24.com/20250626/35243_0615216d/index.m3u8">线路LZ</a>`,
      `<a class="xpbtn" url="https://hn.bfvvs.com/play/BeX21lWb/index.m3u8">线路HN</a>`,
    ].join("");
    const lines = parseDubokuPlayStreamLines(html);
    // Ranked list must lead with the fast lzcdn, never the slow qqqrst mirror.
    expect(lines[0].url).toContain("lzcdn24");
    expect(lines[0].url).not.toContain("qqqrst");
    expect(lines[lines.length - 1].url).toContain("qqqrst");
    // parseDubokuPlayStreamUrl picks the top ranked line.
    expect(parseDubokuPlayStreamUrl(html)).toContain("lzcdn24");
  });

  it("rewrites HLS playlists through edge proxy in /api/duboku?action=hls and /api/kubb?action=hls", async () => {
    const manifest = [
      "#EXTM3U",
      '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"',
      "#EXTINF:6.0,",
      "seg-001.ts",
    ].join("\n");

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response(manifest, {
          status: 200,
          headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        }),
      ),
    );

    const req = new Request(
      "https://dtvsteams.pages.dev/api/kubb?action=hls&url=https%3A%2F%2Fcdn.kubb.tv%2Fvod%2Findex.m3u8",
    );
    const res = await kubbGet({ request: req });
    expect(res.status).toBe(200);
    const text = await res.text();
    expect(text).toContain('/api/kubb?action=hls&url=https%3A%2F%2Fcdn.kubb.tv%2Fvod%2Fkey.bin');
    expect(text).toContain('/api/kubb?action=hls&url=https%3A%2F%2Fcdn.kubb.tv%2Fvod%2Fseg-001.ts');

    const dubReq = new Request(
      "https://dtvsteams.pages.dev/api/duboku?action=hls&url=https%3A%2F%2Fcdn.dbku.tv%2Fvod%2Findex.m3u8",
    );
    const dubRes = await dubokuGet({ request: dubReq });
    expect(dubRes.status).toBe(200);
    const dubText = await dubRes.text();
    expect(dubText).toContain('/api/duboku?action=hls&url=https%3A%2F%2Fcdn.dbku.tv%2Fvod%2Fseg-001.ts');

    const xbReq = new Request(
      "https://dtvsteams.pages.dev/api/xiaobao?action=hls&url=https%3A%2F%2Fcdn.xb.test%2Fvod%2Findex.m3u8",
    );
    const xbRes = await xiaobaoGet({ request: xbReq });
    expect(xbRes.status).toBe(200);
    const xbText = await xbRes.text();
    expect(xbText).toContain('/api/xiaobao?action=hls&url=https%3A%2F%2Fcdn.xb.test%2Fvod%2Fseg-001.ts');
  });

  it("falls back from 403 chunklist.m3u8 to manifest.mpd and synthesizes HLS v7 fMP4 playlists for Kubb", async () => {
    const sampleMpd = `<?xml version="1.0" encoding="UTF-8"?>
<MPD type="static">
  <Period id="0">
    <AdaptationSet id="0" mimeType="video/mp4" width="1024" height="554">
      <SegmentTemplate timescale="90000" media="https://cdn.example.vip/vod/v_$Time$.m4s?tok=1&amp;a=2" initialization="https://cdn.example.vip/vod/v_init.m4s?tok=1&amp;a=2">
        <SegmentTimeline>
          <S t="0" d="900000" r="1"/>
          <S d="450000"/>
        </SegmentTimeline>
      </SegmentTemplate>
      <Representation id="v0" codecs="avc1.64001f" bandwidth="499000"/>
    </AdaptationSet>
    <AdaptationSet id="1" mimeType="audio/mp4" lang="jpn">
      <SegmentTemplate timescale="48000" media="https://cdn.example.vip/vod/a_$Time$.m4s?tok=1" initialization="https://cdn.example.vip/vod/a_init.m4s?tok=1">
        <SegmentTimeline>
          <S t="0" d="480000"/>
        </SegmentTimeline>
      </SegmentTemplate>
      <Representation id="a0" codecs="mp4a.40.2" bandwidth="128000"/>
    </AdaptationSet>
  </Period>
</MPD>`;

    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = String(input);
        if (u.includes("chunklist.m3u8")) {
          return new Response("Forbidden", { status: 403 });
        }
        if (u.includes("manifest.mpd")) {
          return new Response(sampleMpd, {
            status: 200,
            headers: { "Content-Type": "application/dash+xml" },
          });
        }
        return new Response("Not Found", { status: 404 });
      }),
    );

    const masterReq = new Request(
      "https://dtvsteams.pages.dev/api/kubb?action=hls&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fchunklist.m3u8%3Ftok%3D1&ref=https%3A%2F%2Fwww.kubb.tv%2F",
    );
    const masterRes = await kubbGet({ request: masterReq });
    expect(masterRes.status).toBe(200);
    const masterText = await masterRes.text();
    expect(masterText).toContain("#EXT-X-VERSION:7");
    expect(masterText).toContain('#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio"');
    expect(masterText).toContain('track=audio&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fmanifest.mpd%3Ftok%3D1');
    expect(masterText).toContain('/api/kubb?action=hls&track=video&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fmanifest.mpd%3Ftok%3D1');

    const videoReq = new Request(
      "https://dtvsteams.pages.dev/api/kubb?action=hls&track=video&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fmanifest.mpd%3Ftok%3D1&ref=https%3A%2F%2Fwww.kubb.tv%2F",
    );
    const videoRes = await kubbGet({ request: videoReq });
    expect(videoRes.status).toBe(200);
    const videoText = await videoRes.text();
    expect(videoText).toContain('#EXT-X-MAP:URI="/api/kubb?action=hls&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fv_init.m4s%3Ftok%3D1%26a%3D2');
    expect(videoText).toContain("/api/kubb?action=hls&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fv_0.m4s%3Ftok%3D1%26a%3D2");
    expect(videoText).toContain("/api/kubb?action=hls&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fv_900000.m4s%3Ftok%3D1%26a%3D2");
    expect(videoText).toContain("/api/kubb?action=hls&url=https%3A%2F%2Fcdn.example.vip%2Fvod%2Fv_1800000.m4s%3Ftok%3D1%26a%3D2");
    expect(videoText).toContain("#EXTINF:10.000,");
    expect(videoText).toContain("#EXTINF:5.000,");
    expect(videoText).toContain("#EXT-X-ENDLIST");

    expect(convertMpdToHls(sampleMpd, "https://cdn.example.vip/vod/manifest.mpd", "https://www.kubb.tv/", "audio")).toContain(
      "a_init.m4s",
    );
  });

  it("parses XiaobaoTV home sections, detail sources, and MacCMS encrypted playback streams", () => {
    expect(extractXiaobaoVodId("xbtv_45210")).toBe("45210");
    expect(extractXiaobaoVodId("https://xiaobaotv.tv/movie/detail/45210.html")).toBe("45210");
    expect(extractXiaobaoVodId("https://xiaobaotv.tv/movie/play/45210-1-2.html")).toBe("45210");

    const homeHtml = `
      <div class="myui-panel">
        <div class="myui-panel__head">
          <a class="more" href="/index.php/vod/type/id/2.html">更多</a>
          <h3 class="title">熱門連續劇</h3>
        </div>
        <ul class="myui-vodlist">
          <li>
            <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/45210.html" title="光明之路" data-original="/upload/vod/poster.jpg">
              <span class="pic-tag"><span class="tag">9.2</span></span>
              <span class="pic-text">更新至12集</span>
            </a>
            <h4 class="title"><a href="/index.php/vod/detail/id/45210.html">光明之路</a></h4>
            <p class="text">主演：張三,李四</p>
          </li>
        </ul>
      </div>
    `;
    const sections = parseXiaobaoHomeHtml(homeHtml);
    expect(sections.length).toBe(1);
    expect(sections[0].typeId).toBe(2);
    expect(sections[0].items[0]).toMatchObject({
      id: "ibao_45210",
      title: "光明之路",
      posterUrl: "https://ibaotv.com/upload/vod/poster.jpg",
      score: "9.2",
      status: "更新至12集",
    });

    const detailHtml = `
      <div class="myui-content__detail">
        <h1 class="title">光明之路</h1>
      </div>
      <div class="myui-content__thumb">
        <a><img data-original="https://cdn.xb.test/poster.jpg" /></a>
      </div>
      <div class="myui-panel">
        <h3 class="title">主線</h3>
        <ul class="myui-content__list"><li><a href="/index.php/vod/play/id/45210/sid/1/nid/1.html">第01集</a></li></ul>
      </div>
      <div class="myui-panel myui-panel-bg">
        <div class="myui-panel-box">
          <div class="myui-panel__head"><h3 class="title">猜你喜欢</h3></div>
          <div class="tab-content myui-panel_bd">
            <ul id="type" class="myui-vodlist__bd tab-pane fade in active clearfix">
              <li>
                <a class="myui-vodlist__thumb" href="/index.php/vod/detail/id/35267979.html" title="爱·回家" data-original="/upload/vod/rel.webp"></a>
                <h4 class="title"><a href="/index.php/vod/detail/id/35267979.html">爱·回家</a></h4>
              </li>
            </ul>
          </div>
        </div>
      </div>
    `;
    const detail = parseXiaobaoDetailHtml(detailHtml, "ibao_45210");
    expect(detail.title).toBe("光明之路");
    expect(detail.posterUrl).toBe("https://cdn.xb.test/poster.jpg");
    expect(detail.sourceGroups.length).toBe(1);
    expect(detail.sourceGroups[0].episodes[0]).toMatchObject({
      label: "第01集",
      playPath: "/index.php/vod/play/id/45210/sid/1/nid/1.html",
      sid: "1",
      nid: "1",
    });
    expect(detail.relatedTitle).toBe("猜你喜欢");
    expect(detail.relatedItems.length).toBe(1);
    expect(detail.relatedItems[0].id).toBe("ibao_35267979");

    const playHtml = `<script>var player_aaaa={"url":"https%3A%2F%2Fcdn.xb.test%2Fplay%2Fmaster.m3u8","encrypt":1}</script>`;
    expect(parseXiaobaoPlayStreamUrl(playHtml)).toBe("https://cdn.xb.test/play/master.m3u8");
  });

  it("parses Nunuyy home, category filters, detail excluding other, play JSON, and HLS proxy", async () => {
    expect(extractNunuyyVodId("nnvod_202620131")).toBe("202620131");
    expect(extractNunuyyVodId("https://www.nunuyy5.com/vod/202620131.html")).toBe("202620131");
    expect(extractNunuyyVodId("202620131-ep1")).toBe("202620131");

    const homeHtml = `
      <div class="lists lists-thumb-top">
        <header><h3>正在上映</h3><dl><dt>电影</dt><dt>电视剧</dt></dl></header>
        <div class="lists-content"><ul>
          <li><a href="/vod/101.html" class="thumbnail"><img src="/pic2/101.jpg" alt="電影一"></a><h2><a href="/vod/101.html">電影一</a></h2><div class="note"><span>HD</span></div></li>
        </ul></div>
        <div class="lists-content"><ul>
          <li><a href="/vod/202.html" class="thumbnail"><img data-src="/pic2/202.jpg" class="lazy" alt="劇集一"></a><h2><a href="/vod/202.html">劇集一</a></h2><div class="note"><span>第08集</span></div></li>
        </ul></div>
      </div>
      <div class="lists lists-rank"><header><h3>排行榜</h3></header><ul><li><h2><a href="/vod/999.html">Skip</a></h2></li></ul></div>
    `;
    const homeSections = parseNunuyyHomeHtml(homeHtml);
    expect(homeSections.length).toBe(2);
    expect(homeSections[0].title).toBe("正在熱映 · 電影");
    expect(homeSections[0].typeId).toBe("movie");
    expect(homeSections[1].title).toBe("正在熱映 · 電視劇");
    expect(homeSections[1].items[0].posterUrl).toBe("https://www.nunuyy5.com/pic2/202.jpg");

    const catHtml = `
      <div class="lists-content filter">
        <dl><dt>分类:</dt><dd><a href="/type-tv/">全部</a><a href="/type-tv/?genre=ju-qing">剧情</a></dd></dl>
        <dl><dt>年代:</dt><dd><a href="/type-tv/">全部</a><a href="/type-tv/?year=2026">2026</a></dd></dl>
      </div>
      <div class="lists-content">
        <ul>
          <li>
            <a href="/vod/202620131.html" class="thumbnail">
              <img data-src="/pic2/202620131.jpg" alt="不夜港">
              <div class="countrie"><span>2026</span><span>大陆</span></div>
            </a>
            <h2><a href="/vod/202620131.html">不夜港</a></h2>
            <div class="note"><span>第14集</span></div>
            <footer><span class="rate">6.2</span></footer>
          </li>
        </ul>
      </div>
    `;
    const cat = parseNunuyyCategoryHtml(catHtml, 1);
    expect(cat.items.length).toBe(1);
    expect(cat.items[0].remarks).toBe("2026 · 大陆");
    expect(cat.filterGroups.map((g: { key: string; title: string }) => `${g.key}:${g.title}`)).toEqual([
      "genre:類型",
      "year:年份",
    ]);

    const detailHtml = `
      <h1 class="product-title">不夜港 <span>(2026)</span></h1>
      <img src="/pic/202620131.jpg" class="thumb detail-img" />
      <span class="rate">6.2</span>
      <div class="product-excerpt">导演：<span><a>张敖</a></span></div>
      <div class="product-excerpt">主演：<span><a>阳兵卓</a> <a>田轩宁</a></span></div>
      <div class="product-excerpt">剧情简介：<span>繁城故事</span></div>
      <ul id="eps-ul">
        <li class="play-btn" ep_slug="other"><a href="javascript:;">其他版本</a></li>
        <li class="play-btn" ep_slug="ep1"><a href="javascript:;">第01集</a></li>
      </ul>
    `;
    const detail = parseNunuyyDetailHtml(detailHtml, "202620131");
    expect(detail.title).toBe("不夜港");
    expect(detail.year).toBe("2026");
    expect(detail.actors).toBe("阳兵卓, 田轩宁");
    expect(detail.overview).toBe("繁城故事");
    expect(detail.sourceGroups[0].episodes).toHaveLength(1);
    expect(detail.sourceGroups[0].episodes[0].playPath).toBe("202620131-ep1");

    const play = parseNunuyyPlayJson({
      video_plays: [
        { play_data: "https://pptv.qqqrst.com/bad/index.m3u8", src_site: "sdzy2" },
        { play_data: "https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Findex.m3u8", src_site: "bfzy" },
        { play_data: "https://v.lzcdn27.com/2025/index.m3u8", src_site: "lzzy" },
      ],
    }, "202620131-ep1");
    expect(play.streamUrl).toBe("https://v.lzcdn27.com/2025/index.m3u8");
    expect(play.fallbackStreamUrl).toBe("https://v.fengbao14.com/video/index.m3u8");
    expect(play.lines?.map((l: { site: string }) => l.site)).toEqual(["lzzy", "bfzy", "sdzy2"]);
    expect(play.isHls).toBe(true);

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response("#EXTM3U\n#EXTINF:6.0,\nseg-001.ts\n", {
          status: 200,
          headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        }),
      ),
    );
    const nnReq = new Request(
      "https://dtvsteams.pages.dev/api/nunuyy?action=hls&url=https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Findex.m3u8",
    );
    const nnRes = await nunuyyGet({ request: nnReq });
    expect(nnRes.status).toBe(200);
    expect(await nnRes.text()).toContain("/api/nunuyy?action=hls&url=https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Fseg-001.ts");

    const sortedRatingCat = parseNunuyyCategoryHtml(
      `
      <div class="lists-content">
        <ul>
          <li><a href="/vod/203073913.html"><div class="countrie"><span>2030</span></div></a><h2><a>执行外传</a></h2><footer><span class="rate"></span></footer></li>
          <li><a href="/vod/200713126.html"><div class="countrie"><span>2007</span></div></a><h2><a>大明王朝1566</a></h2><footer><span class="rate">9.8</span></footer></li>
          <li><a href="/vod/202620546.html"><div class="countrie"><span>2026</span></div></a><h2><a>太平年</a></h2><footer><span class="rate">8.8</span></footer></li>
          <li><a href="/vod/202627840.html"><div class="countrie"><span>2026</span></div></a><h2><a>生命树</a></h2><footer><span class="rate">8.4</span></footer></li>
          <li><a href="/vod/201957352.html"><div class="countrie"><span>2019</span></div></a><h2><a>摩登家庭</a></h2><footer><span class="rate">9.7</span></footer></li>
        </ul>
      </div>
      `,
      1,
    );
    expect(sortedRatingCat.items.map((x: { id: string }) => x.id)).toEqual([
      "202620546",
      "202627840",
      "201957352",
      "200713126",
      "203073913",
    ]);
  });

  it("parses HuarenOK URLs, home, category, search, detail, player config, and proxies HLS playlists", async () => {
    expect(normalizeHuarenokId("hrok_205646")).toBe("205646");
    expect(normalizeHuarenokId("/voddetail/205646.html")).toBe("205646");
    expect(normalizeHuarenokEpisodePath("/vodplay/205646-3-1.html")).toBe("205646-3-1");
    expect(
      buildHuarenokCategoryUrl({
        typeId: "2",
        page: 2,
        subtype: "14",
        area: "大陆",
        year: "2026",
        lang: "国语",
        by: "hits",
      }),
    ).toBe(
      "https://huarenok.com/vodshow/14/area/%E5%A4%A7%E9%99%86/year/2026/lang/%E5%9B%BD%E8%AF%AD/by/hits/page/2.html",
    );

    const homeHtml = `
      <h2>最新剧集</h2>
      <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/205646.html" title="此刻的生活"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /><span class="public-list-prb">06</span></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/205646.html" title="此刻的生活">此刻的生活</a></div></div>
    `;
    const home = parseHuarenokHomeHtml(homeHtml);
    expect(home.length).toBe(1);
    expect(home[0].typeId).toBe("2");
    expect(home[0].items[0].id).toBe("205646");

    const catHtml = `
      <div class="ec-casc-list box-width">
        <div class="nav-swiper rel"><div class="filter-text"><span>分类</span></div><ul><li><a href="/vodshow/14.html">大陆剧</a></li></ul></div>
        <div class="nav-swiper rel"><div class="filter-text"><span>年份</span></div><ul><li><a href="/vodshow/2/year/2026.html">2026</a></li></ul></div>
      </div>
      <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/205646.html" title="此刻的生活"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /><span class="public-list-prb">06</span></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/205646.html" title="此刻的生活">此刻的生活</a></div></div>
      <div class="page-tip">共40条数据,当前1/2页</div>
    `;
    const cat = parseHuarenokCategoryHtml(catHtml, 1, "2");
    expect(cat.items[0].id).toBe("205646");
    expect(cat.items[0].posterUrl).toBe("https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg");
    expect(cat.totalPages).toBe(2);
    expect(cat.filterGroups.map((g: { key: string }) => g.key)).toEqual(["subtype", "year"]);

    const searchHtml = `
      <div class="public-list-box search-box flex rel"><div class="left"><a href="/voddetail/35865.html"><img data-src="/pic/35865.jpg" /><span class="public-list-prb">40集全</span></a></div><div class="right"><div class="thumb-txt"><a href="/voddetail/35865.html">玫瑰之战</a></div><div class="thumb-else">2022 大陆</div></div></div>
      <div class="page-tip">共10条数据,当前1/1页</div>
    `;
    const sr = parseHuarenokSearchHtml(searchHtml, 1);
    expect(sr.items[0].id).toBe("35865");

    const detailHtml = `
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
    `;
    const detail = parseHuarenokDetailHtml(detailHtml, "hrok_205646");
    expect(detail.title).toBe("此刻的生活");
    expect(detail.score).toBe("6.3");
    expect(detail.relatedItems[0].id).toBe("204755");

    const playerHtml = `<script>let ConFig={"MesData":{"episodeList":{"url":[{"from":"高性能","sid":1,"url":[{"nid":1}]},{"from":"超清4K[限免]","sid":3,"url":[{"nid":1}]}]}},"mt":"tok123","ad_duration_ms":22000,"url":""},box=$("#player");</script>`;
    const cfg = extractHuarenokPlayerConfig(playerHtml, "205646-1-1");
    expect(cfg.mt).toBe("tok123");
    expect(cfg.lines.map((l: { site: string; playPath: string }) => `${l.site}:${l.playPath}`)).toEqual([
      "sid_1:205646-1-1",
      "sid_3:205646-3-1",
    ]);

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response("#EXTM3U\n#EXTINF:10.0,\nmedia_0.ts?token=abc\n", {
          status: 200,
          headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        }),
      ),
    );
    const hrReq = new Request(
      "https://dtvsteams.pages.dev/api/huarenok?action=hls&url=https%3A%2F%2Fhuavod.com%2Flink%2Fpenny.m3u8",
    );
    const hrRes = await huarenokGet({ request: hrReq });
    expect(hrRes.status).toBe(200);
    expect(await hrRes.text()).toContain(
      "/api/huarenok?action=hls&url=https%3A%2F%2Fhuavod.com%2Flink%2Fmedia_0.ts%3Ftoken%3Dabc",
    );
  });

  it("parses KKYS20 (可可影視) ids, home, category, search, detail lines, play m3u8, and proxies HLS", async () => {
    expect(extractKkys20VodId("kkys_337538")).toBe("337538");
    expect(extractKkys20VodId("/detail/337538.html")).toBe("337538");
    expect(extractKkys20VodId("/play/337538-4-2118510.html")).toBe("337538");

    const card = `<a href="/detail/337538.html" class="v-item"><div class="v-item-main"><div class="v-item-cover" id="itemCoverImg"><img class="lazy lazyload" data-original="https://vf.jzxjlj.com/vod_pc_static_kkdy/images/p/logo_placeholder_vertical.png" src="https://vf.jzxjlj.com/vod_pc_static_kkdy/images/p/logo_placeholder_vertical.png" id="noneCoverImg"><img class="lazy lazyload" data-original="/vod1/vod/cover/20260505/21/36/03/a7ac8c86b5dcfe64a124b5ddf5160e8c.webp" src="https://vf.jzxjlj.com/vod_pc_static_kkdy/images/p/logo_placeholder_vertical.png"></div><div class="v-item-top"><div class="v-item-top-left"><span>豆瓣:5.0分</span></div></div><div class="v-item-bottom"><span>TC</span></div></div><div class="v-item-footer"><div class="v-item-title" style="display: none">可可影视-kekys.com</div><div class="v-item-title">泥面人</div></div></a>`;

    const homeHtml = `<div class="section-box fs-margin-section"><div class="section-header"><div class="left"><div class="section-header-title">近期热门电影</div></div></div><div class="section-main fs-margin-top">${card}</div></div><div id="units_footer" class="anchor_banner"></div>`;
    const home = parseKkys20HomeHtml(homeHtml);
    expect(home.length).toBe(1);
    expect(home[0].title).toBe("近期热门电影");
    expect(home[0].items[0].id).toBe("337538");
    expect(home[0].items[0].title).toBe("泥面人");
    expect(home[0].items[0].posterUrl).toBe(
      "https://vres.jzxjlj.com/vod1/vod/cover/20260505/21/36/03/a7ac8c86b5dcfe64a124b5ddf5160e8c.webp",
    );
    expect(home[0].items[0].score).toBe("豆瓣:5.0分");

    const cat = parseKkys20CategoryHtml(`<div class="module-box-inner">${card}</div>`, 1);
    expect(cat.items[0].id).toBe("337538");
    // < 40 cards on a page ⇒ treated as the last page
    expect(cat.totalPages).toBe(1);

    // /show/ filter URL builder + filter-box parser + pager detection
    expect(buildKkys20CategoryPath("home", 1)).toBe("/");
    expect(buildKkys20CategoryPath("new", 1)).toBe("/label/new.html");
    expect(buildKkys20CategoryPath("new", 2)).toBe("/new/2.html");
    expect(buildKkys20CategoryPath("1", 1)).toBe("/show/1------1.html");
    expect(
      buildKkys20CategoryPath("1", 2, {
        class: "剧情",
        area: "中国大陆",
        lang: "国语",
        year: "2025",
        by: "4",
      }),
    ).toBe("/show/1-%E5%89%A7%E6%83%85-%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86-%E5%9B%BD%E8%AF%AD-2025-4-2.html");

    const filteredShowHtml = `
      <div class="filter-box fs-margin-section">
        <div class="filter-row">
          <div class="filter-row-side"><strong>类型:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">类型</a>
            <a href="/show/2-%E5%89%A7%E6%83%85----3-1.html" class="filter-item ">剧情</a>
          </div>
        </div>
        <div class="filter-row">
          <div class="filter-row-side"><strong>地区:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">地区</a>
            <a href="/show/2--%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86---3-1.html" class="filter-item ">大陆</a>
          </div>
        </div>
        <div class="filter-row">
          <div class="filter-row-side"><strong>语言:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">全部</a>
            <a href="/show/2---%E5%9B%BD%E8%AF%AD--3-1.html" class="filter-item ">国语</a>
          </div>
        </div>
        <div class="filter-row">
          <div class="filter-row-side"><strong>年份:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">全部</a>
            <a href="/show/2----2010_2019-3-1.html" class="filter-item ">10年代</a>
          </div>
        </div>
        <div class="filter-row">
          <div class="filter-row-side"><strong>排序:</strong></div>
          <div class="filter-row-main">
            <a href="/show/2-----3-1.html" class="filter-item filter-item-active">最热</a>
          </div>
        </div>
      </div>
      <div class="module-box-inner">${card}</div>
      <div class="pagenation-box fs-margin-section"><a href="/show/2-----3-2.html" class="page-item-next">下一页</a></div>
    `;
    const filteredCat = parseKkys20CategoryHtml(filteredShowHtml, 1);
    expect(filteredCat.totalPages).toBe(2);
    expect(filteredCat.filterGroups.map((g: { key: string }) => g.key)).toEqual([
      "class",
      "area",
      "lang",
      "year",
    ]);
    expect(filteredCat.filterGroups[0].options).toEqual([
      { label: "全部", value: "" },
      { label: "剧情", value: "剧情" },
    ]);
    expect(filteredCat.filterGroups[1].options).toEqual([
      { label: "全部", value: "" },
      { label: "大陆", value: "中国大陆" },
    ]);
    expect(filteredCat.filterGroups[3].options).toEqual([
      { label: "全部", value: "" },
      { label: "10年代", value: "2010_2019" },
    ]);
    expect(parseKkys20FilterGroups(filteredShowHtml).length).toBe(4);

    const catFetchMock = vi.fn(async () => new Response(filteredShowHtml, { status: 200 }));
    vi.stubGlobal("fetch", catFetchMock);
    const kkCatReq = new Request(
      "https://dtvsteams.pages.dev/api/kkys20?action=category&typeId=1&class=%E5%89%A7%E6%83%85&area=%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86&lang=%E5%9B%BD%E8%AF%AD&year=2025&by=4&page=2",
    );
    const kkCatRes = await kkys20Get({ request: kkCatReq });
    expect(kkCatRes.status).toBe(200);
    expect(catFetchMock).toHaveBeenCalledWith(
      "https://www.kkys20.com/show/1-%E5%89%A7%E6%83%85-%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86-%E5%9B%BD%E8%AF%AD-2025-4-2.html",
      expect.any(Object),
    );
    const kkCatJson = await kkCatRes.json();
    expect(kkCatJson.filterGroups.length).toBe(4);

    const searchCard = `<a href="/detail/337538.html" class="search-result-item"><div class="search-result-item-header"><div>电影</div></div><div class="search-result-item-ctn"><div class="search-result-item-side"><div class="search-result-item-pic"><img class="lazy lazyload" data-original="/vod1/vod/cover/20260505/21/36/03/a7ac8c86b5dcfe64a124b5ddf5160e8c.webp" alt="泥面人" title="泥面人"><img data-original="https://vf.jzxjlj.com/vod_pc_static_kkdy/images/p/logo_placeholder_vertical.png" id="noneCoverImg"></div></div><div class="search-result-item-main" id="vodInfo"><div class="title">泥面人</div><div class="tags"></div></div></div></a>`;
    const sr = parseKkys20SearchHtml(searchCard, 1);
    expect(sr.items[0].id).toBe("337538");
    expect(sr.items[0].title).toBe("泥面人");
    expect(sr.items[0].remarks).toBe("电影");

    const detailHtml = `<html><head><title>泥面人-高清免费在线观看-可可影视</title></head><body>
      <div class="detail-pic"><img class="lazy lazyload" data-original="/vod1/vod/cover/20260505/21/36/03/a7ac8c86b5dcfe64a124b5ddf5160e8c.webp" alt="泥面人"></div>
      <div class="detail-title"><strong>𝕜𝕜𝕪𝕤𝟘𝟙.𝕔𝕠𝕞</strong><strong>泥面人</strong><strong>𝕜𝕜𝕪𝕤𝟘𝟙.𝕔𝕠𝕞</strong></div>
      <div class="detail-tags fs-margin-top"><a href="/show/1----2026--.html" class="detail-tags-item">2026</a><a href="/show/1--美国----.html" class="detail-tags-item">美国</a></div>
      <div class="detail-desc"><p>意外面部毁容的演员……</p></div>
      <div class="detail-info-row"><div class="detail-info-row-side">导演:</div><div class="detail-info-row-main"><a>詹姆斯·瓦特金斯</a></div></div>
      <div class="detail-info-row"><div class="detail-info-row-side">演员:</div><div class="detail-info-row-main"><a>汤姆·里斯·哈里斯 / 娜奥米·阿基</a></div></div>
      <div class="detail-info-row"><div class="detail-info-row-side">备注:</div><div class="detail-info-row-main">TC</div></div>
      <div class="source-list-box-main">
        <a href="#" class="source-item source-item-active"><span class="source-item-label">4K</span><span class="source-item-sublabel">秒播/4K</span></a>
        <a href="#" class="source-item "><span class="source-item-label">FF线路</span><span class="source-item-sublabel">播放快/高清</span></a>
      </div>
      <div class="episode-list-box-main">
        <div class="episode-list" style=""><a href="/play/337538-35-3699991.html" class="episode-item" data-index="1"><span>TC</span></a></div>
        <div class="episode-list" style="display: none;"><a href="/play/337538-4-2118510.html" class="episode-item" data-index="1"><span>HD中字</span></a></div>
      </div>
      <div class="section-box fs-margin-section">
        <div class="section-header-title">好片推荐</div>
        <div class="module-box-inner">${card}<a href="/detail/4954.html" class="v-item"><div class="v-item-title">推薦好片B</div></a></div>
      </div>
    </body></html>`;
    const detail = parseKkys20DetailHtml(detailHtml, "337538");
    expect(detail.title).toBe("泥面人");
    expect(detail.year).toBe("2026");
    expect(detail.region).toBe("美国");
    expect(detail.director).toBe("詹姆斯·瓦特金斯");
    expect(detail.status).toBe("TC");
    expect(detail.sourceGroups.length).toBe(2);
    expect(detail.sourceGroups[0].name).toBe("4K");
    expect(detail.sourceGroups[0].episodes[0].playPath).toBe("337538-35-3699991");
    expect(detail.sourceGroups[1].name).toBe("FF线路");
    expect(detail.sourceGroups[1].episodes[0].playPath).toBe("337538-4-2118510");
    expect(detail.relatedTitle).toBe("好片推薦");
    expect(detail.relatedItems.map((r: { id: string }) => r.id)).toEqual(["4954"]);

    // APP-only line has src:"" → empty; playable line embeds the m3u8.
    expect(parseKkys20PlayStreamUrl(`const playSource = { src: "", type: "application/x-mpegURL" }`)).toBe("");
    expect(
      parseKkys20PlayStreamUrl(
        `const playSource = { src: "https://super.ffzy-online6.com/20261203/47145_f63b7375/index.m3u8", type: "application/x-mpegURL" }`,
      ),
    ).toBe("https://super.ffzy-online6.com/20261203/47145_f63b7375/index.m3u8");

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response("#EXTM3U\n#EXTINF:10.0,\nseg-001.ts\n", {
          status: 200,
          headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        }),
      ),
    );
    const kkReq = new Request(
      "https://dtvsteams.pages.dev/api/kkys20?action=hls&url=https%3A%2F%2Fsuper.ffzy-online6.com%2F20261203%2F47145_f63b7375%2Findex.m3u8",
    );
    const kkRes = await kkys20Get({ request: kkReq });
    expect(kkRes.status).toBe(200);
    expect(await kkRes.text()).toContain(
      "/api/kkys20?action=hls&url=https%3A%2F%2Fsuper.ffzy-online6.com%2F20261203%2F47145_f63b7375%2Fseg-001.ts",
    );
  });

  it("parses GiriGiri愛 ids, posters, list, detail, play sources, filters, and proxies HLS", async () => {
    expect(extractGirigiriVodId("giri_27117")).toBe("27117");
    expect(extractGirigiriVodId("https://ani.girigirilove.com/detail/27117")).toBe("27117");
    expect(extractGirigiriVodId("27117-0-1")).toBe("27117");
    expect(normalizeGirigiriImageUrl("upload/vod/20260702-1/cover.webp")).toBe(
      "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp",
    );
    expect(normalizeGirigiriImageUrl("https://jpg.girigirilove.net/upload/a.webp")).toBe(
      "https://jpg.girigirilove.com/upload/a.webp",
    );

    const listPayload = {
      code: 1,
      info: {
        total: 48,
        rows: [
          {
            vod_id: 27117,
            vod_name: "我家的弟弟们 &amp; 日常",
            vod_pic: "upload/vod/20260702-1/cover.webp",
            vod_score: "9.0",
            vod_remarks: "更新至22集",
            vod_actor: "大空直美",
            vod_area: "七月",
            vod_year: "2026",
            vod_blurb: "溫馨家庭喜劇",
          },
        ],
      },
    };
    const page = parseGirigiriListPayload(listPayload, 1, 24, "日番");
    expect(page.totalPages).toBe(2);
    expect(page.items.length).toBe(1);
    expect(page.items[0].id).toBe("27117");
    expect(page.items[0].title).toBe("我家的弟弟们 & 日常");
    expect(page.items[0].posterUrl).toBe(
      "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp",
    );
    expect(page.items[0].categoryName).toBe("日番");

    const groups = parseGirigiriPlaySources(
      "26861",
      "chs$$$DB",
      "第01集$https://akua.girigirilove.com/chs/01/playlist.m3u8#第02集$https://akua.girigirilove.com/chs/02/playlist.m3u8$$$1080P$https://akua.girigirilove.com/db/01/playlist.m3u8",
    );
    expect(groups.length).toBe(2);
    expect(groups[0].name).toBe("chs");
    expect(groups[0].episodes.length).toBe(2);
    expect(groups[0].episodes[0].playPath).toBe(
      "https://akua.girigirilove.com/chs/01/playlist.m3u8",
    );
    expect(groups[1].name).toBe("DB");

    const detail = parseGirigiriDetailPayload(
      {
        code: 1,
        info: {
          vod_id: 26861,
          type_id: 21,
          vod_name: "鬼灭之刃：无限城篇",
          vod_pic: "upload/vod/2025/cover.webp",
          vod_score: "9.5",
          vod_area: "七月",
          vod_year: "2025",
          vod_remarks: "1080P",
          vod_content: "<p>鬼殺隊决战无限城。</p>",
          vod_play_from: "chs",
          vod_play_url: "1080P$https://akua.girigirilove.com/demo/playlist.m3u8",
        },
      },
      "giri_26861",
    );
    expect(detail.id).toBe("26861");
    expect(detail.categoryName).toBe("劇場版");
    expect(detail.overview).toBe("鬼殺隊决战无限城。");
    expect(detail.sourceGroups[0].episodes[0].playPath).toBe(
      "https://akua.girigirilove.com/demo/playlist.m3u8",
    );

    const filterGroups = buildGirigiriFilterGroups();
    expect(filterGroups.map((g: { key: string }) => g.key)).toEqual([
      "class",
      "area",
      "year",
      "version",
      "state",
      "lang",
    ]);

    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = String(input);
        if (u.includes("/Vod/get_detail")) {
          return new Response(
            JSON.stringify({
              code: 1,
              info: {
                vod_id: 26861,
                type_id: 21,
                vod_name: "鬼滅之刃 劇場版",
                vod_play_from: "chs",
                vod_play_url: "1080P$https://akua.girigirilove.com/demo/playlist.m3u8",
              },
            }),
            { status: 200 },
          );
        }
        return new Response(
          JSON.stringify({
            code: 1,
            info: {
              total: 2,
              rows: [
                { vod_id: 26861, type_id: 21, vod_name: "鬼滅之刃 劇場版", vod_pic: "upload/a.jpg" },
                { vod_id: 26862, type_id: 21, vod_name: "咒術迴戰 劇場版", vod_pic: "upload/b.jpg" },
              ],
            },
          }),
          { status: 200 },
        );
      }),
    );
    const giriDetailRes = await girigiriGet({
      request: new Request("https://dtvsteams.pages.dev/api/girigiri?action=detail&id=26861"),
    });
    expect(giriDetailRes.status).toBe(200);
    const giriDetailJson = await giriDetailRes.json();
    expect(giriDetailJson.detail.relatedTitle).toBe("相關推薦");
    expect(giriDetailJson.detail.relatedItems.map((r: { id: string }) => r.id)).toEqual(["26862"]);

    const playRes = await girigiriGet({
      request: new Request(
        "https://dtvsteams.pages.dev/api/girigiri?action=play&path=" +
          encodeURIComponent("https://akua.girigirilove.com/demo/playlist.m3u8"),
      ),
    });
    expect(playRes.status).toBe(200);
    const playJson = await playRes.json();
    expect(playJson.ok).toBe(true);
    expect(playJson.streamUrl).toBe("https://akua.girigirilove.com/demo/playlist.m3u8");
    expect(playJson.isHls).toBe(true);

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        new Response("#EXTM3U\n#EXTINF:5.0,\n0000.ts\n", {
          status: 200,
          headers: { "Content-Type": "application/vnd.apple.mpegurl" },
        }),
      ),
    );
    const hlsRes = await girigiriGet({
      request: new Request(
        "https://dtvsteams.pages.dev/api/girigiri?action=hls&url=https%3A%2F%2Fakua.girigirilove.com%2Fdemo%2Fplaylist.m3u8",
      ),
    });
    expect(hlsRes.status).toBe(200);
    expect(await hlsRes.text()).toContain(
      "/api/girigiri?action=hls&url=https%3A%2F%2Fakua.girigirilove.com%2Fdemo%2F0000.ts",
    );
  });

  it("handles Kazumi Bangumi catalog, KazumiRules source aggregation, and Xifan/GiriGiri playback", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("api.bgm.tv/calendar")) {
          return new Response(
            JSON.stringify([
              {
                weekday: { id: 6, cn: "星期六" },
                items: [
                  {
                    id: 400602,
                    name: "葬送のフリーレン",
                    name_cn: "葬送的芙莉莲",
                    air_date: "2023-09-29",
                    eps: 28,
                    images: { large: "http://lain.bgm.tv/pic/cover/l/400602.jpg" },
                    rating: { score: 8.6 },
                  },
                ],
              },
            ]),
            { status: 200 },
          );
        }
        if (u.includes("api.bgm.tv/v0/search/subjects")) {
          return new Response(
            JSON.stringify({
              total: 1,
              data: [
                {
                  id: 400602,
                  name: "葬送のフリーレン",
                  name_cn: "葬送的芙莉莲",
                  date: "2023-09-29",
                  eps: 28,
                  images: { large: "http://lain.bgm.tv/pic/cover/l/400602.jpg" },
                  rating: { score: 8.6 },
                  summary: "勇者一行",
                },
              ],
            }),
            { status: 200 },
          );
        }
        if (u.includes("/v0/subjects/400602/subjects")) {
          return new Response(JSON.stringify([]), { status: 200 });
        }
        if (u.includes("/v0/subjects/400602")) {
          return new Response(
            JSON.stringify({
              id: 400602,
              name: "葬送のフリーレン",
              name_cn: "葬送的芙莉莲",
              date: "2023-09-29",
              eps: 28,
              images: { large: "http://lain.bgm.tv/pic/cover/l/400602.jpg" },
              rating: { score: 8.6 },
              summary: "<p>魔法旅程</p>",
              tags: [{ name: "奇幻" }],
            }),
            { status: 200 },
          );
        }
        if (u.includes("m3u8.girigirilove.com/api.php/Vod/get_list")) {
          return new Response(
            JSON.stringify({ code: 1, info: { rows: [{ vod_id: 26, vod_name: "葬送的芙莉莲" }] } }),
            { status: 200 },
          );
        }
        if (u.includes("m3u8.girigirilove.com/api.php/Vod/get_detail")) {
          return new Response(
            JSON.stringify({
              code: 1,
              info: {
                vod_id: 26,
                vod_play_from: "cht",
                vod_play_url: "01$https://akua.girigirilove.com/01/playlist.m3u8",
              },
            }),
            { status: 200 },
          );
        }
        if (u.includes("api.xifanacg.com/rest/v1/rpc/search_animes")) {
          return new Response(
            JSON.stringify([{ id: 26, title: "葬送的芙莉莲" }]),
            { status: 200 },
          );
        }
        if (u.includes("api.xifanacg.com/rest/v1/rpc/get_anime_detail")) {
          return new Response(
            JSON.stringify({
              sources: [
                {
                  id: 4,
                  name: "稀饭主线-1",
                  episodes: [{ id: 501, episode_number: 1, title: "第1集" }],
                },
              ],
            }),
            { status: 200 },
          );
        }
        if (u.includes("api.xifanacg.com/functions/v1/issue-web-playback")) {
          return new Response(
            JSON.stringify({
              ok: true,
              url: "https://cdn.example.com/frieren-01.mp4",
              candidates: [{ source_id: 4, source_code: "main", source_name: "主线", url: "https://cdn.example.com/frieren-01.mp4" }],
            }),
            { status: 200 },
          );
        }
        return new Response("[]", { status: 200 });
      }),
    );

    const homeRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=home"),
    });
    const homeJson = await homeRes.json();
    expect(homeRes.status).toBe(200);
    expect(homeJson.sections.length).toBeGreaterThan(0);
    expect(homeJson.sections[0].items[0].posterUrl).toBe(
      "https://lain.bgm.tv/pic/cover/l/400602.jpg",
    );

    const detailRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=detail&id=400602"),
    });
    const detailJson = await detailRes.json();
    expect(detailJson.ok).toBe(true);
    expect(detailJson.detail.sourceGroups.map((g: { name: string }) => g.name)).toEqual([
      "[GiriGiri] cht",
      "[稀飯動漫] 稀饭主线-1",
    ]);

    const playXifanRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=play&path=xifan%3A501%3A4"),
    });
    const playXifanJson = await playXifanRes.json();
    expect(playXifanJson.ok).toBe(true);
    expect(playXifanJson.isHls).toBe(false);
    expect(playXifanJson.proxyUrl).toContain("/api/kazumi?action=stream");
  });

  it("falls back to GiriGiri + XifanACG catalog when Bangumi returns MySQL HTML or errors", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("api.bgm.tv/calendar")) {
          return new Response("<b>Chobits Said</b>: Can not connect to MySQL server", {
            status: 200,
            headers: { "Content-Type": "text/html" },
          });
        }
        if (u.includes("api.bgm.tv")) {
          return new Response("gateway error", { status: 502 });
        }
        if (u.includes("m3u8.girigirilove.com/api.php/Vod/get_list")) {
          return new Response(
            JSON.stringify({
              code: 1,
              info: {
                total: 1,
                rows: [
                  {
                    vod_id: 27204,
                    vod_name: "新 乱马1/2 第三季",
                    vod_pic: "/upload/ranma.jpg",
                    vod_remarks: "更新至第1集",
                    vod_score: "8.5",
                  },
                ],
              },
            }),
            { status: 200 },
          );
        }
        if (u.includes("m3u8.girigirilove.com/api.php/Vod/get_detail")) {
          return new Response(
            JSON.stringify({
              code: 1,
              info: {
                vod_id: 27204,
                type_id: 2,
                vod_name: "新 乱马1/2 第三季",
                vod_pic: "/upload/ranma.jpg",
                vod_play_from: "chs",
                vod_play_url: "第01集$https://akua.girigirilove.com/ranma/01/playlist.m3u8",
              },
            }),
            { status: 200 },
          );
        }
        if (u.includes("rest/v1/rpc/search_animes")) {
          return new Response(
            JSON.stringify([
              {
                id: 3476,
                title: "借出去的魔力要用【分期还款】强制收回",
                cover_url: "https://cdn.example.com/3476.jpg",
                bangumi_score: 7.5,
                is_finished: false,
                current_episodes: 1,
                total_episodes: 12,
              },
            ]),
            { status: 200 },
          );
        }
        return new Response("[]", { status: 200 });
      }),
    );

    const homeRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=home"),
    });
    const homeJson = await homeRes.json();
    expect(homeRes.status).toBe(200);
    expect(homeJson.ok).toBe(true);
    expect(homeJson.sections.length).toBeGreaterThanOrEqual(2);
    expect(homeJson.sections[0].items[0].id).toBe("xifan_3476");

    const catRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=category&typeId=movie&page=1"),
    });
    const catJson = await catRes.json();
    expect(catRes.status).toBe(200);
    expect(catJson.items[0].id).toBe("giri_27204");

    const searchRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=search&q=乱马"),
    });
    const searchJson = await searchRes.json();
    expect(searchRes.status).toBe(200);
    expect(searchJson.items.some((it: { id: string }) => it.id === "giri_27204")).toBe(true);

    const detailRes = await kazumiGet({
      request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=detail&id=giri_27204"),
    });
    const detailJson = await detailRes.json();
    expect(detailRes.status).toBe(200);
    expect(detailJson.ok).toBe(true);
    expect(detailJson.detail.id).toBe("giri_27204");
    expect(detailJson.detail.sourceGroups[0].name).toBe("[GiriGiri] chs");
    expect(detailJson.detail.sourceGroups[0].episodes[0].playPath).toBe(
      "https://akua.girigirilove.com/ranma/01/playlist.m3u8",
    );
  });

  it("maps XifanACG rows and resolves browse, detail, and fallback playback payloads", async () => {
    expect(extractXifanId("xfan_3252")).toBe("3252");
    expect(extractXifanId("https://next.xifanacg.com/anime/3252")).toBe("3252");
    const mapped = mapXifanAnimeRow({
      id: 3252,
      title: "葬送的芙莉莲 第二季",
      cover_url: "https://cdn.example.com/3252.jpg",
      bangumi_score: 8.7,
      is_finished: false,
      current_episodes: 10,
      total_episodes: 12,
      release_year: 2026,
      actors: ["种崎敦美", "市之濑加那"],
      anime_type: { id: 1, name: "连载新番" },
      description: "新旅程。",
    });
    expect(mapped?.id).toBe("3252");
    expect(mapped?.status).toBe("更新至第10話");
    expect(mapped?.score).toBe("8.7");

    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("rpc/search_animes")) {
          return new Response(
            JSON.stringify([
              {
                id: 3252,
                title: "葬送的芙莉莲 第二季",
                cover_url: "https://cdn.example.com/3252.jpg",
                bangumi_score: 8.7,
                total_count: 1,
              },
            ]),
            { status: 200 },
          );
        }
        if (u.includes("rpc/get_anime_detail")) {
          return new Response(
            JSON.stringify({
              anime: { id: 3252, title: "葬送的芙莉莲 第二季", meta_tags: ["奇幻"] },
              sources: [{ id: 4, name: "稀饭新番主线-1", episodes: [{ id: 47463, episode_number: 1, title: "第1集" }] }],
              related: [],
            }),
            { status: 200 },
          );
        }
        if (u.includes("issue-web-playback")) {
          return new Response(
            JSON.stringify({
              ok: true,
              url: "https://apn.moedot.net/video/47463.mp4?sign=xyz",
              candidates: [{ source_id: 4, source_code: "xifan_new_1", source_name: "稀饭新番主线-1", url: "https://apn.moedot.net/video/47463.mp4?sign=xyz" }],
            }),
            { status: 200 },
          );
        }
        return new Response("[]", { status: 200 });
      }),
    );

    const catRes = await xifanacgGet({
      request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=category&typeId=1&page=1"),
    });
    const catJson = await catRes.json();
    expect(catRes.status).toBe(200);
    expect(catJson.items[0].title).toBe("葬送的芙莉莲 第二季");
    expect(catJson.filterGroups.map((g: { key: string }) => g.key)).toEqual([
      "tag",
      "format",
      "year",
    ]);

    const detailRes = await xifanacgGet({
      request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=detail&id=3252"),
    });
    const detailJson = await detailRes.json();
    expect(detailJson.ok).toBe(true);
    expect(detailJson.detail.sourceGroups[0].episodes[0].playPath).toBe("47463:4");

    const playRes = await xifanacgGet({
      request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=play&path=47463%3A4"),
    });
    const playJson = await playRes.json();
    expect(playJson.ok).toBe(true);
    expect(playJson.isHls).toBe(false);
    expect(playJson.referer).toBe("");
    expect(playJson.proxyUrl).toContain("/api/xifanacg?action=stream");
  });

  it("rotates XifanACG playback mirrors on HTTP 429 and strips Referer for moedot.net streams", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.startsWith("https://api.xifanacg.com/functions/v1/issue-web-playback")) {
          return new Response(
            JSON.stringify({ ok: false, error: "rate_limited", retry_after: 120 }),
            { status: 429 },
          );
        }
        if (u.startsWith("https://supa.xifanacg.com/functions/v1/issue-web-playback")) {
          return new Response(
            JSON.stringify({
              ok: true,
              url: "https://apn.moedot.net/d/wo/2610/TEST01.mp4?sign=ok",
              expires_at: Math.floor(Date.now() / 1000) + 1800,
              candidates: [],
            }),
            { status: 200 },
          );
        }
        if (u.startsWith("https://apn.moedot.net/")) {
          const headers = new Headers(init?.headers);
          if (headers.get("Referer")) {
            return new Response("referer rejected", { status: 400 });
          }
          return new Response(new Uint8Array([0, 1, 2, 3]), {
            status: 206,
            headers: {
              "Content-Type": "video/mp4",
              "Content-Range": "bytes 0-3/4",
            },
          });
        }
        return new Response("{}", { status: 404 });
      }),
    );

    const playRes = await xifanacgGet({
      request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=play&path=99887%3A4"),
    });
    const playJson = await playRes.json();
    expect(playRes.status).toBe(200);
    expect(playJson.ok).toBe(true);
    expect(playJson.referer).toBe("");
    expect(playJson.streamUrl).toContain("apn.moedot.net");

    const streamRes = await xifanacgGet({
      request: new Request(
        `https://dtvsteams.pages.dev${playJson.proxyUrl}`,
        { headers: { Range: "bytes=0-3" } },
      ),
    });
    expect(streamRes.status).toBe(206);
  });

  it("resiliently falls back on first page (action=home) for huarenok, kkys20, girigiri, kazumi, and xifanacg", async () => {
    // 1. HuarenOK: primary mirror returns challenge page -> falls back to secondary mirror
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.startsWith("https://huarenok.com/")) {
          return new Response("<html><title>Just a moment</title></html>", { status: 200 });
        }
        if (u.startsWith("https://huavod.com/")) {
          return new Response(
            `<h2>热映排行</h2><div class="public-list-box"><a class="public-list-exp" href="/voddetail/9001.html" title="備援影片"><img data-src="/p.jpg"/></a><a class="time-title" href="/voddetail/9001.html">備援影片</a></div>`,
            { status: 200 },
          );
        }
        return new Response("", { status: 404 });
      }),
    );
    const hrHome = await (await huarenokGet({ request: new Request("https://dtvsteams.pages.dev/api/huarenok?action=home") })).json();
    expect(hrHome.ok).toBe(true);
    expect(hrHome.sections[0].items[0].title).toBe("備援影片");

    // 2. KKYS20: home empty -> falls back to /label/new.html & /channel/1.html, and infers typeId
    const kkCard = `<a href="/detail/337538.html" class="v-item"><div class="v-item-cover"><img data-original="/vod1/c.webp"></div><div class="v-item-title">可可備援電影</div></a>`;
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u === "https://www.kkys20.com/") {
          return new Response("<html><body></body></html>", { status: 200 });
        }
        if (u.includes("/label/new.html") || u.includes("/channel/1.html")) {
          return new Response(`<div class="module-box-inner">${kkCard}</div>`, { status: 200 });
        }
        return new Response("", { status: 404 });
      }),
    );
    const kkHome = await (await kkys20Get({ request: new Request("https://dtvsteams.pages.dev/api/kkys20?action=home") })).json();
    expect(kkHome.ok).toBe(true);
    expect(kkHome.sections.length).toBeGreaterThan(0);
    expect(kkHome.sections[0].items[0].title).toBe("可可備援電影");
    expect(kkHome.sections[0].typeId).toBeTruthy();

    // 3. GiriGiri: partial failure still returns surviving sections
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("type_id=21")) {
          return new Response("error", { status: 500 });
        }
        return new Response(
          JSON.stringify({ code: 1, info: { total: 1, rows: [{ vod_id: 77, vod_name: "Giri存活番劇" }] } }),
          { status: 200 },
        );
      }),
    );
    const giriHome = await (await girigiriGet({ request: new Request("https://dtvsteams.pages.dev/api/girigiri?action=home") })).json();
    expect(giriHome.ok).toBe(true);
    expect(giriHome.sections.length).toBeGreaterThanOrEqual(4);

    // 4. Kazumi: falls back to GET /v0/subjects when /calendar and POST /v0/search/subjects fail
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("/v0/subjects?type=2")) {
          return new Response(
            JSON.stringify({ data: [{ id: 123, name_cn: "Kazumi備援動畫", images: { large: "http://lain.bgm.tv/pic/123.jpg" } }] }),
            { status: 200 },
          );
        }
        return new Response("rate limit", { status: 429 });
      }),
    );
    const kzHome = await (await kazumiGet({ request: new Request("https://dtvsteams.pages.dev/api/kazumi?action=home") })).json();
    expect(kzHome.ok).toBe(true);
    expect(kzHome.sections[0].items[0].title).toBe("Kazumi備援動畫");

    // 5. XifanACG: rotates RPC mirrors on 429 when loading home
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.startsWith("https://api.xifanacg.com/rest/v1/rpc/")) {
          return new Response("rate limit", { status: 429 });
        }
        if (u.startsWith("https://supa.xifanacg.com/rest/v1/rpc/search_animes")) {
          return new Response(
            JSON.stringify([{ id: 555, title: "稀飯鏡像新番", cover_url: "https://cdn.example.com/555.jpg" }]),
            { status: 200 },
          );
        }
        return new Response("[]", { status: 200 });
      }),
    );
    const xfHome = await (await xifanacgGet({ request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=home") })).json();
    expect(xfHome.ok).toBe(true);
    expect(xfHome.sections[0].items[0].title).toBe("稀飯鏡像新番");
  });

  it("fails over XifanACG playback mirror with AbortSignal timeout when primary stalls", async () => {
    const signals: Array<AbortSignal | undefined> = [];
    let attempt = 0;
    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("/functions/v1/issue-web-playback")) {
          signals.push(init?.signal ?? undefined);
          attempt += 1;
          if (attempt === 1) {
            throw new DOMException("The operation was aborted due to timeout", "TimeoutError");
          }
          return new Response(
            JSON.stringify({
              url: "https://play.xfvod.pro:8088/temp/test/01.mp4?sign=ok",
              candidates: [
                {
                  source_code: "AL",
                  source_name: "稀飯新番主线-2",
                  url: "https://play.xfvod.pro:8088/temp/test/01.mp4?sign=ok",
                },
              ],
            }),
            { status: 200 },
          );
        }
        return new Response("not found", { status: 404 });
      }),
    );

    const res = await xifanacgGet({
      request: new Request("https://dtvsteams.pages.dev/api/xifanacg?action=play&path=999002:4"),
    });
    const json = await res.json();
    expect(res.status).toBe(200);
    expect(json.ok).toBe(true);
    expect(json.streamUrl).toContain("play.xfvod.pro");
    expect(signals.length).toBe(2);
    expect(signals[0]).toBeTruthy();
    expect(signals[1]).toBeTruthy();
  });

  it("prioritizes Web-compatible AL/CS XifanACG sources ahead of xfxf1 moedot.net and supports typeId fallback on kubb/huarenok", async () => {
    const sorted = sortXifanSources([
      { id: 4, code: "xfxf1", name: "稀饭新番主线-1" },
      { id: 1, code: "AL", name: "稀饭新番主线-2" },
      { id: 2, code: "CS", name: "稀饭备用-1" },
    ]);
    expect(sorted.map((s: { code: string }) => s.code)).toEqual(["AL", "CS", "xfxf1"]);

    vi.stubGlobal(
      "fetch",
      vi.fn(async (input: RequestInfo | URL) => {
        const u = typeof input === "string" ? input : input.toString();
        if (u.includes("cid=0%2C1%2C3")) {
          return new Response(
            JSON.stringify({ data: { info: [{ recordcount: 1, result: [{ key: "mov1", title: "電影測試" }] }] } }),
            { status: 200 },
          );
        }
        if (u.includes("/vodshow/2")) {
          return new Response(
            `<div class="public-list-box"><a href="/voddetail/123.html" class="time-title" title="劇集測試">劇集測試</a></div>`,
            { status: 200 },
          );
        }
        return new Response("{}", { status: 404 });
      }),
    );

    const kubbRes = await kubbGet({
      request: new Request("https://dtvsteams.pages.dev/api/kubb?action=category&typeId=0%2C1%2C3&page=1"),
    });
    const kubbJson = await kubbRes.json();
    expect(kubbRes.status).toBe(200);
    expect(kubbJson.items[0].title).toBe("電影測試");

    const hrokRes = await huarenokGet({
      request: new Request("https://dtvsteams.pages.dev/api/huarenok?action=category&typeId=2&page=1"),
    });
    const hrokJson = await hrokRes.json();
    expect(hrokRes.status).toBe(200);
    expect(hrokJson.items[0].title).toBe("劇集測試");
  });
});
