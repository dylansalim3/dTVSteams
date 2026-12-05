import { afterEach, describe, expect, it, vi } from "vitest";
import {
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

  it("parses XiaobaoTV home sections, detail sources, and MacCMS encrypted playback streams", () => {
    expect(extractXiaobaoVodId("xbtv_45210")).toBe("45210");
    expect(extractXiaobaoVodId("https://xiaobaotv.tv/movie/detail/45210.html")).toBe("45210");
    expect(extractXiaobaoVodId("https://xiaobaotv.tv/movie/play/45210-1-2.html")).toBe("45210");

    const homeHtml = `
      <div class="myui-panel">
        <div class="myui-panel__head">
          <a class="more" href="/movie/type/2.html">更多</a>
          <h3 class="title">熱門連續劇</h3>
        </div>
        <ul class="myui-vodlist">
          <li>
            <a class="myui-vodlist__thumb" href="/movie/detail/45210.html" title="光明之路" data-original="/upload/vod/poster.jpg">
              <span class="pic-tag"><span class="tag">9.2</span></span>
              <span class="pic-text">更新至12集</span>
            </a>
            <h4 class="title"><a href="/movie/detail/45210.html">光明之路</a></h4>
            <p class="text">主演：張三,李四</p>
          </li>
        </ul>
      </div>
    `;
    const sections = parseXiaobaoHomeHtml(homeHtml);
    expect(sections.length).toBe(1);
    expect(sections[0].typeId).toBe(2);
    expect(sections[0].items[0]).toMatchObject({
      id: "45210",
      title: "光明之路",
      posterUrl: "https://www.xiaobaotv.tv/upload/vod/poster.jpg",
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
        <ul class="myui-content__list"><li><a href="/movie/play/45210-1-1.html">第01集</a></li></ul>
      </div>
      <div class="myui-panel myui-panel-bg">
        <div class="myui-panel-box">
          <div class="myui-panel__head"><h3 class="title">猜你喜欢</h3></div>
          <div class="tab-content myui-panel_bd">
            <ul id="type" class="myui-vodlist__bd tab-pane fade in active clearfix">
              <li>
                <a class="myui-vodlist__thumb" href="/movie/detail/35267979.html" title="爱·回家" data-original="/upload/vod/rel.webp"></a>
                <h4 class="title"><a href="/movie/detail/35267979.html">爱·回家</a></h4>
              </li>
            </ul>
          </div>
        </div>
      </div>
    `;
    const detail = parseXiaobaoDetailHtml(detailHtml, "45210");
    expect(detail.title).toBe("光明之路");
    expect(detail.posterUrl).toBe("https://cdn.xb.test/poster.jpg");
    expect(detail.sourceGroups.length).toBe(1);
    expect(detail.sourceGroups[0].episodes[0]).toMatchObject({
      label: "第01集",
      playPath: "/movie/play/45210-1-1.html",
      sid: "1",
      nid: "1",
    });
    expect(detail.relatedTitle).toBe("猜你喜欢");
    expect(detail.relatedItems.length).toBe(1);
    expect(detail.relatedItems[0].id).toBe("35267979");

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
});
