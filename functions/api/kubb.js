import { handleHlsProxy } from "./duboku.js";

const KUBB_WEB_BASE = "https://www.kubb.tv";
const KUBB_M10_BASE = "https://m10.kubb.tv";
const KUBB_RANK_BASE = "https://rankv21.kubb.tv";

const KUBB_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36",
  Accept: "application/json, text/plain, */*",
  "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
  Referer: `${KUBB_WEB_BASE}/`,
  Origin: KUBB_WEB_BASE,
};

const JSON_CORS_HEADERS = {
  "Content-Type": "application/json; charset=utf-8",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Range",
  "Cache-Control": "no-store",
};

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: JSON_CORS_HEADERS,
  });
}

// Module-level short-lived signing key cache in Worker isolate
let cachedKeys = null;
let cachedKeysAt = 0;

/**
 * Pure-JS RFC 1321 MD5 lowercase hex (exported for unit tests).
 */
export function md5Hex(input) {
  const bytes = new TextEncoder().encode(String(input || ""));
  const s = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  const k = [
    0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
    0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
    0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
    0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
    0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
    0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
    0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
    0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
    0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
    0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
    0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
    0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
    0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
    0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
    0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
    0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
  ];

  const bitLen = bytes.length * 8;
  const padLen = ((56 - ((bytes.length + 1) % 64)) + 64) % 64;
  const padded = new Uint8Array(bytes.length + 1 + padLen + 8);
  padded.set(bytes, 0);
  padded[bytes.length] = 0x80;
  const view = new DataView(padded.buffer);
  view.setUint32(padded.length - 8, bitLen >>> 0, true);
  view.setUint32(padded.length - 4, Math.floor(bitLen / 0x100000000) >>> 0, true);

  let a0 = 0x67452301;
  let b0 = 0xefcdab89;
  let c0 = 0x98badcfe;
  let d0 = 0x10325476;

  for (let offset = 0; offset < padded.length; offset += 64) {
    const m = new Array(16);
    for (let i = 0; i < 16; i += 1) {
      m[i] = view.getUint32(offset + i * 4, true);
    }
    let a = a0;
    let b = b0;
    let c = c0;
    let d = d0;
    for (let i = 0; i < 64; i += 1) {
      let f;
      let g;
      if (i < 16) {
        f = (b & c) | (~b & d);
        g = i;
      } else if (i < 32) {
        f = (d & b) | (~d & c);
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = b ^ c ^ d;
        g = (3 * i + 5) % 16;
      } else {
        f = c ^ (b | ~d);
        g = (7 * i) % 16;
      }
      const temp = d;
      d = c;
      c = b;
      const sum = (a + f + k[i] + m[g]) >>> 0;
      const rot = ((sum << s[i]) | (sum >>> (32 - s[i]))) >>> 0;
      b = (b + rot) >>> 0;
      a = temp;
    }
    a0 = (a0 + a) >>> 0;
    b0 = (b0 + b) >>> 0;
    c0 = (c0 + c) >>> 0;
    d0 = (d0 + d) >>> 0;
  }

  const toHex = (val) => {
    let out = "";
    for (let i = 0; i < 4; i += 1) {
      out += ((val >>> (i * 8)) & 0xff).toString(16).padStart(2, "0");
    }
    return out;
  };
  return `${toHex(a0)}${toHex(b0)}${toHex(c0)}${toHex(d0)}`;
}

async function ensureSigningKeys(forceRefresh = false) {
  if (!forceRefresh && cachedKeys && Date.now() - cachedKeysAt < 5 * 60 * 1000) {
    return cachedKeys;
  }
  const res = await fetch(`${KUBB_WEB_BASE}/`, {
    headers: {
      "User-Agent": KUBB_HEADERS["User-Agent"],
      Accept: "text/html,application/xhtml+xml",
    },
  });
  if (!res.ok) throw new Error(`Kubb config HTTP ${res.status}`);
  const html = await res.text();
  const match = html.match(/"pConfig"\s*:\s*(\{[^}]+\})/);
  if (!match) throw new Error("Missing Kubb pConfig signing keys");
  const decoded = JSON.parse(match[1]);
  const pub = String(decoded.publicKey || "");
  const priv = Array.isArray(decoded.privateKey)
    ? String(decoded.privateKey[0] || "")
    : String(decoded.privateKey || "");
  if (!pub || !priv) throw new Error("Empty Kubb signing keys");
  cachedKeys = { pub, priv };
  cachedKeysAt = Date.now();
  return cachedKeys;
}

function decodeQueryForSignature(rawQuery) {
  if (!rawQuery) return "";
  return rawQuery
    .split("&")
    .map((part) => {
      const idx = part.indexOf("=");
      if (idx < 0) return part;
      const key = part.slice(0, idx);
      const rawVal = part.slice(idx + 1);
      try {
        return `${key}=${decodeURIComponent(rawVal.replace(/\+/g, " "))}`;
      } catch {
        return `${key}=${rawVal.replace(/\+/g, " ")}`;
      }
    })
    .join("&");
}

export function signKubbUrl(url, pub, priv) {
  if (!pub || !priv) return url;
  const qIdx = url.indexOf("?");
  const rawQuery = qIdx >= 0 ? url.slice(qIdx + 1) : "";
  if (rawQuery.includes("pub=") && rawQuery.includes("vv=")) return url;
  const decodedQuery = decodeQueryForSignature(rawQuery);
  const vv = md5Hex(`${pub}&${decodedQuery.toLowerCase()}&${priv}`);
  const sep = rawQuery ? "&" : "?";
  return `${url}${sep}vv=${vv}&pub=${encodeURIComponent(pub)}`;
}

async function getSignedJson(url) {
  let keys = await ensureSigningKeys();
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const res = await fetch(signKubbUrl(url, keys.pub, keys.priv), { headers: KUBB_HEADERS });
    if (!res.ok) throw new Error(`Kubb HTTP ${res.status}`);
    const body = await res.json();
    const code = Number(body?.data?.code ?? 0);
    if (code === 1 && attempt === 0) {
      keys = await ensureSigningKeys(true);
      continue;
    }
    return body;
  }
  throw new Error("Kubb signed GET failed");
}

async function postSignedForm(url, params) {
  let keys = await ensureSigningKeys();
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const entries = Object.entries(params);
    const decodedParts = entries.map(([k, v]) => `${k}=${v}`).join("&");
    const encodedParts = entries
      .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`)
      .join("&");
    const vv = md5Hex(`${keys.pub}&${decodedParts.toLowerCase()}&${keys.priv}`);
    const bodyStr = `${encodedParts}&vv=${vv}&pub=${encodeURIComponent(keys.pub)}`;
    const res = await fetch(url, {
      method: "POST",
      headers: {
        ...KUBB_HEADERS,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: bodyStr,
    });
    if (!res.ok) throw new Error(`Kubb POST HTTP ${res.status}`);
    const body = await res.json();
    const code = Number(body?.data?.code ?? 0);
    const msg = String(body?.data?.msg || "");
    if (code === 1 && attempt === 0 && msg.includes("签名")) {
      keys = await ensureSigningKeys(true);
      continue;
    }
    return body;
  }
  throw new Error("Kubb signed POST failed");
}

export function extractKubbVodKey(input) {
  const trimmed = String(input || "").trim();
  if (trimmed.startsWith("kubb_")) return trimmed.slice(5);
  const playM = trimmed.match(/\/play\/([a-zA-Z0-9_-]+)/);
  if (playM) return playM[1];
  return trimmed;
}

function parseVodItemMap(m) {
  const key = String(m.key || m.contxt || "").trim();
  const posterUrl = String(m.image || m.imgPath || "").trim();
  const rawScore = String(m.score || "").trim();
  const score = !rawScore || rawScore === "暂无评分" ? String(m.rating || "") : rawScore;
  const rawOverview = String(m.contxt || "").trim();
  const overview = rawOverview === key ? "" : rawOverview;

  return {
    id: key,
    key,
    title: String(m.title || "").trim(),
    detailUrl: `${KUBB_WEB_BASE}/play/${key}`,
    posterUrl,
    score,
    status: String(m.lastName || "").trim(),
    actors: String(m.starring || "").trim(),
    director: String(m.directed || "").trim(),
    categoryName: String(m.cid || m.atypeName || "").trim(),
    region: String(m.regional || "").trim(),
    year: String(m.year || ""),
    lang: String(m.lang || "").trim(),
    cid: String(m.videoClassID || m.cidMapper || ""),
    overview,
  };
}

function isAdMediaEntry(entry) {
  if (!entry || typeof entry !== "object") return false;
  if (String(entry.link || "").trim()) return true;
  const result = String(entry.result || "").trim();
  if (result.includes("/vod/anon-")) return true;
  const isHls = entry.isHls === true || result.includes(".m3u8");
  const duration = Number(entry.duration || 0);
  const bitrate = Number(entry.bitrate || 0);
  if (!isHls && duration > 0 && bitrate === 0) return true;
  return false;
}

export function selectKubbStreamUrl(info) {
  let nonHlsFallback = null;
  const pickClean = (entries) => {
    for (const entry of entries) {
      if (!entry || typeof entry !== "object" || isAdMediaEntry(entry)) continue;
      const candidate = String(entry.result || "").trim();
      if (!candidate) continue;
      if (entry.isHls === true || candidate.includes(".m3u8")) return candidate;
      if (!nonHlsFallback) nonHlsFallback = candidate;
    }
    return null;
  };

  if (Array.isArray(info?.clarity)) {
    const hit = pickClean(info.clarity.map((c) => c?.path).filter(Boolean));
    if (hit) return hit;
  }
  if (Array.isArray(info?.flvPathList)) {
    const hit = pickClean(info.flvPathList);
    if (hit) return hit;
  }
  return nonHlsFallback;
}

function hlsResponse(body) {
  return new Response(body, {
    status: 200,
    headers: {
      "Content-Type": "application/vnd.apple.mpegurl; charset=utf-8",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "GET, OPTIONS",
      "Access-Control-Allow-Headers": "Range",
      "Cache-Control": "no-store",
    },
  });
}

function decodeXmlEntities(input) {
  return String(input || "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}

function parseXmlAttrs(attrText) {
  const attrs = {};
  const re = /([a-zA-Z0-9_:-]+)\s*=\s*"([^"]*)"/g;
  let m;
  while ((m = re.exec(String(attrText || ""))) !== null) {
    attrs[m[1]] = decodeXmlEntities(m[2]);
  }
  return attrs;
}

function parseMpdAdaptationSet(setXml, baseMpdUrl) {
  const openMatch = setXml.match(/^<AdaptationSet\b([^>]*)>/i);
  const setAttrs = parseXmlAttrs(openMatch?.[1] || "");
  const repMatch = setXml.match(/<Representation\b([^>]*)>/i);
  const repAttrs = parseXmlAttrs(repMatch?.[1] || "");
  const tplMatch = setXml.match(/<SegmentTemplate\b([^>]*)>/i);
  if (!tplMatch) return null;
  const tplAttrs = parseXmlAttrs(tplMatch[1]);

  const mimeType = (setAttrs.mimeType || repAttrs.mimeType || "").toLowerCase();
  const isAudio = mimeType.startsWith("audio/");
  const isVideo = mimeType.startsWith("video/");
  if (!isAudio && !isVideo) return null;

  const timescale = Math.max(1, Number(tplAttrs.timescale || "1") || 1);
  const startNumber = Math.max(1, Number(tplAttrs.startNumber || "1") || 1);
  const initRaw = tplAttrs.initialization || "";
  const mediaTpl = tplAttrs.media || "";
  if (!mediaTpl) return null;

  const initUrl = initRaw ? new URL(initRaw, baseMpdUrl).toString() : "";
  const timelineBody = setXml.match(/<SegmentTimeline\b[^>]*>([\s\S]*?)<\/SegmentTimeline>/i)?.[1] || "";
  const segments = [];
  let currentTime = 0;
  let segNumber = startNumber;
  const sRe = /<S\b([^>]*)\/?>(?:<\/S>)?/gi;
  let sm;
  while ((sm = sRe.exec(timelineBody)) !== null) {
    const sAttrs = parseXmlAttrs(sm[1]);
    if (sAttrs.t !== undefined && sAttrs.t !== "") {
      currentTime = Number(sAttrs.t) || 0;
    }
    const dur = Number(sAttrs.d || "0");
    if (!(dur > 0)) continue;
    const repeat = Math.max(0, Number(sAttrs.r || "0") || 0);
    for (let i = 0; i <= repeat; i += 1) {
      const rendered = mediaTpl
        .replace(/\$Time\$/g, String(currentTime))
        .replace(/\$Number\$/g, String(segNumber));
      segments.push({
        url: new URL(rendered, baseMpdUrl).toString(),
        duration: dur / timescale,
      });
      currentTime += dur;
      segNumber += 1;
    }
  }
  if (segments.length === 0) return null;

  return {
    kind: isAudio ? "audio" : "video",
    codecs: repAttrs.codecs || setAttrs.codecs || (isAudio ? "mp4a.40.2" : "avc1.64001f"),
    bandwidth: Math.max(1, Number(repAttrs.bandwidth || (isAudio ? "128000" : "500000")) || 500000),
    width: repAttrs.width || setAttrs.width || "",
    height: repAttrs.height || setAttrs.height || "",
    lang: setAttrs.lang || repAttrs.lang || "",
    initUrl,
    segments,
  };
}

function buildHlsMediaPlaylist(track, mkProxyUrl) {
  let maxDur = 1;
  for (const seg of track.segments) {
    if (seg.duration > maxDur) maxDur = seg.duration;
  }
  const lines = [
    "#EXTM3U",
    "#EXT-X-VERSION:7",
    `#EXT-X-TARGETDURATION:${Math.max(1, Math.ceil(maxDur))}`,
    "#EXT-X-MEDIA-SEQUENCE:0",
    "#EXT-X-PLAYLIST-TYPE:VOD",
  ];
  if (track.initUrl) {
    lines.push(`#EXT-X-MAP:URI="${mkProxyUrl(track.initUrl)}"`);
  }
  for (const seg of track.segments) {
    lines.push(`#EXTINF:${seg.duration.toFixed(3)},`);
    lines.push(mkProxyUrl(seg.url));
  }
  lines.push("#EXT-X-ENDLIST");
  return lines.join("\n");
}

/**
 * Converts a Kubb DASH manifest.mpd into an HLS v7 fMP4 master or track playlist
 * whose initialization and media segments route through `/api/kubb?action=hls`.
 */
export function convertMpdToHls(mpdXml, mpdUrl, referer, trackKind = "") {
  const mkProxyUrl = (absUrl, extraTrack = "") => {
    const t = extraTrack ? `&track=${encodeURIComponent(extraTrack)}` : "";
    return `/api/kubb?action=hls${t}&url=${encodeURIComponent(absUrl)}&ref=${encodeURIComponent(referer)}`;
  };
  const sets = [...String(mpdXml || "").matchAll(/<AdaptationSet\b[\s\S]*?<\/AdaptationSet>/gi)].map((m) =>
    parseMpdAdaptationSet(m[0], mpdUrl),
  );
  const parsed = sets.filter(Boolean);
  const videoTrack = parsed.find((t) => t.kind === "video") || null;
  const audioTrack = parsed.find((t) => t.kind === "audio") || null;

  if (trackKind === "audio") {
    if (!audioTrack) return null;
    return buildHlsMediaPlaylist(audioTrack, mkProxyUrl);
  }
  if (trackKind === "video" || (videoTrack && !audioTrack)) {
    if (!videoTrack) return null;
    return buildHlsMediaPlaylist(videoTrack, mkProxyUrl);
  }
  if (!videoTrack && audioTrack) {
    return buildHlsMediaPlaylist(audioTrack, mkProxyUrl);
  }
  if (!videoTrack || !audioTrack) return null;

  const codecs = [videoTrack.codecs, audioTrack.codecs].filter(Boolean).join(",");
  const totalBw = videoTrack.bandwidth + audioTrack.bandwidth;
  const resAttr =
    videoTrack.width && videoTrack.height ? `,RESOLUTION=${videoTrack.width}x${videoTrack.height}` : "";
  const langAttr = audioTrack.lang ? `,LANGUAGE="${audioTrack.lang}"` : "";

  return [
    "#EXTM3U",
    "#EXT-X-VERSION:7",
    `#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Default",DEFAULT=YES,AUTOSELECT=YES${langAttr},URI="${mkProxyUrl(mpdUrl, "audio")}"`,
    `#EXT-X-STREAM-INF:BANDWIDTH=${totalBw},CODECS="${codecs}"${resAttr},AUDIO="audio"`,
    mkProxyUrl(mpdUrl, "video"),
  ].join("\n");
}

async function fetchKubbMpd(mpdUrl, referer) {
  const attempts = referer ? ["with-origin", "no-origin", "bare"] : ["bare"];
  for (const mode of attempts) {
    const hdrs = new Headers({
      "User-Agent": KUBB_HEADERS["User-Agent"],
      Accept: "*/*",
    });
    if (mode !== "bare" && referer) {
      hdrs.set("Referer", referer);
      if (mode === "with-origin") {
        try {
          hdrs.set("Origin", new URL(referer).origin);
        } catch {}
      }
    }
    const res = await fetch(mpdUrl, { headers: hdrs, redirect: "follow" });
    if (res.ok) {
      const text = await res.text();
      if (text.includes("<MPD")) {
        return { ok: true, status: 200, xml: text, finalUrl: res.url || mpdUrl };
      }
    }
  }
  return { ok: false, status: 403, xml: "", finalUrl: mpdUrl };
}

export async function onRequestOptions() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}

export async function onRequestGet({ request }) {
  try {
    const reqUrl = new URL(request.url);
    const action = (reqUrl.searchParams.get("action") || "home").trim();

    if (action === "hls") {
      const targetRaw = reqUrl.searchParams.get("url") || "";
      const referer = reqUrl.searchParams.has("ref")
        ? reqUrl.searchParams.get("ref") || ""
        : `${KUBB_WEB_BASE}/`;
      const trackKind = (reqUrl.searchParams.get("track") || "").trim().toLowerCase();

      if (targetRaw && (trackKind === "video" || trackKind === "audio" || /\.mpd(\?|$)/i.test(targetRaw))) {
        const mpdFetch = await fetchKubbMpd(targetRaw, referer);
        if (!mpdFetch.ok) {
          return jsonResponse({ error: `Upstream MPD HTTP ${mpdFetch.status}` }, mpdFetch.status);
        }
        const m3u8 = convertMpdToHls(mpdFetch.xml, mpdFetch.finalUrl, referer, trackKind);
        if (!m3u8) {
          return jsonResponse({ error: "Unable to parse Kubb DASH manifest" }, 502);
        }
        return hlsResponse(m3u8);
      }

      const proxyRes = await handleHlsProxy(request, "/api/kubb", `${KUBB_WEB_BASE}/`);
      // CDN hosts like dataphasore.vip / netvortex*.vip reject Worker fetches to chunklist.m3u8
      // with HTTP 403 while serving manifest.mpd and .m4s segments normally; synthesize HLS v7.
      if ((proxyRes.status === 403 || proxyRes.status === 520) && targetRaw) {
        try {
          const parsedTarget = new URL(targetRaw);
          if (parsedTarget.pathname.toLowerCase().endsWith(".m3u8")) {
            parsedTarget.pathname = parsedTarget.pathname.replace(/[^/]+\.m3u8$/i, "manifest.mpd");
            const mpdFetch = await fetchKubbMpd(parsedTarget.toString(), referer);
            if (mpdFetch.ok) {
              const m3u8 = convertMpdToHls(mpdFetch.xml, mpdFetch.finalUrl, referer, trackKind);
              if (m3u8) return hlsResponse(m3u8);
            }
          }
        } catch {}
      }
      return proxyRes;
    }

    if (action === "home") {
      const res = await fetch(
        `${KUBB_M10_BASE}/v3/home/getAllVideo?cinema=1&set=1&size=13&isTopic=1&v=1&cacheable=1`,
        { headers: KUBB_HEADERS },
      );
      if (!res.ok) return jsonResponse({ error: `Kubb home HTTP ${res.status}` }, 502);
      const json = await res.json();
      const info = json?.data?.info?.[0] || {};
      const specs = [
        ["tvList", "熱門電視劇", "drama"],
        ["filmList", "熱門電影", "movie"],
        ["varietyList", "熱門綜藝", "variety"],
        ["animeList", "熱門動漫", "anime"],
        ["shortDramaList", "熱門短劇", "short"],
        ["shortList", "熱門短劇", "short"],
        ["documentaryList", "紀錄片精選", "documentary"],
      ];
      const sections = [];
      const seen = new Set();
      for (const [field, title, catId] of specs) {
        const list = info[field];
        if (!Array.isArray(list) || list.length === 0) continue;
        const dedupKey = `${title}|${catId}`;
        if (seen.has(dedupKey)) continue;
        seen.add(dedupKey);
        const items = list
          .filter((x) => x && typeof x === "object")
          .map(parseVodItemMap)
          .filter((x) => x.id && x.title);
        if (items.length > 0) sections.push({ title, typeId: catId, items });
      }
      return jsonResponse({ sections });
    }

    if (action === "conditions") {
      const res = await fetch(
        `${KUBB_M10_BASE}/v3/list/GetSearchCondition?version=1&v=1&cacheable=1`,
        { headers: KUBB_HEADERS },
      );
      if (!res.ok) return jsonResponse({ error: `Kubb conditions HTTP ${res.status}` }, 502);
      const json = await res.json();
      const conds = json?.data?.info?.[0]?.conditions || {};
      const parseOpts = (key) => {
        const raw = conds[key];
        if (!Array.isArray(raw)) return [];
        const opts = [{ label: "全部", value: "" }];
        for (const entry of raw) {
          const title = String(entry?.title || "").trim();
          const link = String(entry?.link || "").trim();
          if (title && link && title !== "全部") opts.push({ label: title, value: link });
        }
        return opts;
      };
      const filterGroups = [];
      const regions = parseOpts("region");
      if (regions.length > 1) filterGroups.push({ title: "地區", key: "region", options: regions });
      const languages = parseOpts("language");
      if (languages.length > 1) filterGroups.push({ title: "語言", key: "language", options: languages });
      const years = parseOpts("year");
      if (years.length > 1) filterGroups.push({ title: "年份", key: "year", options: years });
      return jsonResponse({ filterGroups });
    }

    if (action === "category") {
      const cid = reqUrl.searchParams.get("cid") || reqUrl.searchParams.get("typeId") || "0,1,4";
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const orderby = reqUrl.searchParams.get("by") || "4";
      const region = reqUrl.searchParams.get("region") || "";
      const language = reqUrl.searchParams.get("language") || "";
      const year = reqUrl.searchParams.get("year") || "";

      const u = new URL(`${KUBB_M10_BASE}/api/list/Search`);
      u.searchParams.set("cinema", "1");
      u.searchParams.set("page", String(page));
      u.searchParams.set("size", "36");
      u.searchParams.set("orderby", orderby);
      u.searchParams.set("desc", "1");
      u.searchParams.set("cid", cid);
      if (region) u.searchParams.set("region", region);
      if (language) u.searchParams.set("language", language);
      if (year) u.searchParams.set("year", year);
      u.searchParams.set("isserial", "-1");
      u.searchParams.set("isIndex", "-1");
      u.searchParams.set("isfree", "-1");
      u.searchParams.set("isVertical", "-1");
      u.searchParams.set("v", "1");

      const res = await fetch(u.toString(), { headers: KUBB_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Kubb category HTTP ${res.status}` }, 502);
      const json = await res.json();
      const info = json?.data?.info?.[0] || {};
      const totalCount = Number(info.recordcount || 0);
      const items = (Array.isArray(info.result) ? info.result : [])
        .map(parseVodItemMap)
        .filter((x) => x.id && x.title);
      const totalPages = Math.max(page, totalCount > 0 ? Math.ceil(totalCount / 36) : page);
      return jsonResponse({ items, currentPage: page, totalPages, totalCount });
    }

    if (action === "search") {
      const q = (reqUrl.searchParams.get("q") || "").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      if (!q) return jsonResponse({ items: [], currentPage: page, totalPages: 1, totalCount: 0 });
      const url = `${KUBB_RANK_BASE}/v3/list/briefsearch?cinema=1&orderby=4&page=${page}&size=36&desc=1&v=1`;
      const json = await postSignedForm(url, { tags: q });
      const info = json?.data?.info?.[0] || {};
      const totalCount = Number(info.recordcount || 0);
      const items = (Array.isArray(info.result) ? info.result : [])
        .map(parseVodItemMap)
        .filter((x) => x.id && x.title);
      const totalPages = Math.max(page, totalCount > 0 ? Math.ceil(totalCount / 36) : page);
      return jsonResponse({ items, currentPage: page, totalPages, totalCount });
    }

    if (action === "detail") {
      const cleanKey = extractKubbVodKey(reqUrl.searchParams.get("id") || "");
      if (!cleanKey) return jsonResponse({ error: "Missing id" }, 400);
      const detailUrl = `${KUBB_M10_BASE}/v3/video/detail?cinema=1&device=1&player=CkPlayer&tech=HLS&country=HU&lang=cns&v=1&id=${encodeURIComponent(cleanKey)}`;
      const detailJson = await getSignedJson(detailUrl);
      const info = detailJson?.data?.info?.[0];
      if (!info || typeof info !== "object") {
        return jsonResponse({ error: `Kubb detail not found (${cleanKey})` }, 404);
      }

      const cid = String(info.cid || "0,1,4");
      const title = String(info.title || "未知影片").trim();
      const primaryLang = String(info.lang || info.language || "預設線路").trim() || "預設";
      const targets = [{ label: primaryLang, key: cleanKey }];
      if (Array.isArray(info.languageList)) {
        for (const entry of info.languageList) {
          const altTitle = String(entry?.title || "").trim() || "其他語言";
          const altKey = String(entry?.link || "").trim();
          if (altKey && altKey !== cleanKey) targets.push({ label: altTitle, key: altKey });
        }
      }

      const loadGroup = async (target) => {
        try {
          const plUrl = `${KUBB_M10_BASE}/v3/video/languagesplaylist?cinema=1&vid=${encodeURIComponent(target.key)}&lsk=1&taxis=0&cid=${encodeURIComponent(cid)}&v=1`;
          const plJson = await getSignedJson(plUrl);
          const rawPlayList = plJson?.data?.info?.[0]?.playList || [];
          const episodes = rawPlayList
            .map((ep) => ({
              label: String(ep?.name || "").trim(),
              playPath: String(ep?.key || "").trim(),
              updateDate: String(ep?.updateDate || ""),
            }))
            .filter((ep) => ep.label && ep.playPath);
          if (episodes.length === 0) {
            episodes.push({ label: "正片", playPath: target.key, updateDate: "" });
          }
          return { name: target.label, videoKey: target.key, episodes };
        } catch {
          return null;
        }
      };

      const loadRelated = async () => {
        try {
          const vidId = Number(info.id || 0);
          const relUrl = `${KUBB_RANK_BASE}/api/home/getRelativeVideo?cinema=1&cid=${encodeURIComponent(cid)}&title=${encodeURIComponent(title)}&size=10&set=1&id=${vidId}&v=1`;
          const relJson = await getSignedJson(relUrl);
          const rawRel = relJson?.data?.info || [];
          return (Array.isArray(rawRel) ? rawRel : [])
            .map(parseVodItemMap)
            .filter((item) => item.id && item.id !== cleanKey);
        } catch {
          return [];
        }
      };

      const [groupsRaw, relatedItems] = await Promise.all([
        Promise.all(targets.map(loadGroup)),
        loadRelated(),
      ]);
      const sourceGroups = groupsRaw.filter(Boolean);
      if (sourceGroups.length === 0) {
        sourceGroups.push({
          name: primaryLang,
          videoKey: cleanKey,
          episodes: [{ label: "正片", playPath: cleanKey, updateDate: "" }],
        });
      }

      const detail = {
        id: cleanKey,
        title,
        posterUrl: String(info.imgPath || ""),
        score: String(info.score || ""),
        categoryName: String(info.channel || ""),
        region: String(info.regional || ""),
        year: String(info.post_Year || ""),
        updatedAt: String(info.add_date || ""),
        actors: Array.isArray(info.stars) ? info.stars.join(", ") : "",
        director: Array.isArray(info.directors) ? info.directors.join(", ") : "",
        overview: String(info.contxt || ""),
        cid,
        lang: primaryLang,
        sourceGroups,
        relatedTitle: "相關推薦",
        relatedItems,
      };
      return jsonResponse({ detail });
    }

    if (action === "play") {
      const epKey = extractKubbVodKey(reqUrl.searchParams.get("path") || "");
      if (!epKey) return jsonResponse({ error: "Missing path" }, 400);

      for (const aFlag of ["0", "1"]) {
        const url = `${KUBB_M10_BASE}/v3/video/play?cinema=1&id=${encodeURIComponent(epKey)}&lang=cns&usersign=1&region=GL.&device=1&a=${aFlag}&isMasterSupport=1&v=1`;
        const json = await getSignedJson(url);
        const info = json?.data?.info?.[0];
        if (!info || typeof info !== "object") continue;
        const rawStream = selectKubbStreamUrl(info);
        if (rawStream) {
          const keys = await ensureSigningKeys();
          const signedStream = signKubbUrl(rawStream, keys.pub, keys.priv);
          const proxyUrl = `/api/kubb?action=hls&url=${encodeURIComponent(signedStream)}&ref=${encodeURIComponent(`${KUBB_WEB_BASE}/`)}`;
          return jsonResponse({
            streamUrl: signedStream,
            proxyUrl,
            isHls: signedStream.toLowerCase().includes(".m3u8"),
          });
        }
      }
      return jsonResponse({ error: "無法解析 Kubb 串流位址" }, 404);
    }

    return jsonResponse({ error: `Unknown action: ${action}` }, 400);
  } catch (err) {
    return jsonResponse({ error: String(err?.message || err || "Internal error") }, 500);
  }
}
