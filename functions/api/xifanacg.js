import { handleHlsProxy } from "./duboku.js";

export const XIFANACG_WEB_BASE = "https://next.xifanacg.com";
export const XIFANACG_API_BASE = "https://api.xifanacg.com";
export const XIFANACG_API_BASES = [
  "https://api.xifanacg.com",
  "https://supa.xifanacg.com",
  "https://api2.xifandm.net",
  "https://rzmsnqblptbceicadbyd.galentwww.cn",
];
export const XIFANACG_ANON_KEY = "sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA";

const playbackCache = new Map();
const playbackCooldownUntil = new Map();

const XIFAN_TAGS = [
  "奇幻",
  "科幻",
  "恋爱",
  "喜剧",
  "动作",
  "日常",
  "校园",
  "悬疑",
  "热血",
  "冒险",
  "治愈",
  "异世界",
  "漫画改",
  "轻小说改",
  "原创",
  "百合",
  "催泪",
];

const JSON_CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Range",
  "Cache-Control": "no-store",
};

function jsonResponse(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...JSON_CORS_HEADERS,
    },
  });
}

function errorResponse(message, status = 400) {
  return jsonResponse({ ok: false, error: String(message || "Unknown error") }, status);
}

function corsResponse() {
  return new Response(null, { status: 204, headers: JSON_CORS_HEADERS });
}

function xifanHeaders(extra = {}) {
  return {
    apikey: XIFANACG_ANON_KEY,
    Authorization: `Bearer ${XIFANACG_ANON_KEY}`,
    "Content-Type": "application/json",
    Accept: "application/json",
    Referer: `${XIFANACG_WEB_BASE}/`,
    Origin: XIFANACG_WEB_BASE,
    "User-Agent":
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
    ...extra,
  };
}

export function extractXifanId(raw) {
  const clean = String(raw || "").replace(/^xfan_/, "").trim();
  const match = clean.match(/\/anime\/(\d+)/);
  if (match) return match[1];
  const digits = clean.match(/^(\d+)$/);
  return digits ? digits[1] : clean;
}

function buildFilterGroups() {
  const currentYear = new Date().getFullYear();
  const years = [];
  for (let y = currentYear; y >= 2010; y -= 1) {
    years.push({ label: String(y), value: String(y) });
  }
  return [
    {
      title: "標籤",
      key: "tag",
      options: [{ label: "全部", value: "" }].concat(
        XIFAN_TAGS.map((t) => ({ label: t, value: t })),
      ),
    },
    {
      title: "形式",
      key: "format",
      options: [
        { label: "全部", value: "" },
        { label: "TV", value: "tv" },
        { label: "劇場版", value: "movie" },
        { label: "OVA", value: "ova" },
        { label: "其他", value: "other" },
      ],
    },
    {
      title: "年份",
      key: "year",
      options: [{ label: "全部", value: "" }].concat(years),
    },
  ];
}

export function mapXifanAnimeRow(row, fallbackCategory = "") {
  const id = String(row?.id ?? "").trim();
  if (!id) return null;
  const title = String(row?.title || row?.title_original || "").trim();
  if (!title) return null;
  const scoreVal = Number(row?.bangumi_score || 0);
  const currentEp = Number(row?.current_episodes || 0);
  const totalEp = Number(row?.total_episodes || 0);
  const status = row?.is_finished
    ? totalEp > 0
      ? `全${totalEp}話`
      : "已完結"
    : currentEp > 0
      ? `更新至第${currentEp}話`
      : totalEp > 0
        ? `共${totalEp}話`
        : "";
  const categoryName =
    String(row?.anime_type?.name || "").trim() ||
    fallbackCategory ||
    String(row?.format || "").toUpperCase();
  const actors = Array.isArray(row?.actors)
    ? row.actors.map((a) => String(a || "").trim()).filter(Boolean).join(" / ")
    : String(row?.actors || "").trim();
  return {
    id,
    title,
    detailUrl: `${XIFANACG_WEB_BASE}/anime/${id}`,
    posterUrl: String(row?.cover_url || "").trim(),
    score: scoreVal > 0 ? scoreVal.toFixed(1) : "",
    status,
    actors,
    director: String(row?.director || "").trim(),
    categoryName,
    region: "日本",
    year: row?.release_year ? String(row.release_year) : "",
    lang: "",
    cid: "",
    overview: String(row?.description || "").trim(),
  };
}

const rpcCooldownUntil = new Map();

function orderedXifanBases() {
  const now = Date.now();
  const ready = [];
  const cooling = [];
  for (const base of XIFANACG_API_BASES) {
    const until = rpcCooldownUntil.get(base) || 0;
    if (until <= now) ready.push(base);
    else cooling.push(base);
  }
  return [...ready, ...cooling];
}

async function rpcPost(fnName, body) {
  const controller = new AbortController();
  const signal = AbortSignal.any([controller.signal, AbortSignal.timeout(5000)]);
  const cancelDelays = [];
  try {
    return await Promise.any(orderedXifanBases().map(async (base, index) => {
      // Give the primary a head start. A slow mirror should not block the catalog.
      if (index > 0) {
        await new Promise((resolve) => {
          const timer = setTimeout(resolve, index * 400);
          cancelDelays.push(() => {
            clearTimeout(timer);
            resolve();
          });
        });
      }
      signal.throwIfAborted();
      const res = await fetch(`${base}/rest/v1/rpc/${fnName}`, {
        method: "POST",
        headers: xifanHeaders(),
        body: JSON.stringify(body),
        signal,
      });
      if (res.status === 429) rpcCooldownUntil.set(base, Date.now() + 60_000);
      if (!res.ok) throw new Error(`XifanACG HTTP ${res.status}`);
      return res.json();
    }));
  } catch (error) {
    throw error.errors?.[0] || error;
  } finally {
    controller.abort();
    for (const cancelDelay of cancelDelays) cancelDelay();
  }
}

async function handleHome() {
  const [ongoing, hot, movies, finished, usAnime] = await Promise.allSettled([
    rpcPost("search_animes", {
      filter_type_id: 1,
      page_number: 1,
      items_per_page: 12,
      sort_by: "updated_at",
      sort_order: "desc",
    }),
    rpcPost("search_animes", {
      page_number: 1,
      items_per_page: 12,
      sort_by: "view_count",
      sort_order: "desc",
    }),
    rpcPost("search_animes", {
      filter_type_id: 3,
      page_number: 1,
      items_per_page: 12,
      sort_by: "updated_at",
      sort_order: "desc",
    }),
    rpcPost("search_animes", {
      filter_type_id: 2,
      page_number: 1,
      items_per_page: 12,
      sort_by: "bangumi_score",
      sort_order: "desc",
    }),
    rpcPost("search_animes", {
      filter_type_id: 4,
      page_number: 1,
      items_per_page: 12,
      sort_by: "updated_at",
      sort_order: "desc",
    }),
  ]);

  const toItems = (res, catName) => {
    if (res.status !== "fulfilled" || !Array.isArray(res.value)) return [];
    return res.value.map((r) => mapXifanAnimeRow(r, catName)).filter(Boolean);
  };

  let sections = [
    { title: "連載新番", typeId: "1", items: toItems(ongoing, "連載新番") },
    { title: "熱門排行榜", typeId: "2", items: toItems(hot, "動漫") },
    { title: "劇場版", typeId: "3", items: toItems(movies, "劇場版") },
    { title: "高分完結舊番", typeId: "2", items: toItems(finished, "完結舊番") },
    { title: "美漫精選", typeId: "4", items: toItems(usAnime, "美漫") },
  ].filter((sec) => sec.items.length > 0);

  if (sections.length === 0) {
    try {
      const fallbackRows = await rpcPost("search_animes", {
        page_number: 1,
        items_per_page: 12,
        sort_by: "updated_at",
        sort_order: "desc",
      });
      if (Array.isArray(fallbackRows)) {
        const items = fallbackRows.map((r) => mapXifanAnimeRow(r, "連載新番")).filter(Boolean);
        if (items.length > 0) {
          sections = [{ title: "連載新番", typeId: "1", items }];
        }
      }
    } catch {}
  }

  return jsonResponse({ ok: true, sections });
}

async function handleCategory(url) {
  const rawTypeId = String(url.searchParams.get("typeId") || url.searchParams.get("id") || "1").trim();
  const page = Math.max(1, Number(url.searchParams.get("page") || "1") || 1);
  const limit = 24;
  const sort =
    String(
      url.searchParams.get("by") || url.searchParams.get("sort") || "updated_at",
    ).trim() || "updated_at";
  const tag = String(url.searchParams.get("tag") || "").trim();
  const format = String(url.searchParams.get("format") || "").trim();
  const year = String(url.searchParams.get("year") || "").trim();

  const body = {
    page_number: page,
    items_per_page: limit,
    sort_by: sort,
    sort_order: "desc",
  };
  const numericType = Number(rawTypeId);
  if (Number.isInteger(numericType) && numericType > 0) {
    body.filter_type_id = numericType;
  }
  if (tag) body.filter_meta_tags = [tag];
  if (format) body.filter_format = format;
  if (/^\d{4}$/.test(year)) body.filter_release_year = Number(year);

  const rows = await rpcPost("search_animes", body);
  const list = Array.isArray(rows) ? rows : [];
  const items = list.map((r) => mapXifanAnimeRow(r)).filter(Boolean);
  const totalCount = Number(list[0]?.total_count ?? items.length) || items.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / limit));

  return jsonResponse({
    ok: true,
    items,
    currentPage: page,
    totalPages,
    totalCount,
    filterGroups: buildFilterGroups(),
  });
}

async function handleSearch(url) {
  const q = String(url.searchParams.get("q") || "").trim();
  const page = Math.max(1, Number(url.searchParams.get("page") || "1") || 1);
  if (!q) {
    return jsonResponse({
      ok: true,
      items: [],
      currentPage: 1,
      totalPages: 1,
      totalCount: 0,
      filterGroups: [],
    });
  }
  const limit = 24;
  const rows = await rpcPost("search_animes", {
    search_term: q,
    page_number: page,
    items_per_page: limit,
    sort_by: "view_count",
    sort_order: "desc",
  });
  const list = Array.isArray(rows) ? rows : [];
  const items = list.map((r) => mapXifanAnimeRow(r)).filter(Boolean);
  const totalCount = Number(list[0]?.total_count ?? items.length) || items.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / limit));
  return jsonResponse({
    ok: true,
    items,
    currentPage: page,
    totalPages,
    totalCount,
    filterGroups: [],
  });
}

export function sortXifanSources(sources) {
  const rank = (src) => {
    const code = String(src?.code || "").trim().toLowerCase();
    const name = String(src?.name || "").trim();
    if (code === "al" || code === "xfy2" || name.includes("主线-2") || name.includes("旧番主线")) return 0;
    if (code === "cs" || name.includes("备用")) return 1;
    if (code === "xfxf1" || name.includes("新番主线-1")) return 3;
    return 2;
  };
  return [...(Array.isArray(sources) ? sources : [])].sort((a, b) => rank(a) - rank(b));
}

async function handleDetail(url) {
  const rawId = String(url.searchParams.get("id") || "").trim();
  const cleanId = extractXifanId(rawId);
  if (!cleanId || !/^\d+$/.test(cleanId)) {
    return errorResponse("Invalid xifanacg id", 400);
  }
  const data = await rpcPost("get_anime_detail", { p_id: Number(cleanId) });
  const anime = data?.anime;
  if (!anime) {
    return errorResponse("Anime not found", 404);
  }

  const mapped = mapXifanAnimeRow(anime);
  const tags = Array.isArray(anime?.meta_tags)
    ? anime.meta_tags.slice(0, 5).map((t) => String(t || "").trim()).filter(Boolean).join(" / ")
    : "";

  const sources = sortXifanSources(data?.sources);
  const sourceGroups = [];
  for (const src of sources) {
    const srcId = src?.id;
    if (!srcId) continue;
    const name = String(src?.name || src?.code || `線路 ${sourceGroups.length + 1}`).trim();
    const episodes = [];
    for (const ep of Array.isArray(src?.episodes) ? src.episodes : []) {
      if (!ep?.id) continue;
      const label =
        String(ep?.title || "").trim() ||
        (ep?.episode_number ? `第${ep.episode_number}話` : `第${episodes.length + 1}話`);
      episodes.push({
        label,
        playPath: `${ep.id}:${srcId}`,
        sid: String(srcId),
        nid: String(ep.id),
      });
    }
    if (episodes.length > 0) {
      sourceGroups.push({ name, episodes });
    }
  }

  const relatedItems = [];
  const seenRel = new Set([cleanId]);
  const rawRelated = [
    ...(Array.isArray(data?.series_seasons) ? data.series_seasons : []),
    ...(Array.isArray(data?.related) ? data.related : []),
  ];
  for (const rel of rawRelated) {
    const item = mapXifanAnimeRow(rel);
    if (item && seenRel.add(item.id)) {
      relatedItems.push(item);
    }
  }

  return jsonResponse({
    ok: true,
    detail: {
      id: cleanId,
      title: mapped?.title || String(anime?.title || cleanId),
      posterUrl: mapped?.posterUrl || String(anime?.cover_url || ""),
      score: mapped?.score || "",
      categoryName: tags || mapped?.categoryName || "動漫",
      region: "日本",
      year: mapped?.year || "",
      updatedAt: String(anime?.release_date || mapped?.status || ""),
      actors: mapped?.actors || "",
      director: mapped?.director || "",
      overview: mapped?.overview || "",
      sourceGroups,
      relatedTitle: "系列與相關推薦",
      relatedItems: relatedItems.slice(0, 12),
    },
  });
}

function getOrderedXifanBases() {
  const now = Date.now();
  const ready = [];
  const cooling = [];
  for (const base of XIFANACG_API_BASES) {
    if ((playbackCooldownUntil.get(base) || 0) <= now) {
      ready.push(base);
    } else {
      cooling.push(base);
    }
  }
  return ready.concat(cooling);
}

export async function issueXifanPlaybackData(episodeId, sourceId, proxyEndpoint = "/api/xifanacg") {
  const ep = Number(episodeId);
  const src = Number(sourceId);
  if (!Number.isInteger(ep) || !Number.isInteger(src) || ep <= 0 || src <= 0) {
    throw Object.assign(new Error("Invalid xifanacg play path"), { status: 400 });
  }

  const cacheKey = `${ep}:${src}`;
  const cached = playbackCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) {
    return buildXifanPlayPayload(cached.data, proxyEndpoint);
  }

  const cfCacheUrl = `https://xifan-playback-cache.internal/${ep}/${src}`;
  try {
    if (typeof caches !== "undefined" && caches?.default) {
      const edgeHit = await caches.default.match(cfCacheUrl);
      if (edgeHit) {
        const edgeJson = await edgeHit.json();
        if (edgeJson?.url) {
          return buildXifanPlayPayload(edgeJson, proxyEndpoint);
        }
      }
    }
  } catch {}

  let sawRateLimit = false;
  let maxRetrySec = 60;
  let lastErrorStatus = 502;

  for (const base of getOrderedXifanBases()) {
    try {
      const res = await fetch(`${base}/functions/v1/issue-web-playback`, {
        method: "POST",
        headers: xifanHeaders(),
        body: JSON.stringify({
          action: "fallback",
          episode_id: ep,
          source_id: src,
        }),
        signal: AbortSignal.timeout(10000),
      });
      if (res.status === 429) {
        sawRateLimit = true;
        let retrySec = 60;
        try {
          const errJson = await res.json();
          if (errJson?.retry_after) retrySec = Number(errJson.retry_after) || 60;
        } catch {}
        maxRetrySec = Math.max(maxRetrySec, retrySec);
        playbackCooldownUntil.set(base, Date.now() + Math.min(180_000, retrySec * 1000));
        continue;
      }
      if (!res.ok) {
        lastErrorStatus = res.status;
        continue;
      }
      const data = await res.json();
      const streamUrl = String(data?.url || "").trim();
      if (!streamUrl) continue;

      const expMs =
        typeof data?.expires_at === "number"
          ? data.expires_at * 1000
          : data?.expires_at
            ? Date.parse(String(data.expires_at))
            : 0;
      const ttlMs = expMs > Date.now() + 30_000 ? Math.min(3_600_000, expMs - Date.now() - 30_000) : 10 * 60 * 1000;
      playbackCache.set(cacheKey, { data, expiresAt: Date.now() + ttlMs });
      try {
        if (typeof caches !== "undefined" && caches?.default) {
          const ttlSec = Math.max(60, Math.floor(ttlMs / 1000));
          await caches.default.put(
            cfCacheUrl,
            new Response(JSON.stringify(data), {
              headers: {
                "Content-Type": "application/json",
                "Cache-Control": `public, max-age=${ttlSec}`,
              },
            }),
          );
        }
      } catch {}

      return buildXifanPlayPayload(data, proxyEndpoint);
    } catch {
      continue;
    }
  }

  if (sawRateLimit) {
    const waitMin = Math.max(1, Math.ceil(maxRetrySec / 60));
    throw Object.assign(
      new Error(`稀飯動漫暫時限流（請約 ${waitMin} 分鐘後再試，或改用 Kazumi / GiriGiri愛）`),
      { status: 429 },
    );
  }
  throw Object.assign(new Error(`XifanACG playback HTTP ${lastErrorStatus}`), { status: 502 });
}

function buildXifanPlayPayload(data, proxyEndpoint = "/api/xifanacg") {
  const streamUrl = String(data?.url || "").trim();
  const isHls = /\.m3u8(\?|$)/i.test(streamUrl);
  const needsEmptyRef = streamUrl.includes("moedot.net");
  const referer = needsEmptyRef ? "" : `${XIFANACG_WEB_BASE}/`;
  const proxyAction = isHls ? "hls" : "stream";
  const lines = Array.isArray(data?.candidates)
    ? data.candidates
        .filter((c) => c?.url)
        .map((c) => {
          const candUrl = String(c.url).trim();
          const candIsHls = /\.m3u8(\?|$)/i.test(candUrl);
          const candRef = candUrl.includes("moedot.net") ? "" : `${XIFANACG_WEB_BASE}/`;
          return {
            site: String(c.source_code || "xifan"),
            label: String(c.source_name || "稀飯路線"),
            streamUrl: candUrl,
            proxyUrl: `${proxyEndpoint}?action=${candIsHls ? "hls" : "stream"}&url=${encodeURIComponent(candUrl)}&ref=${encodeURIComponent(candRef)}`,
          };
        })
    : [];

  return {
    ok: true,
    streamUrl,
    proxyUrl: `${proxyEndpoint}?action=${proxyAction}&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`,
    referer,
    isHls,
    lines,
  };
}

async function handlePlay(url) {
  const rawPath = String(url.searchParams.get("path") || "").trim();
  if (!rawPath) return errorResponse("Missing path parameter", 400);
  const cleanPath = rawPath.startsWith("xifan:") ? rawPath.slice(6) : rawPath;
  const [epStr, srcStr] = cleanPath.split(":");
  const episodeId = Number(epStr);
  const sourceId = Number(srcStr);
  if (!Number.isInteger(episodeId) || !Number.isInteger(sourceId) || episodeId <= 0 || sourceId <= 0) {
    return errorResponse("Invalid xifanacg play path", 400);
  }
  try {
    const payload = await issueXifanPlaybackData(episodeId, sourceId, "/api/xifanacg");
    return jsonResponse(payload);
  } catch (err) {
    return errorResponse(err?.message || "無法取得稀飯動漫播放地址", err?.status || 502);
  }
}

export async function onRequestOptions() {
  return corsResponse();
}

export async function onRequestGet({ request }) {
  try {
    const url = new URL(request.url);
    const action = url.searchParams.get("action") || "home";
    if (action === "hls" || action === "stream") {
      return await handleHlsProxy(request, "/api/xifanacg", `${XIFANACG_WEB_BASE}/`);
    }
    if (action === "home") return await handleHome();
    if (action === "category") return await handleCategory(url);
    if (action === "search") return await handleSearch(url);
    if (action === "detail") return await handleDetail(url);
    if (action === "play") return await handlePlay(url);
    return errorResponse("Invalid action parameter", 400);
  } catch (error) {
    return errorResponse(error?.message || "XifanACG proxy error", 502);
  }
}
