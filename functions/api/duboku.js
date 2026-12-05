const DUBOKU_BASE = "https://www.dbku.tv";
const DBKK_BASE = "https://www.dbkk.cc";

const DEFAULT_HEADERS = {
  "User-Agent":
    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36",
  Accept: "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
  "Accept-Language": "zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7",
  Referer: `${DUBOKU_BASE}/`,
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

function normalizeTitleKey(title) {
  return String(title || "")
    .toLowerCase()
    .replace(/[\s·・:：\-—_（）()《》【】\[\]]+/g, "");
}

function isDetailHref(href) {
  return href.includes("/voddetail/") || href.includes("/detail/");
}

function resolveAbsoluteUrl(raw, sourceBaseUrl = DUBOKU_BASE) {
  const trimmed = String(raw || "").trim();
  if (!trimmed) return "";
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (trimmed.startsWith("//")) return `https:${trimmed}`;
  if (trimmed.startsWith("/")) return `${sourceBaseUrl}${trimmed}`;
  return `${sourceBaseUrl}/${trimmed}`;
}

export function extractDubokuVodId(input) {
  const trimmed = String(input || "").trim();
  const dbkuCc = trimmed.match(/^dbku_(cc_\d+)$/);
  if (dbkuCc) return dbkuCc[1];
  const rawCc = trimmed.match(/^(cc_\d+)$/);
  if (rawCc) return rawCc[1];
  const dbkuPrefix = trimmed.match(/^dbku_(\d+)$/);
  if (dbkuPrefix) return dbkuPrefix[1];
  const detailMatch = trimmed.match(/\/voddetail\/(\d+)\.html/);
  if (detailMatch) return detailMatch[1];
  const dbkkDetail = trimmed.match(/\/detail\/(\d+)/);
  if (dbkkDetail) return `cc_${dbkkDetail[1]}`;
  const playMatch = trimmed.match(/\/vodplay\/(\d+)-\d+-\d+\.html/);
  if (playMatch) return playMatch[1];
  const dbkkPlay = trimmed.match(/\/(?:play|dbkp)\/(\d+)[/-]/);
  if (dbkkPlay) return `cc_${dbkkPlay[1]}`;
  if (/^\d+$/.test(trimmed)) return trimmed;
  return trimmed;
}

function headersForUrl(url) {
  if (String(url).includes("dbkk.cc")) {
    return { ...DEFAULT_HEADERS, Referer: `${DBKK_BASE}/` };
  }
  return DEFAULT_HEADERS;
}

function buildCategoryUrl(typeId, page, filter) {
  const safePage = Math.max(1, Number(page) || 1);
  const enc = (v) => (String(v || "").trim() ? encodeURIComponent(String(v).trim()) : "");
  return `${DUBOKU_BASE}/vodshow/${typeId}-${enc(filter.area)}-${enc(filter.by || filter.sortBy)}-${enc(filter.subClass || filter.class)}-${enc(filter.lang)}-${enc(filter.letter)}---${safePage}---${enc(filter.year)}.html`;
}

function buildDbkkHkUrl(page, filter) {
  const safePage = Math.max(1, Number(page) || 1);
  const url = new URL(`${DBKK_BASE}/vtype/tv.html`);
  url.searchParams.set("country", filter.area === "台湾" ? "tw" : "hk");
  if (filter.subClass || filter.class) {
    url.searchParams.set("cat", filter.subClass || filter.class);
  }
  if (filter.year) url.searchParams.set("year", filter.year);
  if (safePage > 1) url.searchParams.set("page", String(safePage));
  return url.toString();
}

function buildDetailUrl(idOrPath) {
  const trimmed = String(idOrPath || "").trim();
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (trimmed.startsWith("/detail/")) return `${DBKK_BASE}${trimmed}`;
  if (trimmed.startsWith("/")) return `${DUBOKU_BASE}${trimmed}`;
  const cleanId = extractDubokuVodId(trimmed);
  if (cleanId.startsWith("cc_")) return `${DBKK_BASE}/detail/${cleanId.slice(3)}`;
  return `${DUBOKU_BASE}/voddetail/${cleanId}.html`;
}

function buildPlayUrl(pathOrUrl) {
  const trimmed = String(pathOrUrl || "").trim();
  if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed;
  if (trimmed.startsWith("/play/") || trimmed.startsWith("/dbkp/")) {
    return `${DBKK_BASE}${trimmed}`;
  }
  if (trimmed.startsWith("/")) return `${DUBOKU_BASE}${trimmed}`;
  return `${DUBOKU_BASE}/vodplay/${trimmed}.html`;
}

function extractPosterFromHtml(snippet, sourceBaseUrl = DUBOKU_BASE) {
  const origMatch = snippet.match(/data-original\s*=\s*["']([^"']+)["']/i);
  if (origMatch && origMatch[1] && !origMatch[1].includes("loading")) {
    return resolveAbsoluteUrl(decodeHtmlEntities(origMatch[1]), sourceBaseUrl);
  }
  const srcMatch = snippet.match(/\bsrc\s*=\s*["']([^"']+)["']/i);
  if (srcMatch && srcMatch[1] && !srcMatch[1].includes("loading")) {
    return resolveAbsoluteUrl(decodeHtmlEntities(srcMatch[1]), sourceBaseUrl);
  }
  return "";
}

function parseVodListItemsFromUl(ulHtml, sourceBaseUrl = DUBOKU_BASE) {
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
    if (!href || !isDetailHref(href)) continue;

    const id = extractDubokuVodId(href);
    if (seenIds.has(id)) continue;
    seenIds.add(id);

    const attrTitle = getAttr(anchorTag, "title") || getAttr(thumbTag, "title");
    const textTitle = titleAnchorMatch ? stripTags(titleAnchorMatch[1]) : "";
    const title = attrTitle || textTitle;
    if (!title) continue;

    const posterUrl = extractPosterFromHtml(thumbTag || li, sourceBaseUrl);
    const scoreM = li.match(/<span\b[^>]*class=["'][^"']*\btag\b[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
    const statusM = li.match(/<span\b[^>]*class=["'][^"']*pic-text[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);
    const actorsM = li.match(/<p\b[^>]*class=["'][^"']*\btext\b[^"']*["'][^>]*>([\s\S]*?)<\/p>/i);

    items.push({
      id,
      title,
      detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl),
      posterUrl,
      score: scoreM ? stripTags(scoreM[1]) : "",
      status: statusM ? stripTags(statusM[1]) : "",
      actors: actorsM ? stripTags(actorsM[1]) : "",
      director: "",
      categoryName: "",
      region: "",
      year: "",
      overview: "",
    });
  }
  return items;
}

function parseHomeHtml(html) {
  const sections = [];
  const chunks = html.split(/(?=<div\b[^>]*class=["'][^"']*\bmyui-panel\b(?!__)[^"']*["'])/i);
  for (const chunk of chunks) {
    if (!chunk.includes("myui-panel")) continue;
    const h3Match = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    if (!h3Match) continue;
    const sectionTitle = stripTags(h3Match[1]);
    if (!sectionTitle) continue;

    const moreMatch = chunk.match(/<a\b[^>]*class=["'][^"']*\bmore\b[^"']*["'][^>]*>/i);
    const moreHref = moreMatch ? getAttr(moreMatch[0], "href") : "";
    const typeMatch = moreHref.match(/\/vodtype\/(\d+)\.html/);
    const typeId = typeMatch ? Number(typeMatch[1]) : null;

    const ulMatch = chunk.match(/<ul\b[^>]*class=["'][^"']*myui-vodlist\b(?!__)[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
    if (!ulMatch) continue;
    const items = parseVodListItemsFromUl(ulMatch[1], DUBOKU_BASE);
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
    const typeMatch = moreHref.match(/\/vodtype\/(\d+)\.html/);
    const typeId = typeMatch ? Number(typeMatch[1]) : null;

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
      if (!href || !href.includes("/voddetail/")) continue;
      const id = extractDubokuVodId(href);
      if (seenIds.has(id)) continue;
      seenIds.add(id);

      const itemTitle = (aMatch ? stripTags(aMatch[1]) : "") || getAttr(thumbTag, "title");
      if (!itemTitle) continue;

      let actors = "";
      let categoryName = "";
      let region = "";
      const pRegex = /<p\b[^>]*>([\s\S]*?)<\/p>/gi;
      let pm;
      while ((pm = pRegex.exec(li)) !== null) {
        const text = stripTags(pm[1]);
        if (text.startsWith("主演：")) {
          actors = text.slice(3).trim();
        } else if (text.includes("类型：")) {
          const catM = text.match(/类型：\s*([^，\s]+)/);
          const regM = text.match(/地区：\s*(\S+)/);
          categoryName = catM ? catM[1].trim() : "";
          region = regM ? regM[1].trim() : "";
        }
      }

      items.push({
        id,
        title: itemTitle,
        detailUrl: resolveAbsoluteUrl(href, DUBOKU_BASE),
        posterUrl: extractPosterFromHtml(thumbTag || li, DUBOKU_BASE),
        score: "",
        status: "",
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
  if (href.includes("/vtype/")) {
    try {
      const url = new URL(href.replace(/&amp;/g, "&"), DBKK_BASE);
      if (key === "area") {
        const c = url.searchParams.get("country") || "";
        return c === "tw" ? "台湾" : c === "hk" ? "香港" : c;
      }
      if (key === "class") return url.searchParams.get("cat") || "";
      if (key === "year") return url.searchParams.get("year") || "";
    } catch {}
    return null;
  }
  const match = href.match(/\/vodshow\/([^/]+)\.html/);
  if (!match) return null;
  const parts = match[1].split("-");
  if (parts.length < 12) return null;
  const idxMap = { type: 0, area: 1, by: 2, class: 3, lang: 4, letter: 5, year: 11 };
  const idx = idxMap[key];
  if (idx === undefined || idx < 0 || idx >= parts.length) return null;
  const raw = parts[idx];
  if (!raw) return "";
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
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
      剧情: "class",
      地区: "area",
      年份: "year",
      语言: "lang",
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
      if (key !== "type" && (label === "全部" || label === "时间")) {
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
    const xsMatch = pageUl[1].match(/<li\b[^>]*class=["'][^"']*visible-xs[^"']*["'][^>]*>[\s\S]*?<a\b[^>]*>([\s\S]*?)<\/a>/i);
    const slashMatch = xsMatch ? stripTags(xsMatch[1]).match(/^(\d+)\s*\/\s*(\d+)$/) : null;
    if (slashMatch) {
      parsedCurrent = Number(slashMatch[1]) || parsedCurrent;
      totalPages = Number(slashMatch[2]) || totalPages;
    } else {
      const hrefRegex = /\bhref\s*=\s*["']([^"']+)["']/gi;
      let hm;
      while ((hm = hrefRegex.exec(pageUl[1])) !== null) {
        const href = hm[1];
        const m1 = href.match(/-(\d+)---[^/]*\.html/);
        if (m1) {
          const p = Number(m1[1]) || 1;
          if (p > totalPages) totalPages = p;
        }
        const m2 = href.match(/[?&]page=(\d+)/);
        if (m2) {
          const p = Number(m2[1]) || 1;
          if (p > totalPages) totalPages = p;
        }
      }
    }
  }
  if (totalPages < parsedCurrent) totalPages = parsedCurrent;
  return { currentPage: parsedCurrent, totalPages };
}

function parseCategoryHtml(html, currentPage = 1, sourceBaseUrl = DUBOKU_BASE) {
  const items = [];
  const seenIds = new Set();
  const ulRegex = /<ul\b[^>]*class=["'][^"']*myui-vodlist\b(?!__)[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
  let um;
  while ((um = ulRegex.exec(html)) !== null) {
    for (const item of parseVodListItemsFromUl(um[1], sourceBaseUrl)) {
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

function parseSearchHtml(html, currentPage = 1, sourceBaseUrl = DUBOKU_BASE) {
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
      if (!href || !isDetailHref(href)) continue;

      const id = extractDubokuVodId(href);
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
        detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl),
        posterUrl: extractPosterFromHtml(thumbTag || li, sourceBaseUrl),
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
  let hasDbkkDescOrder = false;

  const anchorRegex = /<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = anchorRegex.exec(containerHtml)) !== null) {
    const href = getAttr(`<a ${m[1]}>`, "href");
    const label = stripTags(m[2]);
    if (!href || !label) continue;

    const dbkuM = href.match(/\/vodplay\/\d+-(\d+)-(\d+)\.html/);
    if (dbkuM && href.includes("/vodplay/")) {
      if (seen.has(href)) continue;
      seen.add(href);
      episodes.push({ label, playPath: href, sid: dbkuM[1] || "1", nid: dbkuM[2] || "1" });
      continue;
    }

    const dbkkM = href.match(/\/play\/(\d+)-([a-zA-Z0-9_]+)/);
    if (dbkkM) {
      const dbkpPath = `/dbkp/${dbkkM[1]}/${dbkkM[2]}`;
      if (seen.has(dbkpPath)) continue;
      seen.add(dbkpPath);
      hasDbkkDescOrder = true;
      episodes.push({ label, playPath: dbkpPath, sid: "1", nid: dbkkM[2] || "1" });
    }
  }

  if (hasDbkkDescOrder && episodes.length > 1) {
    const extractNum = (lbl) => {
      const nm = lbl.match(/(\d+)/);
      return nm ? Number(nm[1]) : null;
    };
    const firstNum = extractNum(episodes[0].label);
    const lastNum = extractNum(episodes[episodes.length - 1].label);
    if (firstNum !== null && lastNum !== null && firstNum > lastNum) {
      episodes.reverse();
    }
  }
  return episodes;
}

function parseDetailHtml(html, fallbackId, sourceBaseUrl = DUBOKU_BASE) {
  const detailSplit = html.split(/<div\b[^>]*class=["'][^"']*myui-content__detail[^"']*["'][^>]*>/i);
  const detailBlock = detailSplit.length > 1 ? detailSplit[1].split(/<\/div>\s*<div\b/i)[0] : html;

  const titleM = detailBlock.match(/<h1\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h1>/i)
    || html.match(/<h1\b[^>]*class=["'][^"']*title[^"']*["'][^>]*>([\s\S]*?)<\/h1>/i);
  const title = titleM ? stripTags(titleM[1]) : "未知影片";

  const thumbSplit = html.split(/<div\b[^>]*class=["'][^"']*myui-content__thumb[^"']*["'][^>]*>/i);
  const thumbBlock = thumbSplit.length > 1 ? thumbSplit[1].slice(0, 1000) : "";
  const posterUrl = extractPosterFromHtml(thumbBlock, sourceBaseUrl);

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
      const regM = text.match(/地区：\s*([^\s年份]+)/);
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

  const descMatch = html.match(/id=["']desc["'][^>]*>[\s\S]*?<div\b[^>]*class=["'][^"']*(?:data|sketch)[^"']*["'][^>]*>([\s\S]*?)<\/div>/i);
  const fullDesc = descMatch ? stripTags(descMatch[1]) : "";

  const tabNames = {};
  const navTabsM = html.match(/<ul\b[^>]*class=["'][^"']*nav-tabs[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
  if (navTabsM) {
    const tabRegex = /<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
    let tm;
    while ((tm = tabRegex.exec(navTabsM[1])) !== null) {
      const href = getAttr(`<a ${tm[1]}>`, "href");
      if (href.startsWith("#")) {
        tabNames[href.slice(1)] = stripTags(tm[2]);
      }
    }
  }

  const sourceGroups = [];
  const paneRegex = /<div\b([^>]*class=["'][^"']*tab-pane[^"']*["'][^>]*)>([\s\S]*?)<\/ul>\s*<\/div>/gi;
  let paneM;
  while ((paneM = paneRegex.exec(html)) !== null) {
    const paneAttrs = paneM[1];
    const paneId = getAttr(`<div ${paneAttrs}>`, "id");
    const groupName = paneId && tabNames[paneId] ? tabNames[paneId] : `播放線路 ${sourceGroups.length + 1}`;
    const eps = parseEpisodeAnchors(paneM[2]);
    if (eps.length > 0) sourceGroups.push({ name: groupName, episodes: eps });
  }

  if (sourceGroups.length === 0) {
    const listRegex = /<ul\b[^>]*class=["'][^"']*myui-content__list[^"']*["'][^>]*>([\s\S]*?)<\/ul>/gi;
    let lm;
    while ((lm = listRegex.exec(html)) !== null) {
      const eps = parseEpisodeAnchors(lm[1]);
      if (eps.length > 0) {
        sourceGroups.push({ name: `播放線路 ${sourceGroups.length + 1}`, episodes: eps });
      }
    }
  }

  // Related panel
  let relatedTitle = "";
  const relatedItems = [];
  const seenRelated = new Set([fallbackId]);
  const panelChunks = html.split(/(?=<div\b[^>]*class=["'][^"']*myui-panel(?:-box|\b(?!__))[^"']*["'])/i);
  for (const chunk of panelChunks) {
    if (!chunk.includes("myui-panel")) continue;
    const h3 = chunk.match(/<h3\b[^>]*class=["'][^"']*\btitle\b[^"']*["'][^>]*>([\s\S]*?)<\/h3>/i);
    const heading = h3 ? stripTags(h3[1]) : "";
    if (!heading || heading === "剧情简介" || heading.includes("视频列表") || heading.includes("网站通知")) {
      continue;
    }

    const candidates = [];
    const vodUl = chunk.match(/<ul\b[^>]*class=["'][^"']*myui-vodlist\b(?!__)[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
    if (vodUl) candidates.push(...parseVodListItemsFromUl(vodUl[1], sourceBaseUrl));

    const textUl = chunk.match(/<ul\b[^>]*class=["'][^"']*myui-vodlist__text[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
    if (textUl) {
      const aRe = /<a\b([^>]*)>([\s\S]*?)<\/a>/gi;
      let am;
      while ((am = aRe.exec(textUl[1])) !== null) {
        const href = getAttr(`<a ${am[1]}>`, "href");
        if (!href || !isDetailHref(href)) continue;
        const id = extractDubokuVodId(href);
        const attrTitle = getAttr(`<a ${am[1]}>`, "title");
        const cleanTitle = attrTitle || stripTags(am[2].replace(/<span\b[^>]*>[\s\S]*?<\/span>/gi, ""));
        if (cleanTitle) {
          candidates.push({
            id,
            title: cleanTitle,
            detailUrl: resolveAbsoluteUrl(href, sourceBaseUrl),
            posterUrl: "",
            score: "",
            status: "",
            actors: "",
            director: "",
            categoryName: "",
            region: "",
            year: "",
            overview: "",
          });
        }
      }
    }

    const filtered = candidates.filter((c) => !seenRelated.has(c.id) && seenRelated.add(c.id));
    if (filtered.length > 0) {
      relatedTitle = heading;
      relatedItems.push(...filtered);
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

// Rank dbkk.cc multi-line streams so we pick a fast CDN instead of the first.
// Known-slow / broken mirrors get a high (worst) rank.
function dubokuCdnRank(url) {
  const u = String(url || "").toLowerCase();
  if (
    u.includes("qqqrst") ||
    u.includes("iqiyi.qqqrst") ||
    u.includes("1080pzy") ||
    u.includes("ijycnd") ||
    u.includes("suonizy") ||
    u.includes("play.jisuzyv")
  ) {
    return 250;
  }
  if (u.includes("lzcdn") || u.includes("cdnlz")) return 10;
  if (u.includes("fengbao")) return 20;
  if (u.includes("gsuus")) return 30;
  if (u.includes("ffzy") || u.includes("feifei")) return 40;
  if (u.includes("bfvvs")) return 50;
  if (u.includes("modujx")) return 80;
  return 100;
}

// Extract ALL dbkk.cc /dbkp/{id}/{ep} stream buttons, sorted best-CDN-first.
export function parseDubokuPlayStreamLines(html) {
  const streams = [];
  const seen = new Set();
  const anchorRegex = /<a\b([^>]*\burl\s*=[^>]*)>([\s\S]*?)<\/a>/gi;
  let m;
  while ((m = anchorRegex.exec(html)) !== null) {
    const rawUrl = getAttr(`<a ${m[1]}>`, "url");
    if (!rawUrl || (!rawUrl.startsWith("http://") && !rawUrl.startsWith("https://"))) continue;
    if (seen.has(rawUrl)) continue;
    seen.add(rawUrl);
    const label = stripTags(m[2]) || rawUrl;
    const isHls = rawUrl.toLowerCase().includes(".m3u8");
    streams.push({
      site: label,
      label,
      url: rawUrl,
      isHls,
      rank: dubokuCdnRank(rawUrl) + (isHls ? 0 : 40),
      canto: label.includes("粤") || label.includes("粵"),
    });
  }
  // Prefer Cantonese (粤/粵) tracks first, then fastest CDN.
  streams.sort((a, b) => {
    if (a.canto !== b.canto) return a.canto ? -1 : 1;
    return a.rank - b.rank;
  });
  return streams;
}

export function parseDubokuPlayStreamUrl(html) {
  const playerMatch =
    html.match(/var\s+player_data\s*=\s*(\{[\s\S]*?\})\s*;?\s*<\/script>/i) ||
    html.match(/var\s+player_data\s*=\s*(\{[^\n\r]+\})/i);

  if (playerMatch) {
    try {
      const data = JSON.parse(playerMatch[1]);
      const rawUrl = String(data.url || "");
      const encrypt = Number(data.encrypt || 0);
      if (rawUrl) {
        if (encrypt === 1) return jsUnescape(rawUrl);
        if (encrypt === 2) {
          const decodedB64 = decodeURIComponent(escape(atob(rawUrl.trim())));
          return jsUnescape(decodedB64);
        }
        return rawUrl;
      }
    } catch {}
  }

  // Fallback: dbkk.cc /dbkp/{id}/{ep} stream buttons (`a[url]`), ranked.
  const streams = parseDubokuPlayStreamLines(html);
  return streams.length > 0 ? streams[0].url : null;
}

function extractDbkpPath(html) {
  const m = html.match(
    /\/dbkp\/\{0\}\/\{1\}['"]\.replace\(['"]\{0\}['"],\s*['"]([^'"]+)['"]\)\.replace\(['"]\{1\}['"],\s*['"]([^'"]+)['"]\)/,
  );
  if (m) return `/dbkp/${m[1]}/${m[2]}`;
  const direct = html.match(/['"](\/dbkp\/\d+\/[a-zA-Z0-9_]+)['"]/);
  return direct ? direct[1] : null;
}

function mergeVodLists(primaryItems, secondaryItems) {
  const merged = [];
  const seenIds = new Set();
  const seenTitles = new Set();
  for (const item of [...primaryItems, ...secondaryItems]) {
    if (seenIds.has(item.id)) continue;
    seenIds.add(item.id);
    const tKey = normalizeTitleKey(item.title);
    if (tKey && seenTitles.has(tKey)) continue;
    if (tKey) seenTitles.add(tKey);
    merged.push(item);
  }
  return merged;
}

/**
 * Shared HLS manifest-rewriting & binary segment/key CORS+Referer proxy.
 */
export async function handleHlsProxy(request, proxyEndpointPath, defaultReferer) {
  const reqUrl = new URL(request.url);
  const targetRaw = reqUrl.searchParams.get("url") || "";
  const hasExplicitRef = reqUrl.searchParams.has("ref");
  const referer = hasExplicitRef ? reqUrl.searchParams.get("ref") || "" : defaultReferer;
  if (!targetRaw) {
    return jsonResponse({ error: "Missing url parameter" }, 400);
  }
  let targetUrl;
  try {
    targetUrl = new URL(targetRaw);
  } catch {
    return jsonResponse({ error: "Invalid upstream URL" }, 400);
  }
  if (targetUrl.protocol !== "http:" && targetUrl.protocol !== "https:") {
    return jsonResponse({ error: "Unsupported protocol" }, 400);
  }

  const buildUpstreamHeaders = (mode) => {
    const hdrs = new Headers({
      "User-Agent": DEFAULT_HEADERS["User-Agent"],
      Accept: "*/*",
    });
    if (mode !== "bare" && referer) {
      hdrs.set("Referer", referer);
      if (mode === "with-origin" && referer.includes("kubb.tv")) {
        try {
          hdrs.set("Origin", new URL(referer).origin);
        } catch {}
      }
    }
    const rangeHeader = request.headers.get("Range");
    if (rangeHeader) {
      hdrs.set("Range", rangeHeader);
    }
    return hdrs;
  };

  const preferBareFirst = !referer || targetUrl.hostname.endsWith("moedot.net");
  let upstreamRes = await fetch(targetUrl.toString(), {
    headers: buildUpstreamHeaders(preferBareFirst ? "bare" : "with-origin"),
    redirect: "follow",
  });
  if (
    !preferBareFirst &&
    (upstreamRes.status === 400 || upstreamRes.status === 403 || upstreamRes.status === 520)
  ) {
    upstreamRes = await fetch(targetUrl.toString(), {
      headers: buildUpstreamHeaders("no-origin"),
      redirect: "follow",
    });
  }
  if (
    !preferBareFirst &&
    (upstreamRes.status === 400 || upstreamRes.status === 403 || upstreamRes.status === 520)
  ) {
    upstreamRes = await fetch(targetUrl.toString(), {
      headers: buildUpstreamHeaders("bare"),
      redirect: "follow",
    });
  }

  if (!upstreamRes.ok && upstreamRes.status !== 206) {
    return jsonResponse({ error: `Upstream HTTP ${upstreamRes.status}` }, upstreamRes.status);
  }

  const contentType = (upstreamRes.headers.get("content-type") || "").toLowerCase();
  const isPlaylist =
    targetUrl.pathname.toLowerCase().includes(".m3u8") ||
    contentType.includes("mpegurl") ||
    contentType.includes("x-mpegurl");

  if (isPlaylist) {
    const rawText = await upstreamRes.text();
    const baseHref = upstreamRes.url || targetUrl.toString();
    const mkProxyUrl = (absOrRel) => {
      const resolved = new URL(absOrRel, baseHref).toString();
      return `${proxyEndpointPath}?action=hls&url=${encodeURIComponent(resolved)}&ref=${encodeURIComponent(referer)}`;
    };

    const rewritten = rawText
      .split(/\r?\n/)
      .map((rawLine) => {
        const line = rawLine.trim();
        if (!line) return "";
        if (line.startsWith("#")) {
          if (line.includes('URI="')) {
            return line.replace(/URI="([^"]+)"/g, (_, uri) => `URI="${mkProxyUrl(uri)}"`);
          }
          return line;
        }
        return mkProxyUrl(line);
      })
      .join("\n");

    return new Response(rewritten, {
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

  const outHeaders = new Headers({
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, OPTIONS",
    "Access-Control-Allow-Headers": "Range",
    "Access-Control-Expose-Headers": "Content-Length, Content-Range, Accept-Ranges",
    "Cache-Control": "public, max-age=300",
  });

  const lowerPath = targetUrl.pathname.toLowerCase();
  let resolvedType = contentType || "application/octet-stream";
  if (lowerPath.endsWith(".ts") || resolvedType.includes("text/plain")) {
    if (lowerPath.endsWith(".ts")) resolvedType = "video/mp2t";
  } else if (lowerPath.endsWith(".mp4")) {
    resolvedType = "video/mp4";
  }
  outHeaders.set("Content-Type", resolvedType);

  for (const h of ["content-length", "content-range", "accept-ranges"]) {
    const val = upstreamRes.headers.get(h);
    if (val) outHeaders.set(h, val);
  }

  return new Response(upstreamRes.body, {
    status: upstreamRes.status,
    headers: outHeaders,
  });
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
      return await handleHlsProxy(request, "/api/duboku", `${DUBOKU_BASE}/`);
    }

    if (action === "home") {
      const res = await fetch(`${DUBOKU_BASE}/`, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Duboku home HTTP ${res.status}` }, 502);
      const sections = parseHomeHtml(await res.text());
      return jsonResponse({ sections });
    }

    if (action === "updates") {
      const res = await fetch(`${DUBOKU_BASE}/label/new.html`, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Duboku updates HTTP ${res.status}` }, 502);
      const sections = parseRecentUpdatesHtml(await res.text());
      return jsonResponse({ sections });
    }

    if (action === "category") {
      const typeId = Number(reqUrl.searchParams.get("typeId") || "2");
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      const filter = {
        area: reqUrl.searchParams.get("area") || "",
        by: reqUrl.searchParams.get("by") || "time",
        subClass: reqUrl.searchParams.get("class") || "",
        lang: reqUrl.searchParams.get("lang") || "",
        letter: reqUrl.searchParams.get("letter") || "",
        year: reqUrl.searchParams.get("year") || "",
      };

      if (typeId === 20) {
        const dbkkUrl = buildDbkkHkUrl(page, filter);
        const dbkuUrl = buildCategoryUrl(20, page, filter);
        const [dbkkRes, dbkuRes] = await Promise.all([
          fetch(dbkkUrl, { headers: headersForUrl(dbkkUrl) })
            .then(async (r) =>
              r.ok ? parseCategoryHtml(await r.text(), page, DBKK_BASE) : null,
            )
            .catch(() => null),
          page === 1
            ? fetch(dbkuUrl, { headers: DEFAULT_HEADERS })
                .then(async (r) =>
                  r.ok ? parseCategoryHtml(await r.text(), page, DUBOKU_BASE) : null,
                )
                .catch(() => null)
            : Promise.resolve(null),
        ]);

        if (!dbkkRes && !dbkuRes) {
          return jsonResponse({ error: "Duboku HK drama fetch failed" }, 502);
        }
        if (!dbkkRes) return jsonResponse(dbkuRes);
        if (!dbkuRes || page > 1) return jsonResponse(dbkkRes);
        return jsonResponse({
          items: mergeVodLists(dbkkRes.items, dbkuRes.items),
          currentPage: dbkkRes.currentPage,
          totalPages: dbkkRes.totalPages,
          filterGroups: dbkkRes.filterGroups.length ? dbkkRes.filterGroups : dbkuRes.filterGroups,
        });
      }

      const url = buildCategoryUrl(typeId, page, filter);
      const res = await fetch(url, { headers: DEFAULT_HEADERS });
      if (!res.ok) return jsonResponse({ error: `Duboku category HTTP ${res.status}` }, 502);
      return jsonResponse(parseCategoryHtml(await res.text(), page, DUBOKU_BASE));
    }

    if (action === "search") {
      const q = (reqUrl.searchParams.get("q") || "").trim();
      const page = Math.max(1, Number(reqUrl.searchParams.get("page") || "1") || 1);
      if (!q) return jsonResponse({ items: [], currentPage: page, totalPages: 1 });

      const dbkuUrl =
        page <= 1
          ? `${DUBOKU_BASE}/vodsearch/-------------.html?wd=${encodeURIComponent(q)}`
          : `${DUBOKU_BASE}/vodsearch/${encodeURIComponent(q)}----------${page}---.html`;
      const dbkkUrl = `${DBKK_BASE}/vodsearch?wd=${encodeURIComponent(q)}`;

      const [dbkuRes, dbkkRes] = await Promise.all([
        fetch(dbkuUrl, { headers: DEFAULT_HEADERS })
          .then(async (r) =>
            r.ok ? parseSearchHtml(await r.text(), page, DUBOKU_BASE) : null,
          )
          .catch(() => null),
        page === 1
          ? fetch(dbkkUrl, { headers: headersForUrl(dbkkUrl) })
              .then(async (r) =>
                r.ok ? parseSearchHtml(await r.text(), page, DBKK_BASE) : null,
              )
              .catch(() => null)
          : Promise.resolve(null),
      ]);

      if (!dbkuRes && !dbkkRes) {
        return jsonResponse({ error: "Duboku search failed" }, 502);
      }
      if (!dbkkRes || dbkkRes.items.length === 0) return jsonResponse(dbkuRes);
      if (!dbkuRes || dbkuRes.items.length === 0) return jsonResponse(dbkkRes);
      return jsonResponse({
        items: mergeVodLists(dbkuRes.items, dbkkRes.items),
        currentPage: dbkuRes.currentPage,
        totalPages: Math.max(dbkuRes.totalPages, dbkkRes.totalPages),
      });
    }

    if (action === "detail") {
      const id = (reqUrl.searchParams.get("id") || "").trim();
      if (!id) return jsonResponse({ error: "Missing id" }, 400);
      const url = buildDetailUrl(id);
      const sourceBase = url.includes("dbkk.cc") ? DBKK_BASE : DUBOKU_BASE;
      const res = await fetch(url, { headers: headersForUrl(url) });
      if (!res.ok) return jsonResponse({ error: `Duboku detail HTTP ${res.status}` }, 502);
      const detail = parseDetailHtml(await res.text(), extractDubokuVodId(id), sourceBase);
      return jsonResponse({ detail });
    }

    if (action === "play") {
      const path = (reqUrl.searchParams.get("path") || "").trim();
      if (!path) return jsonResponse({ error: "Missing path" }, 400);
      const url = buildPlayUrl(path);
      const res = await fetch(url, { headers: headersForUrl(url) });
      if (!res.ok) return jsonResponse({ error: `Duboku play HTTP ${res.status}` }, 502);
      const body = await res.text();
      let rankedLines = parseDubokuPlayStreamLines(body);
      let streamUrl = parseDubokuPlayStreamUrl(body);
      if (!streamUrl) {
        const dbkpPath = extractDbkpPath(body);
        if (dbkpPath) {
          const dbkpUrl = `${DBKK_BASE}${dbkpPath}`;
          const dbkpRes = await fetch(dbkpUrl, { headers: headersForUrl(dbkpUrl) });
          if (dbkpRes.ok) {
            const dbkpBody = await dbkpRes.text();
            rankedLines = parseDubokuPlayStreamLines(dbkpBody);
            streamUrl = parseDubokuPlayStreamUrl(dbkpBody);
          }
        }
      }
      if (!streamUrl) {
        return jsonResponse({ error: "無法解析 Duboku 串流位址" }, 404);
      }
      const referer = url.includes("dbkk.cc") ? `${DBKK_BASE}/` : `${DUBOKU_BASE}/`;
      const proxyUrl = `/api/duboku?action=hls&url=${encodeURIComponent(streamUrl)}&ref=${encodeURIComponent(referer)}`;
      // Many duboku CDNs send ACAO=* so the browser can play the m3u8 directly,
      // skipping the per-segment edge proxy (which is the main source of lag).
      const hlsHosts = new Set();
      for (const l of rankedLines) {
        try {
          hlsHosts.add(new URL(l.url).hostname);
        } catch {}
      }
      const preferDirectHosts = Array.from(hlsHosts).some((h) =>
        /lzcdn|cdnlz|fengbao|gsuus|ffzy|feifei|bfvvs|modujx/i.test(h),
      );
      return jsonResponse({
        streamUrl,
        proxyUrl,
        isHls: streamUrl.toLowerCase().includes(".m3u8"),
        preferDirect: preferDirectHosts,
        referer,
        lines: rankedLines.slice(0, 6).map((l, idx) => ({
          site: l.site || `line${idx}`,
          label: l.label,
          streamUrl: l.url,
          proxyUrl: `/api/duboku?action=hls&url=${encodeURIComponent(l.url)}&ref=${encodeURIComponent(referer)}`,
        })),
      });
    }

    return jsonResponse({ error: `Unknown action: ${action}` }, 400);
  } catch (err) {
    return jsonResponse({ error: String(err?.message || err || "Internal error") }, 500);
  }
}
