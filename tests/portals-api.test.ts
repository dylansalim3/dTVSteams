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

    const playHtml = `<script>var player_aaaa={"url":"https%3A%2F%2Fcdn.xb.test%2Fplay%2Fmaster.m3u8","encrypt":1}</script>`;
    expect(parseXiaobaoPlayStreamUrl(playHtml)).toBe("https://cdn.xb.test/play/master.m3u8");
  });
});
