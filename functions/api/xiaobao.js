import { handleHlsProxy } from "./duboku.js";

const XIAOBAO_BASE = "https://ibaotv.com";
const LEGACY_BASE = "https://www.xiaobaotv.tv";
const VOD_PATH = "/index.php/vod";
const CURRENT_DETAIL = /\/vod\/detail\/id\/(\d+)\.html/;
const LEGACY_DETAIL = /\/movie\/detail\/(\d+)\.html/;
const CURRENT_PLAY = /\/vod\/play\/id\/(\d+)\/sid\/(\d+)\/nid\/(\d+)\.html/;
const LEGACY_PLAY = /\/movie\/play\/(\d+)-(\d+)-(\d+)\.html/;

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36",
  Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
  "Accept-Language": "zh-CN,zh;q=0.9,en-US;q=0.8,en;q=0.7",
  Referer: `${XIAOBAO_BASE}/`,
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

function decodeHtmlEntities(input) {
  return String(input || "")
    .replace(/&amp;/g, "&")
    .replace(/&#0*38;/g, "&")
    .replace(/&#0*39;|&apos;|&rsquo;|&lsquo;/g, "'")
    .replace(/&quot;|&#0*34;|&ldquo;|&rdquo;/g, '"')
    .replace(/&#8211;|&ndash;/g, "-")
    .replace(/&#8212;|&mdash;/g, "-")
    .replace(/&nbsp;/g, " ")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
}

function stripTags(html) {
  return decodeHtmlEntities(String(html || "").replace(/<[^>]+>/g, " "))
    .replace(/\s+/g, " ")
    .trim();
}

function getAttr(tagHtml, attrName) {
  const re = new RegExp(
    `\\b${attrName}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`,
    "i",
  );
  const m = String(tagHtml || "").match(re);
  return m ? decodeHtmlEntities((m[1] ?? m[2] ?? m[3] ?? "").trim()) : "";
}

function resolveAbsoluteUrl(raw) {
  const trimmed = String(raw || "").trim();
  if (!trimmed) return "";
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (trimmed.startsWith("//")) return `https:${trimmed}`;
  if (trimmed.startsWith("/")) return `${XIAOBAO_BASE}${trimmed}`;
  return `${XIAOBAO_BASE}/${trimmed}`;
}

export function extractXiaobaoVodId(input) {
  const trimmed = String(input || "").trim();
  const current = trimmed.match(CURRENT_DETAIL) || trimmed.match(CURRENT_PLAY);
  // The catalogs assign different numeric IDs to titles.
  if (current) return `ibao_${current[1]}`;
  const legacy = trimmed.match(LEGACY_DETAIL) || trimmed.match(LEGACY_PLAY);
  return legacy?.[1] ?? trimmed.replace(/^xbtv_/, "");
}

function extractTypeId(href) {
  return (href.match(/\/vod\/(?:type|show)\/(?:[^/]+\/)*?id\/(\d+)/) ||
    href.match(/\/movie\/(?:type|show)\/(\d+)/))?.[1] ?? null;
}

function isDetailPath(href) {
  return CURRENT_DETAIL.test(href) || LEGACY_DETAIL.test(href);
}

function buildCategoryUrl(typeId, page, filter) {
  const safePage = Math.max(1, Number(page) || 1);
  const effectiveId = String(filter.subType || "").trim() || String(typeId || 202);
  const segments = [`${XIAOBAO_BASE}${VOD_PATH}/show/id/${effectiveId === "202" ? "34" : effectiveId}`];
  if (filter.area && String(filter.area).trim()) {
    segments.push(`area/${encodeURIComponent(String(filter.area).trim())}`);
  }
  if (filter.year && String(filter.year).trim()) {
    segments.push(`year/${encodeURIComponent(String(filter.year).trim())}`);
  }
  if (filter.letter && String(filter.letter).trim()) {
    segments.push(`letter/${encodeURIComponent(String(filter.letter).trim())}`);
  }
  if (filter.by && filter.by !== "time") {
    segments.push(`by/${encodeURIComponent(filter.by)}`);
  }
  if (safePage > 1) {
    segments.push(`page/${safePage}`);
  }
  return `${segments.join("/")}.html`;
}

function buildDetailUrl(idOrPath) {
  const trimmed = String(idOrPath || "").trim();
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (LEGACY_DETAIL.test(trimmed)) return `${LEGACY_BASE}${trimmed}`;
  if (trimmed.startsWith("/")) return `${XIAOBAO_BASE}${trimmed}`;
  const cleanId = extractXiaobaoVodId(trimmed);
  const current = cleanId.match(/^ibao_(\d+)$/);
  return current
    ? `${XIAOBAO_BASE}${VOD_PATH}/detail/id/${current[1]}.html`
    : `${LEGACY_BASE}/movie/detail/${cleanId}.html`;
}

function buildPlayUrl(pathOrUrl) {
  const trimmed = String(pathOrUrl || "").trim();
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (LEGACY_PLAY.test(trimmed)) return `${LEGACY_BASE}${trimmed}`;
  if (trimmed.startsWith("/")) return `${XIAOBAO_BASE}${trimmed}`;
  return `${LEGACY_BASE}/movie/play/${trimmed}.html`;
}

function extractPosterFromHtml(snippet) {
  const origMatch = snippet.match(/data-original\s*=\s*["']([^"']+)["']/i);
  if (origMatch && origMatch[1] && !origMatch[1].includes("loading")) {
    return resolveAbsoluteUrl(decodeHtmlEntities(origMatch[1]));
  }
  const srcMatch = snippet.match(/\bsrc\s*=\s*["']([^"']+)["']/i);
  if (srcMatch && srcMatch[1] && !srcMatch[1].includes("loading")) {
    return resolveAbsoluteUrl(decodeHtmlEntities(srcMatch[1]));
  }
  return "";
}

function parseVodListItemsFromUl(ulHtml) {
  const items = [];
  const seenIds = new Set();
  const liRegex = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
  let m;
  while ((m = liRegex.exec(ulHtml)) !== null) {
    const li = m[1];
    const thumbMatch = li.match(/<a\b[^>]*class=["'][^"']*myui-vodlist__thumb[^"']*["'][^>]*>/i);
    const thumbTag = thumbMatch ? thumbMatch[0] : "";
    const h4Match = li.match(/<h4\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h4>/i);
    const titleAnchorMatch = h4Match ? h4Match[1].match(/<a\b[^>]*>([\s\S]*?)<\/a>/i) : null;

    const anchorTag = titleAnchorMatch ? titleAnchorMatch[0] : thumbTag;
    const href = getAttr(anchorTag, "href") || getAttr(thumbTag, "href");
    if (!isDetailPath(href)) continue;

    const id = extractXiaobaoVodId(href);
    if (seenIds.has(id)) continue;
    seenIds.add(id);

    const attrTitle = getAttr(anchorTag, "title") || getAttr(thumbTag, "title");
    const textTitle = titleAnchorMatch ? stripTags(titleAnchorMatch[1]) : "";
    const title = attrTitle || textTitle;
    if (!title) continue;

    const scoreM = li.match(/<span\b[^>]*class=["'][^"']*\btag\b[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
    const statusM = li.match(/<span\b[^>]*class=["'][^"']*pic-text[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
    const actorsM = li.match(/<p\b[^>]*class=["'][^"']*\btext\b[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);
    const rawActors = actorsM ? stripTags(actorsM[1]) : "";
    const actors = rawActors.startsWith("主演：") ? rawActors.slice(3).trim() : rawActors;

    items.push({
      id,
      title,
      detailUrl: buildDetailUrl(href),
      posterUrl: extractPosterFromHtml(thumbTag || li),
      score: scoreM ? stripTags(scoreM[1]) : "",
      status: statusM ? stripTags(statusM[1]) : "",
      actors,
      director: "",
      categoryName: "",
      region: "",
      year: "",
      overview: "",
    });
  }
  return items;
}

export function parseXiaobaoHomeHtml(html) {
  const sections = [];
  const chunks = html.split(/(?=<div\b[^>]*class=["'][^"']*\bmyui-panel\b(?!__)[^"']*["'])/i);
  for (const chunk of chunks) {
    if (!chunk.includes("myui-panel")) continue;
    const h3Match = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    if (!h3Match) continue;
    const sectionTitle = stripTags(h3Match[1]);
    if (!sectionTitle || sectionTitle === "友情链接") continue;

    const moreMatch = chunk.match(/<a\b[^>]*class=["'][^"']*\bmore\b[^"']*["'][^>]*>/i);
    const moreHref = moreMatch ? getAttr(moreMatch[0], "href") : "";
    const typeId = Number(extractTypeId(moreHref)) || null;

    const ulMatch = chunk.match(/<ul\b[^>]*class=["'][^"']*myui-vodlist\b(?!__)[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
    if (!ulMatch) continue;
    const items = parseVodListItemsFromUl(ulMatch[1]);
    if (items.length > 0) {
      sections.push({ title: sectionTitle, typeId, items });
    }
  }
  return sections;
}

function parseRecentUpdatesHtml(html) {
  const sections = [];
  const chunks = html.split(/(?=<div\b[^>]*class=["'][^"']*\bmyui-panel_hd\b[^"']*["'])/i);
  for (const chunk of chunks) {
    if (!chunk.includes("myui-panel_hd")) continue;
    const h3Match = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    if (!h3Match) continue;
    const title = stripTags(h3Match[1]);
    if (!title) continue;

    const moreMatch = chunk.match(/<a\b[^>]*class=["'][^"']*\bmore\b[^"']*["'][^>]*>/i);
    const moreHref = moreMatch ? getAttr(moreMatch[0], "href") : "";
    const typeId = Number(extractTypeId(moreHref)) || null;

    const ulMatch = chunk.match(/<ul\b[^>]*class=["'][^"']*myui-vodlist__media[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
    if (!ulMatch) continue;

    const items = [];
    const seenIds = new Set();
    const liRegex = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
    let m;
    while ((m = liRegex.exec(ulMatch[1])) !== null) {
      const li = m[1];
      const thumbMatch = li.match(/<a\b[^>]*class=["'][^"']*myui-vodlist__thumb[^"']*["'][^>]*>/i);
      const thumbTag = thumbMatch ? thumbMatch[0] : "";
      const h4Match = li.match(/<h4\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h4>/i);
      const aMatch = h4Match ? h4Match[1].match(/<a\b[^>]*>([\s\S]*?)<\/a>/i) : null;
      const href = getAttr(aMatch ? aMatch[0] : thumbTag, "href") || getAttr(thumbTag, "href");
      if (!isDetailPath(href)) continue;
      const id = extractXiaobaoVodId(href);
      if (seenIds.has(id)) continue;
      seenIds.add(id);

      const itemTitle = (aMatch ? stripTags(aMatch[1]) : "") || getAttr(thumbTag, "title");
      if (!itemTitle) continue;

      const scoreM = li.match(/<span\b[^>]*class=["'][^"']*\btag\b[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
      const statusM = li.match(/<span\b[^>]*class=["'][^"']*pic-text[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);

      let actors = "";
      let categoryName = "";
      let region = "";
      const pRegex = /<p\b[^>]*>([\s\S]*?)<\/p>/gi;
      let pm;
      while ((pm = pRegex.exec(li)) !== null) {
        const text = stripTags(pm[1]);
        if (text.startsWith("主演：")) {
          actors = text.slice(3).trim();
        } else if (text.includes("类型：") || text.includes("分类：")) {
          const catM = text.match(/(?:类型|分类)：\s*([^，\s]+)/);
          const regM = text.match(/地区：\s*(\S+)/);
          categoryName = catM ? catM[1].trim() : categoryName;
          region = regM ? regM[1].trim() : region;
        }
      }

      items.push({
        id,
        title: itemTitle,
        detailUrl: buildDetailUrl(href),
        posterUrl: extractPosterFromHtml(thumbTag || li),
        score: scoreM ? stripTags(scoreM[1]) : "",
        status: statusM ? stripTags(statusM[1]) : "",
        actors,
        director: "",
        categoryName,
        region,
        year: "",
        overview: "",
      });
    }
    if (items.length > 0) sections.push({ title, typeId, items });
  }
  return sections;
}

function extractFilterValueFromHref(href, key) {
  if (key === "type") {
    return extractTypeId(href);
  }
  const m = href.match(new RegExp(`/${key}/([^/]+?)(?:/|\\.html)`));
  if (!m) return null;
  try {
    return decodeURIComponent(m[1]);
  } catch {
    return m[1];
  }
}

function parseFilterGroups(html) {
  const groups = [];
  const ulRegex = /<ul\b[^>]*class=["'][^"']*myui-screen__list[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
  let m;
  while ((m = ulRegex.exec(html)) !== null) {
    const anchors = [...m[1].matchAll(/<a\b([^>]*)>([\s\S]*?)<\/a>/gi)];
    if (anchors.length < 2) continue;
    const groupTitle = stripTags(anchors[0][2]);
    const keyMap = {
      类型: "type",
      地区: "area",
      年份: "year",
      字母: "letter",
      排序: "by",
    };
    const key = keyMap[groupTitle];
    if (!key) continue;

    const options = [];
    for (let i = 1; i < anchors.length; i += 1) {
      const attrs = anchors[i][1];
      const label = stripTags(anchors[i][2]);
      const href = getAttr(`<a ${attrs}>`, "href");
      if (!label || !href) continue;
      if (label === "全部" || label === "时间") {
        options.push({ label, value: "" });
        continue;
      }
      const val = extractFilterValueFromHref(href, key);
      options.push({ label, value: val !== null ? val : label });
    }
    if (options.length > 0) {
      groups.push({ title: groupTitle, key, options });
    }
  }
  return groups;
}

function parsePagination(html, currentPage = 1) {
  let parsedCurrent = currentPage;
  let totalPages = currentPage;

  const pageUl = html.match(/<ul\b[^>]*class=["'][^"']*myui-page[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
  if (pageUl) {
    const xsMatch = pageUl[1].match(
      /<li\b[^>]*class=["'][^"']*visible-xs[^"']*["'][^>]*>[\s\S]*?<a\b[^>]*>([\s\S]*?)<\/a>/i,
    );
    const slashMatch = xsMatch ? stripTags(xsMatch[1]).match(/^(\d+)\s*\/\s*(\d+)$/) : null;
    if (slashMatch) {
      parsedCurrent = Number(slashMatch[1]) || parsedCurrent;
      totalPages = Number(slashMatch[2]) || totalPages;
    } else {
      const hrefRegex = /\bhref\s*=\s*["']([^"']+)["']/gi;
      let hm;
      while ((hm = hrefRegex.exec(pageUl[1])) !== null) {
        const m1 = hm[1].match(/\/page\/(\d+)/);
        if (m1) {
          const p = Number(m1[1]) || 1;
          if (p > totalPages) totalPages = p;
        }
      }
    }
  }
  if (totalPages < parsedCurrent) totalPages = parsedCurrent;
  return { currentPage: parsedCurrent, totalPages };
}

function parseCategoryHtml(html, currentPage = 1) {
  const items = [];
  const seenIds = new Set();
  const ulRegex = /<ul\b[^>]*class=["'][^"']*myui-vodlist\b(?!__)[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
  let um;
  while ((um = ulRegex.exec(html)) !== null) {
    for (const item of parseVodListItemsFromUl(um[1])) {
      if (!seenIds.has(item.id)) {
        seenIds.add(item.id);
        items.push(item);
      }
    }
  }
  const filterGroups = parseFilterGroups(html);
  const pagination = parsePagination(html, currentPage);
  return {
    items,
    currentPage: pagination.currentPage,
    totalPages: pagination.totalPages,
    filterGroups,
  };
}

function parseSearchHtml(html, currentPage = 1) {
  const items = [];
  const seenIds = new Set();
  const ulRegex = /<ul\b[^>]*class=["'][^"']*myui-vodlist__media[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
  let um;
  while ((um = ulRegex.exec(html)) !== null) {
    const liRegex = /<li\b[^>]*>([\s\S]*?)<\/li>/gi;
    let lm;
    while ((lm = liRegex.exec(um[1])) !== null) {
      const li = lm[1];
      const thumbM = li.match(/<a\b[^>]*class=["'][^"']*myui-vodlist__thumb[^"']*["'][^>]*>/i);
      const thumbTag = thumbM ? thumbM[0] : "";
      const h4M = li.match(/<h4\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h4>/i);
      const aM = h4M ? h4M[1].match(/<a\b[^>]*>([\s\S]*?)<\/a>/i) : null;
      const href = getAttr(aM ? aM[0] : thumbTag, "href") || getAttr(thumbTag, "href");
      if (!isDetailPath(href)) continue;

      const id = extractXiaobaoVodId(href);
      if (seenIds.has(id)) continue;
      seenIds.add(id);

      const title = (aM ? stripTags(aM[1]) : "") || getAttr(thumbTag, "title");
      if (!title) continue;

      const scoreM = li.match(/<span\b[^>]*class=["'][^"']*\btag\b[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
      const statusM = li.match(/<span\b[^>]*class=["'][^"']*pic-text[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);

      let director = "";
      let actors = "";
      let categoryName = "";
      let region = "";
      let year = "";
      let overview = "";
      const pRegex = /<p\b[^>]*>([\s\S]*?)<\/p>/gi;
      let pm;
      while ((pm = pRegex.exec(li)) !== null) {
        const text = stripTags(pm[1]);
        if (text.startsWith("导演：")) {
          director = text.slice(3).trim();
        } else if (text.startsWith("主演：")) {
          actors = text.slice(3).trim();
        } else if (text.startsWith("简介：")) {
          overview = text.slice(3).replace(/详情\s*>?\s*$/, "").trim();
        } else if (text.includes("分类：")) {
          const catM = text.match(/分类：\s*([^\s地区年份]+)/);
          const regM = text.match(/地区：\s*([^\s年份]+)/);
          const yearM = text.match(/年份：\s*(\S+)/);
          categoryName = catM ? catM[1].trim() : "";
          region = regM ? regM[1].trim() : "";
          year = yearM ? yearM[1].trim() : "";
        }
      }

      items.push({
        id,
        title,
        detailUrl: buildDetailUrl(href),
        posterUrl: extractPosterFromHtml(thumbTag || li),
        score: scoreM ? stripTags(scoreM[1]) : "",
        status: statusM ? stripTags(statusM[1]) : "",
        actors,
        director,
        categoryName,
        region,
        year,
        overview,
      });
    }
  }
  const pagination = parsePagination(html, currentPage);
  return {
    items,
    currentPage: pagination.currentPage,
    totalPages: pagination.totalPages,
  };
}

function parseEpisodeAnchors(containerHtml) {
  const episodes = [];
  const seen = new Set();
  const anchorRegex = /<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = anchorRegex.exec(containerHtml)) !== null) {
    const href = getAttr(`<a ${m[1]}>`, "href");
    const label = stripTags(m[2]);
    if (!href || !label) continue;
    const xbM = href.match(CURRENT_PLAY) || href.match(LEGACY_PLAY);
    if (xbM && !seen.has(href)) {
      seen.add(href);
      episodes.push({
        label,
        playPath: href,
        sid: xbM[2],
        nid: xbM[3],
      });
    }
  }
  return episodes;
}

export function parseXiaobaoDetailHtml(html, fallbackId) {
  const detailSplit = html.split(/<div\b[^>]*class=["'][^"']*myui-content__detail[^"']*["'][^>]*>/i);
  const detailBlock = detailSplit.length > 1 ? detailSplit[1].split(/<\/div>\s*<div\b/i)[0] : html;

  const titleM =
    detailBlock.match(/<h1\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h1>/i) ||
    html.match(/<h1\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleM ? stripTags(titleM[1]) : "未知影片";

  const thumbSplit = html.split(/<div\b[^>]*class=["'][^"']*myui-content__thumb[^"']*["'][^>]*>/i);
  const thumbBlock = thumbSplit.length > 1 ? thumbSplit[1].slice(0, 1000) : "";
  const posterUrl = extractPosterFromHtml(thumbBlock);

  const scoreM = detailBlock.match(/<span\b[^>]*class=["'][^"']*branch[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
  const score = scoreM ? stripTags(scoreM[1]) : "";

  let categoryName = "";
  let region = "";
  let year = "";
  let updatedAt = "";
  let actors = "";
  let director = "";
  let shortOverview = "";

  const dataPRegex = /<p\b[^>]*class=["'][^"']*\bdata\b[^"']*["'][^>]*>([\s\S]*?)<\/p>/gi;
  let pm;
  while ((pm = dataPRegex.exec(detailBlock)) !== null) {
    const text = stripTags(pm[1]);
    if (text.includes("分类：")) {
      const catM = text.match(/分类：\s*([^\s地区年份]+)/);
      const regM = text.match(/地区：\s*(.+?)(?=\s+年份：|$)/);
      const yearM = text.match(/年份：\s*(\S+)/);
      if (catM) categoryName = catM[1].trim();
      if (regM) region = regM[1].trim();
      if (yearM) year = yearM[1].trim();
    } else if (text.startsWith("更新：")) {
      updatedAt = text.slice(3).trim();
    } else if (text.startsWith("主演：")) {
      actors = text.slice(3).trim();
    } else if (text.startsWith("导演：")) {
      director = text.slice(3).trim();
    } else if (text.startsWith("简介：")) {
      shortOverview = text.slice(3).replace(/详情\s*>?\s*$/, "").trim();
    }
  }

  const descMatch = html.match(
    /id=["']desc["'][^>]*>[\s\S]*?<div\b[^>]*class=["'][^"']*(?:data|sketch)[^"']*["'][^>]*>([\s\S]*?)<\/div>/i,
  );
  const fullDesc = descMatch ? stripTags(descMatch[1]) : "";

  const sourceGroups = [];
  const seenPlaySets = new Set();
  const panelChunks = html.split(/(?=<div\b[^>]*class=["'][^"']*myui-panel(?:-box|\b(?!__))[^"']*["'])/i);
  for (const chunk of panelChunks) {
    if (!chunk.includes("myui-panel")) continue;
    const h3 = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    const heading = h3 ? stripTags(h3[1]) : "";
    const listRegex = /<ul\b[^>]*class=["'][^"']*myui-content__list[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
    let lm;
    while ((lm = listRegex.exec(chunk)) !== null) {
      const eps = parseEpisodeAnchors(lm[1]);
      if (eps.length === 0) continue;
      const sig = eps.map((e) => e.playPath).join(",");
      if (seenPlaySets.has(sig)) continue;
      seenPlaySets.add(sig);
      sourceGroups.push({
        name: heading || `播放線路 ${sourceGroups.length + 1}`,
        episodes: eps,
      });
    }
  }

  if (sourceGroups.length === 0) {
    const listRegex = /<ul\b[^>]*class=["'][^"']*myui-content__list[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
    let lm;
    while ((lm = listRegex.exec(html)) !== null) {
      const eps = parseEpisodeAnchors(lm[1]);
      if (eps.length > 0) {
        sourceGroups.push({
          name: `播放線路 ${sourceGroups.length + 1}`,
          episodes: eps,
        });
      }
    }
  }

  let relatedTitle = "";
  const relatedItems = [];
  const seenRelated = new Set([fallbackId]);
  for (const chunk of panelChunks) {
    if (!chunk.includes("myui-panel")) continue;
    if (chunk.includes("myui-content__list")) continue;
    const h3 = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    const heading = h3 ? stripTags(h3[1]) : "";
    if (!heading || heading === "剧情简介" || heading === "影片评论") continue;

    const vodUlRegex =
      /<ul\b[^>]*class=["'][^"']*\bmyui-vodlist(?:__bd)?\b[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
    const candidates = [];
    let ulMatch;
    while ((ulMatch = vodUlRegex.exec(chunk)) !== null) {
      for (const c of parseVodListItemsFromUl(ulMatch[1])) {
        if (!seenRelated.has(c.id) && seenRelated.add(c.id)) {
          candidates.push(c);
        }
      }
    }
    if (candidates.length > 0) {
      relatedTitle = heading;
      relatedItems.push(...candidates);
      break;
    }
  }

  return {
    id: fallbackId,
    title,
    posterUrl,
    score,
    categoryName,
    region,
    year,
    updatedAt,
    actors,
    director,
    overview: fullDesc || shortOverview,
    sourceGroups,
    relatedTitle,
    relatedItems,
  };
}

function jsUnescape(input) {
  const uFixed = String(input || "").replace(/%u([0-9a-fA-F]{4})/g, (_, hex) =>
    String.fromCharCode(parseInt(hex, 16)),
  );
  try {
    return decodeURIComponent(uFixed);
  } catch {
    return uFixed.replace(/%([0-9a-fA-F]{2})/g, (_, hex) =>
      String.fromCharCode(parseInt(hex, 16)),
    );
  }
}

export function parseXiaobaoPlayStreamUrl(html) {
  const match =
    html.match(/var\s+player_(?:aaaa|data)\s*=\s*(\{[\s\S]*?\})\s*;?\s*<\/script>/i) ||
    html.match(/var\s+player_(?:aaaa|data)\s*=\s*(\{[^\n\r]+\})/i);
  if (!match) return null;
  try {
    const decoded = JSON.parse(match[1]);
    const rawUrl = String(decoded.url || "");
    if (!rawUrl) return null;
    const encrypt = Number(decoded.encrypt || 0);
    if (encrypt === 1) return jsUnescape(rawUrl);
    if (encrypt === 2) {
      const decodedB64 = decodeURIComponent(escape(atob(rawUrl.trim())));
      return jsUnescape(decodedB64);
    }
    return rawUrl;
  } catch {
    return null;
  }
}

export async function onRequestOptions() {
  return new Response(null, {
    status: 204,
    headers: JSON_CORS_HEADERS,
  });
}

export async function onRequestGet({ request }) {
  try {
    const reqUrl = new URL(request.url);
    const action = (reqUrl.searchParams.get("action") || "home").trim();

    if (action === "hls") {
      return await handleHlsProxy(request, "/api/xiaobao", `${XIAOBAO_BASE}/`);
    }

    if (action === "home") {
      const res = await fetch(`${XIAOBAO_BASE}/`, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao home HTTP ${res.status}` }, 502);
      const sections = parseXiaobaoHomeHtml(await res.text());
      return jsonResponse({ sections });
    }

    if (action === "updates") {
      const res = await fetch(`${XIAOBAO_BASE}/index.php/label/new.html`, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao updates HTTP ${res.status}` }, 502);
      const sections = parseRecentUpdatesHtml(await res.text());
      return jsonResponse({ sections });
    }

    if (action === "category") {
      const typeId = Number(reqUrl.searchParams.get("typeId") || "202");
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const filter = {
        subType: reqUrl.searchParams.get("type") || reqUrl.searchParams.get("subType") || "",
        area: reqUrl.searchParams.get("area") || "",
        year: reqUrl.searchParams.get("year") || "",
        letter: reqUrl.searchParams.get("letter") || "",
        by: reqUrl.searchParams.get("by") || "time",
      };
      const url = buildCategoryUrl(typeId, page, filter);
      const res = await fetch(url, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao category HTTP ${res.status}` }, 502);
      return jsonResponse(parseCategoryHtml(await res.text(), page));
    }

    if (action === "search") {
      const q = (reqUrl.searchParams.get("q") || "").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      if (!q) return jsonResponse({ items: [], currentPage: page, totalPages: 1 });
      const url =
        page <= 1
          ? `${XIAOBAO_BASE}${VOD_PATH}/search.html?wd=${encodeURIComponent(q)}`
          : `${XIAOBAO_BASE}${VOD_PATH}/search/page/${page}/wd/${encodeURIComponent(q)}.html`;
      const res = await fetch(url, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao search HTTP ${res.status}` }, 502);
      return jsonResponse(parseSearchHtml(await res.text(), page));
    }

    if (action === "detail") {
      const id = (reqUrl.searchParams.get("id") || "").trim();
      if (!id) return jsonResponse({ error: "Missing id" }, 400);
      const url = buildDetailUrl(id);
      const res = await fetch(url, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao detail HTTP ${res.status}` }, 502);
      const detail = parseXiaobaoDetailHtml(await res.text(), extractXiaobaoVodId(id));
      return jsonResponse({ detail });
    }

    if (action === "play") {
      const path = (reqUrl.searchParams.get("path") || "").trim();
      if (!path) return jsonResponse({ error: "Missing path" }, 400);
      const url = buildPlayUrl(path);
      const res = await fetch(url, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Xiaobao play HTTP ${res.status}` }, 502);
      const streamUrl = parseXiaobaoPlayStreamUrl(await res.text());
      if (!streamUrl) {
        return jsonResponse({ error: "無法解析小寶影院串流位址" }, 404);
      }
      const referer = `${XIAOBAO_BASE}/`;
      const proxyUrl = `/api/xiaobao?action=hls&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`;
      return jsonResponse({
        streamUrl,
        proxyUrl,
        isHls: streamUrl.toLowerCase().includes(".m3u8"),
      });
    }

    return jsonResponse({ error: `Unknown action: ${action}` }, 400);
  } catch (err) {
    return jsonResponse({ error: String(err?.message || err || "Internal error") }, 500);
  }
}
