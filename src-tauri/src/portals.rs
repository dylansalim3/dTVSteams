use std::collections::{HashMap, HashSet};
use std::sync::{LazyLock, Mutex, OnceLock};

use regex::Regex;
use reqwest::header::{
    HeaderMap, HeaderValue, ACCEPT, ACCEPT_LANGUAGE, AUTHORIZATION, CONTENT_TYPE, ORIGIN, REFERER,
    USER_AGENT,
};
use scraper::{ElementRef, Html, Selector};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::catalog::http_client;

pub const DUBOKU_BASE: &str = "https://www.dbku.tv";
pub const DBKK_BASE: &str = "https://www.dbkk.cc";
pub const KUBB_WEB_BASE: &str = "https://www.kubb.tv";
pub const KUBB_M10_BASE: &str = "https://m10.kubb.tv";
pub const KUBB_RANK_BASE: &str = "https://rankv21.kubb.tv";
pub const XIAOBAO_BASE: &str = "https://ibaotv.com";
pub const NUNUYY_BASE: &str = "https://www.nunuyy5.com";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalVodItem {
    pub id: String,
    #[serde(default)]
    pub key: String,
    pub title: String,
    pub detail_url: String,
    pub poster_url: String,
    pub score: String,
    pub status: String,
    pub actors: String,
    pub director: String,
    pub category_name: String,
    pub region: String,
    pub year: String,
    #[serde(default)]
    pub lang: String,
    #[serde(default)]
    pub cid: String,
    pub overview: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalHomeSection {
    pub title: String,
    pub type_id: Option<Value>,
    pub items: Vec<PortalVodItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalFilterOption {
    pub label: String,
    pub value: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalFilterGroup {
    pub title: String,
    pub key: String,
    pub options: Vec<PortalFilterOption>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalPageResult {
    pub items: Vec<PortalVodItem>,
    pub current_page: u32,
    pub total_pages: u32,
    pub total_count: Option<u64>,
    pub filter_groups: Vec<PortalFilterGroup>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalEpisodeLink {
    pub label: String,
    pub play_path: String,
    pub sid: String,
    pub nid: String,
    pub update_date: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalSourceGroup {
    pub name: String,
    pub video_key: String,
    pub episodes: Vec<PortalEpisodeLink>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalVodDetail {
    pub id: String,
    pub title: String,
    pub poster_url: String,
    pub score: String,
    pub category_name: String,
    pub region: String,
    pub year: String,
    pub updated_at: String,
    pub actors: String,
    pub director: String,
    pub overview: String,
    pub lang: String,
    pub cid: String,
    pub source_groups: Vec<PortalSourceGroup>,
    pub related_title: String,
    pub related_items: Vec<PortalVodItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalPlayLineOption {
    pub site: String,
    pub label: String,
    pub play_path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PortalPlayResult {
    pub stream_url: String,
    pub referer: String,
    pub is_hls: bool,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub lines: Vec<PortalPlayLineOption>,
}

#[derive(Debug, Clone)]
pub struct HlsSegment {
    pub url: String,
    pub duration: f64,
}

#[derive(Debug, Clone)]
pub struct HlsVariant {
    pub url: String,
    pub bandwidth: u64,
}

#[derive(Debug, Clone)]
pub struct HlsPlaylistInfo {
    pub is_master: bool,
    pub variants: Vec<HlsVariant>,
    pub segments: Vec<HlsSegment>,
    pub target_duration: u64,
    pub has_unsupported_encryption: bool,
}

pub fn parse_hls_playlist(content: &str, base_url: &str) -> HlsPlaylistInfo {
    let base = reqwest::Url::parse(base_url).ok();
    let mut variants = Vec::new();
    let mut segments = Vec::new();
    let mut has_unsupported_encryption = false;
    let mut pending_bandwidth: Option<u64> = None;
    let mut next_is_variant = false;
    let mut pending_duration: f64 = 10.0;
    let mut target_duration: u64 = 10;

    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }
        if line.starts_with("#EXT-X-KEY:") && !line.contains("METHOD=NONE") {
            has_unsupported_encryption = true;
            continue;
        }
        if let Some(rest) = line.strip_prefix("#EXT-X-TARGETDURATION:") {
            if let Ok(td) = rest.trim().parse::<u64>() {
                target_duration = td.max(1);
            }
            continue;
        }
        if let Some(rest) = line.strip_prefix("#EXTINF:") {
            let num_str = rest.split(',').next().unwrap_or("").trim();
            pending_duration = num_str.parse::<f64>().unwrap_or(10.0).max(0.1);
            continue;
        }
        if line.starts_with("#EXT-X-STREAM-INF:") {
            let bw = Regex::new(r"BANDWIDTH=(\d+)")
                .ok()
                .and_then(|re| re.captures(line))
                .and_then(|c| c.get(1))
                .and_then(|m| m.as_str().parse::<u64>().ok())
                .unwrap_or(0);
            pending_bandwidth = Some(bw);
            next_is_variant = true;
            continue;
        }
        if line.starts_with('#') {
            continue;
        }
        let resolved = base
            .as_ref()
            .and_then(|b| b.join(line).ok())
            .map(|u| u.to_string())
            .unwrap_or_else(|| line.to_string());
        if next_is_variant {
            variants.push(HlsVariant {
                url: resolved,
                bandwidth: pending_bandwidth.unwrap_or(0),
            });
            pending_bandwidth = None;
            next_is_variant = false;
        } else {
            segments.push(HlsSegment {
                url: resolved,
                duration: pending_duration,
            });
            pending_duration = 10.0;
        }
    }

    variants.sort_by(|a, b| b.bandwidth.cmp(&a.bandwidth));
    HlsPlaylistInfo {
        is_master: !variants.is_empty() && segments.is_empty(),
        variants,
        segments,
        target_duration,
        has_unsupported_encryption,
    }
}

// ---------- Shared Text & Crypto Helpers ----------

fn normalize_ws(input: &str) -> String {
    input.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn elem_text(el: &ElementRef) -> String {
    normalize_ws(&el.text().collect::<Vec<_>>().join(" "))
}

fn normalize_title_key(title: &str) -> String {
    title
        .to_lowercase()
        .chars()
        .filter(|c| {
            !c.is_whitespace()
                && !matches!(
                    c,
                    '·' | '・' | ':' | '：' | '-' | '—' | '_' | '（' | '）' | '(' | ')' | '《' | '》' | '【' | '】' | '[' | ']'
                )
        })
        .collect()
}

fn decode_base64(input: &str) -> Result<Vec<u8>, String> {
    let cleaned: String = input.chars().filter(|c| !c.is_whitespace()).collect();
    let mut out = Vec::with_capacity((cleaned.len() * 3) / 4);
    let mut buf: u32 = 0;
    let mut bits: u8 = 0;
    for ch in cleaned.chars() {
        if ch == '=' {
            break;
        }
        let val = match ch {
            'A'..='Z' => (ch as u8 - b'A') as u32,
            'a'..='z' => (ch as u8 - b'a' + 26) as u32,
            '0'..='9' => (ch as u8 - b'0' + 52) as u32,
            '+' => 62,
            '/' => 63,
            _ => continue,
        };
        buf = (buf << 6) | val;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push(((buf >> bits) & 0xff) as u8);
        }
    }
    Ok(out)
}

fn js_unescape(input: &str) -> String {
    let unicode_fixed = Regex::new(r"%u([0-9a-fA-F]{4})")
        .map(|re| {
            re.replace_all(input, |caps: &regex::Captures| {
                u32::from_str_radix(&caps[1], 16)
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string())
                    .unwrap_or_default()
            })
            .into_owned()
        })
        .unwrap_or_else(|_| input.to_string());

    urlencoding::decode(&unicode_fixed)
        .map(|s| s.into_owned())
        .unwrap_or(unicode_fixed)
}

pub fn decode_player_url(raw_url: &str, encrypt: i64) -> String {
    if raw_url.trim().is_empty() {
        return String::new();
    }
    match encrypt {
        1 => js_unescape(raw_url),
        2 => {
            if let Ok(bytes) = decode_base64(raw_url) {
                let s = String::from_utf8_lossy(&bytes);
                js_unescape(&s)
            } else {
                String::new()
            }
        }
        _ => raw_url.trim().to_string(),
    }
}

/// Pure-Rust RFC 1321 MD5 lowercase hex.
pub fn md5_hex(input: &str) -> String {
    let bytes = input.as_bytes();
    const S: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
        5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
        4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
        6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];
    const K: [u32; 64] = [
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

    let bit_len = (bytes.len() as u64) * 8;
    let pad_len = (56usize.wrapping_sub(bytes.len() + 1)) % 64;
    let mut padded = Vec::with_capacity(bytes.len() + 1 + pad_len + 8);
    padded.extend_from_slice(bytes);
    padded.push(0x80);
    padded.resize(bytes.len() + 1 + pad_len, 0);
    padded.extend_from_slice(&bit_len.to_le_bytes());

    let mut a0: u32 = 0x67452301;
    let mut b0: u32 = 0xefcdab89;
    let mut c0: u32 = 0x98badcfe;
    let mut d0: u32 = 0x10325476;

    for chunk in padded.chunks_exact(64) {
        let mut m = [0u32; 16];
        for (i, w) in m.iter_mut().enumerate() {
            let j = i * 4;
            *w = u32::from_le_bytes([chunk[j], chunk[j + 1], chunk[j + 2], chunk[j + 3]]);
        }
        let (mut a, mut b, mut c, mut d) = (a0, b0, c0, d0);
        for i in 0..64 {
            let (f, g) = match i {
                0..=15 => ((b & c) | ((!b) & d), i),
                16..=31 => ((d & b) | ((!d) & c), (5 * i + 1) % 16),
                32..=47 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | (!d)), (7 * i) % 16),
            };
            let temp = d;
            d = c;
            c = b;
            let sum = a.wrapping_add(f).wrapping_add(K[i]).wrapping_add(m[g]);
            b = b.wrapping_add(sum.rotate_left(S[i]));
            a = temp;
        }
        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }

    let mut out = String::with_capacity(32);
    for v in [a0, b0, c0, d0] {
        for b in v.to_le_bytes() {
            out.push_str(&format!("{:02x}", b));
        }
    }
    out
}

// ---------- Duboku Client & Parsers ----------

fn duboku_headers(referer: &str) -> HeaderMap {
    let mut map = HeaderMap::new();
    map.insert(
        ACCEPT,
        HeaderValue::from_static("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"),
    );
    map.insert(
        ACCEPT_LANGUAGE,
        HeaderValue::from_static("zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7"),
    );
    if let Ok(val) = HeaderValue::from_str(referer) {
        map.insert(REFERER, val);
    }
    map
}

fn is_detail_href(href: &str) -> bool {
    href.contains("/voddetail/") || href.contains("/detail/")
}

pub fn extract_duboku_vod_id(input: &str) -> String {
    let trimmed = input.trim();
    if let Some(rest) = trimmed.strip_prefix("dbku_") {
        return rest.to_string();
    }
    if trimmed.starts_with("cc_") && trimmed[3..].chars().all(|c| c.is_ascii_digit()) {
        return trimmed.to_string();
    }
    if let Some(c) = Regex::new(r"/voddetail/(\d+)\.html").ok().and_then(|r| r.captures(trimmed)) {
        return c[1].to_string();
    }
    if let Some(c) = Regex::new(r"/detail/(\d+)").ok().and_then(|r| r.captures(trimmed)) {
        return format!("cc_{}", &c[1]);
    }
    if let Some(c) = Regex::new(r"/vodplay/(\d+)-\d+-\d+\.html").ok().and_then(|r| r.captures(trimmed)) {
        return c[1].to_string();
    }
    if let Some(c) = Regex::new(r"/(?:play|dbkp)/(\d+)[/-]").ok().and_then(|r| r.captures(trimmed)) {
        return format!("cc_{}", &c[1]);
    }
    trimmed.to_string()
}

fn resolve_abs(raw: &str, base: &str) -> String {
    let t = raw.trim();
    if t.is_empty() {
        return String::new();
    }
    if t.starts_with("http://") || t.starts_with("https://") {
        return t.to_string();
    }
    if t.starts_with("//") {
        return format!("https:{}", t);
    }
    if t.starts_with('/') {
        return format!("{}{}", base, t);
    }
    format!("{}/{}", base, t)
}

fn extract_poster_el(el: Option<ElementRef>, base: &str) -> String {
    let Some(el) = el else {
        return String::new();
    };
    if let Some(d) = el.value().attr("data-original") {
        let d = d.trim();
        if !d.is_empty() && !d.contains("loading") {
            return resolve_abs(d, base);
        }
    }
    if let Some(s) = el.value().attr("src") {
        let s = s.trim();
        if !s.is_empty() && !s.contains("loading") {
            return resolve_abs(s, base);
        }
    }
    String::new()
}

fn parse_vod_list_nodes<'a>(
    nodes: impl Iterator<Item = ElementRef<'a>>,
    base: &str,
) -> Vec<PortalVodItem> {
    let sel_thumb = Selector::parse("a.myui-vodlist__thumb").unwrap();
    let sel_h4_a = Selector::parse("h4.title a").unwrap();
    let sel_tag = Selector::parse("span.pic-tag span.tag").unwrap();
    let sel_pic_text = Selector::parse("span.pic-text").unwrap();
    let sel_p_text = Selector::parse("p.text").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for li in nodes {
        let thumb = li.select(&sel_thumb).next();
        let title_a = li.select(&sel_h4_a).next().or(thumb);
        let Some(title_a) = title_a else { continue };
        let href = title_a
            .value()
            .attr("href")
            .or_else(|| thumb.and_then(|t| t.value().attr("href")))
            .unwrap_or("")
            .trim();
        if href.is_empty() || !is_detail_href(href) {
            continue;
        }
        let id = extract_duboku_vod_id(href);
        if !seen.insert(id.clone()) {
            continue;
        }
        let attr_title = title_a.value().attr("title").unwrap_or("").trim();
        let raw_title = if !attr_title.is_empty() {
            attr_title.to_string()
        } else {
            elem_text(&title_a)
        };
        if raw_title.is_empty() {
            continue;
        }
        items.push(PortalVodItem {
            id,
            key: String::new(),
            title: raw_title,
            detail_url: resolve_abs(href, base),
            poster_url: extract_poster_el(thumb, base),
            score: li.select(&sel_tag).next().map(|e| elem_text(&e)).unwrap_or_default(),
            status: li.select(&sel_pic_text).next().map(|e| elem_text(&e)).unwrap_or_default(),
            actors: li.select(&sel_p_text).next().map(|e| elem_text(&e)).unwrap_or_default(),
            director: String::new(),
            category_name: String::new(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        });
    }
    items
}

fn extract_filter_val_from_href(href: &str, key: &str) -> Option<String> {
    if href.contains("/vtype/") {
        let cleaned = href.replace("&amp;", "&");
        let parsed = reqwest::Url::parse(&format!("{}{}", DBKK_BASE, cleaned))
            .or_else(|_| reqwest::Url::parse(&cleaned))
            .ok()?;
        let pairs: HashMap<String, String> = parsed.query_pairs().into_owned().collect();
        return match key {
            "area" => match pairs.get("country").map(String::as_str) {
                Some("tw") => Some("台湾".to_string()),
                Some("hk") => Some("香港".to_string()),
                Some(v) => Some(v.to_string()),
                None => None,
            },
            "class" => Some(pairs.get("cat").cloned().unwrap_or_default()),
            "year" => Some(pairs.get("year").cloned().unwrap_or_default()),
            _ => None,
        };
    }
    let m = Regex::new(r"/vodshow/([^/]+)\.html").ok()?.captures(href)?;
    let parts: Vec<&str> = m[1].split('-').collect();
    if parts.len() < 12 {
        return None;
    }
    let idx = match key {
        "type" => 0,
        "area" => 1,
        "by" => 2,
        "class" => 3,
        "lang" => 4,
        "letter" => 5,
        "year" => 11,
        _ => return None,
    };
    let raw = parts.get(idx).copied().unwrap_or("");
    if raw.is_empty() {
        return Some(String::new());
    }
    Some(urlencoding::decode(raw).map(|s| s.into_owned()).unwrap_or_else(|_| raw.to_string()))
}

fn parse_pagination(doc: &Html, current_page: u32) -> (u32, u32) {
    let mut parsed_curr = current_page;
    let mut total_pages = current_page;
    let sel_xs = Selector::parse("ul.myui-page li.visible-xs a").unwrap();
    if let Some(a) = doc.select(&sel_xs).next() {
        let text = elem_text(&a);
        if let Some(cap) = Regex::new(r"^(\d+)\s*/\s*(\d+)$").ok().and_then(|r| r.captures(&text)) {
            parsed_curr = cap[1].parse::<u32>().unwrap_or(parsed_curr);
            total_pages = cap[2].parse::<u32>().unwrap_or(total_pages);
            return (parsed_curr, total_pages.max(parsed_curr));
        }
    }
    let sel_a = Selector::parse("ul.myui-page li a").unwrap();
    let re1 = Regex::new(r"-(\d+)---[^/]*\.html").unwrap();
    let re2 = Regex::new(r"[?&]page=(\d+)").unwrap();
    for a in doc.select(&sel_a) {
        let href = a.value().attr("href").unwrap_or("");
        if let Some(c) = re1.captures(href) {
            total_pages = total_pages.max(c[1].parse::<u32>().unwrap_or(1));
        }
        if let Some(c) = re2.captures(href) {
            total_pages = total_pages.max(c[1].parse::<u32>().unwrap_or(1));
        }
    }
    (parsed_curr, total_pages.max(parsed_curr))
}

fn parse_duboku_category_html(html: &str, current_page: u32, base: &str) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_ul = Selector::parse("ul.myui-vodlist li").unwrap();
    let items = parse_vod_list_nodes(doc.select(&sel_ul), base);

    let sel_screen = Selector::parse("ul.myui-screen__list").unwrap();
    let sel_a = Selector::parse("li a").unwrap();
    let mut filter_groups = Vec::new();
    for ul in doc.select(&sel_screen) {
        let anchors: Vec<ElementRef> = ul.select(&sel_a).collect();
        if anchors.len() < 2 {
            continue;
        }
        let g_title = elem_text(&anchors[0]);
        let key = match g_title.as_str() {
            "类型" => "type",
            "剧情" => "class",
            "地区" => "area",
            "年份" => "year",
            "语言" => "lang",
            "字母" => "letter",
            "排序" => "by",
            _ => continue,
        };
        let mut options = Vec::new();
        for a in anchors.iter().skip(1) {
            let label = elem_text(a);
            let href = a.value().attr("href").unwrap_or("").trim();
            if label.is_empty() || href.is_empty() {
                continue;
            }
            if key != "type" && (label == "全部" || label == "时间") {
                options.push(PortalFilterOption {
                    label,
                    value: String::new(),
                });
                continue;
            }
            let val = extract_filter_val_from_href(href, key).unwrap_or_else(|| label.clone());
            options.push(PortalFilterOption { label, value: val });
        }
        if !options.is_empty() {
            filter_groups.push(PortalFilterGroup {
                title: g_title,
                key: key.to_string(),
                options,
            });
        }
    }

    let (curr, total) = parse_pagination(&doc, current_page);
    PortalPageResult {
        items,
        current_page: curr,
        total_pages: total,
        total_count: None,
        filter_groups,
    }
}

fn parse_duboku_search_html(html: &str, current_page: u32, base: &str) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_li = Selector::parse("ul.myui-vodlist__media li").unwrap();
    let sel_thumb = Selector::parse("a.myui-vodlist__thumb").unwrap();
    let sel_h4_a = Selector::parse("h4.title a").unwrap();
    let sel_tag = Selector::parse("span.tag").unwrap();
    let sel_status = Selector::parse("span.pic-text").unwrap();
    let sel_p = Selector::parse("div.detail p").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for li in doc.select(&sel_li) {
        let thumb = li.select(&sel_thumb).next();
        let title_a = li.select(&sel_h4_a).next().or(thumb);
        let Some(title_a) = title_a else { continue };
        let href = title_a
            .value()
            .attr("href")
            .or_else(|| thumb.and_then(|t| t.value().attr("href")))
            .unwrap_or("")
            .trim();
        if href.is_empty() || !is_detail_href(href) {
            continue;
        }
        let id = extract_duboku_vod_id(href);
        if !seen.insert(id.clone()) {
            continue;
        }
        let raw_title = {
            let t = elem_text(&title_a);
            if t.is_empty() {
                thumb
                    .and_then(|x| x.value().attr("title"))
                    .unwrap_or("")
                    .trim()
                    .to_string()
            } else {
                t
            }
        };
        if raw_title.is_empty() {
            continue;
        }

        let (mut director, mut actors, mut cat, mut region, mut year, mut overview) = (
            String::new(),
            String::new(),
            String::new(),
            String::new(),
            String::new(),
            String::new(),
        );
        for p in li.select(&sel_p) {
            let text = elem_text(&p);
            if let Some(v) = text.strip_prefix("导演：") {
                director = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("主演：") {
                actors = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("简介：") {
                overview = Regex::new(r"详情\s*>?\s*$")
                    .map(|re| re.replace(v.trim(), "").trim().to_string())
                    .unwrap_or_else(|_| v.trim().to_string());
            } else if text.contains("分类：") {
                if let Some(c) = Regex::new(r"分类：\s*([^\s地区年份]+)").ok().and_then(|r| r.captures(&text)) {
                    cat = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"地区：\s*([^\s年份]+)").ok().and_then(|r| r.captures(&text)) {
                    region = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"年份：\s*(\S+)").ok().and_then(|r| r.captures(&text)) {
                    year = c[1].trim().to_string();
                }
            }
        }

        items.push(PortalVodItem {
            id,
            key: String::new(),
            title: raw_title,
            detail_url: resolve_abs(href, base),
            poster_url: extract_poster_el(thumb, base),
            score: li.select(&sel_tag).next().map(|e| elem_text(&e)).unwrap_or_default(),
            status: li.select(&sel_status).next().map(|e| elem_text(&e)).unwrap_or_default(),
            actors,
            director,
            category_name: cat,
            region,
            year,
            lang: String::new(),
            cid: String::new(),
            overview,
        });
    }
    let (curr, total) = parse_pagination(&doc, current_page);
    PortalPageResult {
        items,
        current_page: curr,
        total_pages: total,
        total_count: None,
        filter_groups: Vec::new(),
    }
}

fn parse_episode_anchors<'a>(anchors: impl Iterator<Item = ElementRef<'a>>) -> Vec<PortalEpisodeLink> {
    let re_dbku = Regex::new(r"/vodplay/\d+-(\d+)-(\d+)\.html").unwrap();
    let re_dbkk = Regex::new(r"/play/(\d+)-([a-zA-Z0-9_]+)").unwrap();
    let mut eps = Vec::new();
    let mut seen = HashSet::new();
    let mut has_dbkk_desc = false;

    for a in anchors {
        let href = a.value().attr("href").unwrap_or("").trim();
        let label = elem_text(&a);
        if href.is_empty() || label.is_empty() {
            continue;
        }
        if let Some(c) = re_dbku.captures(href) {
            if href.contains("/vodplay/") && seen.insert(href.to_string()) {
                eps.push(PortalEpisodeLink {
                    label,
                    play_path: href.to_string(),
                    sid: c[1].to_string(),
                    nid: c[2].to_string(),
                    update_date: String::new(),
                });
                continue;
            }
        }
        if let Some(c) = re_dbkk.captures(href) {
            let dbkp_path = format!("/dbkp/{}/{}", &c[1], &c[2]);
            if seen.insert(dbkp_path.clone()) {
                has_dbkk_desc = true;
                eps.push(PortalEpisodeLink {
                    label,
                    play_path: dbkp_path,
                    sid: "1".to_string(),
                    nid: c[2].to_string(),
                    update_date: String::new(),
                });
            }
        }
    }

    if has_dbkk_desc && eps.len() > 1 {
        let re_num = Regex::new(r"(\d+)").unwrap();
        let first_n = re_num.captures(&eps[0].label).and_then(|c| c[1].parse::<u32>().ok());
        let last_n = re_num.captures(&eps[eps.len() - 1].label).and_then(|c| c[1].parse::<u32>().ok());
        if let (Some(f), Some(l)) = (first_n, last_n) {
            if f > l {
                eps.reverse();
            }
        }
    }
    eps
}

pub fn parse_duboku_detail_html(html: &str, fallback_id: &str, base: &str) -> PortalVodDetail {
    let doc = Html::parse_document(html);
    let sel_detail = Selector::parse("div.myui-content__detail").unwrap();
    let sel_thumb = Selector::parse("div.myui-content__thumb").unwrap();
    let sel_h1 = Selector::parse("h1.title").unwrap();

    let detail_root = doc.select(&sel_detail).next();
    let thumb_root = doc.select(&sel_thumb).next();
    let title = detail_root
        .and_then(|r| r.select(&sel_h1).next())
        .or_else(|| doc.select(&sel_h1).next())
        .map(|h| elem_text(&h))
        .unwrap_or_else(|| "未知影片".to_string());

    let poster_url = thumb_root
        .and_then(|t| t.select(&Selector::parse("img").unwrap()).next())
        .map(|i| extract_poster_el(Some(i), base))
        .filter(|s| !s.is_empty())
        .or_else(|| {
            thumb_root
                .and_then(|t| t.select(&Selector::parse("a.myui-vodlist__thumb").unwrap()).next())
                .map(|a| extract_poster_el(Some(a), base))
        })
        .unwrap_or_default();

    let score = detail_root
        .and_then(|r| r.select(&Selector::parse("span.branch").unwrap()).next())
        .map(|s| elem_text(&s))
        .unwrap_or_default();

    let (mut cat, mut region, mut year, mut updated_at, mut actors, mut director, mut short_ov) = (
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
    );
    if let Some(dr) = detail_root {
        let sel_p = Selector::parse("p.data").unwrap();
        for p in dr.select(&sel_p) {
            let text = elem_text(&p);
            if text.contains("分类：") {
                if let Some(c) = Regex::new(r"分类：\s*([^\s地区年份]+)").ok().and_then(|r| r.captures(&text)) {
                    cat = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"地区：\s*([^\s年份]+)").ok().and_then(|r| r.captures(&text)) {
                    region = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"年份：\s*(\S+)").ok().and_then(|r| r.captures(&text)) {
                    year = c[1].trim().to_string();
                }
            } else if let Some(v) = text.strip_prefix("更新：") {
                updated_at = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("主演：") {
                actors = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("导演：") {
                director = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("简介：") {
                short_ov = Regex::new(r"详情\s*>?\s*$")
                    .map(|re| re.replace(v.trim(), "").trim().to_string())
                    .unwrap_or_else(|_| v.trim().to_string());
            }
        }
    }

    let full_desc = doc
        .select(&Selector::parse("#desc .data, #desc .sketch").unwrap())
        .next()
        .map(|e| elem_text(&e))
        .unwrap_or_default();

    let mut tab_names = HashMap::new();
    for a in doc.select(&Selector::parse(".nav-tabs li a").unwrap()) {
        if let Some(href) = a.value().attr("href") {
            if let Some(id) = href.trim().strip_prefix('#') {
                tab_names.insert(id.to_string(), elem_text(&a));
            }
        }
    }

    let mut source_groups = Vec::new();
    let panes: Vec<ElementRef> = doc.select(&Selector::parse(".tab-content .tab-pane").unwrap()).collect();
    let sel_ep_a = Selector::parse(".myui-content__list li a").unwrap();
    if !panes.is_empty() {
        for (i, pane) in panes.iter().enumerate() {
            let pid = pane.value().attr("id").unwrap_or("");
            let name = tab_names
                .get(pid)
                .cloned()
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| format!("播放線路 {}", i + 1));
            let eps = parse_episode_anchors(pane.select(&sel_ep_a));
            if !eps.is_empty() {
                source_groups.push(PortalSourceGroup {
                    name,
                    video_key: String::new(),
                    episodes: eps,
                });
            }
        }
    } else {
        let sel_list = Selector::parse("ul.myui-content__list").unwrap();
        let sel_a = Selector::parse("li a").unwrap();
        for (i, ul) in doc.select(&sel_list).enumerate() {
            let eps = parse_episode_anchors(ul.select(&sel_a));
            if !eps.is_empty() {
                source_groups.push(PortalSourceGroup {
                    name: format!("播放線路 {}", i + 1),
                    video_key: String::new(),
                    episodes: eps,
                });
            }
        }
    }

    let mut related_title = String::new();
    let mut related_items = Vec::new();
    let mut seen_rel = HashSet::new();
    seen_rel.insert(fallback_id.to_string());
    let sel_box = Selector::parse(".myui-panel-box, .myui-panel").unwrap();
    for b in doc.select(&sel_box) {
        let heading = b
            .select(&Selector::parse(".myui-panel__head h3.title").unwrap())
            .next()
            .map(|h| elem_text(&h))
            .unwrap_or_default();
        if heading.is_empty()
            || heading == "剧情简介"
            || heading.contains("视频列表")
            || heading.contains("网站通知")
        {
            continue;
        }
        let mut cands = parse_vod_list_nodes(b.select(&Selector::parse("ul.myui-vodlist li").unwrap()), base);
        for a in b.select(&Selector::parse("ul.myui-vodlist__text li a").unwrap()) {
            let href = a.value().attr("href").unwrap_or("").trim();
            if href.is_empty() || !is_detail_href(href) {
                continue;
            }
            let id = extract_duboku_vod_id(href);
            let title = a
                .value()
                .attr("title")
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| elem_text(&a));
            if !title.is_empty() {
                cands.push(PortalVodItem {
                    id,
                    key: String::new(),
                    title,
                    detail_url: resolve_abs(href, base),
                    poster_url: String::new(),
                    score: String::new(),
                    status: String::new(),
                    actors: String::new(),
                    director: String::new(),
                    category_name: String::new(),
                    region: String::new(),
                    year: String::new(),
                    lang: String::new(),
                    cid: String::new(),
                    overview: String::new(),
                });
            }
        }
        let filtered: Vec<_> = cands
            .into_iter()
            .filter(|c| seen_rel.insert(c.id.clone()))
            .collect();
        if !filtered.is_empty() {
            related_title = heading;
            related_items = filtered;
            break;
        }
    }

    PortalVodDetail {
        id: fallback_id.to_string(),
        title,
        poster_url,
        score,
        category_name: cat,
        region,
        year,
        updated_at,
        actors,
        director,
        overview: if !full_desc.is_empty() { full_desc } else { short_ov },
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title,
        related_items,
    }
}

pub fn parse_duboku_play_stream_url(html: &str) -> Option<String> {
    let re_player = Regex::new(r"var\s+player_data\s*=\s*(\{[\s\S]*?\})\s*;?\s*</script>")
        .or_else(|_| Regex::new(r"var\s+player_data\s*=\s*(\{[^\n\r]+\})"))
        .ok();
    if let Some(m) = re_player.and_then(|r| r.captures(html)) {
        if let Ok(val) = serde_json::from_str::<Value>(&m[1]) {
            let raw_url = val.get("url").and_then(Value::as_str).unwrap_or("");
            let encrypt = val
                .get("encrypt")
                .and_then(|v| v.as_i64().or_else(|| v.as_str().and_then(|s| s.parse().ok())))
                .unwrap_or(0);
            let decoded = decode_player_url(raw_url, encrypt);
            if !decoded.is_empty() {
                return Some(decoded);
            }
        }
    }

    let doc = Html::parse_document(html);
    let sel_a = Selector::parse("a.xpbtn, a[url]").unwrap();
    let mut streams = Vec::new();
    let mut seen = HashSet::new();
    for a in doc.select(&sel_a) {
        let u = a.value().attr("url").unwrap_or("").trim();
        if u.is_empty() || (!u.starts_with("http://") && !u.starts_with("https://")) {
            continue;
        }
        if seen.insert(u.to_string()) {
            streams.push((elem_text(&a), u.to_string()));
        }
    }
    if let Some((_, u)) = streams
        .iter()
        .find(|(lbl, u)| (lbl.contains('粤') || lbl.contains('粵')) && u.to_lowercase().contains(".m3u8"))
    {
        return Some(u.clone());
    }
    if let Some((_, u)) = streams.iter().find(|(_, u)| u.to_lowercase().contains(".m3u8")) {
        return Some(u.clone());
    }
    streams.into_iter().next().map(|(_, u)| u)
}

#[tauri::command]
pub async fn fetch_duboku_home() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(format!("{}/", DUBOKU_BASE))
        .headers(duboku_headers(&format!("{}/", DUBOKU_BASE)))
        .send()
        .await
        .map_err(|e| format!("Duboku home error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Duboku home HTTP {}", res.status()));
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    let doc = Html::parse_document(&html);
    let sel_panel = Selector::parse(".myui-panel").unwrap();
    let sel_h3 = Selector::parse(".myui-panel__head h3.title").unwrap();
    let sel_more = Selector::parse(".myui-panel__head a.more").unwrap();
    let sel_li = Selector::parse("ul.myui-vodlist li").unwrap();
    let re_type = Regex::new(r"/vodtype/(\d+)\.html").unwrap();

    let mut sections = Vec::new();
    for panel in doc.select(&sel_panel) {
        let Some(h3) = panel.select(&sel_h3).next() else { continue };
        let title = elem_text(&h3);
        if title.is_empty() {
            continue;
        }
        let type_id = panel
            .select(&sel_more)
            .next()
            .and_then(|a| a.value().attr("href"))
            .and_then(|href| re_type.captures(href))
            .and_then(|c| c[1].parse::<u64>().ok())
            .map(Value::from);
        let items = parse_vod_list_nodes(panel.select(&sel_li), DUBOKU_BASE);
        if !items.is_empty() {
            sections.push(PortalHomeSection { title, type_id, items });
        }
    }
    Ok(sections)
}

#[tauri::command]
pub async fn fetch_duboku_updates() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(format!("{}/label/new.html", DUBOKU_BASE))
        .headers(duboku_headers(&format!("{}/", DUBOKU_BASE)))
        .send()
        .await
        .map_err(|e| format!("Duboku updates error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Duboku updates HTTP {}", res.status()));
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    let doc = Html::parse_document(&html);
    let sel_hd = Selector::parse(".myui-panel_hd").unwrap();
    let sel_h3 = Selector::parse("h3.title").unwrap();
    let sel_more = Selector::parse("a.more").unwrap();
    let sel_bd = Selector::parse(".myui-panel_bd").unwrap();
    let re_type = Regex::new(r"/vodtype/(\d+)\.html").unwrap();

    let mut sections = Vec::new();
    for hd in doc.select(&sel_hd) {
        let title = hd.select(&sel_h3).next().map(|e| elem_text(&e)).unwrap_or_default();
        if title.is_empty() {
            continue;
        }
        let type_id = hd
            .select(&sel_more)
            .next()
            .and_then(|a| a.value().attr("href"))
            .and_then(|h| re_type.captures(h))
            .and_then(|c| c[1].parse::<u64>().ok())
            .map(Value::from);
        let Some(parent) = hd.parent().and_then(ElementRef::wrap) else { continue };
        let Some(bd) = parent.select(&sel_bd).next() else { continue };
        let bd_html = bd.html();
        let parsed = parse_duboku_search_html(&bd_html, 1, DUBOKU_BASE);
        if !parsed.items.is_empty() {
            sections.push(PortalHomeSection {
                title,
                type_id,
                items: parsed.items,
            });
        }
    }
    Ok(sections)
}

#[tauri::command]
pub async fn fetch_duboku_category(
    type_id: u32,
    page: Option<u32>,
    area: Option<String>,
    by: Option<String>,
    sub_class: Option<String>,
    lang: Option<String>,
    letter: Option<String>,
    year: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let area_v = area.unwrap_or_default();
    let by_v = by.unwrap_or_else(|| "time".to_string());
    let class_v = sub_class.unwrap_or_default();
    let lang_v = lang.unwrap_or_default();
    let letter_v = letter.unwrap_or_default();
    let year_v = year.unwrap_or_default();

    let enc = |v: &str| {
        if v.trim().is_empty() {
            String::new()
        } else {
            urlencoding::encode(v.trim()).into_owned()
        }
    };
    let dbku_url = format!(
        "{}/vodshow/{}-{}-{}-{}-{}-{}---{}---{}.html",
        DUBOKU_BASE,
        type_id,
        enc(&area_v),
        enc(&by_v),
        enc(&class_v),
        enc(&lang_v),
        enc(&letter_v),
        safe_page,
        enc(&year_v)
    );

    let client = http_client()?;
    if type_id == 20 {
        let mut dbkk_url = reqwest::Url::parse(&format!("{}/vtype/tv.html", DBKK_BASE)).unwrap();
        {
            let mut qp = dbkk_url.query_pairs_mut();
            qp.append_pair("country", if area_v == "台湾" { "tw" } else { "hk" });
            if !class_v.is_empty() {
                qp.append_pair("cat", &class_v);
            }
            if !year_v.is_empty() {
                qp.append_pair("year", &year_v);
            }
            if safe_page > 1 {
                qp.append_pair("page", &safe_page.to_string());
            }
        }
        let dbkk_fut = async {
            let r = client
                .get(dbkk_url)
                .headers(duboku_headers(&format!("{}/", DBKK_BASE)))
                .send()
                .await
                .ok()?;
            if !r.status().is_success() {
                return None;
            }
            let body = r.text().await.ok()?;
            Some(parse_duboku_category_html(&body, safe_page, DBKK_BASE))
        };
        let dbku_fut = async {
            if safe_page != 1 {
                return None;
            }
            let r = client
                .get(&dbku_url)
                .headers(duboku_headers(&format!("{}/", DUBOKU_BASE)))
                .send()
                .await
                .ok()?;
            if !r.status().is_success() {
                return None;
            }
            let body = r.text().await.ok()?;
            Some(parse_duboku_category_html(&body, safe_page, DUBOKU_BASE))
        };
        let (dbkk_res, dbku_res) = tokio::join!(dbkk_fut, dbku_fut);
        match (dbkk_res, dbku_res) {
            (None, None) => return Err("Duboku HK drama fetch failed".to_string()),
            (None, Some(ku)) => return Ok(ku),
            (Some(kk), None) => return Ok(kk),
            (Some(mut kk), Some(ku)) => {
                let mut seen_ids: HashSet<String> = kk.items.iter().map(|i| i.id.clone()).collect();
                let mut seen_titles: HashSet<String> = kk
                    .items
                    .iter()
                    .map(|i| normalize_title_key(&i.title))
                    .filter(|t| !t.is_empty())
                    .collect();
                for item in ku.items {
                    if !seen_ids.insert(item.id.clone()) {
                        continue;
                    }
                    let tk = normalize_title_key(&item.title);
                    if !tk.is_empty() && !seen_titles.insert(tk) {
                        continue;
                    }
                    kk.items.push(item);
                }
                if kk.filter_groups.is_empty() {
                    kk.filter_groups = ku.filter_groups;
                }
                return Ok(kk);
            }
        }
    }

    let res = client
        .get(&dbku_url)
        .headers(duboku_headers(&format!("{}/", DUBOKU_BASE)))
        .send()
        .await
        .map_err(|e| format!("Duboku category error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Duboku category HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_duboku_category_html(&body, safe_page, DUBOKU_BASE))
}

#[tauri::command]
pub async fn search_duboku(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: None,
            filter_groups: Vec::new(),
        });
    }
    let client = http_client()?;
    let dbku_url = if safe_page <= 1 {
        format!(
            "{}/vodsearch/-------------.html?wd={}",
            DUBOKU_BASE,
            urlencoding::encode(trimmed)
        )
    } else {
        format!(
            "{}/vodsearch/{}----------{}---.html",
            DUBOKU_BASE,
            urlencoding::encode(trimmed),
            safe_page
        )
    };
    let dbkk_url = format!("{}/vodsearch?wd={}", DBKK_BASE, urlencoding::encode(trimmed));

    let dbku_fut = async {
        let r = client
            .get(&dbku_url)
            .headers(duboku_headers(&format!("{}/", DUBOKU_BASE)))
            .send()
            .await
            .ok()?;
        if !r.status().is_success() {
            return None;
        }
        Some(parse_duboku_search_html(&r.text().await.ok()?, safe_page, DUBOKU_BASE))
    };
    let dbkk_fut = async {
        if safe_page != 1 {
            return None;
        }
        let r = client
            .get(&dbkk_url)
            .headers(duboku_headers(&format!("{}/", DBKK_BASE)))
            .send()
            .await
            .ok()?;
        if !r.status().is_success() {
            return None;
        }
        Some(parse_duboku_search_html(&r.text().await.ok()?, safe_page, DBKK_BASE))
    };

    let (dbku_res, dbkk_res) = tokio::join!(dbku_fut, dbkk_fut);
    match (dbku_res, dbkk_res) {
        (None, None) => Err("Duboku search failed".to_string()),
        (Some(ku), None) => Ok(ku),
        (None, Some(kk)) => Ok(kk),
        (Some(mut ku), Some(kk)) => {
            if ku.items.is_empty() {
                return Ok(kk);
            }
            let mut seen_ids: HashSet<String> = ku.items.iter().map(|i| i.id.clone()).collect();
            let mut seen_titles: HashSet<String> = ku
                .items
                .iter()
                .map(|i| normalize_title_key(&i.title))
                .filter(|t| !t.is_empty())
                .collect();
            for item in kk.items {
                if !seen_ids.insert(item.id.clone()) {
                    continue;
                }
                let tk = normalize_title_key(&item.title);
                if !tk.is_empty() && !seen_titles.insert(tk) {
                    continue;
                }
                ku.items.push(item);
            }
            ku.total_pages = ku.total_pages.max(kk.total_pages);
            Ok(ku)
        }
    }
}

#[tauri::command]
pub async fn fetch_duboku_detail(id: String) -> Result<PortalVodDetail, String> {
    let trimmed = id.trim();
    let clean_id = extract_duboku_vod_id(trimmed);
    let url = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_string()
    } else if trimmed.starts_with("/detail/") {
        format!("{}{}", DBKK_BASE, trimmed)
    } else if trimmed.starts_with('/') {
        format!("{}{}", DUBOKU_BASE, trimmed)
    } else if let Some(rest) = clean_id.strip_prefix("cc_") {
        format!("{}/detail/{}", DBKK_BASE, rest)
    } else {
        format!("{}/voddetail/{}.html", DUBOKU_BASE, clean_id)
    };
    let source_base = if url.contains("dbkk.cc") {
        DBKK_BASE
    } else {
        DUBOKU_BASE
    };
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(duboku_headers(&format!("{}/", source_base)))
        .send()
        .await
        .map_err(|e| format!("Duboku detail error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Duboku detail HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_duboku_detail_html(&body, &clean_id, source_base))
}

#[tauri::command]
pub async fn resolve_duboku_play(path: String) -> Result<PortalPlayResult, String> {
    let trimmed = path.trim();
    let url = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_string()
    } else if trimmed.starts_with("/play/") || trimmed.starts_with("/dbkp/") {
        format!("{}{}", DBKK_BASE, trimmed)
    } else if trimmed.starts_with('/') {
        format!("{}{}", DUBOKU_BASE, trimmed)
    } else {
        format!("{}/vodplay/{}.html", DUBOKU_BASE, trimmed)
    };
    let referer = if url.contains("dbkk.cc") {
        format!("{}/", DBKK_BASE)
    } else {
        format!("{}/", DUBOKU_BASE)
    };
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(duboku_headers(&referer))
        .send()
        .await
        .map_err(|e| format!("Duboku play error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Duboku play HTTP {}", res.status()));
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    let mut stream = parse_duboku_play_stream_url(&html);
    if stream.is_none() {
        let re_replace = Regex::new(
            r#"/dbkp/\{0\}/\{1\}['"]\.replace\(['"]\{0\}['"],\s*['"]([^'"]+)['"]\)\.replace\(['"]\{1\}['"],\s*['"]([^'"]+)['"]\)"#,
        )
        .unwrap();
        let re_direct = Regex::new(r#"['"](/dbkp/\d+/[a-zA-Z0-9_]+)['"]"#).unwrap();
        let dbkp_path = re_replace
            .captures(&html)
            .map(|c| format!("/dbkp/{}/{}", &c[1], &c[2]))
            .or_else(|| re_direct.captures(&html).map(|c| c[1].to_string()));
        if let Some(p) = dbkp_path {
            let dbkp_url = format!("{}{}", DBKK_BASE, p);
            if let Ok(r2) = client.get(&dbkp_url).headers(duboku_headers(&referer)).send().await {
                if r2.status().is_success() {
                    if let Ok(body2) = r2.text().await {
                        stream = parse_duboku_play_stream_url(&body2);
                    }
                }
            }
        }
    }
    let stream_url = stream.ok_or_else(|| "無法解析 Duboku 串流位址".to_string())?;
    let is_hls = stream_url.to_lowercase().contains(".m3u8");
    Ok(PortalPlayResult {
        stream_url,
        referer,
        is_hls,
        lines: Vec::new(),
    })
}

// ---------- Kubb TV Client & Ad Bypass ----------

static KUBB_KEYS: OnceLock<Mutex<Option<(String, String)>>> = OnceLock::new();

fn kubb_headers() -> HeaderMap {
    let mut map = HeaderMap::new();
    map.insert(
        ACCEPT,
        HeaderValue::from_static("application/json, text/plain, */*"),
    );
    map.insert(
        ACCEPT_LANGUAGE,
        HeaderValue::from_static("zh-CN,zh;q=0.9,en;q=0.8"),
    );
    map.insert(REFERER, HeaderValue::from_static("https://www.kubb.tv/"));
    map.insert(ORIGIN, HeaderValue::from_static("https://www.kubb.tv"));
    map
}

pub fn extract_kubb_vod_key(input: &str) -> String {
    let trimmed = input.trim();
    if let Some(rest) = trimmed.strip_prefix("kubb_") {
        return rest.to_string();
    }
    if let Some(c) = Regex::new(r"/play/([a-zA-Z0-9_-]+)")
        .ok()
        .and_then(|r| r.captures(trimmed))
    {
        return c[1].to_string();
    }
    trimmed.to_string()
}

fn decode_query_for_sig(raw_query: &str) -> String {
    if raw_query.is_empty() {
        return String::new();
    }
    raw_query
        .split('&')
        .map(|part| match part.split_once('=') {
            Some((k, v)) => {
                let plus_fixed = v.replace('+', " ");
                let decoded = urlencoding::decode(&plus_fixed)
                    .map(|s| s.into_owned())
                    .unwrap_or(plus_fixed);
                format!("{}={}", k, decoded)
            }
            None => part.to_string(),
        })
        .collect::<Vec<_>>()
        .join("&")
}

pub fn sign_kubb_url(url: &str, pub_key: &str, priv_key: &str) -> String {
    if pub_key.is_empty() || priv_key.is_empty() {
        return url.to_string();
    }
    let raw_query = url.split_once('?').map(|(_, q)| q).unwrap_or("");
    if raw_query.contains("pub=") && raw_query.contains("vv=") {
        return url.to_string();
    }
    let decoded = decode_query_for_sig(raw_query);
    let vv = md5_hex(&format!("{}&{}&{}", pub_key, decoded.to_lowercase(), priv_key));
    let sep = if raw_query.is_empty() { "?" } else { "&" };
    format!("{}{}vv={}&pub={}", url, sep, vv, urlencoding::encode(pub_key))
}

async fn ensure_kubb_keys(force_refresh: bool) -> Result<(String, String), String> {
    let lock = KUBB_KEYS.get_or_init(|| Mutex::new(None));
    if !force_refresh {
        if let Ok(guard) = lock.lock() {
            if let Some(pair) = guard.as_ref() {
                if !pair.0.is_empty() && !pair.1.is_empty() {
                    return Ok(pair.clone());
                }
            }
        }
    }

    let client = http_client()?;
    let res = client
        .get(format!("{}/", KUBB_WEB_BASE))
        .header(ACCEPT, "text/html,application/xhtml+xml")
        .send()
        .await
        .map_err(|e| format!("Kubb config error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Kubb config HTTP {}", res.status()));
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    let m = Regex::new(r#""pConfig"\s*:\s*(\{[^}]+\})"#)
        .unwrap()
        .captures(&html)
        .ok_or_else(|| "Missing Kubb pConfig signing keys".to_string())?;
    let parsed: Value = serde_json::from_str(&m[1]).map_err(|e| e.to_string())?;
    let pub_key = parsed
        .get("publicKey")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string();
    let priv_key = match parsed.get("privateKey") {
        Some(Value::Array(arr)) => arr.first().and_then(Value::as_str).unwrap_or("").to_string(),
        Some(Value::String(s)) => s.clone(),
        _ => String::new(),
    };
    if pub_key.is_empty() || priv_key.is_empty() {
        return Err("Empty Kubb signing keys".to_string());
    }
    if let Ok(mut guard) = lock.lock() {
        *guard = Some((pub_key.clone(), priv_key.clone()));
    }
    Ok((pub_key, priv_key))
}

async fn kubb_get_signed_json(url: &str) -> Result<Value, String> {
    let client = http_client()?;
    let mut keys = ensure_kubb_keys(false).await?;
    for attempt in 0..2 {
        let signed = sign_kubb_url(url, &keys.0, &keys.1);
        let res = client
            .get(&signed)
            .headers(kubb_headers())
            .send()
            .await
            .map_err(|e| format!("Kubb GET error: {}", e))?;
        if !res.status().is_success() {
            return Err(format!("Kubb HTTP {}", res.status()));
        }
        let val: Value = res.json().await.map_err(|e| e.to_string())?;
        let code = val
            .pointer("/data/code")
            .and_then(Value::as_i64)
            .unwrap_or(0);
        if code == 1 && attempt == 0 {
            keys = ensure_kubb_keys(true).await?;
            continue;
        }
        return Ok(val);
    }
    Err("Kubb signed GET failed".to_string())
}

async fn kubb_post_signed_form(url: &str, params: &[(&str, &str)]) -> Result<Value, String> {
    let client = http_client()?;
    let mut keys = ensure_kubb_keys(false).await?;
    for attempt in 0..2 {
        let decoded_parts = params
            .iter()
            .map(|(k, v)| format!("{}={}", k, v))
            .collect::<Vec<_>>()
            .join("&");
        let encoded_parts = params
            .iter()
            .map(|(k, v)| format!("{}={}", urlencoding::encode(k), urlencoding::encode(v)))
            .collect::<Vec<_>>()
            .join("&");
        let vv = md5_hex(&format!(
            "{}&{}&{}",
            keys.0,
            decoded_parts.to_lowercase(),
            keys.1
        ));
        let body = format!("{}&vv={}&pub={}", encoded_parts, vv, urlencoding::encode(&keys.0));
        let res = client
            .post(url)
            .headers(kubb_headers())
            .header(CONTENT_TYPE, "application/x-www-form-urlencoded")
            .body(body)
            .send()
            .await
            .map_err(|e| format!("Kubb POST error: {}", e))?;
        if !res.status().is_success() {
            return Err(format!("Kubb POST HTTP {}", res.status()));
        }
        let val: Value = res.json().await.map_err(|e| e.to_string())?;
        let code = val.pointer("/data/code").and_then(Value::as_i64).unwrap_or(0);
        let msg = val.pointer("/data/msg").and_then(Value::as_str).unwrap_or("");
        if code == 1 && attempt == 0 && msg.contains("签名") {
            keys = ensure_kubb_keys(true).await?;
            continue;
        }
        return Ok(val);
    }
    Err("Kubb signed POST failed".to_string())
}

fn val_str(v: &Value, key: &str) -> String {
    match v.get(key) {
        Some(Value::String(s)) => s.trim().to_string(),
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

fn parse_kubb_vod_item(m: &Value) -> PortalVodItem {
    let key = {
        let k = val_str(m, "key");
        if k.is_empty() { val_str(m, "contxt") } else { k }
    };
    let poster = {
        let i = val_str(m, "image");
        if i.is_empty() { val_str(m, "imgPath") } else { i }
    };
    let raw_score = val_str(m, "score");
    let score = if raw_score.is_empty() || raw_score == "暂无评分" {
        val_str(m, "rating")
    } else {
        raw_score
    };
    let raw_ov = val_str(m, "contxt");
    let overview = if raw_ov == key { String::new() } else { raw_ov };

    PortalVodItem {
        id: key.clone(),
        key: key.clone(),
        title: val_str(m, "title"),
        detail_url: format!("{}/play/{}", KUBB_WEB_BASE, key),
        poster_url: poster,
        score,
        status: val_str(m, "lastName"),
        actors: val_str(m, "starring"),
        director: val_str(m, "directed"),
        category_name: {
            let c = val_str(m, "cid");
            if c.is_empty() { val_str(m, "atypeName") } else { c }
        },
        region: val_str(m, "regional"),
        year: val_str(m, "year"),
        lang: val_str(m, "lang"),
        cid: {
            let c = val_str(m, "videoClassID");
            if c.is_empty() { val_str(m, "cidMapper") } else { c }
        },
        overview,
    }
}

fn is_ad_media_entry(entry: &Value) -> bool {
    if !val_str(entry, "link").is_empty() {
        return true;
    }
    let result = val_str(entry, "result");
    if result.contains("/vod/anon-") {
        return true;
    }
    let is_hls = entry.get("isHls").and_then(Value::as_bool) == Some(true) || result.contains(".m3u8");
    let duration = entry.get("duration").and_then(Value::as_i64).unwrap_or(0);
    let bitrate = entry.get("bitrate").and_then(Value::as_i64).unwrap_or(0);
    !is_hls && duration > 0 && bitrate == 0
}

pub fn select_kubb_stream_url(info: &Value) -> Option<String> {
    let mut non_hls_fallback: Option<String> = None;
    let mut pick_clean = |entries: Vec<&Value>| -> Option<String> {
        for entry in entries {
            if is_ad_media_entry(entry) {
                continue;
            }
            let cand = val_str(entry, "result");
            if cand.is_empty() {
                continue;
            }
            let is_hls = entry.get("isHls").and_then(Value::as_bool) == Some(true)
                || cand.contains(".m3u8");
            if is_hls {
                return Some(cand);
            }
            if non_hls_fallback.is_none() {
                non_hls_fallback = Some(cand);
            }
        }
        None
    };

    if let Some(arr) = info.get("clarity").and_then(Value::as_array) {
        let paths: Vec<&Value> = arr.iter().filter_map(|c| c.get("path")).collect();
        if let Some(hit) = pick_clean(paths) {
            return Some(hit);
        }
    }
    if let Some(arr) = info.get("flvPathList").and_then(Value::as_array) {
        let list: Vec<&Value> = arr.iter().collect();
        if let Some(hit) = pick_clean(list) {
            return Some(hit);
        }
    }
    non_hls_fallback
}

#[tauri::command]
pub async fn fetch_kubb_home() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(format!(
            "{}/v3/home/getAllVideo?cinema=1&set=1&size=13&isTopic=1&v=1&cacheable=1",
            KUBB_M10_BASE
        ))
        .headers(kubb_headers())
        .send()
        .await
        .map_err(|e| format!("Kubb home error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Kubb home HTTP {}", res.status()));
    }
    let val: Value = res.json().await.map_err(|e| e.to_string())?;
    let info = val
        .pointer("/data/info/0")
        .ok_or_else(|| "Empty Kubb home info".to_string())?;
    let specs = [
        ("tvList", "熱門電視劇", "drama"),
        ("filmList", "熱門電影", "movie"),
        ("varietyList", "熱門綜藝", "variety"),
        ("animeList", "熱門動漫", "anime"),
        ("shortDramaList", "熱門短劇", "short"),
        ("shortList", "熱門短劇", "short"),
        ("documentaryList", "紀錄片精選", "documentary"),
    ];
    let mut sections = Vec::new();
    let mut seen = HashSet::new();
    for (field, title, cat_id) in specs {
        let Some(arr) = info.get(field).and_then(Value::as_array) else { continue };
        if !seen.insert(format!("{}|{}", title, cat_id)) {
            continue;
        }
        let items: Vec<PortalVodItem> = arr
            .iter()
            .filter(|x| x.is_object())
            .map(parse_kubb_vod_item)
            .filter(|i| !i.id.is_empty() && !i.title.is_empty())
            .collect();
        if !items.is_empty() {
            sections.push(PortalHomeSection {
                title: title.to_string(),
                type_id: Some(Value::String(cat_id.to_string())),
                items,
            });
        }
    }
    Ok(sections)
}

#[tauri::command]
pub async fn fetch_kubb_conditions() -> Result<Vec<PortalFilterGroup>, String> {
    let client = http_client()?;
    let res = client
        .get(format!(
            "{}/v3/list/GetSearchCondition?version=1&v=1&cacheable=1",
            KUBB_M10_BASE
        ))
        .headers(kubb_headers())
        .send()
        .await
        .map_err(|e| format!("Kubb conditions error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Kubb conditions HTTP {}", res.status()));
    }
    let val: Value = res.json().await.map_err(|e| e.to_string())?;
    let Some(conds) = val.pointer("/data/info/0/conditions") else {
        return Ok(Vec::new());
    };
    let parse_opts = |key: &str| -> Vec<PortalFilterOption> {
        let Some(arr) = conds.get(key).and_then(Value::as_array) else {
            return Vec::new();
        };
        let mut opts = vec![PortalFilterOption {
            label: "全部".to_string(),
            value: String::new(),
        }];
        for e in arr {
            let t = val_str(e, "title");
            let l = val_str(e, "link");
            if !t.is_empty() && !l.is_empty() && t != "全部" {
                opts.push(PortalFilterOption { label: t, value: l });
            }
        }
        opts
    };
    let mut groups = Vec::new();
    for (title, key) in [("地區", "region"), ("語言", "language"), ("年份", "year")] {
        let opts = parse_opts(key);
        if opts.len() > 1 {
            groups.push(PortalFilterGroup {
                title: title.to_string(),
                key: key.to_string(),
                options: opts,
            });
        }
    }
    Ok(groups)
}

#[tauri::command]
pub async fn fetch_kubb_category(
    cid: String,
    page: Option<u32>,
    by: Option<String>,
    region: Option<String>,
    language: Option<String>,
    year: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let mut url = reqwest::Url::parse(&format!("{}/api/list/Search", KUBB_M10_BASE)).unwrap();
    {
        let mut qp = url.query_pairs_mut();
        qp.append_pair("cinema", "1");
        qp.append_pair("page", &safe_page.to_string());
        qp.append_pair("size", "36");
        qp.append_pair("orderby", by.as_deref().unwrap_or("4"));
        qp.append_pair("desc", "1");
        qp.append_pair("cid", &cid);
        if let Some(r) = region.as_deref().filter(|s| !s.is_empty()) {
            qp.append_pair("region", r);
        }
        if let Some(l) = language.as_deref().filter(|s| !s.is_empty()) {
            qp.append_pair("language", l);
        }
        if let Some(y) = year.as_deref().filter(|s| !s.is_empty()) {
            qp.append_pair("year", y);
        }
        qp.append_pair("isserial", "-1");
        qp.append_pair("isIndex", "-1");
        qp.append_pair("isfree", "-1");
        qp.append_pair("isVertical", "-1");
        qp.append_pair("v", "1");
    }
    let client = http_client()?;
    let res = client
        .get(url)
        .headers(kubb_headers())
        .send()
        .await
        .map_err(|e| format!("Kubb category error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Kubb category HTTP {}", res.status()));
    }
    let val: Value = res.json().await.map_err(|e| e.to_string())?;
    let info = val.pointer("/data/info/0").unwrap_or(&Value::Null);
    let total_count = info.get("recordcount").and_then(Value::as_u64).unwrap_or(0);
    let items: Vec<PortalVodItem> = info
        .get("result")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(parse_kubb_vod_item)
                .filter(|i| !i.id.is_empty() && !i.title.is_empty())
                .collect()
        })
        .unwrap_or_default();
    let total_pages = if total_count > 0 {
        ((total_count + 35) / 36) as u32
    } else {
        safe_page
    }
    .max(safe_page);
    Ok(PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(total_count),
        filter_groups: Vec::new(),
    })
}

#[tauri::command]
pub async fn search_kubb(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: Some(0),
            filter_groups: Vec::new(),
        });
    }
    let url = format!(
        "{}/v3/list/briefsearch?cinema=1&orderby=4&page={}&size=36&desc=1&v=1",
        KUBB_RANK_BASE, safe_page
    );
    let val = kubb_post_signed_form(&url, &[("tags", trimmed)]).await?;
    let info = val.pointer("/data/info/0").unwrap_or(&Value::Null);
    let total_count = info.get("recordcount").and_then(Value::as_u64).unwrap_or(0);
    let items: Vec<PortalVodItem> = info
        .get("result")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(parse_kubb_vod_item)
                .filter(|i| !i.id.is_empty() && !i.title.is_empty())
                .collect()
        })
        .unwrap_or_default();
    let total_pages = if total_count > 0 {
        ((total_count + 35) / 36) as u32
    } else {
        safe_page
    }
    .max(safe_page);
    Ok(PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(total_count),
        filter_groups: Vec::new(),
    })
}

#[tauri::command]
pub async fn fetch_kubb_detail(id: String) -> Result<PortalVodDetail, String> {
    let clean_key = extract_kubb_vod_key(&id);
    let detail_url = format!(
        "{}/v3/video/detail?cinema=1&device=1&player=CkPlayer&tech=HLS&country=HU&lang=cns&v=1&id={}",
        KUBB_M10_BASE,
        urlencoding::encode(&clean_key)
    );
    let detail_json = kubb_get_signed_json(&detail_url).await?;
    let info = detail_json
        .pointer("/data/info/0")
        .filter(|v| v.is_object())
        .ok_or_else(|| format!("Kubb detail not found ({})", clean_key))?
        .clone();

    let cid = {
        let c = val_str(&info, "cid");
        if c.is_empty() { "0,1,4".to_string() } else { c }
    };
    let title = {
        let t = val_str(&info, "title");
        if t.is_empty() { "未知影片".to_string() } else { t }
    };
    let primary_lang = {
        let l = val_str(&info, "lang");
        if !l.is_empty() {
            l
        } else {
            let l2 = val_str(&info, "language");
            if l2.is_empty() { "預設線路".to_string() } else { l2 }
        }
    };

    let mut targets = vec![(primary_lang.clone(), clean_key.clone())];
    if let Some(arr) = info.get("languageList").and_then(Value::as_array) {
        for entry in arr {
            let alt_title = val_str(entry, "title");
            let alt_key = val_str(entry, "link");
            if !alt_key.is_empty() && alt_key != clean_key {
                targets.push((
                    if alt_title.is_empty() { "其他語言".to_string() } else { alt_title },
                    alt_key,
                ));
            }
        }
    }

    let mut source_groups = Vec::new();
    for (lang_label, key) in targets {
        let pl_url = format!(
            "{}/v3/video/languagesplaylist?cinema=1&vid={}&lsk=1&taxis=0&cid={}&v=1",
            KUBB_M10_BASE,
            urlencoding::encode(&key),
            urlencoding::encode(&cid)
        );
        if let Ok(pl_json) = kubb_get_signed_json(&pl_url).await {
            let mut episodes: Vec<PortalEpisodeLink> = pl_json
                .pointer("/data/info/0/playList")
                .and_then(Value::as_array)
                .map(|arr| {
                    arr.iter()
                        .filter_map(|ep| {
                            let ep_key = val_str(ep, "key");
                            let ep_name = val_str(ep, "name");
                            if ep_key.is_empty() || ep_name.is_empty() {
                                return None;
                            }
                            Some(PortalEpisodeLink {
                                label: ep_name,
                                play_path: ep_key,
                                sid: String::new(),
                                nid: String::new(),
                                update_date: val_str(ep, "updateDate"),
                            })
                        })
                        .collect()
                })
                .unwrap_or_default();
            if episodes.is_empty() {
                episodes.push(PortalEpisodeLink {
                    label: "正片".to_string(),
                    play_path: key.clone(),
                    sid: String::new(),
                    nid: String::new(),
                    update_date: String::new(),
                });
            }
            source_groups.push(PortalSourceGroup {
                name: lang_label,
                video_key: key,
                episodes,
            });
        }
    }

    if source_groups.is_empty() {
        source_groups.push(PortalSourceGroup {
            name: primary_lang.clone(),
            video_key: clean_key.clone(),
            episodes: vec![PortalEpisodeLink {
                label: "正片".to_string(),
                play_path: clean_key.clone(),
                sid: String::new(),
                nid: String::new(),
                update_date: String::new(),
            }],
        });
    }

    let vid_id = info.get("id").and_then(Value::as_i64).unwrap_or(0);
    let rel_url = format!(
        "{}/api/home/getRelativeVideo?cinema=1&cid={}&title={}&size=10&set=1&id={}&v=1",
        KUBB_RANK_BASE,
        urlencoding::encode(&cid),
        urlencoding::encode(&title),
        vid_id
    );
    let related_items = kubb_get_signed_json(&rel_url)
        .await
        .ok()
        .and_then(|v| v.pointer("/data/info").and_then(Value::as_array).cloned())
        .map(|arr| {
            arr.iter()
                .map(parse_kubb_vod_item)
                .filter(|i| !i.id.is_empty() && i.id != clean_key)
                .collect()
        })
        .unwrap_or_default();

    let join_list = |k: &str| {
        info.get(k)
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_str)
                    .collect::<Vec<_>>()
                    .join(", ")
            })
            .unwrap_or_default()
    };

    Ok(PortalVodDetail {
        id: clean_key,
        title,
        poster_url: val_str(&info, "imgPath"),
        score: val_str(&info, "score"),
        category_name: val_str(&info, "channel"),
        region: val_str(&info, "regional"),
        year: val_str(&info, "post_Year"),
        updated_at: val_str(&info, "add_date"),
        actors: join_list("stars"),
        director: join_list("directors"),
        overview: val_str(&info, "contxt"),
        lang: primary_lang,
        cid,
        source_groups,
        related_title: "相關推薦".to_string(),
        related_items,
    })
}

#[tauri::command]
pub async fn resolve_kubb_play(path: String) -> Result<PortalPlayResult, String> {
    let ep_key = extract_kubb_vod_key(&path);
    if ep_key.is_empty() {
        return Err("Missing Kubb episode key".to_string());
    }
    for a_flag in ["0", "1"] {
        let url = format!(
            "{}/v3/video/play?cinema=1&id={}&lang=cns&usersign=1&region=GL.&device=1&a={}&isMasterSupport=1&v=1",
            KUBB_M10_BASE,
            urlencoding::encode(&ep_key),
            a_flag
        );
        let json = kubb_get_signed_json(&url).await?;
        let Some(info) = json.pointer("/data/info/0").filter(|v| v.is_object()) else {
            continue;
        };
        if let Some(raw_stream) = select_kubb_stream_url(info) {
            let keys = ensure_kubb_keys(false).await?;
            let signed = sign_kubb_url(&raw_stream, &keys.0, &keys.1);
            let is_hls = signed.to_lowercase().contains(".m3u8");
            return Ok(PortalPlayResult {
                stream_url: signed,
                referer: format!("{}/", KUBB_WEB_BASE),
                is_hls,
                lines: Vec::new(),
            });
        }
    }
    Err("無法解析 Kubb 串流位址".to_string())
}

// ---------- Xiaobao TV Client & Parsers ----------

const XIAOBAO_LEGACY_BASE: &str = "https://www.xiaobaotv.tv";
const XIAOBAO_VOD_PATH: &str = "/index.php/vod";
static XIAOBAO_DETAIL: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/vod/detail/id/(\d+)\.html").unwrap());
static XIAOBAO_LEGACY_DETAIL: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/movie/detail/(\d+)\.html").unwrap());
static XIAOBAO_PLAY: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/vod/play/id/(\d+)/sid/(\d+)/nid/(\d+)\.html").unwrap());
static XIAOBAO_LEGACY_PLAY: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/movie/play/(\d+)-(\d+)-(\d+)\.html").unwrap());
static XIAOBAO_TYPE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/vod/(?:type|show)/(?:[^/]+/)*?id/(\d+)").unwrap());
static XIAOBAO_LEGACY_TYPE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"/movie/(?:type|show)/(\d+)").unwrap());

pub fn extract_xiaobao_vod_id(input: &str) -> String {
    let trimmed = input.trim();
    if let Some(c) = XIAOBAO_DETAIL
        .captures(trimmed)
        .or_else(|| XIAOBAO_PLAY.captures(trimmed))
    {
        // The catalogs assign different numeric IDs to titles.
        return format!("ibao_{}", &c[1]);
    }
    XIAOBAO_LEGACY_DETAIL
        .captures(trimmed)
        .or_else(|| XIAOBAO_LEGACY_PLAY.captures(trimmed))
        .map(|c| c[1].to_string())
        .unwrap_or_else(|| trimmed.strip_prefix("xbtv_").unwrap_or(trimmed).to_string())
}

fn xiaobao_type_id(href: &str) -> Option<&str> {
    XIAOBAO_TYPE
        .captures(href)
        .or_else(|| XIAOBAO_LEGACY_TYPE.captures(href))
        .and_then(|c| c.get(1))
        .map(|m| m.as_str())
}

fn is_xiaobao_detail_path(href: &str) -> bool {
    XIAOBAO_DETAIL.is_match(href) || XIAOBAO_LEGACY_DETAIL.is_match(href)
}

fn xiaobao_detail_url(input: &str) -> String {
    if input.starts_with("http://") || input.starts_with("https://") {
        return input.to_string();
    }
    if input.starts_with('/') {
        let base = if XIAOBAO_LEGACY_DETAIL.is_match(input) {
            XIAOBAO_LEGACY_BASE
        } else {
            XIAOBAO_BASE
        };
        return format!("{base}{input}");
    }
    let id = extract_xiaobao_vod_id(input);
    if let Some(current) = id.strip_prefix("ibao_") {
        return format!("{XIAOBAO_BASE}{XIAOBAO_VOD_PATH}/detail/id/{current}.html");
    }
    format!("{XIAOBAO_LEGACY_BASE}/movie/detail/{id}.html")
}

fn xiaobao_headers() -> HeaderMap {
    duboku_headers(&format!("{}/", XIAOBAO_BASE))
}

fn parse_xiaobao_vod_list_in_root<'a>(
    items_iter: impl Iterator<Item = ElementRef<'a>>,
) -> Vec<PortalVodItem> {
    let sel_thumb = Selector::parse("a.myui-vodlist__thumb").unwrap();
    let sel_h4_a = Selector::parse("h4.title a").unwrap();
    let sel_tag = Selector::parse("span.pic-tag span.tag, span.tag").unwrap();
    let sel_status = Selector::parse("span.pic-text").unwrap();
    let sel_text = Selector::parse("p.text").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for li in items_iter {
        let thumb = li.select(&sel_thumb).next();
        let title_a = li.select(&sel_h4_a).next().or(thumb);
        let Some(title_a) = title_a else { continue };
        let href = title_a
            .value()
            .attr("href")
            .or_else(|| thumb.and_then(|t| t.value().attr("href")))
            .unwrap_or("")
            .trim();
        if !is_xiaobao_detail_path(href) {
            continue;
        }
        let id = extract_xiaobao_vod_id(href);
        if !seen.insert(id.clone()) {
            continue;
        }
        let attr_title = title_a.value().attr("title").unwrap_or("").trim();
        let raw_title = if !attr_title.is_empty() {
            attr_title.to_string()
        } else {
            elem_text(&title_a)
        };
        if raw_title.is_empty() {
            continue;
        }
        let raw_actors = li
            .select(&sel_text)
            .next()
            .map(|e| elem_text(&e))
            .unwrap_or_default();
        let actors = raw_actors
            .strip_prefix("主演：")
            .unwrap_or(&raw_actors)
            .trim()
            .to_string();

        items.push(PortalVodItem {
            id,
            key: String::new(),
            title: raw_title,
            detail_url: xiaobao_detail_url(href),
            poster_url: extract_poster_el(thumb, XIAOBAO_BASE),
            score: li
                .select(&sel_tag)
                .next()
                .map(|e| elem_text(&e))
                .unwrap_or_default(),
            status: li
                .select(&sel_status)
                .next()
                .map(|e| elem_text(&e))
                .unwrap_or_default(),
            actors,
            director: String::new(),
            category_name: String::new(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        });
    }
    items
}

fn parse_xiaobao_home_html(html: &str) -> Vec<PortalHomeSection> {
    let doc = Html::parse_document(html);
    let sel_panel = Selector::parse(".myui-panel").unwrap();
    let sel_title = Selector::parse(".myui-panel__head h3.title").unwrap();
    let sel_more = Selector::parse(".myui-panel__head a.more").unwrap();
    let sel_li = Selector::parse("ul.myui-vodlist li").unwrap();

    let mut sections = Vec::new();
    for panel in doc.select(&sel_panel) {
        let Some(h3) = panel.select(&sel_title).next() else {
            continue;
        };
        let title = elem_text(&h3);
        if title.is_empty() || title == "友情链接" {
            continue;
        }
        let more_href = panel
            .select(&sel_more)
            .next()
            .and_then(|a| a.value().attr("href"))
            .unwrap_or("");
        let type_id = xiaobao_type_id(more_href)
            .and_then(|id| id.parse::<i64>().ok())
            .map(Value::from);
        let items = parse_xiaobao_vod_list_in_root(panel.select(&sel_li));
        if !items.is_empty() {
            sections.push(PortalHomeSection {
                title,
                type_id,
                items,
            });
        }
    }
    sections
}

fn parse_xiaobao_updates_html(html: &str) -> Vec<PortalHomeSection> {
    let doc = Html::parse_document(html);
    let sel_head = Selector::parse(".myui-panel_hd").unwrap();
    let sel_title = Selector::parse("h3.title").unwrap();
    let sel_more = Selector::parse("a.more").unwrap();
    let sel_body = Selector::parse(".myui-panel_bd").unwrap();
    let sel_li = Selector::parse("ul.myui-vodlist__media li").unwrap();
    let sel_thumb = Selector::parse("a.myui-vodlist__thumb").unwrap();
    let sel_h4_a = Selector::parse("h4.title a").unwrap();
    let sel_tag = Selector::parse("span.pic-tag span.tag").unwrap();
    let sel_status = Selector::parse("span.pic-text").unwrap();
    let sel_p = Selector::parse("p").unwrap();

    let mut sections = Vec::new();
    for head in doc.select(&sel_head) {
        let title = head
            .select(&sel_title)
            .next()
            .map(|e| elem_text(&e))
            .unwrap_or_default();
        if title.is_empty() {
            continue;
        }
        let more_href = head
            .select(&sel_more)
            .next()
            .and_then(|a| a.value().attr("href"))
            .unwrap_or("");
        let type_id = xiaobao_type_id(more_href)
            .and_then(|id| id.parse::<i64>().ok())
            .map(Value::from);

        let Some(parent_el) = head.parent().and_then(ElementRef::wrap) else {
            continue;
        };
        let Some(body) = parent_el.select(&sel_body).next() else {
            continue;
        };
        let mut items = Vec::new();
        let mut seen = HashSet::new();
        for li in body.select(&sel_li) {
            let thumb = li.select(&sel_thumb).next();
            let title_a = li.select(&sel_h4_a).next().or(thumb);
            let Some(title_a) = title_a else { continue };
            let href = title_a
                .value()
                .attr("href")
                .or_else(|| thumb.and_then(|t| t.value().attr("href")))
                .unwrap_or("")
                .trim();
            if !is_xiaobao_detail_path(href) {
                continue;
            }
            let id = extract_xiaobao_vod_id(href);
            if !seen.insert(id.clone()) {
                continue;
            }
            let item_title = {
                let t = elem_text(&title_a);
                if t.is_empty() {
                    thumb
                        .and_then(|x| x.value().attr("title"))
                        .unwrap_or("")
                        .trim()
                        .to_string()
                } else {
                    t
                }
            };
            if item_title.is_empty() {
                continue;
            }
            let mut actors = String::new();
            let mut cat = String::new();
            let mut region = String::new();
            for p in li.select(&sel_p) {
                let text = elem_text(&p);
                if let Some(v) = text.strip_prefix("主演：") {
                    actors = v.trim().to_string();
                } else if text.contains("类型：") || text.contains("分类：") {
                    if let Some(c) = Regex::new(r"(?:类型|分类)：\s*([^，\s]+)")
                        .ok()
                        .and_then(|r| r.captures(&text))
                    {
                        cat = c[1].trim().to_string();
                    }
                    if let Some(c) = Regex::new(r"地区：\s*(\S+)")
                        .ok()
                        .and_then(|r| r.captures(&text))
                    {
                        region = c[1].trim().to_string();
                    }
                }
            }
            items.push(PortalVodItem {
                id,
                key: String::new(),
                title: item_title,
                detail_url: xiaobao_detail_url(href),
                poster_url: extract_poster_el(thumb, XIAOBAO_BASE),
                score: li
                    .select(&sel_tag)
                    .next()
                    .map(|e| elem_text(&e))
                    .unwrap_or_default(),
                status: li
                    .select(&sel_status)
                    .next()
                    .map(|e| elem_text(&e))
                    .unwrap_or_default(),
                actors,
                director: String::new(),
                category_name: cat,
                region,
                year: String::new(),
                lang: String::new(),
                cid: String::new(),
                overview: String::new(),
            });
        }
        if !items.is_empty() {
            sections.push(PortalHomeSection {
                title,
                type_id,
                items,
            });
        }
    }
    sections
}

fn parse_xiaobao_filter_groups(doc: &Html) -> Vec<PortalFilterGroup> {
    let sel_ul = Selector::parse("ul.myui-screen__list").unwrap();
    let sel_a = Selector::parse("li a").unwrap();
    let mut groups = Vec::new();
    for ul in doc.select(&sel_ul) {
        let anchors: Vec<_> = ul.select(&sel_a).collect();
        if anchors.len() < 2 {
            continue;
        }
        let title = elem_text(&anchors[0]);
        let key = match title.as_str() {
            "类型" => "type",
            "地区" => "area",
            "年份" => "year",
            "字母" => "letter",
            "排序" => "by",
            _ => continue,
        };
        let mut options = Vec::new();
        for a in anchors.iter().skip(1) {
            let label = elem_text(a);
            let href = a.value().attr("href").unwrap_or("").trim();
            if label.is_empty() || href.is_empty() {
                continue;
            }
            if label == "全部" || label == "时间" {
                options.push(PortalFilterOption {
                    label,
                    value: String::new(),
                });
                continue;
            }
            let val = if key == "type" {
                xiaobao_type_id(href).map(str::to_string)
            } else {
                Regex::new(&format!(r"/{}/([^/]+?)(?:/|\.html)", key))
                    .ok()
                    .and_then(|r| r.captures(href))
                    .map(|c| {
                        urlencoding::decode(&c[1])
                            .map(|s| s.into_owned())
                            .unwrap_or_else(|_| c[1].to_string())
                    })
            }
            .unwrap_or_else(|| label.clone());
            options.push(PortalFilterOption { label, value: val });
        }
        if !options.is_empty() {
            groups.push(PortalFilterGroup {
                title,
                key: key.to_string(),
                options,
            });
        }
    }
    groups
}

fn parse_xiaobao_pagination(doc: &Html, current_page: u32) -> (u32, u32) {
    let mut parsed_curr = current_page;
    let mut total_pages = current_page;
    let sel_xs = Selector::parse("ul.myui-page li.visible-xs a").unwrap();
    if let Some(xs) = doc.select(&sel_xs).next() {
        let text = elem_text(&xs);
        if let Some(c) = Regex::new(r"^(\d+)\s*/\s*(\d+)$")
            .ok()
            .and_then(|r| r.captures(&text))
        {
            parsed_curr = c[1].parse().unwrap_or(parsed_curr);
            total_pages = c[2].parse().unwrap_or(total_pages);
        }
    } else {
        let sel_a = Selector::parse("ul.myui-page li a").unwrap();
        let re_page = Regex::new(r"/page/(\d+)").unwrap();
        for a in doc.select(&sel_a) {
            if let Some(href) = a.value().attr("href") {
                if let Some(c) = re_page.captures(href) {
                    if let Ok(p) = c[1].parse::<u32>() {
                        if p > total_pages {
                            total_pages = p;
                        }
                    }
                }
            }
        }
    }
    (parsed_curr, total_pages.max(parsed_curr))
}

fn parse_xiaobao_category_html(html: &str, current_page: u32) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_li = Selector::parse("ul.myui-vodlist li").unwrap();
    let items = parse_xiaobao_vod_list_in_root(doc.select(&sel_li));
    let filter_groups = parse_xiaobao_filter_groups(&doc);
    let (curr, total) = parse_xiaobao_pagination(&doc, current_page);
    PortalPageResult {
        items,
        current_page: curr,
        total_pages: total,
        total_count: None,
        filter_groups,
    }
}

fn parse_xiaobao_search_html(html: &str, current_page: u32) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_li = Selector::parse("ul.myui-vodlist__media li").unwrap();
    let sel_thumb = Selector::parse("a.myui-vodlist__thumb").unwrap();
    let sel_h4_a = Selector::parse("h4.title a").unwrap();
    let sel_tag = Selector::parse("span.tag").unwrap();
    let sel_status = Selector::parse("span.pic-text").unwrap();
    let sel_p = Selector::parse("div.detail p").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for li in doc.select(&sel_li) {
        let thumb = li.select(&sel_thumb).next();
        let title_a = li.select(&sel_h4_a).next().or(thumb);
        let Some(title_a) = title_a else { continue };
        let href = title_a
            .value()
            .attr("href")
            .or_else(|| thumb.and_then(|t| t.value().attr("href")))
            .unwrap_or("")
            .trim();
        if !is_xiaobao_detail_path(href) {
            continue;
        }
        let id = extract_xiaobao_vod_id(href);
        if !seen.insert(id.clone()) {
            continue;
        }
        let raw_title = {
            let t = elem_text(&title_a);
            if t.is_empty() {
                thumb
                    .and_then(|x| x.value().attr("title"))
                    .unwrap_or("")
                    .trim()
                    .to_string()
            } else {
                t
            }
        };
        if raw_title.is_empty() {
            continue;
        }
        let (mut director, mut actors, mut cat, mut region, mut year, mut overview) = (
            String::new(),
            String::new(),
            String::new(),
            String::new(),
            String::new(),
            String::new(),
        );
        for p in li.select(&sel_p) {
            let text = elem_text(&p);
            if let Some(v) = text.strip_prefix("导演：") {
                director = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("主演：") {
                actors = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("简介：") {
                overview = Regex::new(r"详情\s*>?\s*$")
                    .map(|re| re.replace(v.trim(), "").trim().to_string())
                    .unwrap_or_else(|_| v.trim().to_string());
            } else if text.contains("分类：") {
                if let Some(c) = Regex::new(r"分类：\s*([^\s地区年份]+)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    cat = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"地区：\s*([^\s年份]+)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    region = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"年份：\s*(\S+)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    year = c[1].trim().to_string();
                }
            }
        }
        items.push(PortalVodItem {
            id,
            key: String::new(),
            title: raw_title,
            detail_url: xiaobao_detail_url(href),
            poster_url: extract_poster_el(thumb, XIAOBAO_BASE),
            score: li
                .select(&sel_tag)
                .next()
                .map(|e| elem_text(&e))
                .unwrap_or_default(),
            status: li
                .select(&sel_status)
                .next()
                .map(|e| elem_text(&e))
                .unwrap_or_default(),
            actors,
            director,
            category_name: cat,
            region,
            year,
            lang: String::new(),
            cid: String::new(),
            overview,
        });
    }
    let (curr, total) = parse_xiaobao_pagination(&doc, current_page);
    PortalPageResult {
        items,
        current_page: curr,
        total_pages: total,
        total_count: None,
        filter_groups: Vec::new(),
    }
}

fn parse_xiaobao_detail_html(html: &str, fallback_id: &str) -> PortalVodDetail {
    let doc = Html::parse_document(html);
    let detail_root = doc
        .select(&Selector::parse("div.myui-content__detail").unwrap())
        .next();
    let thumb_root = doc
        .select(&Selector::parse("div.myui-content__thumb").unwrap())
        .next();

    let title = detail_root
        .and_then(|d| d.select(&Selector::parse("h1.title").unwrap()).next())
        .or_else(|| doc.select(&Selector::parse("h1.title").unwrap()).next())
        .map(|e| elem_text(&e))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "未知影片".to_string());

    let poster_url = thumb_root
        .and_then(|t| {
            let img = t.select(&Selector::parse("img").unwrap()).next();
            let u = extract_poster_el(img, XIAOBAO_BASE);
            if !u.is_empty() {
                Some(u)
            } else {
                let a = t
                    .select(&Selector::parse("a.myui-vodlist__thumb").unwrap())
                    .next();
                let u2 = extract_poster_el(a, XIAOBAO_BASE);
                if u2.is_empty() { None } else { Some(u2) }
            }
        })
        .unwrap_or_default();

    let score = detail_root
        .and_then(|d| d.select(&Selector::parse("span.branch").unwrap()).next())
        .map(|e| elem_text(&e))
        .unwrap_or_default();

    let (
        mut cat,
        mut region,
        mut year,
        mut updated_at,
        mut actors,
        mut director,
        mut short_overview,
    ) = (
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
        String::new(),
    );
    if let Some(d) = detail_root {
        for p in d.select(&Selector::parse("p.data").unwrap()) {
            let text = elem_text(&p);
            if text.contains("分类：") {
                if let Some(c) = Regex::new(r"分类：\s*([^\s地区年份]+)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    cat = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"地区：\s*(.+?)(?=\s+年份：|$)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    region = c[1].trim().to_string();
                }
                if let Some(c) = Regex::new(r"年份：\s*(\S+)")
                    .ok()
                    .and_then(|r| r.captures(&text))
                {
                    year = c[1].trim().to_string();
                }
            } else if let Some(v) = text.strip_prefix("更新：") {
                updated_at = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("主演：") {
                actors = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("导演：") {
                director = v.trim().to_string();
            } else if let Some(v) = text.strip_prefix("简介：") {
                short_overview = Regex::new(r"详情\s*>?\s*$")
                    .map(|re| re.replace(v.trim(), "").trim().to_string())
                    .unwrap_or_else(|_| v.trim().to_string());
            }
        }
    }

    let full_desc = doc
        .select(&Selector::parse("#desc .data, #desc .sketch").unwrap())
        .next()
        .map(|e| elem_text(&e))
        .unwrap_or_default();

    let sel_panel = Selector::parse(".myui-panel, .myui-panel-box").unwrap();
    let sel_head_title = Selector::parse(".myui-panel__head h3.title").unwrap();
    let sel_list = Selector::parse("ul.myui-content__list").unwrap();
    let sel_li_a = Selector::parse("li a").unwrap();

    let mut source_groups = Vec::new();
    let mut seen_play_sets = HashSet::new();
    for panel in doc.select(&sel_panel) {
        let heading = panel
            .select(&sel_head_title)
            .next()
            .map(|e| elem_text(&e))
            .unwrap_or_default();
        for list in panel.select(&sel_list) {
            let mut eps = Vec::new();
            let mut seen_eps = HashSet::new();
            for a in list.select(&sel_li_a) {
                let href = a.value().attr("href").unwrap_or("").trim();
                let label = elem_text(&a);
                if href.is_empty() || label.is_empty() {
                    continue;
                }
                if let Some(c) = XIAOBAO_PLAY
                    .captures(href)
                    .or_else(|| XIAOBAO_LEGACY_PLAY.captures(href))
                {
                    if seen_eps.insert(href.to_string()) {
                        eps.push(PortalEpisodeLink {
                            label,
                            play_path: href.to_string(),
                            sid: c[2].to_string(),
                            nid: c[3].to_string(),
                            update_date: String::new(),
                        });
                    }
                }
            }
            if eps.is_empty() {
                continue;
            }
            let sig = eps
                .iter()
                .map(|e| e.play_path.as_str())
                .collect::<Vec<_>>()
                .join(",");
            if !seen_play_sets.insert(sig) {
                continue;
            }
            let name = if heading.is_empty() {
                format!("播放線路 {}", source_groups.len() + 1)
            } else {
                heading.clone()
            };
            source_groups.push(PortalSourceGroup {
                name,
                video_key: String::new(),
                episodes: eps,
            });
        }
    }

    let mut related_title = String::new();
    let mut related_items = Vec::new();
    let mut seen_related = HashSet::new();
    seen_related.insert(fallback_id.to_string());
    let sel_vod_li = Selector::parse("ul.myui-vodlist li, ul.myui-vodlist__bd li").unwrap();
    for panel in doc.select(&sel_panel) {
        let heading = panel
            .select(&sel_head_title)
            .next()
            .map(|e| elem_text(&e))
            .unwrap_or_default();
        if heading.is_empty()
            || heading == "剧情简介"
            || heading == "影片评论"
            || panel.select(&sel_list).next().is_some()
        {
            continue;
        }
        let candidates: Vec<PortalVodItem> = parse_xiaobao_vod_list_in_root(panel.select(&sel_vod_li))
            .into_iter()
            .filter(|c| seen_related.insert(c.id.clone()))
            .collect();
        if !candidates.is_empty() {
            related_title = heading;
            related_items = candidates;
            break;
        }
    }

    PortalVodDetail {
        id: fallback_id.to_string(),
        title,
        poster_url,
        score,
        category_name: cat,
        region,
        year,
        updated_at,
        actors,
        director,
        overview: if full_desc.is_empty() {
            short_overview
        } else {
            full_desc
        },
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title,
        related_items,
    }
}

pub fn parse_xiaobao_play_stream_url(html: &str) -> Option<String> {
    let re = Regex::new(r"var\s+player_(?:aaaa|data)\s*=\s*(\{[\s\S]*?\})\s*;?\s*</script>")
        .ok()
        .and_then(|r| r.captures(html))
        .or_else(|| {
            Regex::new(r"var\s+player_(?:aaaa|data)\s*=\s*(\{[^\n\r]+\})")
                .ok()
                .and_then(|r| r.captures(html))
        })?;
    let val: Value = serde_json::from_str(&re[1]).ok()?;
    let raw_url = val.get("url")?.as_str()?;
    let encrypt = val
        .get("encrypt")
        .and_then(|v| {
            v.as_i64()
                .or_else(|| v.as_str().and_then(|s| s.parse().ok()))
        })
        .unwrap_or(0);
    let out = decode_player_url(raw_url, encrypt);
    if out.is_empty() { None } else { Some(out) }
}

#[tauri::command]
pub async fn fetch_xiaobao_home() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(format!("{}/", XIAOBAO_BASE))
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao home error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao home HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_xiaobao_home_html(&body))
}

#[tauri::command]
pub async fn fetch_xiaobao_updates() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(format!("{XIAOBAO_BASE}/index.php/label/new.html"))
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao updates error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao updates HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_xiaobao_updates_html(&body))
}

#[tauri::command]
pub async fn fetch_xiaobao_category(
    type_id: u32,
    page: Option<u32>,
    sub_type: Option<String>,
    area: Option<String>,
    year: Option<String>,
    letter: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let effective_id = sub_type
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| type_id.to_string());
    let category_id = if effective_id == "202" { "34" } else { &effective_id };
    let mut segments = vec![format!("{XIAOBAO_BASE}{XIAOBAO_VOD_PATH}/show/id/{category_id}")];
    if let Some(v) = area.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        segments.push(format!("area/{}", urlencoding::encode(v)));
    }
    if let Some(v) = year.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        segments.push(format!("year/{}", urlencoding::encode(v)));
    }
    if let Some(v) = letter.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        segments.push(format!("letter/{}", urlencoding::encode(v)));
    }
    if let Some(v) = by.as_deref().map(str::trim).filter(|s| !s.is_empty() && *s != "time") {
        segments.push(format!("by/{}", urlencoding::encode(v)));
    }
    if safe_page > 1 {
        segments.push(format!("page/{}", safe_page));
    }
    let url = format!("{}.html", segments.join("/"));
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao category error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao category HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_xiaobao_category_html(&body, safe_page))
}

#[tauri::command]
pub async fn search_xiaobao(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: None,
            filter_groups: Vec::new(),
        });
    }
    let url = if safe_page <= 1 {
        format!("{XIAOBAO_BASE}{XIAOBAO_VOD_PATH}/search.html?wd={}", urlencoding::encode(trimmed))
    } else {
        format!(
            "{XIAOBAO_BASE}{XIAOBAO_VOD_PATH}/search/page/{}/wd/{}.html",
            safe_page,
            urlencoding::encode(trimmed)
        )
    };
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao search error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao search HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_xiaobao_search_html(&body, safe_page))
}

#[tauri::command]
pub async fn fetch_xiaobao_detail(id: String) -> Result<PortalVodDetail, String> {
    let trimmed = id.trim();
    let clean_id = extract_xiaobao_vod_id(trimmed);
    let url = xiaobao_detail_url(trimmed);
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao detail error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao detail HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_xiaobao_detail_html(&body, &clean_id))
}

#[tauri::command]
pub async fn resolve_xiaobao_play(path: String) -> Result<PortalPlayResult, String> {
    let trimmed = path.trim();
    let url = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_string()
    } else if XIAOBAO_LEGACY_PLAY.is_match(trimmed) {
        format!("{XIAOBAO_LEGACY_BASE}{trimmed}")
    } else if trimmed.starts_with('/') {
        format!("{XIAOBAO_BASE}{trimmed}")
    } else {
        format!("{XIAOBAO_LEGACY_BASE}/movie/play/{trimmed}.html")
    };
    let referer = format!("{}/", XIAOBAO_BASE);
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(xiaobao_headers())
        .send()
        .await
        .map_err(|e| format!("Xiaobao play error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Xiaobao play HTTP {}", res.status()));
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    let stream_url =
        parse_xiaobao_play_stream_url(&html).ok_or_else(|| "無法解析小寶影院串流位址".to_string())?;
    let is_hls = stream_url.to_lowercase().contains(".m3u8");
    Ok(PortalPlayResult {
        stream_url,
        referer,
        is_hls,
        lines: Vec::new(),
    })
}

// ---------- Nunuyy (努努影院) Client & Parsers ----------

pub fn extract_nunuyy_vod_id(input: &str) -> String {
    let trimmed = input.trim();
    let clean = trimmed.strip_prefix("nnvod_").unwrap_or(trimmed).trim();
    if let Some(c) = Regex::new(r"/vod/(\d+)(?:\.html)?")
        .ok()
        .and_then(|r| r.captures(clean))
    {
        return c[1].to_string();
    }
    if let Some(c) = Regex::new(r"(?:/nnvod/)?(\d+)-[a-zA-Z0-9_]+")
        .ok()
        .and_then(|r| r.captures(clean))
    {
        return c[1].to_string();
    }
    if let Some(c) = Regex::new(r"(\d+)").ok().and_then(|r| r.captures(clean)) {
        return c[1].to_string();
    }
    clean.to_string()
}

fn nunuyy_headers(referer: Option<&str>) -> HeaderMap {
    let default_ref = format!("{}/", NUNUYY_BASE);
    duboku_headers(referer.unwrap_or(&default_ref))
}

fn parse_nunuyy_cards<'a>(li_iter: impl Iterator<Item = ElementRef<'a>>) -> Vec<PortalVodItem> {
    let sel_h2_a = Selector::parse("h2 a").unwrap();
    let sel_a_vod = Selector::parse(r#"a[href*="/vod/"]"#).unwrap();
    let sel_img = Selector::parse("img").unwrap();
    let sel_note = Selector::parse("div.note").unwrap();
    let sel_rate = Selector::parse("span.rate").unwrap();
    let sel_countrie_span = Selector::parse("div.countrie span").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();

    for li in li_iter {
        let link = li.select(&sel_a_vod).next();
        let Some(link) = link else { continue };
        let href = link.value().attr("href").unwrap_or("").trim();
        if !href.contains("/vod/") {
            continue;
        }
        let id = extract_nunuyy_vod_id(href);
        if id.is_empty() || !seen.insert(id.clone()) {
            continue;
        }

        let img_el = li.select(&sel_img).next();
        let h2_title = li.select(&sel_h2_a).next().map(|el| elem_text(&el)).unwrap_or_default();
        let alt_title = img_el
            .and_then(|img| img.value().attr("alt"))
            .map(normalize_ws)
            .unwrap_or_default();
        let title = if !h2_title.is_empty() { h2_title } else { alt_title };
        if title.is_empty() {
            continue;
        }

        let poster_raw = img_el
            .and_then(|img| {
                img.value()
                    .attr("data-src")
                    .or_else(|| img.value().attr("src"))
            })
            .unwrap_or("")
            .trim();
        let poster_url = resolve_abs(poster_raw, NUNUYY_BASE);

        let status = li
            .select(&sel_note)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let score = li
            .select(&sel_rate)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();

        let mut year = String::new();
        let mut region = String::new();
        for sp in li.select(&sel_countrie_span) {
            let txt = elem_text(&sp);
            if txt.is_empty() {
                continue;
            }
            if year.is_empty() && txt.len() == 4 && txt.chars().all(|c| c.is_ascii_digit()) {
                year = txt;
            } else if region.is_empty() {
                region = txt;
            }
        }

        items.push(PortalVodItem {
            id: id.clone(),
            key: String::new(),
            title,
            detail_url: format!("{}/vod/{}.html", NUNUYY_BASE, id),
            poster_url,
            score,
            status,
            actors: String::new(),
            director: String::new(),
            category_name: String::new(),
            region,
            year,
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        });
    }

    let current_year = current_utc_year();
    items.sort_by_key(|item| {
        let yr = extract_nunuyy_item_year(&item.year, &item.id);
        let (band, sec) = if yr > 0 && yr <= current_year {
            (2u8, yr as i32)
        } else if yr > current_year {
            (1u8, -(yr as i32))
        } else {
            (0u8, 0i32)
        };
        (std::cmp::Reverse(band), std::cmp::Reverse(sec))
    });

    items
}

fn current_utc_year() -> u32 {
    let secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let days = secs.div_euclid(86_400);
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let yr = y + if m <= 2 { 1 } else { 0 };
    yr.max(2026) as u32
}

fn extract_nunuyy_item_year(year: &str, id: &str) -> u32 {
    let trimmed = year.trim();
    if trimmed.len() == 4 {
        if let Ok(n) = trimmed.parse::<u32>() {
            if (1900..=2100).contains(&n) {
                return n;
            }
        }
    }
    if id.len() >= 4 {
        if let Ok(n) = id[..4].parse::<u32>() {
            if (1900..=2100).contains(&n) {
                return n;
            }
        }
    }
    0
}

fn nunuyy_tab_mapping(dt_label: &str) -> Option<(&'static str, &'static str)> {
    match dt_label.trim() {
        "电影" | "電影" => Some(("電影", "movie")),
        "电视剧" | "電視劇" => Some(("電視劇", "tv")),
        "综艺" | "綜藝" => Some(("綜藝", "show")),
        "动漫" | "動漫" => Some(("動漫", "anime")),
        _ => None,
    }
}

fn nunuyy_trad_heading(raw: &str) -> String {
    match raw.trim() {
        "正在上映" => "正在熱映".to_string(),
        "热门电影" => "熱門電影".to_string(),
        "热门电视剧" => "熱門電視劇".to_string(),
        "热门综艺" => "熱門綜藝".to_string(),
        "热门动漫" => "熱門動漫".to_string(),
        other => other.to_string(),
    }
}

pub fn parse_nunuyy_home_html(html: &str) -> Vec<PortalHomeSection> {
    let doc = Html::parse_document(html);
    let sel_lists = Selector::parse("div.lists").unwrap();
    let sel_h3 = Selector::parse("header h3, h3").unwrap();
    let sel_dt = Selector::parse("header dt, dl dt").unwrap();
    let sel_ul = Selector::parse("div.lists-content ul, ul").unwrap();
    let sel_li = Selector::parse("li").unwrap();
    let sel_type_a = Selector::parse(r#"a[href*="/type-"]"#).unwrap();
    let type_re = Regex::new(r"/type-([a-z0-9]+)/").unwrap();

    let mut sections = Vec::new();
    for block in doc.select(&sel_lists) {
        let classes = block.value().attr("class").unwrap_or("");
        if classes.split_whitespace().any(|c| c == "lists-rank" || c == "list-like") {
            continue;
        }

        let heading = block
            .select(&sel_h3)
            .next()
            .map(|el| nunuyy_trad_heading(&elem_text(&el)))
            .unwrap_or_default();

        let dts: Vec<String> = block.select(&sel_dt).map(|el| elem_text(&el)).collect();
        let uls: Vec<ElementRef> = block.select(&sel_ul).collect();
        let has_media_tabs = dts.iter().any(|dt| nunuyy_tab_mapping(dt).is_some());

        if has_media_tabs && !uls.is_empty() {
            for (idx, dt) in dts.iter().enumerate() {
                let Some((suffix, cat_slug)) = nunuyy_tab_mapping(dt) else {
                    continue;
                };
                let Some(ul) = uls.get(idx) else { continue };
                let items = parse_nunuyy_cards(ul.select(&sel_li));
                if !items.is_empty() {
                    let prefix = if heading.is_empty() { "正在熱映" } else { heading.as_str() };
                    sections.push(PortalHomeSection {
                        title: format!("{} · {}", prefix, suffix),
                        type_id: Some(Value::String(cat_slug.to_string())),
                        items,
                    });
                }
            }
            continue;
        }

        if uls.is_empty() || heading.is_empty() {
            continue;
        }
        let type_id = block
            .select(&sel_type_a)
            .next()
            .and_then(|a| a.value().attr("href"))
            .and_then(|href| type_re.captures(href))
            .map(|c| Value::String(c[1].to_string()));
        let items = parse_nunuyy_cards(uls[0].select(&sel_li));
        if !items.is_empty() {
            sections.push(PortalHomeSection {
                title: heading,
                type_id,
                items,
            });
        }
    }

    sections
}

fn parse_nunuyy_filter_groups(doc: &Html) -> Vec<PortalFilterGroup> {
    let sel_filter_dl = Selector::parse("div.lists-content.filter dl").unwrap();
    let sel_dt = Selector::parse("dt").unwrap();
    let sel_a = Selector::parse("dd a, a").unwrap();

    let mut groups = Vec::new();
    for dl in doc.select(&sel_filter_dl) {
        let raw_dt = dl
            .select(&sel_dt)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let clean_dt = raw_dt.trim_end_matches(|c| c == ':' || c == '：').trim();
        let (key, title) = match clean_dt {
            "分类" | "类型" | "類型" => ("genre", "類型"),
            "地区" | "地區" => ("country", "地區"),
            "年代" | "年份" => ("year", "年份"),
            _ => continue,
        };

        let mut options = vec![PortalFilterOption {
            label: "全部".to_string(),
            value: String::new(),
        }];
        let mut seen = HashSet::new();
        seen.insert(String::new());

        for a in dl.select(&sel_a) {
            let label = elem_text(&a);
            if label.is_empty() {
                continue;
            }
            let href = a.value().attr("href").unwrap_or("");
            let full = resolve_abs(href, NUNUYY_BASE);
            let val = reqwest::Url::parse(&full)
                .ok()
                .and_then(|u| {
                    u.query_pairs()
                        .find(|(k, _)| k == key)
                        .map(|(_, v)| v.into_owned())
                })
                .unwrap_or_default();
            if seen.insert(val.clone()) {
                options.push(PortalFilterOption { label, value: val });
            }
        }

        if options.len() > 1 {
            groups.push(PortalFilterGroup {
                title: title.to_string(),
                key: key.to_string(),
                options,
            });
        }
    }

    groups
}

fn compute_nunuyy_total_pages(html: &str, item_count: usize, page: u32) -> u32 {
    let mut max_page = if item_count >= 24 { page + 1 } else { page };
    if let Ok(re) = Regex::new(r"[?&]page=(\d+)") {
        for cap in re.captures_iter(html) {
            if let Ok(n) = cap[1].parse::<u32>() {
                if n > max_page {
                    max_page = n;
                }
            }
        }
    }
    max_page.max(page)
}

pub fn parse_nunuyy_category_html(html: &str, current_page: u32) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_content = Selector::parse("div.lists-content").unwrap();
    let sel_li = Selector::parse("ul li, li").unwrap();

    let grid_el = doc
        .select(&sel_content)
        .find(|el| !el.value().attr("class").unwrap_or("").contains("filter"));
    let items = if let Some(grid) = grid_el {
        parse_nunuyy_cards(grid.select(&sel_li))
    } else {
        Vec::new()
    };
    let filter_groups = parse_nunuyy_filter_groups(&doc);
    let total_pages = compute_nunuyy_total_pages(html, items.len(), current_page);

    PortalPageResult {
        items,
        current_page,
        total_pages,
        total_count: None,
        filter_groups,
    }
}

pub fn parse_nunuyy_search_html(html: &str, current_page: u32) -> PortalPageResult {
    let mut res = parse_nunuyy_category_html(html, current_page);
    res.filter_groups.clear();
    res
}

pub fn parse_nunuyy_detail_html(html: &str, fallback_id: &str) -> PortalVodDetail {
    let clean_id = extract_nunuyy_vod_id(fallback_id);
    let doc = Html::parse_document(html);

    let sel_h1 = Selector::parse("h1.product-title, h1").unwrap();
    let sel_span = Selector::parse("span").unwrap();
    let mut title = String::new();
    let mut year = String::new();
    if let Some(h1) = doc.select(&sel_h1).next() {
        let span_txt = h1
            .select(&sel_span)
            .next()
            .map(|sp| elem_text(&sp))
            .unwrap_or_default();
        if let Some(c) = Regex::new(r"(\d{4})").ok().and_then(|r| r.captures(&span_txt)) {
            year = c[1].to_string();
        }
        let full_h1 = elem_text(&h1);
        title = if !span_txt.is_empty() {
            normalize_ws(&full_h1.replace(&span_txt, ""))
        } else {
            full_h1
        };
    }

    let sel_detail_img = Selector::parse("img.detail-img, img[src*='/pic']").unwrap();
    let poster_url = doc
        .select(&sel_detail_img)
        .next()
        .and_then(|img| img.value().attr("data-src").or_else(|| img.value().attr("src")))
        .map(|raw| resolve_abs(raw, NUNUYY_BASE))
        .unwrap_or_default();

    let sel_rate = Selector::parse("span.rate").unwrap();
    let score = doc
        .select(&sel_rate)
        .next()
        .map(|el| elem_text(&el))
        .unwrap_or_default();

    let sel_excerpt = Selector::parse("div.product-excerpt").unwrap();
    let sel_a = Selector::parse("a").unwrap();
    let mut director = String::new();
    let mut actors = String::new();
    let mut category_name = String::new();
    let mut region = String::new();
    let mut overview = String::new();

    for ex in doc.select(&sel_excerpt) {
        let full = elem_text(&ex);
        let links: Vec<String> = ex
            .select(&sel_a)
            .map(|a| elem_text(&a))
            .filter(|s| !s.is_empty())
            .collect();
        if let Some(rest) = full
            .strip_prefix("导演：")
            .or_else(|| full.strip_prefix("導演："))
            .or_else(|| full.strip_prefix("导演:"))
        {
            director = rest.trim().to_string();
        } else if full.starts_with("主演：") || full.starts_with("主演:") {
            actors = if !links.is_empty() {
                links.join(", ")
            } else {
                full.replace("主演：", "").replace("主演:", "").trim().to_string()
            };
        } else if full.starts_with("类型：")
            || full.starts_with("類型：")
            || full.starts_with("类型:")
        {
            category_name = if !links.is_empty() {
                links.join(" / ")
            } else {
                full.replace("类型：", "")
                    .replace("類型：", "")
                    .replace("类型:", "")
                    .trim()
                    .to_string()
            };
        } else if let Some(rest) = full
            .strip_prefix("制片国家/地区：")
            .or_else(|| full.strip_prefix("製片國家/地區："))
            .or_else(|| full.strip_prefix("地区："))
            .or_else(|| full.strip_prefix("地區："))
        {
            region = rest.trim().to_string();
        } else if let Some(rest) = full
            .strip_prefix("剧情简介：")
            .or_else(|| full.strip_prefix("劇情簡介："))
            .or_else(|| full.strip_prefix("简介："))
        {
            overview = rest.trim().to_string();
        }
    }

    let sel_ep_li = Selector::parse("ul#eps-ul li").unwrap();
    let mut episodes = Vec::new();
    let mut seen_slugs = HashSet::new();
    for li in doc.select(&sel_ep_li) {
        let slug = li.value().attr("ep_slug").unwrap_or("").trim();
        if slug.is_empty() || slug.eq_ignore_ascii_case("other") || !seen_slugs.insert(slug.to_string()) {
            continue;
        }
        let label = li
            .select(&sel_a)
            .next()
            .map(|a| elem_text(&a))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| slug.to_string());
        episodes.push(PortalEpisodeLink {
            label,
            play_path: format!("{}-{}", clean_id, slug),
            sid: "1".to_string(),
            nid: slug.to_string(),
            update_date: String::new(),
        });
    }

    let source_groups = if episodes.is_empty() {
        Vec::new()
    } else {
        vec![PortalSourceGroup {
            name: "努努雲播".to_string(),
            video_key: String::new(),
            episodes,
        }]
    };

    let sel_like_li = Selector::parse("div.list-like li").unwrap();
    let related_items = parse_nunuyy_cards(doc.select(&sel_like_li));

    PortalVodDetail {
        id: clean_id,
        title,
        poster_url,
        score,
        category_name,
        region,
        year,
        updated_at: String::new(),
        actors,
        director,
        overview,
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title: "猜你喜歡".to_string(),
        related_items,
    }
}

fn nunuyy_cdn_rank(site: &str, url: &str) -> u32 {
    let s = site.to_lowercase();
    let u = url.to_lowercase();
    if u.contains("top.1080pzy.co")
        || u.contains("pptv.qqqrst.com")
        || u.contains("hd.ijycnd.com")
        || u.contains("play.jisuzyv.com")
        || u.contains("suonizy")
        || matches!(s.as_str(), "sdzy2" | "jyzy" | "jszy" | "snzy")
    {
        return 250;
    }
    if s == "lzzy" || u.contains("lzcdn") || u.contains("cdnlz") {
        return 10;
    }
    if s == "bfzy" || u.contains("fengbao") {
        return 20;
    }
    if s == "gszy" || u.contains("gsuus") {
        return 30;
    }
    if s == "ffzy" || u.contains("ffzy") || u.contains("feifei") {
        return 40;
    }
    if s == "hnzy" || u.contains("bfvvs") {
        return 50;
    }
    if s == "ikzy" || u.contains("bfikuncdn") {
        return 60;
    }
    if s == "xlzy" || u.contains("xluuss") {
        return 70;
    }
    if s == "mdzy" || u.contains("modujx") {
        return 80;
    }
    if s.starts_with("wjzy") {
        return 90;
    }
    if s == "ukzy" || s == "yhzy" {
        return 110;
    }
    100
}

pub fn parse_nunuyy_play_json(json: &Value) -> Option<String> {
    let plays = json.get("video_plays")?.as_array()?;
    let mut candidates: Vec<(u32, usize, String)> = Vec::new();
    for (idx, item) in plays.iter().enumerate() {
        let Some(raw) = item.get("play_data").and_then(|v| v.as_str()) else {
            continue;
        };
        let mut decoded = raw.trim().to_string();
        if decoded.contains("%3A%2F%2F") || decoded.contains("%2F") {
            if let Ok(d) = urlencoding::decode(&decoded) {
                decoded = d.into_owned();
            }
        }
        let abs = resolve_abs(&decoded, NUNUYY_BASE);
        if abs.starts_with("http://") || abs.starts_with("https://") {
            let site = item.get("src_site").and_then(|v| v.as_str()).unwrap_or("");
            let hls_penalty = if abs.to_lowercase().contains(".m3u8") { 0 } else { 150 };
            let rank = nunuyy_cdn_rank(site, &abs) + hls_penalty;
            candidates.push((rank, idx, abs));
        }
    }
    candidates.sort_by_key(|(rank, idx, _)| (*rank, *idx));
    candidates.into_iter().map(|(_, _, u)| u).next()
}

#[tauri::command]
pub async fn fetch_nunuyy_home() -> Result<Vec<PortalHomeSection>, String> {
    let client = http_client()?;
    let res = client
        .get(&format!("{}/", NUNUYY_BASE))
        .headers(nunuyy_headers(None))
        .send()
        .await
        .map_err(|e| format!("Nunuyy home error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Nunuyy home HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_nunuyy_home_html(&body))
}

#[tauri::command]
pub async fn fetch_nunuyy_category(
    type_id: String,
    page: Option<u32>,
    genre: Option<String>,
    country: Option<String>,
    year: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let slug = match type_id.trim().to_lowercase().as_str() {
        "movie" | "tv" | "show" | "anime" => type_id.trim().to_lowercase(),
        _ => "tv".to_string(),
    };
    let explicit_year = year.as_deref().map(str::trim).unwrap_or("");
    let ob = by
        .as_deref()
        .map(str::trim)
        .map(|b| match b.to_lowercase().as_str() {
            "click" | "hits" => "click",
            "rating" | "score" => "rating",
            _ => "",
        })
        .unwrap_or("");
    let default_year = if explicit_year.is_empty() && ob.is_empty() {
        current_utc_year().to_string()
    } else {
        String::new()
    };

    let build_url = |year_val: &str| -> Result<reqwest::Url, String> {
        let mut params: Vec<(&str, String)> = Vec::new();
        if let Some(g) = genre.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            params.push(("genre", g.to_string()));
        }
        if let Some(c) = country.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            params.push(("country", c.to_string()));
        }
        if !year_val.is_empty() {
            params.push(("year", year_val.to_string()));
        }
        if !ob.is_empty() {
            params.push(("ob", ob.to_string()));
        }
        if safe_page > 1 {
            params.push(("page", safe_page.to_string()));
        }

        let mut u = reqwest::Url::parse(&format!("{}/type-{}/", NUNUYY_BASE, slug))
            .map_err(|e| e.to_string())?;
        if !params.is_empty() {
            let mut qp = u.query_pairs_mut();
            for (k, v) in &params {
                qp.append_pair(k, v);
            }
        }
        Ok(u)
    };

    let primary_year = if explicit_year.is_empty() {
        default_year.as_str()
    } else {
        explicit_year
    };
    let client = http_client()?;
    let res = client
        .get(build_url(primary_year)?)
        .headers(nunuyy_headers(None))
        .send()
        .await
        .map_err(|e| format!("Nunuyy category error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Nunuyy category HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    let mut parsed = parse_nunuyy_category_html(&body, safe_page);
    if !default_year.is_empty() && parsed.items.is_empty() {
        let fallback_res = client
            .get(build_url("")?)
            .headers(nunuyy_headers(None))
            .send()
            .await
            .map_err(|e| format!("Nunuyy category error: {}", e))?;
        if fallback_res.status().is_success() {
            if let Ok(fallback_body) = fallback_res.text().await {
                parsed = parse_nunuyy_category_html(&fallback_body, safe_page);
            }
        }
    }
    Ok(parsed)
}

#[tauri::command]
pub async fn search_nunuyy(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: None,
            filter_groups: Vec::new(),
        });
    }
    let mut url = format!("{}/vodsearch?q={}", NUNUYY_BASE, urlencoding::encode(trimmed));
    if safe_page > 1 {
        url.push_str(&format!("&page={}", safe_page));
    }
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(nunuyy_headers(None))
        .send()
        .await
        .map_err(|e| format!("Nunuyy search error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Nunuyy search HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_nunuyy_search_html(&body, safe_page))
}

#[tauri::command]
pub async fn fetch_nunuyy_detail(id: String) -> Result<PortalVodDetail, String> {
    let clean_id = extract_nunuyy_vod_id(&id);
    if clean_id.is_empty() {
        return Err("缺少影片 ID".to_string());
    }
    let url = format!("{}/vod/{}.html", NUNUYY_BASE, clean_id);
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(nunuyy_headers(None))
        .send()
        .await
        .map_err(|e| format!("Nunuyy detail error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Nunuyy detail HTTP {}", res.status()));
    }
    let body = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_nunuyy_detail_html(&body, &clean_id))
}

#[tauri::command]
pub async fn resolve_nunuyy_play(path: String) -> Result<PortalPlayResult, String> {
    let clean_path = path
        .trim()
        .trim_start_matches("https://www.nunuyy5.com")
        .trim_start_matches('/')
        .trim_start_matches("nnvod/")
        .split('#')
        .next()
        .unwrap_or("")
        .trim();
    if clean_path.is_empty() {
        return Err("缺少播放路徑".to_string());
    }
    let vod_id = extract_nunuyy_vod_id(clean_path);
    let referer = if !vod_id.is_empty() {
        format!("{}/vod/{}.html", NUNUYY_BASE, vod_id)
    } else {
        format!("{}/", NUNUYY_BASE)
    };
    let url = format!("{}/nnvod/{}", NUNUYY_BASE, clean_path);
    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(nunuyy_headers(Some(&referer)))
        .send()
        .await
        .map_err(|e| format!("Nunuyy play error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("Nunuyy play HTTP {}", res.status()));
    }
    let json: Value = res.json().await.map_err(|e| format!("Nunuyy play JSON error: {}", e))?;
    let stream_url =
        parse_nunuyy_play_json(&json).ok_or_else(|| "無法解析努努影院串流位址".to_string())?;
    let is_hls = stream_url.to_lowercase().contains(".m3u8")
        || (!stream_url.to_lowercase().contains(".mp4")
            && !stream_url.to_lowercase().contains(".mkv"));
    Ok(PortalPlayResult {
        stream_url,
        referer,
        is_hls,
        lines: Vec::new(),
    })
}

// ---------- HuarenOK (華人影院) Client & Parsers ----------

const HUARENOK_BASES: &[&str] = &["https://huarenok.com", "https://huavod.com"];
const HUARENOK_PLAYER_BASE: &str = "https://huavod.com";

pub fn extract_huarenok_vod_id(input: &str) -> String {
    let trimmed = input.trim().trim_start_matches("hrok_");
    let re = Regex::new(r"(?:voddetail/|vodplay/)?(\d+)").unwrap();
    if let Some(c) = re.captures(trimmed).and_then(|caps| caps.get(1)) {
        return c.as_str().to_string();
    }
    trimmed.to_string()
}

pub fn normalize_huarenok_episode_path(input: &str) -> String {
    let trimmed = input.trim();
    let re = Regex::new(r"(\d+-\d+-\d+)").unwrap();
    if let Some(c) = re.captures(trimmed).and_then(|caps| caps.get(1)) {
        return c.as_str().to_string();
    }
    trimmed
        .trim_start_matches('/')
        .trim_end_matches(".html")
        .to_string()
}

fn huarenok_headers(referer: Option<&str>) -> HeaderMap {
    let mut map = HeaderMap::new();
    map.insert(
        REFERER,
        HeaderValue::from_str(referer.unwrap_or("https://huarenok.com/"))
            .unwrap_or_else(|_| HeaderValue::from_static("https://huarenok.com/")),
    );
    map.insert(
        ACCEPT,
        HeaderValue::from_static("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"),
    );
    map.insert(
        "Accept-Language",
        HeaderValue::from_static("zh-CN,zh;q=0.9,en;q=0.8"),
    );
    map
}

async fn huarenok_fetch_html(path_or_url: &str, referer: Option<&str>) -> Result<String, String> {
    let urls: Vec<String> =
        if path_or_url.starts_with("http://") || path_or_url.starts_with("https://") {
            vec![path_or_url.to_string()]
        } else {
            let p = if path_or_url.starts_with('/') {
                path_or_url.to_string()
            } else {
                format!("/{}", path_or_url)
            };
            HUARENOK_BASES
                .iter()
                .map(|b| format!("{}{}", b, p))
                .collect()
        };

    let client = http_client()?;
    let mut last_err = String::from("HuarenOK request failed");
    for u in urls {
        match client
            .get(&u)
            .headers(huarenok_headers(referer))
            .send()
            .await
        {
            Ok(res) if res.status().is_success() => {
                if let Ok(txt) = res.text().await {
                    return Ok(txt);
                }
            }
            Ok(res) => {
                last_err = format!("HuarenOK HTTP {} for {}", res.status(), u);
            }
            Err(e) => {
                last_err = format!("HuarenOK network error: {}", e);
            }
        }
    }
    Err(last_err)
}

fn parse_huarenok_cards_in_doc(doc: &Html) -> Vec<PortalVodItem> {
    let sel_box = Selector::parse("div.public-list-box").unwrap();
    let sel_a_exp = Selector::parse("a.public-list-exp").unwrap();
    let sel_a_title = Selector::parse("a.time-title").unwrap();
    let sel_img = Selector::parse("img").unwrap();
    let sel_prt = Selector::parse("span.public-prt").unwrap();
    let sel_prb = Selector::parse("span.public-list-prb").unwrap();
    let sel_sub = Selector::parse("div.public-list-subtitle").unwrap();

    let id_re = Regex::new(r"/voddetail/(\d+)\.html").unwrap();
    let mut items = Vec::new();
    let mut seen = HashSet::new();

    for card in doc.select(&sel_box) {
        let exp_a = card.select(&sel_a_exp).next();
        let title_a = card.select(&sel_a_title).next();
        let href = exp_a
            .and_then(|a| a.value().attr("href"))
            .or_else(|| title_a.and_then(|a| a.value().attr("href")))
            .unwrap_or("");
        let id = match id_re.captures(href).and_then(|c| c.get(1)) {
            Some(m) => m.as_str().to_string(),
            None => continue,
        };
        if !seen.insert(id.clone()) {
            continue;
        }

        let title = title_a
            .and_then(|a| a.value().attr("title"))
            .map(normalize_ws)
            .filter(|s| !s.is_empty())
            .or_else(|| title_a.map(|a| elem_text(&a)).filter(|s| !s.is_empty()))
            .or_else(|| {
                exp_a
                    .and_then(|a| a.value().attr("title"))
                    .map(normalize_ws)
                    .filter(|s| !s.is_empty())
            })
            .unwrap_or_default();
        if title.is_empty() {
            continue;
        }

        let poster_raw = card
            .select(&sel_img)
            .next()
            .and_then(|img| {
                img.value()
                    .attr("data-src")
                    .or_else(|| img.value().attr("src"))
            })
            .unwrap_or("");
        let poster_url = if poster_raw.starts_with("data:") {
            String::new()
        } else {
            resolve_abs(poster_raw, HUARENOK_BASES[0])
        };

        let prb = card
            .select(&sel_prb)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let tag = card
            .select(&sel_prt)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let actors = card
            .select(&sel_sub)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let status = if !prb.is_empty() { prb } else { tag };

        items.push(PortalVodItem {
            id: id.clone(),
            key: String::new(),
            title,
            detail_url: format!("{}/voddetail/{}.html", HUARENOK_BASES[0], id),
            poster_url,
            status,
            score: String::new(),
            category_name: String::new(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            actors,
            director: String::new(),
            overview: String::new(),
        });
    }
    items
}

pub fn parse_huarenok_home_html(html: &str) -> Vec<PortalHomeSection> {
    let h2_re = Regex::new(r"(?is)<h2[^>]*>([\s\S]*?)</h2>").unwrap();
    let tag_re = Regex::new(r"<[^>]+>").unwrap();
    let matches: Vec<_> = h2_re.find_iter(html).collect();
    let mut sections = Vec::new();
    let mut seen_titles = HashSet::new();

    for (idx, m) in matches.iter().enumerate() {
        let caps = match h2_re.captures(m.as_str()) {
            Some(c) => c,
            None => continue,
        };
        let raw_title = caps.get(1).map(|g| g.as_str()).unwrap_or("");
        let title = normalize_ws(&tag_re.replace_all(raw_title, " "));
        if title.is_empty()
            || title == "友情链接"
            || title == "搜索"
            || title == "播放记录"
            || !seen_titles.insert(title.clone())
        {
            continue;
        }

        let start = m.end();
        let end = matches
            .get(idx + 1)
            .map(|nm| nm.start())
            .unwrap_or(html.len());
        let fragment = Html::parse_fragment(&html[start..end]);
        let mut items = parse_huarenok_cards_in_doc(&fragment);
        if items.is_empty() {
            continue;
        }
        items.truncate(18);

        let type_id = if title.contains("电视") || title.contains("剧集") {
            "2"
        } else if title.contains("综艺") {
            "3"
        } else if title.contains("动漫") {
            "4"
        } else if title.contains("短剧") {
            "5"
        } else if title.contains("纪录") {
            "42"
        } else {
            "1"
        };

        sections.push(PortalHomeSection {
            title,
            type_id: Some(Value::String(type_id.to_string())),
            items,
        });
    }

    sections
}

fn parse_huarenok_page_tip(html: &str, fallback_page: u32) -> (u32, u32) {
    let re = Regex::new(r"当前\s*(\d+)\s*/\s*(\d+)\s*页").unwrap();
    if let Some(c) = re.captures(html) {
        let cur = c
            .get(1)
            .and_then(|m| m.as_str().parse::<u32>().ok())
            .unwrap_or(fallback_page);
        let total = c
            .get(2)
            .and_then(|m| m.as_str().parse::<u32>().ok())
            .unwrap_or(1);
        return (cur.max(1), total.max(cur.max(1)));
    }
    (fallback_page.max(1), fallback_page.max(1))
}

fn parse_huarenok_filter_groups(doc: &Html) -> Vec<PortalFilterGroup> {
    let sel_casc = Selector::parse("div.ec-casc-list").unwrap();
    let sel_row = Selector::parse("div.nav-swiper").unwrap();
    let sel_label = Selector::parse("div.filter-text").unwrap();
    let sel_a = Selector::parse("a").unwrap();

    let sub_re = Regex::new(r"/vodshow/(\d+)\.html").unwrap();
    let area_re = Regex::new(r"/area/([^/.]+)\.html").unwrap();
    let year_re = Regex::new(r"/year/([^/.]+)\.html").unwrap();
    let lang_re = Regex::new(r"/lang/([^/.]+)\.html").unwrap();

    let casc = match doc.select(&sel_casc).next() {
        Some(el) => el,
        None => return Vec::new(),
    };

    let mut groups = Vec::new();
    for row in casc.select(&sel_row) {
        let label = row
            .select(&sel_label)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        if label.is_empty() || label == "频道" {
            continue;
        }
        let (key, title) = match label.as_str() {
            "分类" => ("subtype", "類型"),
            "地区" => ("area", "地區"),
            "年份" => ("year", "年份"),
            "语言" => ("lang", "語言"),
            _ => continue,
        };

        let mut options = vec![PortalFilterOption {
            label: "全部".to_string(),
            value: String::new(),
        }];
        let mut seen = HashSet::new();

        for a in row.select(&sel_a) {
            let opt_label = elem_text(&a);
            let href = a.value().attr("href").unwrap_or("");
            if opt_label.is_empty() || opt_label == "全部" || href.starts_with("javascript:") {
                continue;
            }
            let val = match key {
                "subtype" => sub_re
                    .captures(href)
                    .and_then(|c| c.get(1))
                    .map(|m| m.as_str().to_string())
                    .unwrap_or_default(),
                "area" => area_re
                    .captures(href)
                    .and_then(|c| c.get(1))
                    .map(|m| {
                        urlencoding::decode(m.as_str())
                            .map(|s| s.into_owned())
                            .unwrap_or_else(|_| opt_label.clone())
                    })
                    .unwrap_or_else(|| opt_label.clone()),
                "year" => year_re
                    .captures(href)
                    .and_then(|c| c.get(1))
                    .map(|m| m.as_str().to_string())
                    .unwrap_or_else(|| opt_label.clone()),
                "lang" => lang_re
                    .captures(href)
                    .and_then(|c| c.get(1))
                    .map(|m| {
                        urlencoding::decode(m.as_str())
                            .map(|s| s.into_owned())
                            .unwrap_or_else(|_| opt_label.clone())
                    })
                    .unwrap_or_else(|| opt_label.clone()),
                _ => String::new(),
            };
            if !val.is_empty() && seen.insert(val.clone()) {
                options.push(PortalFilterOption {
                    label: opt_label,
                    value: val,
                });
            }
        }
        if options.len() > 1 {
            groups.push(PortalFilterGroup {
                title: title.to_string(),
                key: key.to_string(),
                options,
            });
        }
    }
    groups
}

pub fn build_huarenok_category_url(
    type_id: &str,
    page: u32,
    subtype: &str,
    area: &str,
    year: &str,
    lang: &str,
    by: &str,
) -> String {
    let eff_id = if !subtype.trim().is_empty() {
        subtype.trim()
    } else if !type_id.trim().is_empty() && type_id.trim() != "home" {
        type_id.trim()
    } else {
        "1"
    };
    let mut segs = vec![String::from("/vodshow"), eff_id.to_string()];
    if !area.trim().is_empty() {
        segs.push(String::from("area"));
        segs.push(urlencoding::encode(area.trim()).into_owned());
    }
    if !year.trim().is_empty() {
        segs.push(String::from("year"));
        segs.push(urlencoding::encode(year.trim()).into_owned());
    }
    if !lang.trim().is_empty() {
        segs.push(String::from("lang"));
        segs.push(urlencoding::encode(lang.trim()).into_owned());
    }
    let sort_val = by.trim();
    if !sort_val.is_empty() && sort_val != "time" {
        segs.push(String::from("by"));
        segs.push(urlencoding::encode(sort_val).into_owned());
    }
    if page > 1 {
        segs.push(String::from("page"));
        segs.push(page.to_string());
    }
    format!("{}{}.html", HUARENOK_BASES[0], segs.join("/"))
}

pub fn parse_huarenok_category_html(html: &str, current_page: u32) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let items = parse_huarenok_cards_in_doc(&doc);
    let filter_groups = parse_huarenok_filter_groups(&doc);
    let (cur, total) = parse_huarenok_page_tip(html, current_page);
    PortalPageResult {
        items,
        current_page: cur,
        total_pages: total,
        total_count: None,
        filter_groups,
    }
}

pub fn parse_huarenok_search_html(html: &str, current_page: u32) -> PortalPageResult {
    let doc = Html::parse_document(html);
    let sel_box = Selector::parse("div.search-box").unwrap();
    let sel_a = Selector::parse("a").unwrap();
    let sel_img = Selector::parse("img").unwrap();
    let sel_prb = Selector::parse("span.public-list-prb").unwrap();
    let sel_txt = Selector::parse("div.thumb-txt a").unwrap();
    let sel_else = Selector::parse("div.thumb-else").unwrap();

    let id_re = Regex::new(r"/voddetail/(\d+)\.html").unwrap();
    let mut items = Vec::new();
    let mut seen = HashSet::new();

    for card in doc.select(&sel_box) {
        let mut id = String::new();
        for a in card.select(&sel_a) {
            if let Some(href) = a.value().attr("href") {
                if let Some(c) = id_re.captures(href).and_then(|cap| cap.get(1)) {
                    id = c.as_str().to_string();
                    break;
                }
            }
        }
        if id.is_empty() || !seen.insert(id.clone()) {
            continue;
        }
        let title = card
            .select(&sel_txt)
            .next()
            .map(|a| elem_text(&a))
            .unwrap_or_default();
        if title.is_empty() {
            continue;
        }
        let poster_raw = card
            .select(&sel_img)
            .next()
            .and_then(|img| {
                img.value()
                    .attr("data-src")
                    .or_else(|| img.value().attr("src"))
            })
            .unwrap_or("");
        let poster_url = if poster_raw.starts_with("data:") {
            String::new()
        } else {
            resolve_abs(poster_raw, HUARENOK_BASES[0])
        };
        let status = card
            .select(&sel_prb)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();
        let extra = card
            .select(&sel_else)
            .next()
            .map(|el| elem_text(&el))
            .unwrap_or_default();

        items.push(PortalVodItem {
            id: id.clone(),
            key: String::new(),
            title,
            detail_url: format!("{}/voddetail/{}.html", HUARENOK_BASES[0], id),
            poster_url,
            status: if !status.is_empty() {
                status
            } else {
                extra.clone()
            },
            score: String::new(),
            category_name: String::new(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            actors: String::new(),
            director: String::new(),
            overview: extra,
        });
    }

    let (cur, total) = parse_huarenok_page_tip(html, current_page);
    PortalPageResult {
        items,
        current_page: cur,
        total_pages: total,
        total_count: None,
        filter_groups: Vec::new(),
    }
}

pub fn parse_huarenok_detail_html(html: &str, fallback_id: &str) -> PortalVodDetail {
    let clean_id = extract_huarenok_vod_id(fallback_id);
    let doc = Html::parse_document(html);

    let title = Selector::parse("h1.slide-info-title")
        .ok()
        .and_then(|sel| doc.select(&sel).next())
        .map(|el| elem_text(&el))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("影片 {}", clean_id));

    let poster_raw = Selector::parse("div.detail-pic img")
        .ok()
        .and_then(|sel| doc.select(&sel).next())
        .and_then(|img| {
            img.value()
                .attr("data-src")
                .or_else(|| img.value().attr("src"))
        })
        .unwrap_or("");
    let poster_url = if poster_raw.starts_with("data:") {
        String::new()
    } else {
        resolve_abs(poster_raw, HUARENOK_BASES[0])
    };

    let score = Regex::new(r"(?is)<title>[\s\S]*?豆瓣\s*(\d+(?:\.\d+)?)")
        .ok()
        .and_then(|re| re.captures(html))
        .and_then(|c| c.get(1))
        .map(|m| m.as_str().to_string())
        .unwrap_or_default();

    let year = Regex::new(r#"/vodsearch/year/([^".]+)\.html"#)
        .ok()
        .and_then(|re| re.captures(html))
        .and_then(|c| c.get(1))
        .map(|m| normalize_ws(m.as_str()))
        .unwrap_or_default();

    let region = Regex::new(r#"/vodsearch/area/([^".]+)\.html"#)
        .ok()
        .and_then(|re| re.captures(html))
        .and_then(|c| c.get(1))
        .map(|m| {
            urlencoding::decode(m.as_str())
                .map(|s| s.into_owned())
                .unwrap_or_default()
        })
        .unwrap_or_default();

    let genres: Vec<String> = Selector::parse("a[href*='/class/']")
        .ok()
        .map(|sel| {
            doc.select(&sel)
                .map(|a| elem_text(&a))
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_default();
    let category_name = genres.join(" / ");

    let mut director = String::new();
    let mut actors = String::new();
    let mut updated_at = String::new();
    if let Ok(sel_info) = Selector::parse("div.slide-info") {
        let sel_strong = Selector::parse("strong").unwrap();
        let sel_a = Selector::parse("a").unwrap();
        for div in doc.select(&sel_info) {
            let label = div
                .select(&sel_strong)
                .next()
                .map(|el| elem_text(&el))
                .unwrap_or_default();
            if label.contains("导演") {
                let vals: Vec<String> = div
                    .select(&sel_a)
                    .map(|a| elem_text(&a))
                    .filter(|s| !s.is_empty())
                    .collect();
                if !vals.is_empty() {
                    director = vals.join(", ");
                }
            } else if label.contains("演员") {
                let vals: Vec<String> = div
                    .select(&sel_a)
                    .map(|a| elem_text(&a))
                    .filter(|s| !s.is_empty())
                    .collect();
                if !vals.is_empty() {
                    actors = vals.join(", ");
                }
            } else if label.contains("备注") && updated_at.is_empty() {
                updated_at = elem_text(&div).replace(&label, "").trim().to_string();
            }
        }
    }

    let overview = Selector::parse("div#height_limit")
        .ok()
        .and_then(|sel| doc.select(&sel).next())
        .map(|el| elem_text(&el))
        .unwrap_or_default();

    let tab_labels: Vec<String> = Selector::parse("div.anthology-tab a.swiper-slide")
        .ok()
        .map(|sel| {
            doc.select(&sel)
                .map(|a| elem_text(&a))
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_default();

    let ep_re = Regex::new(r"/vodplay/([^/.]+)\.html").unwrap();
    let mut source_groups = Vec::new();
    if let Ok(sel_list) = Selector::parse("ul.anthology-list-play") {
        let sel_a = Selector::parse("a").unwrap();
        for (idx, ul) in doc.select(&sel_list).enumerate() {
            let mut episodes = Vec::new();
            let mut seen_ep = HashSet::new();
            for a in ul.select(&sel_a) {
                let href = a.value().attr("href").unwrap_or("");
                let play_path = match ep_re.captures(href).and_then(|c| c.get(1)) {
                    Some(m) => m.as_str().to_string(),
                    None => continue,
                };
                if !seen_ep.insert(play_path.clone()) {
                    continue;
                }
                let label = elem_text(&a);
                let sid = play_path.split('-').nth(1).unwrap_or("1").to_string();
                let nid = play_path.split('-').nth(2).unwrap_or("1").to_string();
                episodes.push(PortalEpisodeLink {
                    label: if label.is_empty() {
                        format!("第{}集", episodes.len() + 1)
                    } else {
                        label
                    },
                    play_path,
                    sid,
                    nid,
                    update_date: String::new(),
                });
            }
            if !episodes.is_empty() {
                source_groups.push(PortalSourceGroup {
                    name: tab_labels
                        .get(idx)
                        .cloned()
                        .unwrap_or_else(|| format!("線路 {}", idx + 1)),
                    video_key: String::new(),
                    episodes,
                });
            }
        }
    }

    let related_items = if let Some(rel_idx) = html.find("相关影片") {
        let end = (rel_idx + 45000).min(html.len());
        let rel_frag = Html::parse_fragment(&html[rel_idx..end]);
        parse_huarenok_cards_in_doc(&rel_frag)
            .into_iter()
            .filter(|it| it.id != clean_id)
            .take(16)
            .collect()
    } else {
        Vec::new()
    };

    PortalVodDetail {
        id: clean_id,
        title,
        poster_url,
        score,
        category_name,
        region,
        year,
        updated_at,
        actors,
        director,
        overview,
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title: if related_items.is_empty() {
            String::new()
        } else {
            "相關影片".to_string()
        },
        related_items,
    }
}

pub fn extract_huarenok_player_config(
    html: &str,
    episode_path: &str,
) -> Result<(String, String, u64, Vec<PortalPlayLineOption>), String> {
    let ep = normalize_huarenok_episode_path(episode_path);
    let ep_parts: Vec<&str> = ep.split('-').collect();
    let vid = ep_parts.first().copied().unwrap_or("");
    let current_nid = ep_parts.get(2).copied().unwrap_or("1");

    let cfg_re = Regex::new(r"(?s)ConFig\s*=\s*(\{[\s\S]*?\})\s*,\s*box\s*=").unwrap();
    let raw_json = cfg_re
        .captures(html)
        .and_then(|c| c.get(1))
        .map(|m| m.as_str())
        .ok_or_else(|| "無法解析華人影院播放器設定".to_string())?;
    let val: Value =
        serde_json::from_str(raw_json).map_err(|e| format!("HuarenOK ConFig JSON error: {}", e))?;

    let inline_url = val
        .get("url")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    let mt = val
        .get("mt")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .trim()
        .to_string();
    let ad_ms = val
        .get("ad_duration_ms")
        .and_then(|v| v.as_u64())
        .unwrap_or(0);

    let mut lines = Vec::new();
    if let Some(arr) = val
        .get("MesData")
        .and_then(|m| m.get("episodeList"))
        .and_then(|e| e.get("url"))
        .and_then(|u| u.as_array())
    {
        for src in arr {
            let sid = src
                .get("sid")
                .map(|s| s.to_string().trim_matches('"').to_string())
                .unwrap_or_default();
            let label = src
                .get("from")
                .and_then(|f| f.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(|| format!("線路 {}", lines.len() + 1));
            let target_nid = src
                .get("url")
                .and_then(|u| u.as_array())
                .and_then(|eps| {
                    eps.iter()
                        .find(|e| {
                            e.get("nid")
                                .map(|n| n.to_string().trim_matches('"').to_string())
                                .as_deref()
                                == Some(current_nid)
                        })
                        .or_else(|| eps.first())
                })
                .and_then(|e| e.get("nid"))
                .map(|n| n.to_string().trim_matches('"').to_string())
                .unwrap_or_else(|| current_nid.to_string());
            if !vid.is_empty() && !sid.is_empty() {
                lines.push(PortalPlayLineOption {
                    site: format!("sid_{}", sid),
                    label,
                    play_path: format!("{}-{}-{}", vid, sid, target_nid),
                });
            }
        }
    }

    Ok((inline_url, mt, ad_ms, lines))
}

#[tauri::command]
pub async fn fetch_huarenok_home() -> Result<Vec<PortalHomeSection>, String> {
    let mut last_err: Option<String> = None;
    for base in HUARENOK_BASES {
        match huarenok_fetch_html(&format!("{}/", base), None).await {
            Ok(html) => {
                let secs = parse_huarenok_home_html(&html);
                if !secs.is_empty() {
                    return Ok(secs);
                }
            }
            Err(e) => last_err = Some(e),
        }
    }
    let mut fallback = Vec::new();
    for (title, tid) in [("最新電影", "1"), ("最新劇集", "2")] {
        let url = build_huarenok_category_url(tid, 1, "", "", "", "", "time");
        if let Ok(html) = huarenok_fetch_html(&url, None).await {
            let mut res = parse_huarenok_category_html(&html, 1);
            if !res.items.is_empty() {
                res.items.truncate(18);
                fallback.push(PortalHomeSection {
                    title: title.to_string(),
                    type_id: Some(Value::String(tid.to_string())),
                    items: res.items,
                });
            }
        }
    }
    if !fallback.is_empty() {
        return Ok(fallback);
    }
    Err(last_err.unwrap_or_else(|| "無法取得華人影院首頁內容".to_string()))
}

#[tauri::command]
pub async fn fetch_huarenok_category(
    type_id: String,
    page: Option<u32>,
    subtype: Option<String>,
    area: Option<String>,
    year: Option<String>,
    lang: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let url = build_huarenok_category_url(
        &type_id,
        safe_page,
        subtype.as_deref().unwrap_or(""),
        area.as_deref().unwrap_or(""),
        year.as_deref().unwrap_or(""),
        lang.as_deref().unwrap_or(""),
        by.as_deref().unwrap_or("time"),
    );
    let html = huarenok_fetch_html(&url, None).await?;
    Ok(parse_huarenok_category_html(&html, safe_page))
}

#[tauri::command]
pub async fn search_huarenok(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: None,
            filter_groups: Vec::new(),
        });
    }
    let url = format!(
        "{}/vodsearch.html?wd={}&page={}",
        HUARENOK_BASES[0],
        urlencoding::encode(trimmed),
        safe_page
    );
    let html = huarenok_fetch_html(&url, None).await?;
    Ok(parse_huarenok_search_html(&html, safe_page))
}

#[tauri::command]
pub async fn fetch_huarenok_detail(id: String) -> Result<PortalVodDetail, String> {
    let vod_id = extract_huarenok_vod_id(&id);
    if vod_id.is_empty() {
        return Err("無效的華人影院影片 ID".to_string());
    }
    let html = huarenok_fetch_html(&format!("/voddetail/{}.html", vod_id), None).await?;
    Ok(parse_huarenok_detail_html(&html, &vod_id))
}

#[tauri::command]
pub async fn resolve_huarenok_play(path: String) -> Result<PortalPlayResult, String> {
    let ep = normalize_huarenok_episode_path(&path);
    if ep.is_empty() {
        return Err("無效的華人影院劇集路徑".to_string());
    }
    let player_url = format!(
        "{}/Player/ec?episode={}",
        HUARENOK_PLAYER_BASE,
        urlencoding::encode(&ep)
    );
    let referer = format!("{}/vodplay/{}.html", HUARENOK_PLAYER_BASE, ep);
    let player_html = huarenok_fetch_html(&player_url, Some(&referer)).await?;
    let (mut stream_url, mt, ad_ms, lines) = extract_huarenok_player_config(&player_html, &ep)?;

    if stream_url.is_empty() && !mt.is_empty() {
        let wait_ms = ad_ms.saturating_sub(1800).min(20_000);
        if wait_ms > 0 {
            tokio::time::sleep(std::time::Duration::from_millis(wait_ms)).await;
        }
        let client = http_client()?;
        for attempt in 0..4u32 {
            if attempt > 0 {
                tokio::time::sleep(std::time::Duration::from_millis(700)).await;
            }
            let res = client
                .post(format!("{}/Player/resolveUrl", HUARENOK_PLAYER_BASE))
                .headers(huarenok_headers(Some(&player_url)))
                .form(&[("token", mt.as_str())])
                .send()
                .await
                .map_err(|e| format!("HuarenOK resolveUrl error: {}", e))?;
            if !res.status().is_success() {
                return Err(format!("HuarenOK resolveUrl HTTP {}", res.status()));
            }
            let body: Value = res
                .json()
                .await
                .map_err(|e| format!("HuarenOK resolveUrl JSON error: {}", e))?;
            let resolved = body
                .get("data")
                .and_then(|d| d.get("url"))
                .and_then(|u| u.as_str())
                .map(str::trim)
                .unwrap_or("")
                .to_string();
            if !resolved.is_empty() {
                stream_url = resolved;
                break;
            }
            let msg = body.get("msg").and_then(|m| m.as_str()).unwrap_or("");
            if !msg.contains("early") {
                break;
            }
        }
    }

    if stream_url.is_empty() {
        return Err("無法解析華人影院串流位址".to_string());
    }
    let is_hls =
        stream_url.to_lowercase().contains(".m3u8") || !stream_url.to_lowercase().contains(".mp4");

    Ok(PortalPlayResult {
        stream_url,
        referer: format!("{}/", HUARENOK_PLAYER_BASE),
        is_hls,
        lines,
    })
}

// ---------- KKYS20 (可可影視) Client & Parsers ----------

pub const KKYS20_BASE: &str = "https://www.kkys20.com";
/// Posters (`data-original="/vod1/..."`) are served from a resource CDN; the
/// site origin 403s relative/hotlinked image fetches.
pub const KKYS20_RES_BASE: &str = "https://vres.jzxjlj.com";

pub fn extract_kkys20_vod_id(input: &str) -> String {
    let clean = input.trim().trim_start_matches("kkys_").trim();
    if let Some(c) = Regex::new(r"/detail/(\d+)\.html")
        .ok()
        .and_then(|re| re.captures(clean))
        .and_then(|caps| caps.get(1))
    {
        return c.as_str().to_string();
    }
    if let Some(c) = Regex::new(r"/play/(\d+)-")
        .ok()
        .and_then(|re| re.captures(clean))
        .and_then(|caps| caps.get(1))
    {
        return c.as_str().to_string();
    }
    if let Some(c) = Regex::new(r"(\d+)")
        .ok()
        .and_then(|re| re.captures(clean))
        .and_then(|caps| caps.get(1))
    {
        return c.as_str().to_string();
    }
    clean.to_string()
}

/// `/play/{vodId}-{sid}-{nid}.html` — sid/nid are needed by the episode DTO even
/// though kkys20 only embeds a single direct stream per play page.
pub fn normalize_kkys20_play_path(input: &str, vod_id: &str) -> String {
    let mut p = input.trim().to_string();
    if let Some(m) = Regex::new(r"^https?://[^/]+")
        .ok()
        .and_then(|re| re.find(&p))
    {
        p = p[m.end()..].to_string();
    }
    p = p.trim_start_matches('/').to_string();
    if let Some(rest) = p.strip_prefix("play/") {
        p = rest.to_string();
    }
    if let Some(rest) = p.strip_suffix(".html") {
        p = rest.to_string();
    }
    if let Some(rest) = p.strip_prefix("kkys_") {
        p = rest.to_string();
    }
    if p.contains('-') {
        return p;
    }
    // Single-episode fallback: playPath omitted sid/nid — use the detail id only.
    if !vod_id.is_empty() {
        return vod_id.to_string();
    }
    p
}

pub fn build_kkys20_category_path(type_id: &str, page: u32) -> String {
    build_kkys20_category_path_with_filters(type_id, page, "", "", "", "", "")
}

pub fn build_kkys20_category_path_with_filters(
    type_id: &str,
    page: u32,
    vod_class: &str,
    area: &str,
    lang: &str,
    year: &str,
    by: &str,
) -> String {
    let id = type_id.trim();
    if id.is_empty() || id == "home" {
        return "/".to_string();
    }
    let safe_page = page.max(1);
    if id == "new" {
        return if safe_page <= 1 {
            "/label/new.html".to_string()
        } else {
            format!("/new/{}.html", safe_page)
        };
    }
    let raw_sort = by.trim();
    let sort = match raw_sort {
        "hits" => "3",
        "time" => "2",
        "score" => "4",
        other => other,
    };
    let enc = |v: &str| {
        let trimmed = v.trim();
        if trimmed.is_empty() {
            String::new()
        } else {
            urlencoding::encode(trimmed).into_owned()
        }
    };
    format!(
        "/show/{}-{}-{}-{}-{}-{}-{}.html",
        urlencoding::encode(id),
        enc(vod_class),
        enc(area),
        enc(lang),
        enc(year),
        enc(sort),
        safe_page
    )
}

fn kkys20_decode_entities(input: &str) -> String {
    let mut out = input
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&nbsp;", " ");
    if let Ok(re) = Regex::new(r"&#(\d+);") {
        out = re
            .replace_all(&out, |caps: &regex::Captures| {
                caps[1]
                    .parse::<u32>()
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string())
                    .unwrap_or_default()
            })
            .into_owned();
    }
    if let Ok(re) = Regex::new(r"&#x([0-9a-fA-F]+);") {
        out = re
            .replace_all(&out, |caps: &regex::Captures| {
                u32::from_str_radix(&caps[1], 16)
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string())
                    .unwrap_or_default()
            })
            .into_owned();
    }
    out
}

fn kkys20_clean_text(raw: &str) -> String {
    let stripped = Regex::new(r"(?s)<[^>]+>")
        .ok()
        .map(|re| re.replace_all(raw, " ").into_owned())
        .unwrap_or_else(|| raw.to_string());
    normalize_ws(&kkys20_decode_entities(&stripped))
}

fn kkys20_absolutize_url(raw: &str) -> String {
    let s = kkys20_decode_entities(raw.trim());
    if s.is_empty()
        || s.starts_with("data:")
        || s.starts_with("javascript:")
        || s.contains("logo_placeholder")
    {
        return String::new();
    }
    if s.starts_with("https://") || s.starts_with("http://") {
        // Absolute /vod1/ posters on the site origin are hotlink-blocked; the
        // resource CDN serves them. Rewrite the origin to KKYS20_RES_BASE.
        for prefix in ["https://www.kkys20.com/vod1/", "http://www.kkys20.com/vod1/"] {
            if let Some(rest) = s.strip_prefix(prefix) {
                return format!("{}/vod1/{}", KKYS20_RES_BASE, rest);
            }
        }
        return s;
    }
    if let Some(rest) = s.strip_prefix("//") {
        return format!("https://{}", rest);
    }
    // /vod1/... lives on the resource CDN, not the site origin (which 403s).
    if let Some(rest) = s.strip_prefix("/vod1/").or_else(|| s.strip_prefix("vod1/")) {
        return format!("{}/vod1/{}", KKYS20_RES_BASE, rest);
    }
    if s.starts_with('/') {
        return format!("{}{}", KKYS20_BASE, s);
    }
    let rest = s.strip_prefix("./").unwrap_or(&s);
    format!("{}/{}", KKYS20_BASE, rest)
}

fn parse_kkys20_v_item_cards(html: &str) -> Vec<PortalVodItem> {
    let card_re =
        Regex::new(r#"(?s)<a href="/detail/(\d+)\.html" class="v-item[^"]*">([\s\S]*?)</a>"#)
            .unwrap();
    let original_re = Regex::new(r#"data-original="([^"]+)""#).unwrap();
    let score_re = Regex::new(r#"(?s)v-item-top-left">\s*<span>([\s\S]*?)</span>"#).unwrap();
    let status_re = Regex::new(r#"(?s)v-item-bottom">\s*<span>([\s\S]*?)</span>"#).unwrap();
    let title_re = Regex::new(r#"(?s)<div class="v-item-title"([^>]*)>([\s\S]*?)</div>"#).unwrap();
    let alt_re = Regex::new(r#"alt="([^"]+)""#).unwrap();
    let hidden_re = Regex::new(r"display:\s*none").unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();

    for caps in card_re.captures_iter(html) {
        let id = caps[1].to_string();
        if id.is_empty() || !seen.insert(id.clone()) {
            continue;
        }
        let body = &caps[2];

        let poster_raw = original_re
            .captures_iter(body)
            .map(|c| c[1].to_string())
            .find(|u| !u.is_empty() && !u.contains("logo_placeholder"))
            .unwrap_or_default();
        let poster_url = kkys20_absolutize_url(&poster_raw);

        let score = score_re
            .captures(body)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();
        let status = status_re
            .captures(body)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();

        let mut title = String::new();
        for tc in title_re.captures_iter(body) {
            let open_attrs = tc.get(1).map(|m| m.as_str()).unwrap_or("");
            if hidden_re.is_match(open_attrs) {
                continue;
            }
            let t = kkys20_clean_text(&tc[2]);
            if !t.is_empty() {
                title = t;
                break;
            }
        }
        if title.is_empty() {
            title = alt_re
                .captures_iter(body)
                .map(|c| kkys20_clean_text(&c[1]))
                .find(|t| !t.is_empty() && !t.contains("可可影视"))
                .unwrap_or_default();
        }
        if title.is_empty() {
            continue;
        }

        items.push(PortalVodItem {
            id: id.clone(),
            key: String::new(),
            title,
            detail_url: format!("{}/detail/{}.html", KKYS20_BASE, id),
            poster_url,
            score,
            status: status.clone(),
            actors: String::new(),
            director: String::new(),
            category_name: String::new(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        });
    }
    items
}

fn compute_kkys20_total_pages(item_count: usize, page: u32, html: &str) -> u32 {
    let safe_page = page.max(1);
    if Regex::new(r#"class="[^"]*page-item-next[^"]*""#)
        .ok()
        .is_some_and(|re| re.is_match(html))
    {
        return safe_page + 1;
    }
    if item_count == 0 {
        return safe_page;
    }
    if item_count >= 40 {
        safe_page + 1
    } else {
        safe_page
    }
}

fn kkys20_filter_group_meta(raw_title: &str) -> Option<(&'static str, &'static str, usize)> {
    let clean = kkys20_clean_text(raw_title)
        .replace([':', '：'], "")
        .trim()
        .to_string();
    match clean.as_str() {
        "类型" | "類型" => Some(("class", "類型", 1)),
        "地区" | "地區" => Some(("area", "地區", 2)),
        "语言" | "語言" => Some(("lang", "語言", 3)),
        "年份" => Some(("year", "年份", 4)),
        _ => None,
    }
}

pub fn parse_kkys20_filter_groups(html: &str) -> Vec<PortalFilterGroup> {
    let row_re = Regex::new(
        r#"(?s)<div class="filter-row">\s*<div class="filter-row-side">([\s\S]*?)</div>\s*<div class="filter-row-main">([\s\S]*?)</div>"#,
    )
    .unwrap();
    let link_re = Regex::new(r#"(?s)<a\b([^>]*)>([\s\S]*?)</a>"#).unwrap();
    let href_re = Regex::new(r#"href="([^"]+)""#).unwrap();
    let origin_re = Regex::new(r"(?i)^https?://[^/]+").unwrap();

    let mut groups = Vec::new();
    for row in row_re.captures_iter(html) {
        let Some((key, title, slot)) = kkys20_filter_group_meta(&row[1]) else {
            continue;
        };
        let mut options = Vec::new();
        let mut seen = HashSet::new();
        for link in link_re.captures_iter(&row[2]) {
            let attrs = link.get(1).map(|m| m.as_str()).unwrap_or("");
            let raw_label = kkys20_clean_text(&link[2]);
            if raw_label.is_empty() {
                continue;
            }
            let href = href_re
                .captures(attrs)
                .map(|c| kkys20_decode_entities(c[1].trim()))
                .unwrap_or_default();
            let mut val = String::new();
            if !href.is_empty() {
                let without_origin = origin_re.replace(&href, "");
                let slug = without_origin
                    .trim_start_matches('/')
                    .strip_prefix("show/")
                    .unwrap_or(&without_origin)
                    .strip_suffix(".html")
                    .unwrap_or(&without_origin);
                let parts: Vec<&str> = slug.split('-').collect();
                if parts.len() >= 7 {
                    let raw_seg = parts[slot];
                    val = urlencoding::decode(raw_seg)
                        .map(|s| s.into_owned())
                        .unwrap_or_else(|_| raw_seg.to_string())
                        .trim()
                        .to_string();
                }
            }
            let label = if val.is_empty()
                && matches!(
                    raw_label.as_str(),
                    "类型" | "類型" | "地区" | "地區" | "语言" | "語言" | "年份"
                ) {
                "全部".to_string()
            } else {
                raw_label
            };
            if !seen.insert(val.clone()) {
                continue;
            }
            options.push(PortalFilterOption { label, value: val });
        }
        if !options.is_empty() {
            groups.push(PortalFilterGroup {
                title: title.to_string(),
                key: key.to_string(),
                options,
            });
        }
    }
    groups
}

fn kkys20_section_type_id(title: &str) -> Option<Value> {
    let tid = if title.contains("短劇") || title.contains("短剧") {
        Some("6")
    } else if title.contains("動漫") || title.contains("动漫") {
        Some("3")
    } else if title.contains("連續劇")
        || title.contains("连续剧")
        || title.contains("電視劇")
        || title.contains("电视剧")
        || title.contains("剧集")
        || title.contains("劇集")
        || title.contains('剧')
        || title.contains('劇')
    {
        Some("2")
    } else if title.contains("綜藝")
        || title.contains("综艺")
        || title.contains("紀錄")
        || title.contains("纪录")
    {
        Some("4")
    } else if title.contains("電影") || title.contains("电影") {
        Some("1")
    } else if title.contains("更新") {
        Some("new")
    } else {
        None
    };
    tid.map(|s| Value::String(s.to_string()))
}

pub fn parse_kkys20_home_html(html: &str) -> Vec<PortalHomeSection> {
    let marker = r#"<div class="section-box fs-margin-section">"#;
    let title_re = Regex::new(r#"(?s)<div class="section-header-title">([\s\S]*?)</div>"#).unwrap();
    let positions: Vec<(usize, usize)> = html
        .match_indices(marker)
        .map(|(idx, m)| (idx, m.len()))
        .collect();

    let mut sections = Vec::new();
    for (pos_idx, (pos, len)) in positions.iter().enumerate() {
        let start = pos + len;
        let mut end = positions
            .get(pos_idx + 1)
            .map(|(next_pos, _)| *next_pos)
            .unwrap_or(html.len());
        if let Some(footer_off) = html[start..].find(r#"<div id="units_footer""#) {
            end = end.min(start + footer_off);
        }
        if end <= start {
            continue;
        }
        let block = &html[start..end];

        let title = title_re
            .captures(block)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();
        if title.is_empty() {
            continue;
        }
        let items = parse_kkys20_v_item_cards(block);
        if items.is_empty() {
            continue;
        }
        let type_id = kkys20_section_type_id(&title);
        sections.push(PortalHomeSection {
            title,
            type_id,
            items,
        });
    }
    sections
}

pub fn parse_kkys20_category_html(html: &str, current_page: u32) -> PortalPageResult {
    let items = parse_kkys20_v_item_cards(html);
    let safe_page = current_page.max(1);
    let total_pages = compute_kkys20_total_pages(items.len(), safe_page, html);
    let filter_groups = parse_kkys20_filter_groups(html);
    PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: None,
        filter_groups,
    }
}

pub fn parse_kkys20_search_html(html: &str, current_page: u32) -> PortalPageResult {
    let card_re = Regex::new(
        r#"(?s)<a href="/detail/(\d+)\.html" class="search-result-item">([\s\S]*?)</a>"#,
    )
    .unwrap();
    let title_re = Regex::new(r#"(?s)<div class="title">([\s\S]*?)</div>"#).unwrap();
    let original_re = Regex::new(r#"data-original="([^"]+)""#).unwrap();
    let category_re =
        Regex::new(r#"(?s)search-result-item-header">\s*<div>([\s\S]*?)</div>"#).unwrap();
    let score_re = Regex::new(r#"豆瓣[:：]?\s*[\d.]+分"#).unwrap();

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for caps in card_re.captures_iter(html) {
        let id = caps[1].to_string();
        if id.is_empty() || !seen.insert(id.clone()) {
            continue;
        }
        let body = &caps[2];
        let title = title_re
            .captures(body)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();
        if title.is_empty() {
            continue;
        }
        let poster_raw = original_re
            .captures_iter(body)
            .map(|c| c[1].to_string())
            .find(|u| !u.is_empty() && !u.contains("logo_placeholder"))
            .unwrap_or_default();
        let category = category_re
            .captures(body)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();
        let score = score_re
            .find(body)
            .map(|m| kkys20_clean_text(m.as_str()))
            .unwrap_or_default();

        items.push(PortalVodItem {
            id: id.clone(),
            key: String::new(),
            title,
            detail_url: format!("{}/detail/{}.html", KKYS20_BASE, id),
            poster_url: kkys20_absolutize_url(&poster_raw),
            score,
            status: String::new(),
            actors: String::new(),
            director: String::new(),
            category_name: category.clone(),
            region: String::new(),
            year: String::new(),
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        });
    }

    let safe_page = current_page.max(1);
    let total_pages = compute_kkys20_total_pages(items.len(), safe_page, html);
    PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: None,
        filter_groups: Vec::new(),
    }
}

pub fn parse_kkys20_detail_html(html: &str, fallback_id: &str) -> PortalVodDetail {
    let clean_id = extract_kkys20_vod_id(fallback_id);

    // The title box interleaves obfuscated-domain <strong> markers with the real
    // title. Prefer the strong that contains CJK and is not a domain marker.
    let domain_re = Regex::new(r"(?i)kys|kkys|\.com").unwrap();
    let cjk_re = Regex::new(r"[\u{4e00}-\u{9fff}]").unwrap();
    let mut title = String::new();
    if let Some(title_box) = Regex::new(r#"(?s)<div class="detail-title">([\s\S]*?)</div>"#)
        .ok()
        .and_then(|re| re.captures(html))
    {
        let strongs: Vec<String> = Regex::new(r"(?s)<strong>([\s\S]*?)</strong>")
            .map(|re| {
                re.captures_iter(&title_box[1])
                    .map(|c| kkys20_clean_text(&c[1]))
                    .collect()
            })
            .unwrap_or_default();
        title = strongs
            .iter()
            .find(|t| !t.is_empty() && cjk_re.is_match(t) && !domain_re.is_match(t))
            .cloned()
            .or_else(|| {
                strongs
                    .iter()
                    .find(|t| !t.is_empty() && !domain_re.is_match(t))
                    .cloned()
            })
            .unwrap_or_default();
    }
    if title.is_empty() {
        title = Regex::new(r"<title>([^<]+)</title>")
            .ok()
            .and_then(|re| re.captures(html))
            .map(|c| {
                let raw = c[1].split('-').next().unwrap_or("").to_string();
                kkys20_clean_text(&raw)
            })
            .unwrap_or_default();
    }

    let poster_raw =
        Regex::new(r#"(?s)<div class="detail-pic">[\s\S]*?<img[^>]*data-original="([^"]+)""#)
            .ok()
            .and_then(|re| re.captures(html))
            .map(|c| c[1].to_string())
            .unwrap_or_default();
    let poster_url = kkys20_absolutize_url(&poster_raw);

    let tags: Vec<String> = Regex::new(r#"(?s)class="detail-tags-item"[^>]*>([\s\S]*?)</a>"#)
        .map(|re| {
            re.captures_iter(html)
                .map(|c| kkys20_clean_text(&c[1]))
                .collect()
        })
        .unwrap_or_default();
    let year_re = Regex::new(r"^(?:19|20)\d{2}$").unwrap();
    let year = tags
        .iter()
        .find(|t| year_re.is_match(t))
        .cloned()
        .unwrap_or_default();
    let region = tags
        .iter()
        .find(|t| **t != year && !year_re.is_match(t))
        .cloned()
        .unwrap_or_default();

    let overview = Regex::new(r#"(?s)<div class="detail-desc">([\s\S]*?)</div>"#)
        .ok()
        .and_then(|re| re.captures(html))
        .map(|c| kkys20_clean_text(&c[1]))
        .unwrap_or_default();

    let mut info: HashMap<String, String> = HashMap::new();
    if let Ok(re) = Regex::new(
        r#"(?s)<div class="detail-info-row">\s*<div class="detail-info-row-side">([\s\S]*?)</div>\s*<div class="detail-info-row-main">([\s\S]*?)</div>"#,
    ) {
        for caps in re.captures_iter(html) {
            let key = kkys20_clean_text(&caps[1])
                .replace(':', "")
                .replace('：', "");
            let value = kkys20_clean_text(&caps[2]);
            if !key.is_empty() && !info.contains_key(&key) {
                info.insert(key, value);
            }
        }
    }
    let info_get = |keys: [&str; 2]| -> String {
        keys.iter()
            .find_map(|k| info.get(*k).cloned())
            .unwrap_or_default()
    };
    let director = info_get(["导演", "導演"]);
    let actors = info_get(["演员", "演員"]);
    let category_name = info_get(["类型", "類型"]);
    let status = info_get(["备注", "備註"]);

    // Source line tabs and episode lists are parallel arrays — zip by index.
    let source_re =
        Regex::new(r##"(?s)<a href="#" class="source-item[^"]*">([\s\S]*?)</a>"##).unwrap();
    let label_re = Regex::new(r#"(?s)source-item-label">([\s\S]*?)</span>"#).unwrap();
    let sublabel_re = Regex::new(r#"(?s)source-item-sublabel">([\s\S]*?)</span>"#).unwrap();
    let sources: Vec<String> = source_re
        .captures_iter(html)
        .map(|c| {
            let label = label_re
                .captures(&c[1])
                .map(|lc| kkys20_clean_text(&lc[1]))
                .unwrap_or_default();
            // Keep the sublabel visible when the site provides one (e.g. "APP").
            let sublabel = sublabel_re
                .captures(&c[1])
                .map(|sc| kkys20_clean_text(&sc[1]))
                .unwrap_or_default();
            if label.is_empty() {
                sublabel
            } else if sublabel.is_empty() {
                label
            } else {
                format!("{} {}", label, sublabel)
            }
        })
        .collect();

    let list_re = Regex::new(r#"(?s)<div class="episode-list"[^>]*>([\s\S]*?)</div>"#).unwrap();
    let ep_re = Regex::new(
        r#"(?s)<a href="/play/([^"]+?)\.html"[^>]*class="episode-item"[^>]*>\s*<span>([\s\S]*?)</span>"#,
    )
    .unwrap();
    let lists: Vec<Vec<PortalEpisodeLink>> = list_re
        .captures_iter(html)
        .map(|c| {
            let mut seen_eps = HashSet::new();
            let mut episodes = Vec::new();
            for ep in ep_re.captures_iter(&c[1]) {
                let play_path = ep[1].to_string();
                if !seen_eps.insert(play_path.clone()) {
                    continue;
                }
                let label = kkys20_clean_text(&ep[2]);
                let mut parts = play_path.split('-');
                parts.next();
                let sid = parts.next().unwrap_or("1").to_string();
                let nid = parts.next().unwrap_or("1").to_string();
                episodes.push(PortalEpisodeLink {
                    label: if label.is_empty() {
                        format!("第{}集", episodes.len() + 1)
                    } else {
                        label
                    },
                    play_path,
                    sid,
                    nid,
                    update_date: String::new(),
                });
            }
            episodes
        })
        .filter(|eps| !eps.is_empty())
        .collect();

    let mut source_groups = Vec::new();
    for idx in 0..sources.len().min(lists.len()) {
        let name = if sources[idx].is_empty() {
            format!("線路 {}", idx + 1)
        } else {
            sources[idx].clone()
        };
        source_groups.push(PortalSourceGroup {
            name,
            video_key: String::new(),
            episodes: lists[idx].clone(),
        });
    }

    let mut related_items = Vec::new();
    let sec_marker = r#"<div class="section-box"#;
    let sec_title_re = Regex::new(r#"(?s)<div class="section-header-title"[^>]*>([\s\S]*?)</div>"#).unwrap();
    let sec_positions: Vec<usize> = html.match_indices(sec_marker).map(|(idx, _)| idx).collect();
    for (idx, &start) in sec_positions.iter().enumerate() {
        let end = sec_positions.get(idx + 1).copied().unwrap_or(html.len());
        let block = &html[start..end];
        let sec_title = sec_title_re
            .captures(block)
            .map(|c| kkys20_clean_text(&c[1]))
            .unwrap_or_default();
        if !(sec_title.contains("推荐")
            || sec_title.contains("推薦")
            || sec_title.contains("相关")
            || sec_title.contains("相關")
            || sec_title.contains("猜你"))
        {
            continue;
        }
        let candidates: Vec<PortalVodItem> = parse_kkys20_v_item_cards(block)
            .into_iter()
            .filter(|it| it.id != clean_id)
            .take(12)
            .collect();
        if !candidates.is_empty() {
            related_items = candidates;
            break;
        }
    }

    PortalVodDetail {
        id: clean_id,
        title,
        poster_url,
        score: String::new(),
        category_name,
        region,
        year,
        // The shared DTO has no dedicated `status` slot; keep the 备注 row here.
        updated_at: status,
        actors,
        director,
        overview,
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title: if related_items.is_empty() {
            String::new()
        } else {
            "好片推薦".to_string()
        },
        related_items,
    }
}

/// Extract the direct stream URL embedded in a /play/ page.
/// Returns "" when the line is APP-only (`src: ""`).
pub fn parse_kkys20_play_stream_url(html: &str) -> String {
    let raw = Regex::new(r#"(?s)const playSource\s*=\s*\{\s*src:\s*"([^"]*)""#)
        .ok()
        .and_then(|re| re.captures(html))
        .map(|c| kkys20_decode_entities(&c[1]).trim().to_string())
        .unwrap_or_default();
    if raw.is_empty() {
        return String::new();
    }
    kkys20_absolutize_url(&raw)
}

/// Scrape the per-session search token from any listing page.
fn extract_kkys20_search_token(html: &str) -> String {
    Regex::new(r#"name="t"\s+value="([^"]+)""#)
        .ok()
        .and_then(|re| re.captures(html))
        .map(|c| kkys20_decode_entities(&c[1]))
        .unwrap_or_default()
}

fn kkys20_headers(referer: Option<&str>) -> HeaderMap {
    let mut map = HeaderMap::new();
    let default_ref = format!("{}/", KKYS20_BASE);
    map.insert(
        REFERER,
        HeaderValue::from_str(referer.unwrap_or(&default_ref))
            .unwrap_or_else(|_| HeaderValue::from_static("https://www.kkys20.com/")),
    );
    map.insert(
        ACCEPT,
        HeaderValue::from_static(
            "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
        ),
    );
    map.insert(
        ACCEPT_LANGUAGE,
        HeaderValue::from_static("zh-TW,zh;q=0.9,en;q=0.8"),
    );
    map
}

async fn kkys20_fetch_html(path_or_url: &str, referer: Option<&str>) -> Result<String, String> {
    let url = if path_or_url.starts_with("http://") || path_or_url.starts_with("https://") {
        path_or_url.to_string()
    } else if path_or_url.starts_with('/') {
        format!("{}{}", KKYS20_BASE, path_or_url)
    } else {
        format!("{}/{}", KKYS20_BASE, path_or_url)
    };

    let client = http_client()?;
    let res = client
        .get(&url)
        .headers(kkys20_headers(referer))
        .send()
        .await
        .map_err(|e| format!("KKYS20 network error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("KKYS20 HTTP {} for {}", res.status(), url));
    }
    res.text()
        .await
        .map_err(|e| format!("KKYS20 body error: {}", e))
}

#[tauri::command]
pub async fn fetch_kkys20_home() -> Result<Vec<PortalHomeSection>, String> {
    let mut last_err: Option<String> = None;
    match kkys20_fetch_html("/", None).await {
        Ok(html) => {
            let secs = parse_kkys20_home_html(&html);
            if !secs.is_empty() {
                return Ok(secs);
            }
        }
        Err(e) => last_err = Some(e),
    }
    let mut fallback = Vec::new();
    for (title, tid) in [("今日更新", "new"), ("近期熱門電影", "1"), ("近期熱門劇集", "2")] {
        let path = build_kkys20_category_path(tid, 1);
        if let Ok(html) = kkys20_fetch_html(&path, None).await {
            let mut res = parse_kkys20_category_html(&html, 1);
            if !res.items.is_empty() {
                res.items.truncate(18);
                fallback.push(PortalHomeSection {
                    title: title.to_string(),
                    type_id: Some(Value::String(tid.to_string())),
                    items: res.items,
                });
            }
        }
    }
    if !fallback.is_empty() {
        return Ok(fallback);
    }
    Err(last_err.unwrap_or_else(|| "無法取得可可影視首頁內容".to_string()))
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
pub async fn fetch_kkys20_category(
    type_id: String,
    page: Option<u32>,
    vod_class: Option<String>,
    area: Option<String>,
    lang: Option<String>,
    year: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let path = build_kkys20_category_path_with_filters(
        &type_id,
        safe_page,
        vod_class.as_deref().unwrap_or(""),
        area.as_deref().unwrap_or(""),
        lang.as_deref().unwrap_or(""),
        year.as_deref().unwrap_or(""),
        by.as_deref().unwrap_or(""),
    );
    let html = kkys20_fetch_html(&path, None).await?;
    Ok(parse_kkys20_category_html(&html, safe_page))
}

#[tauri::command]
pub async fn search_kkys20(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let trimmed = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if trimmed.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: None,
            filter_groups: Vec::new(),
        });
    }
    // Search requires the per-session `t` token; scrape it from a listing page.
    let token_page = kkys20_fetch_html("/channel/1.html", None).await?;
    let token = extract_kkys20_search_token(&token_page);

    let mut qp = format!("k={}", urlencoding::encode(trimmed));
    if safe_page > 1 {
        qp.push_str(&format!("&page={}", safe_page));
    }
    if !token.is_empty() {
        qp.push_str(&format!("&t={}", urlencoding::encode(&token)));
    }
    let html = kkys20_fetch_html(&format!("/search?{}", qp), None).await?;
    Ok(parse_kkys20_search_html(&html, safe_page))
}

#[tauri::command]
pub async fn fetch_kkys20_detail(id: String) -> Result<PortalVodDetail, String> {
    let vod_id = extract_kkys20_vod_id(&id);
    if vod_id.is_empty() {
        return Err("缺少影片 ID".to_string());
    }
    let html = kkys20_fetch_html(&format!("/detail/{}.html", vod_id), None).await?;
    Ok(parse_kkys20_detail_html(&html, &vod_id))
}

#[tauri::command]
pub async fn resolve_kkys20_play(path: String) -> Result<PortalPlayResult, String> {
    let vod_id = extract_kkys20_vod_id(&path);
    let play_path = normalize_kkys20_play_path(&path, &vod_id);
    if play_path.is_empty() {
        return Err("缺少播放路徑".to_string());
    }
    let referer = if vod_id.is_empty() {
        format!("{}/", KKYS20_BASE)
    } else {
        format!("{}/detail/{}.html", KKYS20_BASE, vod_id)
    };
    let html = kkys20_fetch_html(&format!("/play/{}.html", play_path), Some(&referer)).await?;
    let stream_url = parse_kkys20_play_stream_url(&html);
    let is_hls = {
        let lower = stream_url.to_lowercase();
        let cut = lower.find(['?', '#']).unwrap_or(lower.len());
        lower[..cut].ends_with(".m3u8")
    };
    // An empty stream_url means the line is APP-only; the client auto-advances.
    Ok(PortalPlayResult {
        stream_url,
        referer,
        is_hls,
        lines: Vec::new(),
    })
}

// ---------- GiriGiri愛 (ani.girigirilove.com) Client & Parsers ----------

pub const GIRIGIRI_WEB_BASE: &str = "https://ani.girigirilove.com";
pub const GIRIGIRI_API_BASE: &str = "https://m3u8.girigirilove.com/api.php";
pub const GIRIGIRI_IMG_BASE: &str = "https://jpg.girigirilove.com";

pub fn extract_girigiri_vod_id(input: &str) -> String {
    let clean = input.trim().trim_start_matches("giri_").trim();
    if let Ok(re) = Regex::new(r"/(?:detail|play|video)/(\d+)") {
        if let Some(caps) = re.captures(clean) {
            return caps[1].to_string();
        }
    }
    if let Ok(re) = Regex::new(r"^(\d+)-\d+-\d+$") {
        if let Some(caps) = re.captures(clean) {
            return caps[1].to_string();
        }
    }
    if clean.chars().all(|c| c.is_ascii_digit()) {
        return clean.to_string();
    }
    clean.to_string()
}

pub fn normalize_girigiri_image_url(raw: &str) -> String {
    let s = kkys20_decode_entities(raw.trim());
    if s.is_empty() || s.starts_with("data:") || s.starts_with("javascript:") {
        return String::new();
    }
    if let Ok(re) = Regex::new(r"(?i)^https?://jpg\.girigirilove\.net/") {
        if re.is_match(&s) {
            return re.replace(&s, format!("{}/", GIRIGIRI_IMG_BASE)).into_owned();
        }
    }
    if s.starts_with("https://") || s.starts_with("http://") {
        return s;
    }
    if let Some(rest) = s.strip_prefix("//") {
        return format!("https://{}", rest);
    }
    if s.starts_with('/') {
        return format!("{}{}", GIRIGIRI_IMG_BASE, s);
    }
    let rest = s.strip_prefix("./").unwrap_or(&s);
    format!("{}/{}", GIRIGIRI_IMG_BASE, rest)
}

fn girigiri_category_name(type_id: &str) -> &'static str {
    match type_id.trim() {
        "2" => "日番",
        "3" => "美番",
        "20" => "真人番劇",
        "21" => "劇場版",
        "24" => "BD副音軌",
        "26" => "演唱會及其他",
        _ => "",
    }
}

fn girigiri_format_score(val: &Value) -> String {
    let s = match val {
        Value::String(s) => s.trim().to_string(),
        Value::Number(n) => n.to_string(),
        _ => String::new(),
    };
    if s.is_empty() || s == "0" || s == "0.0" {
        String::new()
    } else {
        s
    }
}

fn girigiri_val_str(val: Option<&Value>) -> String {
    match val {
        Some(Value::String(s)) => s.clone(),
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

fn girigiri_format_unix_date(ts: i64) -> String {
    if ts <= 1_000_000_000 {
        return String::new();
    }
    // Howard Hinnant's civil-from-days algorithm (UTC YYYY-MM-DD).
    let z = ts.div_euclid(86_400) + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp + if mp < 10 { 3 } else { -9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    format!("{:04}-{:02}-{:02}", year, m, d)
}

pub fn map_girigiri_vod_row(row: &Value, fallback_category: &str) -> Option<PortalVodItem> {
    let id = girigiri_val_str(row.get("vod_id")).trim().to_string();
    if id.is_empty() {
        return None;
    }
    let title = kkys20_clean_text(&girigiri_val_str(row.get("vod_name")));
    if title.is_empty() {
        return None;
    }
    let type_id = girigiri_val_str(row.get("type_id"));
    let type_name = kkys20_clean_text(&girigiri_val_str(row.get("type_name")));
    let mapped_cat = girigiri_category_name(&type_id);
    let category_name = if !type_name.is_empty() {
        type_name
    } else if !mapped_cat.is_empty() {
        mapped_cat.to_string()
    } else {
        fallback_category.to_string()
    };

    let pic_raw = {
        let p = girigiri_val_str(row.get("vod_pic"));
        if p.is_empty() {
            girigiri_val_str(row.get("vod_pic_thumb"))
        } else {
            p
        }
    };

    Some(PortalVodItem {
        id: id.clone(),
        key: String::new(),
        title,
        detail_url: format!("{}/detail/{}", GIRIGIRI_WEB_BASE, id),
        poster_url: normalize_girigiri_image_url(&pic_raw),
        score: row.get("vod_score").map(girigiri_format_score).unwrap_or_default(),
        status: kkys20_clean_text(&girigiri_val_str(row.get("vod_remarks"))),
        actors: kkys20_clean_text(&girigiri_val_str(row.get("vod_actor"))),
        director: kkys20_clean_text(&girigiri_val_str(row.get("vod_director"))),
        category_name,
        region: kkys20_clean_text(&girigiri_val_str(row.get("vod_area"))),
        year: kkys20_clean_text(&girigiri_val_str(row.get("vod_year"))),
        lang: kkys20_clean_text(&girigiri_val_str(row.get("vod_lang"))),
        cid: type_id,
        overview: kkys20_clean_text(&girigiri_val_str(row.get("vod_blurb"))),
    })
}

pub fn parse_girigiri_list_payload(
    payload: &Value,
    page: u32,
    limit: u32,
    fallback_category: &str,
) -> PortalPageResult {
    let info = payload.get("info").unwrap_or(&Value::Null);
    let rows = info
        .get("rows")
        .and_then(|r| r.as_array())
        .map(|v| v.as_slice())
        .unwrap_or(&[]);

    let mut items = Vec::new();
    let mut seen = HashSet::new();
    for row in rows {
        if let Some(mapped) = map_girigiri_vod_row(row, fallback_category) {
            if seen.insert(mapped.id.clone()) {
                items.push(mapped);
            }
        }
    }

    let total = info
        .get("total")
        .and_then(|t| t.as_u64().or_else(|| t.as_str().and_then(|s| s.parse().ok())))
        .unwrap_or(0);
    let safe_page = page.max(1);
    let safe_limit = limit.max(1) as u64;
    let total_pages = if total > 0 {
        ((total + safe_limit - 1) / safe_limit).max(1) as u32
    } else if items.len() >= safe_limit as usize {
        safe_page + 1
    } else {
        safe_page
    };

    PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(if total > 0 { total } else { 0 }),
        filter_groups: Vec::new(),
    }
}

pub fn parse_girigiri_play_sources(
    vod_id: &str,
    vod_play_from: &str,
    vod_play_url: &str,
) -> Vec<PortalSourceGroup> {
    let from_parts: Vec<&str> = vod_play_from.split("$$$").collect();
    let url_parts: Vec<&str> = vod_play_url.split("$$$").collect();
    let max_len = from_parts.len().max(url_parts.len());
    let mut groups = Vec::new();

    for g_idx in 0..max_len {
        let raw_name = from_parts.get(g_idx).copied().unwrap_or("").trim();
        let raw_url_list = url_parts.get(g_idx).copied().unwrap_or("").trim();
        if raw_url_list.is_empty() {
            continue;
        }
        let mut episodes = Vec::new();
        for (ep_idx, raw_tok) in raw_url_list.split('#').enumerate() {
            let token = raw_tok.trim();
            if token.is_empty() {
                continue;
            }
            let (label, stream_url) = if let Some(d_idx) = token.find('$') {
                let lbl = kkys20_clean_text(&token[..d_idx]);
                let url = token[d_idx + 1..].trim().to_string();
                (
                    if lbl.is_empty() {
                        format!("第{}集", episodes.len() + 1)
                    } else {
                        lbl
                    },
                    url,
                )
            } else {
                (format!("第{}集", episodes.len() + 1), token.to_string())
            };
            if stream_url.is_empty() {
                continue;
            }
            let play_path = if stream_url.starts_with("http://") || stream_url.starts_with("https://") {
                stream_url
            } else {
                format!("{}-{}-{}", vod_id, g_idx, ep_idx)
            };
            episodes.push(PortalEpisodeLink {
                label,
                play_path,
                sid: (g_idx + 1).to_string(),
                nid: (ep_idx + 1).to_string(),
                update_date: String::new(),
            });
        }

        if !episodes.is_empty() {
            groups.push(PortalSourceGroup {
                name: if raw_name.is_empty() {
                    format!("線路 {}", groups.len() + 1)
                } else {
                    raw_name.to_string()
                },
                video_key: String::new(),
                episodes,
            });
        }
    }

    groups
}

pub fn parse_girigiri_detail_payload(payload: &Value, fallback_id: &str) -> PortalVodDetail {
    let info = payload.get("info").unwrap_or(&Value::Null);
    let raw_id = girigiri_val_str(info.get("vod_id"));
    let id = if raw_id.trim().is_empty() {
        extract_girigiri_vod_id(fallback_id)
    } else {
        raw_id.trim().to_string()
    };
    let type_id = girigiri_val_str(info.get("type_id"));
    let type_name = kkys20_clean_text(&girigiri_val_str(info.get("type_name")));
    let category_name = if !type_name.is_empty() {
        type_name
    } else {
        girigiri_category_name(&type_id).to_string()
    };
    let overview_html = kkys20_clean_text(&girigiri_val_str(info.get("vod_content")));
    let overview_blurb = kkys20_clean_text(&girigiri_val_str(info.get("vod_blurb")));
    let remarks = kkys20_clean_text(&girigiri_val_str(info.get("vod_remarks")));
    let updated_at = if !remarks.is_empty() {
        remarks
    } else {
        info.get("vod_time")
            .and_then(|v| v.as_i64().or_else(|| v.as_str().and_then(|s| s.parse().ok())))
            .map(girigiri_format_unix_date)
            .unwrap_or_default()
    };
    let pic_raw = {
        let p = girigiri_val_str(info.get("vod_pic"));
        if p.is_empty() {
            girigiri_val_str(info.get("vod_pic_thumb"))
        } else {
            p
        }
    };
    let play_from = girigiri_val_str(info.get("vod_play_from"));
    let play_url = girigiri_val_str(info.get("vod_play_url"));
    let source_groups = parse_girigiri_play_sources(&id, &play_from, &play_url);

    PortalVodDetail {
        id,
        title: kkys20_clean_text(&girigiri_val_str(info.get("vod_name"))),
        poster_url: normalize_girigiri_image_url(&pic_raw),
        score: info.get("vod_score").map(girigiri_format_score).unwrap_or_default(),
        category_name,
        region: kkys20_clean_text(&girigiri_val_str(info.get("vod_area"))),
        year: kkys20_clean_text(&girigiri_val_str(info.get("vod_year"))),
        updated_at,
        actors: kkys20_clean_text(&girigiri_val_str(info.get("vod_actor"))),
        director: kkys20_clean_text(&girigiri_val_str(info.get("vod_director"))),
        overview: if !overview_html.is_empty() {
            overview_html
        } else {
            overview_blurb
        },
        lang: kkys20_clean_text(&girigiri_val_str(info.get("vod_lang"))),
        cid: type_id,
        source_groups,
        related_title: String::new(),
        related_items: Vec::new(),
    }
}

fn girigiri_default_filter_groups() -> Vec<PortalFilterGroup> {
    let to_opts = |items: &[&str]| -> Vec<PortalFilterOption> {
        let mut out = vec![PortalFilterOption {
            label: "全部".to_string(),
            value: String::new(),
        }];
        for item in items {
            out.push(PortalFilterOption {
                label: (*item).to_string(),
                value: (*item).to_string(),
            });
        }
        out
    };
    vec![
        PortalFilterGroup {
            title: "類型".to_string(),
            key: "class".to_string(),
            options: to_opts(&[
                "喜剧", "爱情", "恐怖", "动作", "科幻", "剧情", "战争", "奇幻", "冒险", "悬疑",
                "校园", "后宫", "热血", "运动", "职场", "百合", "乙女", "机甲", "日常",
                "魔法少女", "异世界", "爱抖露", "音乐", "萌",
            ]),
        },
        PortalFilterGroup {
            title: "季度".to_string(),
            key: "area".to_string(),
            options: to_opts(&["十月", "一月", "七月", "四月"]),
        },
        PortalFilterGroup {
            title: "年份".to_string(),
            key: "year".to_string(),
            options: to_opts(&[
                "2026", "2025", "2024", "2023", "2022", "2021", "2020", "2019", "2018", "2017",
                "2016", "2015", "2014", "2013", "2012", "2011", "2010", "2009", "2008", "2007",
                "2006", "2005", "2004", "2003", "2002", "2001", "2000至90年代",
            ]),
        },
        PortalFilterGroup {
            title: "版本".to_string(),
            key: "version".to_string(),
            options: to_opts(&["TV番", "泡面番", "OVA"]),
        },
        PortalFilterGroup {
            title: "改編".to_string(),
            key: "state".to_string(),
            options: to_opts(&["小说改", "漫画改", "游戏改", "原创"]),
        },
        PortalFilterGroup {
            title: "語言".to_string(),
            key: "lang".to_string(),
            options: to_opts(&["日语", "国语"]),
        },
    ]
}

fn girigiri_headers() -> HeaderMap {
    let mut headers = HeaderMap::new();
    headers.insert(ACCEPT, HeaderValue::from_static("application/json, text/plain, */*"));
    headers.insert(ACCEPT_LANGUAGE, HeaderValue::from_static("zh-CN,zh;q=0.9,en;q=0.8"));
    headers.insert(
        REFERER,
        HeaderValue::from_static("https://ani.girigirilove.com/"),
    );
    headers.insert(
        ORIGIN,
        HeaderValue::from_static("https://ani.girigirilove.com"),
    );
    headers
}

async fn girigiri_fetch_json(path: &str) -> Result<Value, String> {
    let url = if path.starts_with('/') {
        format!("{}{}", GIRIGIRI_API_BASE, path)
    } else {
        format!("{}/{}", GIRIGIRI_API_BASE, path)
    };
    let res = http_client()?
        .get(&url)
        .headers(girigiri_headers())
        .send()
        .await
        .map_err(|e| format!("GiriGiri network error: {}", e))?;
    if !res.status().is_success() {
        return Err(format!("GiriGiri HTTP {} for {}", res.status(), url));
    }
    let val: Value = res
        .json()
        .await
        .map_err(|e| format!("GiriGiri JSON error: {}", e))?;
    let code = val
        .get("code")
        .and_then(|c| c.as_i64().or_else(|| c.as_str().and_then(|s| s.parse().ok())))
        .unwrap_or(0);
    if code != 1 && code != 200 {
        let msg = girigiri_val_str(val.get("msg"));
        return Err(if msg.is_empty() {
            format!("GiriGiri API error: {}", code)
        } else {
            msg
        });
    }
    Ok(val)
}

async fn girigiri_fetch_filter_groups() -> Vec<PortalFilterGroup> {
    static FILTER_CACHE: OnceLock<Mutex<Option<Vec<PortalFilterGroup>>>> = OnceLock::new();
    let cache = FILTER_CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(guard) = cache.lock() {
        if let Some(groups) = guard.as_ref() {
            return groups.clone();
        }
    }

    let (class_res, area_res, year_res, tag_res) = tokio::join!(
        girigiri_fetch_json("/Vod/get_class?type_id_1=0"),
        girigiri_fetch_json("/Vod/get_area?type_id_1=0"),
        girigiri_fetch_json("/Vod/get_year?type_id_1=0"),
        girigiri_fetch_json("/Vod/getAllTagOption")
    );

    let extract_rows = |res: Result<Value, String>, key: &str, reverse: bool| -> Vec<String> {
        let Ok(val) = res else {
            return Vec::new();
        };
        let arr = val
            .get("info")
            .and_then(|i| i.get(key))
            .and_then(|a| a.as_array())
            .cloned()
            .unwrap_or_default();
        let mut out: Vec<String> = arr
            .iter()
            .filter_map(|v| v.as_str().map(|s| s.trim().to_string()))
            .filter(|s| !s.is_empty())
            .collect();
        if reverse {
            out.reverse();
        }
        out
    };

    let defaults = girigiri_default_filter_groups();
    let make_group = |title: &str, key: &str, values: Vec<String>, fallback_idx: usize| -> PortalFilterGroup {
        if values.is_empty() {
            return defaults[fallback_idx].clone();
        }
        let mut options = vec![PortalFilterOption {
            label: "全部".to_string(),
            value: String::new(),
        }];
        for v in values {
            options.push(PortalFilterOption {
                label: v.clone(),
                value: v,
            });
        }
        PortalFilterGroup {
            title: title.to_string(),
            key: key.to_string(),
            options,
        }
    };

    let groups = vec![
        make_group("類型", "class", extract_rows(class_res, "rows", false), 0),
        make_group("季度", "area", extract_rows(area_res, "rows", false), 1),
        make_group("年份", "year", extract_rows(year_res, "rows", true), 2),
        make_group("版本", "version", extract_rows(tag_res.as_ref().map(|v| v.clone()).map_err(|e| e.clone()), "vod_version", false), 3),
        make_group("改編", "state", extract_rows(tag_res.as_ref().map(|v| v.clone()).map_err(|e| e.clone()), "vod_state", false), 4),
        make_group("語言", "lang", extract_rows(tag_res, "vod_lang", false), 5),
    ];

    if let Ok(mut guard) = cache.lock() {
        *guard = Some(groups.clone());
    }
    groups
}

#[tauri::command]
pub async fn fetch_girigiri_home() -> Result<Vec<PortalHomeSection>, String> {
    let (r_jp, r_hot, r_mov, r_us, r_live) = tokio::join!(
        girigiri_fetch_json("/Vod/get_list?type_id=2&offset=0&limit=12"),
        girigiri_fetch_json("/Vod/get_list?type_id=2&offset=0&limit=12&orderby=hits"),
        girigiri_fetch_json("/Vod/get_list?type_id=21&offset=0&limit=12"),
        girigiri_fetch_json("/Vod/get_list?type_id=3&offset=0&limit=12"),
        girigiri_fetch_json("/Vod/get_list?type_id=20&offset=0&limit=12"),
    );

    let specs = [
        ("日番更新", "2", r_jp),
        ("熱門日番", "2", r_hot),
        ("劇場版", "21", r_mov),
        ("美番精選", "3", r_us),
        ("真人番劇", "20", r_live),
    ];

    let mut sections = Vec::new();
    let mut first_err: Option<String> = None;
    for (title, type_id, res) in specs {
        match res {
            Ok(payload) => {
                let items = parse_girigiri_list_payload(&payload, 1, 12, girigiri_category_name(type_id)).items;
                if !items.is_empty() {
                    sections.push(PortalHomeSection {
                        title: title.to_string(),
                        type_id: Some(Value::String(type_id.to_string())),
                        items,
                    });
                }
            }
            Err(e) => {
                if first_err.is_none() {
                    first_err = Some(e);
                }
            }
        }
    }
    if sections.is_empty() {
        if let Ok(payload) = girigiri_fetch_json("/Vod/get_list?offset=0&limit=24").await {
            let items = parse_girigiri_list_payload(&payload, 1, 24, "日番").items;
            if !items.is_empty() {
                sections.push(PortalHomeSection {
                    title: "精選動畫".to_string(),
                    type_id: Some(Value::String("2".to_string())),
                    items,
                });
            }
        }
    }
    if sections.is_empty() {
        if let Some(err) = first_err {
            return Err(err);
        }
    }
    Ok(sections)
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
pub async fn fetch_girigiri_category(
    type_id: String,
    page: Option<u32>,
    vod_class: Option<String>,
    area: Option<String>,
    year: Option<String>,
    lang: Option<String>,
    version: Option<String>,
    state: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let eff_type = if type_id.trim().is_empty() || type_id.trim() == "home" {
        "2"
    } else {
        type_id.trim()
    };
    let safe_page = page.unwrap_or(1).max(1);
    let limit = 24u32;
    let offset = (safe_page - 1) * limit;
    let mut qp = format!("type_id={}&offset={}&limit={}", urlencoding::encode(eff_type), offset, limit);
    for (k, v) in [
        ("orderby", by),
        ("vod_class", vod_class),
        ("vod_area", area),
        ("vod_year", year),
        ("vod_lang", lang),
        ("vod_version", version),
        ("vod_state", state),
    ] {
        if let Some(val) = v {
            let t = val.trim();
            if !t.is_empty() {
                qp.push_str(&format!("&{}={}", k, urlencoding::encode(t)));
            }
        }
    }

    let list_path = format!("/Vod/get_list?{}", qp);
    let (list_res, filter_groups) = tokio::join!(
        girigiri_fetch_json(&list_path),
        girigiri_fetch_filter_groups(),
    );
    let payload = list_res?;
    let mut result = parse_girigiri_list_payload(&payload, safe_page, limit, girigiri_category_name(eff_type));
    result.filter_groups = filter_groups;
    Ok(result)
}

#[tauri::command]
pub async fn search_girigiri(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let q = query.trim();
    let safe_page = page.unwrap_or(1).max(1);
    if q.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: safe_page,
            total_pages: 1,
            total_count: Some(0),
            filter_groups: Vec::new(),
        });
    }
    let limit = 24u32;
    let offset = (safe_page - 1) * limit;
    let payload = girigiri_fetch_json(&format!(
        "/Vod/get_list?vod_name={}&offset={}&limit={}",
        urlencoding::encode(q),
        offset,
        limit
    ))
    .await?;
    Ok(parse_girigiri_list_payload(&payload, safe_page, limit, ""))
}

#[tauri::command]
pub async fn fetch_girigiri_detail(id: String) -> Result<PortalVodDetail, String> {
    let vod_id = extract_girigiri_vod_id(&id);
    if vod_id.is_empty() {
        return Err("缺少影片 ID".to_string());
    }
    let payload = girigiri_fetch_json(&format!(
        "/Vod/get_detail?vod_id={}",
        urlencoding::encode(&vod_id)
    ))
    .await?;
    let mut detail = parse_girigiri_detail_payload(&payload, &vod_id);
    let raw_type_id = payload
        .get("info")
        .and_then(|v| v.get("type_id"))
        .and_then(|v| {
            v.as_str()
                .map(|s| s.trim().to_string())
                .or_else(|| v.as_i64().map(|n| n.to_string()))
        })
        .filter(|s| !s.is_empty() && s != "0")
        .unwrap_or_else(|| "2".to_string());
    if let Ok(rel_payload) = girigiri_fetch_json(&format!(
        "/Vod/get_list?type_id={}&offset=0&limit=13&orderby=hits",
        urlencoding::encode(&raw_type_id)
    ))
    .await
    {
        let fallback_cat = if detail.category_name.is_empty() {
            girigiri_category_name(&raw_type_id)
        } else {
            detail.category_name.as_str()
        };
        let related: Vec<PortalVodItem> = parse_girigiri_list_payload(&rel_payload, 1, 13, fallback_cat)
            .items
            .into_iter()
            .filter(|it| it.id != vod_id)
            .take(12)
            .collect();
        if !related.is_empty() {
            detail.related_title = "相關推薦".to_string();
            detail.related_items = related;
        }
    }
    Ok(detail)
}

#[tauri::command]
pub async fn resolve_girigiri_play(path: String) -> Result<PortalPlayResult, String> {
    let raw = path.trim();
    if raw.is_empty() {
        return Err("缺少播放路徑".to_string());
    }
    let stream_url = if raw.starts_with("http://") || raw.starts_with("https://") {
        raw.to_string()
    } else {
        let parts: Vec<&str> = raw.split('-').collect();
        let vod_id = extract_girigiri_vod_id(parts.first().copied().unwrap_or(raw));
        let group_idx = parts.get(1).and_then(|s| s.parse::<usize>().ok()).unwrap_or(0);
        let ep_idx = parts.get(2).and_then(|s| s.parse::<usize>().ok()).unwrap_or(0);
        let detail = fetch_girigiri_detail(vod_id).await?;
        detail
            .source_groups
            .get(group_idx)
            .and_then(|g| g.episodes.get(ep_idx))
            .or_else(|| detail.source_groups.first().and_then(|g| g.episodes.first()))
            .map(|e| e.play_path.clone())
            .unwrap_or_default()
    };
    if stream_url.is_empty() {
        return Err("無法解析 GiriGiri愛 串流位址".to_string());
    }
    let is_hls = {
        let lower = stream_url.to_lowercase();
        let cut = lower.find(['?', '#']).unwrap_or(lower.len());
        lower[..cut].ends_with(".m3u8")
    };
    Ok(PortalPlayResult {
        stream_url,
        referer: format!("{}/", GIRIGIRI_WEB_BASE),
        is_hls,
        lines: Vec::new(),
    })
}

pub const BGM_API_BASE: &str = "https://api.bgm.tv";
pub const KAZUMI_USER_AGENT: &str = "Predidit/Kazumi (https://github.com/Predidit/Kazumi)";
pub const XIFAN_API_BASE: &str = "https://api.xifanacg.com";
pub const XIFAN_WEB_BASE: &str = "https://next.xifanacg.com";
pub const XIFAN_ANON_KEY: &str = "sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA";
pub const MOONCI_WEB_BASE: &str = "https://www.moonci.com";

fn bgm_headers() -> HeaderMap {
    let mut headers = HeaderMap::new();
    headers.insert(USER_AGENT, HeaderValue::from_static(KAZUMI_USER_AGENT));
    headers.insert(ACCEPT, HeaderValue::from_static("application/json"));
    headers
}

fn xifan_headers() -> HeaderMap {
    let mut headers = HeaderMap::new();
    headers.insert("apikey", HeaderValue::from_static(XIFAN_ANON_KEY));
    headers.insert(
        AUTHORIZATION,
        HeaderValue::from_static("Bearer sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA"),
    );
    headers.insert(CONTENT_TYPE, HeaderValue::from_static("application/json"));
    headers.insert(ACCEPT, HeaderValue::from_static("application/json"));
    headers.insert(REFERER, HeaderValue::from_static("https://next.xifanacg.com/"));
    headers.insert(ORIGIN, HeaderValue::from_static("https://next.xifanacg.com"));
    headers
}

fn kazumi_upgrade_poster(raw: &str) -> String {
    let v = raw.trim();
    if v.is_empty() {
        return String::new();
    }
    if v.starts_with("//") {
        return format!("https:{}", v);
    }
    if let Some(rest) = v.strip_prefix("http://lain.bgm.tv/") {
        return format!("https://lain.bgm.tv/{}", rest);
    }
    v.to_string()
}

fn kazumi_weekday_utc8() -> i64 {
    use std::time::{SystemTime, UNIX_EPOCH};
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    // 1970-01-01 was Thursday (4); +8h UTC+8 offset.
    let days = (secs + 8 * 3600).div_euclid(86_400);
    ((days + 3).rem_euclid(7)) + 1
}

pub fn map_bgm_subject_item(item: &Value) -> PortalVodItem {
    let id = girigiri_val_str(item.get("id"));
    let name_cn = girigiri_val_str(item.get("name_cn"));
    let name_raw = girigiri_val_str(item.get("name"));
    let title = if !name_cn.is_empty() { name_cn } else { name_raw.clone() };
    let images = item.get("images").unwrap_or(&Value::Null);
    let poster_raw = ["large", "common", "medium", "small"]
        .iter()
        .map(|k| girigiri_val_str(images.get(k)))
        .find(|s| !s.is_empty())
        .unwrap_or_default();
    let score_num = item
        .get("rating")
        .and_then(|r| r.get("score"))
        .or_else(|| item.get("score"))
        .and_then(|v| v.as_f64())
        .unwrap_or(0.0);
    let air_date = {
        let d = girigiri_val_str(item.get("date"));
        if !d.is_empty() {
            d
        } else {
            girigiri_val_str(item.get("air_date"))
        }
    };
    let year = if air_date.len() >= 4 && air_date.chars().take(4).all(|c| c.is_ascii_digit()) {
        air_date[..4].to_string()
    } else {
        String::new()
    };
    let eps = item
        .get("eps")
        .or_else(|| item.get("total_episodes"))
        .and_then(|v| v.as_i64())
        .unwrap_or(0);
    let status = if eps > 0 {
        format!("全{}話", eps)
    } else {
        air_date
    };
    let platform = girigiri_val_str(item.get("platform"));
    PortalVodItem {
        id: id.clone(),
        key: String::new(),
        title,
        detail_url: format!("https://bgm.tv/subject/{}", id),
        poster_url: kazumi_upgrade_poster(&poster_raw),
        score: if score_num > 0.0 {
            format!("{:.1}", score_num)
        } else {
            String::new()
        },
        status,
        actors: String::new(),
        director: String::new(),
        category_name: if platform.is_empty() {
            "動畫".to_string()
        } else {
            platform
        },
        region: "日本".to_string(),
        year,
        lang: String::new(),
        cid: String::new(),
        overview: kkys20_clean_text(&girigiri_val_str(item.get("summary"))),
    }
}

fn kazumi_filter_groups() -> Vec<PortalFilterGroup> {
    let tags = [
        "奇幻", "科幻", "恋爱", "喜剧", "动作", "日常", "校园", "悬疑", "热血", "冒险",
        "治愈", "异世界", "漫画改", "小说改", "原创", "音乐", "运动", "百合",
    ];
    let mut tag_opts = vec![PortalFilterOption {
        label: "全部".to_string(),
        value: String::new(),
    }];
    for t in tags {
        tag_opts.push(PortalFilterOption {
            label: t.to_string(),
            value: t.to_string(),
        });
    }
    let mut year_opts = vec![PortalFilterOption {
        label: "全部".to_string(),
        value: String::new(),
    }];
    for y in (2010..=2026).rev() {
        year_opts.push(PortalFilterOption {
            label: y.to_string(),
            value: y.to_string(),
        });
    }
    vec![
        PortalFilterGroup {
            title: "類型".to_string(),
            key: "tag".to_string(),
            options: tag_opts,
        },
        PortalFilterGroup {
            title: "年份".to_string(),
            key: "year".to_string(),
            options: year_opts,
        },
    ]
}

fn bgm_cooldown_until() -> &'static Mutex<Option<std::time::Instant>> {
    static CD: OnceLock<Mutex<Option<std::time::Instant>>> = OnceLock::new();
    CD.get_or_init(|| Mutex::new(None))
}

fn is_bgm_in_cooldown() -> bool {
    bgm_cooldown_until()
        .lock()
        .ok()
        .and_then(|g| *g)
        .map(|until| until > std::time::Instant::now())
        .unwrap_or(false)
}

fn mark_bgm_unavailable() {
    if let Ok(mut g) = bgm_cooldown_until().lock() {
        *g = Some(std::time::Instant::now() + std::time::Duration::from_secs(60));
    }
}

async fn bgm_get_json(path: &str) -> Result<Value, String> {
    if is_bgm_in_cooldown() {
        return Err("Bangumi temporarily unavailable".to_string());
    }
    let client = http_client()?;
    let url = format!("{}{}", BGM_API_BASE, path);
    let res = client
        .get(&url)
        .headers(bgm_headers())
        .timeout(std::time::Duration::from_secs(5))
        .send()
        .await
        .map_err(|e| {
            mark_bgm_unavailable();
            format!("Bangumi network error: {}", e)
        })?;
    if !res.status().is_success() {
        if res.status().as_u16() >= 500 {
            mark_bgm_unavailable();
        }
        return Err(format!("Bangumi HTTP {}", res.status()));
    }
    let text = res.text().await.map_err(|e| {
        mark_bgm_unavailable();
        format!("Bangumi read error: {}", e)
    })?;
    let trimmed = text.trim_start();
    if !trimmed.starts_with('{') && !trimmed.starts_with('[') {
        mark_bgm_unavailable();
        return Err("Bangumi returned non-JSON response".to_string());
    }
    serde_json::from_str::<Value>(trimmed).map_err(|e| {
        mark_bgm_unavailable();
        format!("Bangumi JSON error: {}", e)
    })
}

async fn bgm_search_subjects(
    keyword: &str,
    sort: &str,
    category_tag: &str,
    tag: &str,
    year: &str,
    page: u32,
    limit: u32,
) -> Result<PortalPageResult, String> {
    if is_bgm_in_cooldown() {
        return Err("Bangumi temporarily unavailable".to_string());
    }
    let safe_page = page.max(1);
    let offset = (safe_page - 1) * limit;
    let mut tags = Vec::new();
    if !category_tag.trim().is_empty() {
        tags.push(category_tag.trim().to_string());
    }
    if !tag.trim().is_empty() && tag.trim() != category_tag.trim() {
        tags.push(tag.trim().to_string());
    }
    let mut filter = serde_json::json!({ "type": [2] });
    if !tags.is_empty() {
        filter["tag"] = Value::from(tags);
    }
    let y_trimmed = year.trim();
    if y_trimmed.len() == 4 && y_trimmed.chars().all(|c| c.is_ascii_digit()) {
        if let Ok(y) = y_trimmed.parse::<i32>() {
            filter["air_date"] = serde_json::json!([
                format!(">={}-01-01", y),
                format!("<{}-01-01", y + 1),
            ]);
        }
    }
    let body = serde_json::json!({
        "keyword": keyword.trim(),
        "sort": if sort.trim().is_empty() { "heat" } else { sort.trim() },
        "filter": filter,
    });
    let client = http_client()?;
    let res = client
        .post(format!("{}/v0/search/subjects?limit={}&offset={}", BGM_API_BASE, limit, offset))
        .headers(bgm_headers())
        .json(&body)
        .timeout(std::time::Duration::from_secs(5))
        .send()
        .await
        .map_err(|e| {
            mark_bgm_unavailable();
            format!("Bangumi search error: {}", e)
        })?;
    if !res.status().is_success() {
        if res.status().as_u16() >= 500 {
            mark_bgm_unavailable();
        }
        return Err(format!("Bangumi search HTTP {}", res.status()));
    }
    let text = res.text().await.map_err(|e| {
        mark_bgm_unavailable();
        format!("Bangumi read error: {}", e)
    })?;
    let trimmed = text.trim_start();
    if !trimmed.starts_with('{') {
        mark_bgm_unavailable();
        return Err("Bangumi search returned non-JSON response".to_string());
    }
    let val: Value = serde_json::from_str(trimmed).map_err(|e| {
        mark_bgm_unavailable();
        format!("Bangumi JSON error: {}", e)
    })?;
    let list = val.get("data").and_then(|v| v.as_array()).cloned().unwrap_or_default();
    let items: Vec<PortalVodItem> = list
        .iter()
        .map(map_bgm_subject_item)
        .filter(|i| !i.id.is_empty() && !i.title.is_empty())
        .collect();
    let total_count = val
        .get("total")
        .and_then(|v| v.as_u64())
        .unwrap_or(items.len() as u64);
    let total_pages = (((total_count + u64::from(limit) - 1) / u64::from(limit)).max(1)) as u32;
    Ok(PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(total_count),
        filter_groups: Vec::new(),
    })
}

fn kazumi_norm_title(raw: &str) -> String {
    raw.to_lowercase()
        .chars()
        .filter(|c| c.is_alphanumeric() || ('\u{4e00}'..='\u{9fff}').contains(c) || ('\u{3040}'..='\u{30ff}').contains(c))
        .collect()
}

fn kazumi_title_variants(subject: &Value) -> Vec<String> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    let strip_re = Regex::new(r"(?i)(?:第[一二三四五六七八九十\d]+[季部期篇]|Season\s*\d+|Part\s*\d+)").ok();
    for key in ["name_cn", "name"] {
        let val = girigiri_val_str(subject.get(key));
        let clean = val.trim().to_string();
        if !clean.is_empty() && seen.insert(clean.clone()) {
            out.push(clean.clone());
        }
        if let Some(re) = &strip_re {
            let stripped = re.replace_all(&clean, "").trim().to_string();
            if stripped.chars().count() >= 2 && seen.insert(stripped.clone()) {
                out.push(stripped);
            }
        }
    }
    out
}

fn kazumi_score_title(cand: &str, targets: &[String]) -> i32 {
    let cand_norm = kazumi_norm_title(cand);
    if cand_norm.is_empty() {
        return -1;
    }
    let mut best = 0;
    for (idx, t) in targets.iter().enumerate() {
        let t_norm = kazumi_norm_title(t);
        if t_norm.is_empty() {
            continue;
        }
        let bonus = if idx == 0 { 10 } else { 0 };
        if cand_norm == t_norm {
            best = best.max(1000 + bonus);
        } else if cand_norm.contains(&t_norm) || t_norm.contains(&cand_norm) {
            let diff = (cand_norm.chars().count() as i32 - t_norm.chars().count() as i32).abs();
            best = best.max(700 + bonus - (diff * 5).min(200));
        } else {
            let t_chars: HashSet<char> = t_norm.chars().collect();
            let overlap = t_chars.iter().filter(|ch| cand_norm.contains(**ch)).count();
            let ratio = (overlap as f64) / (t_norm.chars().count().max(1) as f64);
            if ratio >= 0.45 {
                best = best.max(((ratio * 400.0).round() as i32) + bonus);
            }
        }
    }
    best
}

const XIFAN_API_BASES: [&str; 4] = [
    "https://api.xifanacg.com",
    "https://supa.xifanacg.com",
    "https://api2.xifandm.net",
    "https://rzmsnqblptbceicadbyd.galentwww.cn",
];

fn xifan_play_cache() -> &'static Mutex<HashMap<String, (PortalPlayResult, std::time::Instant)>> {
    static CACHE: OnceLock<Mutex<HashMap<String, (PortalPlayResult, std::time::Instant)>>> =
        OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn xifan_base_cooldowns() -> &'static Mutex<HashMap<&'static str, std::time::Instant>> {
    static COOLDOWNS: OnceLock<Mutex<HashMap<&'static str, std::time::Instant>>> =
        OnceLock::new();
    COOLDOWNS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn ordered_xifan_bases() -> Vec<&'static str> {
    let now = std::time::Instant::now();
    let guard = xifan_base_cooldowns().lock().ok();
    let mut ready = Vec::new();
    let mut cooling = Vec::new();
    for &base in &XIFAN_API_BASES {
        let is_cooling = guard
            .as_ref()
            .and_then(|m| m.get(base))
            .map(|&until| until > now)
            .unwrap_or(false);
        if is_cooling {
            cooling.push(base);
        } else {
            ready.push(base);
        }
    }
    ready.extend(cooling);
    ready
}

async fn xifan_rpc_post(fn_name: &str, body: Value) -> Result<Value, String> {
    let client = http_client()?;
    let mut last_err = String::from("Xifan RPC failed");
    for base in ordered_xifan_bases() {
        let res = match client
            .post(format!("{}/rest/v1/rpc/{}", base, fn_name))
            .headers(xifan_headers())
            .json(&body)
            .send()
            .await
        {
            Ok(r) => r,
            Err(e) => {
                last_err = format!("Xifan RPC error: {}", e);
                continue;
            }
        };
        if res.status().as_u16() == 429 {
            if let Ok(mut m) = xifan_base_cooldowns().lock() {
                m.insert(
                    base,
                    std::time::Instant::now() + std::time::Duration::from_secs(60),
                );
            }
            last_err = "Xifan RPC HTTP 429".to_string();
            continue;
        }
        if !res.status().is_success() {
            last_err = format!("Xifan RPC HTTP {}", res.status());
            continue;
        }
        return res
            .json::<Value>()
            .await
            .map_err(|e| format!("Xifan JSON error: {}", e));
    }
    Err(last_err)
}

async fn xifan_issue_playback(episode_id: i64, source_id: i64) -> Result<PortalPlayResult, String> {
    let cache_key = format!("{}:{}", episode_id, source_id);
    if let Ok(guard) = xifan_play_cache().lock() {
        if let Some((res, exp)) = guard.get(&cache_key) {
            if *exp > std::time::Instant::now() {
                return Ok(res.clone());
            }
        }
    }

    let client = http_client()?;
    let mut saw_rate_limit = false;
    let mut max_retry_sec: u64 = 60;
    let mut last_err = String::from("Xifan playback failed");

    for base in ordered_xifan_bases() {
        let res = match client
            .post(format!("{}/functions/v1/issue-web-playback", base))
            .headers(xifan_headers())
            .json(&serde_json::json!({
                "action": "fallback",
                "episode_id": episode_id,
                "source_id": source_id,
            }))
            .send()
            .await
        {
            Ok(r) => r,
            Err(e) => {
                last_err = format!("Xifan playback error: {}", e);
                continue;
            }
        };

        if res.status().as_u16() == 429 {
            saw_rate_limit = true;
            let retry_sec = res
                .json::<Value>()
                .await
                .ok()
                .and_then(|v| v.get("retry_after").and_then(|r| r.as_u64()))
                .unwrap_or(60)
                .clamp(15, 180);
            max_retry_sec = max_retry_sec.max(retry_sec);
            if let Ok(mut m) = xifan_base_cooldowns().lock() {
                m.insert(
                    base,
                    std::time::Instant::now() + std::time::Duration::from_secs(retry_sec),
                );
            }
            continue;
        }

        if !res.status().is_success() {
            last_err = format!("Xifan playback HTTP {}", res.status());
            continue;
        }
        let val: Value = match res.json().await {
            Ok(v) => v,
            Err(e) => {
                last_err = format!("Xifan JSON error: {}", e);
                continue;
            }
        };
        let stream_url = girigiri_val_str(val.get("url"));
        if stream_url.is_empty() {
            last_err = "未取得稀飯動漫播放地址".to_string();
            continue;
        }
        let is_hls = {
            let lower = stream_url.to_lowercase();
            let cut = lower.find(['?', '#']).unwrap_or(lower.len());
            lower[..cut].ends_with(".m3u8")
        };
        let referer = if stream_url.contains("moedot.net") {
            String::new()
        } else {
            format!("{}/", XIFAN_WEB_BASE)
        };
        let lines = val
            .get("candidates")
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|c| {
                        let cu = girigiri_val_str(c.get("url"));
                        if cu.is_empty() {
                            return None;
                        }
                        Some(PortalPlayLineOption {
                            site: {
                                let s = girigiri_val_str(c.get("source_code"));
                                if s.is_empty() { "xifan".to_string() } else { s }
                            },
                            label: {
                                let l = girigiri_val_str(c.get("source_name"));
                                if l.is_empty() { "稀飯路線".to_string() } else { l }
                            },
                            play_path: cu,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        let out = PortalPlayResult {
            stream_url,
            referer,
            is_hls,
            lines,
        };
        if let Ok(mut guard) = xifan_play_cache().lock() {
            guard.insert(
                cache_key,
                (
                    out.clone(),
                    std::time::Instant::now() + std::time::Duration::from_secs(600),
                ),
            );
        }
        return Ok(out);
    }

    if saw_rate_limit {
        let wait_min = (max_retry_sec + 59) / 60;
        return Err(format!(
            "稀飯動漫暫時限流（請約 {} 分鐘後再試，或改用 Kazumi / GiriGiri愛）",
            wait_min.max(1)
        ));
    }
    Err(last_err)
}

async fn kazumi_query_girigiri(targets: &[String]) -> Vec<PortalSourceGroup> {
    let kws: Vec<&String> = targets.iter().take(2).collect();
    if kws.is_empty() {
        return Vec::new();
    }
    let search_fut_0 = async {
        girigiri_fetch_json(&format!(
            "/Vod/get_list?vod_name={}&limit=8&offset=0",
            urlencoding::encode(kws[0])
        ))
        .await
    };
    let search_fut_1 = async {
        if let Some(kw1) = kws.get(1) {
            girigiri_fetch_json(&format!(
                "/Vod/get_list?vod_name={}&limit=8&offset=0",
                urlencoding::encode(kw1)
            ))
            .await
        } else {
            Err("no second keyword".to_string())
        }
    };
    let (res0, res1) = tokio::join!(search_fut_0, search_fut_1);
    let mut best_id = String::new();
    let mut best_score = 0;
    for res in [res0, res1] {
        let Ok(list_val) = res else { continue };
        let rows = list_val
            .get("info")
            .and_then(|i| i.get("rows"))
            .and_then(|r| r.as_array())
            .cloned()
            .unwrap_or_default();
        for row in &rows {
            let name = girigiri_val_str(row.get("vod_name"));
            let vid = girigiri_val_str(row.get("vod_id"));
            let s = kazumi_score_title(&name, targets);
            if s > best_score && !vid.is_empty() {
                best_score = s;
                best_id = vid;
            }
        }
    }
    if best_score < 220 || best_id.is_empty() {
        return Vec::new();
    }
    let Ok(detail_val) = girigiri_fetch_json(&format!(
        "/Vod/get_detail?vod_id={}",
        urlencoding::encode(&best_id)
    ))
    .await
    else {
        return Vec::new();
    };
    let parsed = parse_girigiri_detail_payload(&detail_val, &best_id);
    parsed
        .source_groups
        .into_iter()
        .filter_map(|mut g| {
            g.episodes
                .retain(|ep| ep.play_path.starts_with("http://") || ep.play_path.starts_with("https://"));
            if g.episodes.is_empty() {
                None
            } else {
                g.name = format!("[GiriGiri] {}", g.name);
                Some(g)
            }
        })
        .collect()
}

fn xifan_source_rank(src: &Value) -> u8 {
    let code = girigiri_val_str(src.get("code")).to_lowercase();
    let name = girigiri_val_str(src.get("name"));
    if code == "al"
        || code == "xfy2"
        || name.contains("主线-2")
        || name.contains("旧番主线")
    {
        return 0;
    }
    if code == "cs" || name.contains("备用") {
        return 1;
    }
    if code == "xfxf1" || name.contains("新番主线-1") {
        return 3;
    }
    2
}

fn sort_xifan_sources(mut sources: Vec<Value>) -> Vec<Value> {
    sources.sort_by_key(xifan_source_rank);
    sources
}

async fn kazumi_query_xifan(targets: &[String]) -> Vec<PortalSourceGroup> {
    let kws: Vec<&String> = targets.iter().take(2).collect();
    if kws.is_empty() {
        return Vec::new();
    }
    let f0 = xifan_rpc_post(
        "search_animes",
        serde_json::json!({
            "search_term": kws[0],
            "page_number": 1,
            "items_per_page": 8,
            "sort_by": "view_count",
            "sort_order": "desc",
        }),
    );
    let f1 = async {
        if let Some(kw1) = kws.get(1) {
            xifan_rpc_post(
                "search_animes",
                serde_json::json!({
                    "search_term": kw1,
                    "page_number": 1,
                    "items_per_page": 8,
                    "sort_by": "view_count",
                    "sort_order": "desc",
                }),
            )
            .await
        } else {
            Err("no second keyword".to_string())
        }
    };
    let (res0, res1) = tokio::join!(f0, f1);
    let mut best_id: i64 = 0;
    let mut best_score = 0;
    for res in [res0, res1] {
        let Ok(rows_val) = res else { continue };
        let rows = rows_val.as_array().cloned().unwrap_or_default();
        for row in &rows {
            let title = {
                let t = girigiri_val_str(row.get("title"));
                if t.is_empty() {
                    girigiri_val_str(row.get("title_original"))
                } else {
                    t
                }
            };
            let id = row.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
            let s = kazumi_score_title(&title, targets);
            if s > best_score && id > 0 {
                best_score = s;
                best_id = id;
            }
        }
    }
    if best_score < 220 || best_id <= 0 {
        return Vec::new();
    }
    let Ok(detail) = xifan_rpc_post("get_anime_detail", serde_json::json!({ "p_id": best_id })).await else {
        return Vec::new();
    };
    let sources = sort_xifan_sources(
        detail
            .get("sources")
            .and_then(|s| s.as_array())
            .cloned()
            .unwrap_or_default(),
    );
    let mut groups = Vec::new();
    for (s_idx, src) in sources.iter().enumerate() {
        let src_id = src.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
        if src_id <= 0 {
            continue;
        }
        let src_name = {
            let n = girigiri_val_str(src.get("name"));
            if n.is_empty() {
                girigiri_val_str(src.get("code"))
            } else {
                n
            }
        };
        let eps = src
            .get("episodes")
            .and_then(|e| e.as_array())
            .cloned()
            .unwrap_or_default();
        let mut ep_links = Vec::new();
        for (e_idx, ep) in eps.iter().enumerate() {
            let ep_id = ep.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
            if ep_id <= 0 {
                continue;
            }
            let ep_num = girigiri_val_str(ep.get("episode_number"));
            let raw_title = girigiri_val_str(ep.get("title"));
            let label = if !raw_title.is_empty() {
                raw_title
            } else if !ep_num.is_empty() {
                format!("第{}話", ep_num)
            } else {
                format!("第{}話", e_idx + 1)
            };
            ep_links.push(PortalEpisodeLink {
                label,
                play_path: format!("xifan:{}:{}", ep_id, src_id),
                sid: src_id.to_string(),
                nid: ep_id.to_string(),
                update_date: String::new(),
            });
        }
        if !ep_links.is_empty() {
            groups.push(PortalSourceGroup {
                name: format!(
                    "[稀飯動漫] {}",
                    if src_name.is_empty() {
                        format!("線路 {}", s_idx + 1)
                    } else {
                        src_name
                    }
                ),
                video_key: String::new(),
                episodes: ep_links,
            });
        }
    }
    groups
}

fn bgm_infobox_value(subject: &Value, keys: &[&str]) -> String {
    let Some(arr) = subject.get("infobox").and_then(|v| v.as_array()) else {
        return String::new();
    };
    for entry in arr {
        let key = girigiri_val_str(entry.get("key"));
        if !keys.contains(&key.as_str()) {
            continue;
        }
        if let Some(s) = entry.get("value").and_then(|v| v.as_str()) {
            let trimmed = s.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
        if let Some(items) = entry.get("value").and_then(|v| v.as_array()) {
            let joined: Vec<String> = items
                .iter()
                .filter_map(|v| v.get("v").and_then(|x| x.as_str()).map(|s| s.trim().to_string()))
                .filter(|s| !s.is_empty())
                .collect();
            if !joined.is_empty() {
                return joined.join(" / ");
            }
        }
    }
    String::new()
}

fn kazumi_home_cache() -> &'static Mutex<Option<(Vec<PortalHomeSection>, std::time::Instant)>> {
    static CACHE: OnceLock<Mutex<Option<(Vec<PortalHomeSection>, std::time::Instant)>>> =
        OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(None))
}

fn kazumi_detail_cache() -> &'static Mutex<HashMap<String, (PortalVodDetail, std::time::Instant)>> {
    static CACHE: OnceLock<Mutex<HashMap<String, (PortalVodDetail, std::time::Instant)>>> =
        OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

fn to_kazumi_giri_item(mut item: PortalVodItem) -> PortalVodItem {
    if !item.id.starts_with("giri_") {
        item.id = format!("giri_{}", item.id);
    }
    if item.region.is_empty() {
        item.region = "日本".to_string();
    }
    item
}

fn to_kazumi_xifan_item(mut item: PortalVodItem) -> PortalVodItem {
    if !item.id.starts_with("xifan_") {
        item.id = format!("xifan_{}", item.id);
    }
    item
}

async fn kazumi_fallback_home_sections() -> Vec<PortalHomeSection> {
    let (giri_recent, giri_hot, giri_movie, xifan_ongoing, xifan_movie) = tokio::join!(
        fetch_girigiri_category("2".to_string(), Some(1), None, None, None, None, None, None, None),
        fetch_girigiri_category("2".to_string(), Some(1), None, None, None, None, None, None, Some("hits".to_string())),
        fetch_girigiri_category("21".to_string(), Some(1), None, None, None, None, None, None, None),
        fetch_xifanacg_category("1".to_string(), Some(1), None, None, None, Some("updated_at".to_string())),
        fetch_xifanacg_category("3".to_string(), Some(1), None, None, None, Some("updated_at".to_string())),
    );
    let mut sections = Vec::new();
    let xifan_items: Vec<PortalVodItem> = xifan_ongoing
        .map(|p| p.items.into_iter().take(14).map(to_kazumi_xifan_item).collect())
        .unwrap_or_default();
    let giri_recent_items: Vec<PortalVodItem> = giri_recent
        .map(|p| p.items.into_iter().take(14).map(to_kazumi_giri_item).collect())
        .unwrap_or_default();
    if !xifan_items.is_empty() {
        sections.push(PortalHomeSection {
            title: "連載新番（備援目錄）".to_string(),
            type_id: Some(Value::String("calendar".to_string())),
            items: xifan_items.clone(),
        });
    } else if !giri_recent_items.is_empty() {
        sections.push(PortalHomeSection {
            title: "新番更新（備援目錄）".to_string(),
            type_id: Some(Value::String("calendar".to_string())),
            items: giri_recent_items.clone(),
        });
    }
    if let Ok(hot) = giri_hot {
        let items: Vec<PortalVodItem> = hot.items.into_iter().take(14).map(to_kazumi_giri_item).collect();
        if !items.is_empty() {
            sections.push(PortalHomeSection {
                title: "熱門動畫（備援目錄）".to_string(),
                type_id: Some(Value::String("tv".to_string())),
                items,
            });
        }
    }
    if !giri_recent_items.is_empty() && !xifan_items.is_empty() {
        sections.push(PortalHomeSection {
            title: "日番精選（備援目錄）".to_string(),
            type_id: Some(Value::String("home".to_string())),
            items: giri_recent_items,
        });
    }
    let giri_mov_items: Vec<PortalVodItem> = giri_movie
        .map(|p| p.items.into_iter().take(12).map(to_kazumi_giri_item).collect())
        .unwrap_or_default();
    let xifan_mov_items: Vec<PortalVodItem> = xifan_movie
        .map(|p| p.items.into_iter().take(12).map(to_kazumi_xifan_item).collect())
        .unwrap_or_default();
    let mov_items = if !giri_mov_items.is_empty() { giri_mov_items } else { xifan_mov_items };
    if !mov_items.is_empty() {
        sections.push(PortalHomeSection {
            title: "動畫劇場版（備援目錄）".to_string(),
            type_id: Some(Value::String("movie".to_string())),
            items: mov_items,
        });
    }
    sections
}

async fn kazumi_fallback_category(
    tid: &str,
    page: u32,
    tag_val: &str,
    year_val: &str,
    sort_val: &str,
) -> Result<PortalPageResult, String> {
    let giri_tid = if tid == "movie" { "21" } else { "2" };
    let giri_order = match sort_val {
        "rank" => "score",
        "match" => "time",
        _ => "hits",
    };
    let giri_ver = if tid == "ova" { Some("OVA".to_string()) } else { None };
    let giri_res = fetch_girigiri_category(
        giri_tid.to_string(),
        Some(page),
        if tag_val.is_empty() { None } else { Some(tag_val.to_string()) },
        None,
        if year_val.is_empty() { None } else { Some(year_val.to_string()) },
        None,
        giri_ver,
        None,
        Some(giri_order.to_string()),
    )
    .await;
    if let Ok(mut res) = giri_res {
        res.items = res.items.into_iter().map(to_kazumi_giri_item).collect();
        if !res.items.is_empty() {
            return Ok(res);
        }
    }
    let xifan_tid = match tid {
        "movie" => "3",
        "tv" | "calendar" => "1",
        _ => "all",
    };
    let xifan_fmt = if tid == "ova" { Some("ova".to_string()) } else { None };
    let xifan_sort = match sort_val {
        "rank" => "bangumi_score",
        "match" => "updated_at",
        _ => "view_count",
    };
    let mut res = fetch_xifanacg_category(
        xifan_tid.to_string(),
        Some(page),
        if tag_val.is_empty() { None } else { Some(tag_val.to_string()) },
        xifan_fmt,
        if year_val.is_empty() { None } else { Some(year_val.to_string()) },
        Some(xifan_sort.to_string()),
    )
    .await?;
    res.items = res.items.into_iter().map(to_kazumi_xifan_item).collect();
    Ok(res)
}

async fn kazumi_fallback_search(q: &str, page: u32) -> Result<PortalPageResult, String> {
    let (giri_res, xifan_res) = tokio::join!(
        search_girigiri(q.to_string(), Some(page)),
        search_xifanacg(q.to_string(), Some(page)),
    );
    let mut items = Vec::new();
    let mut seen = HashSet::new();
    if let Ok(g) = giri_res {
        for it in g.items {
            let mapped = to_kazumi_giri_item(it);
            if seen.insert(mapped.id.clone()) {
                items.push(mapped);
            }
        }
    }
    if let Ok(x) = xifan_res {
        for it in x.items {
            let mapped = to_kazumi_xifan_item(it);
            if seen.insert(mapped.id.clone()) {
                items.push(mapped);
            }
        }
    }
    let total = items.len() as u64;
    Ok(PortalPageResult {
        items,
        current_page: page.max(1),
        total_pages: page.max(1),
        total_count: Some(total),
        filter_groups: Vec::new(),
    })
}

#[tauri::command]
pub async fn fetch_kazumi_home() -> Result<Vec<PortalHomeSection>, String> {
    if let Ok(guard) = kazumi_home_cache().lock() {
        if let Some((sections, exp)) = guard.as_ref() {
            if *exp > std::time::Instant::now() {
                return Ok(sections.clone());
            }
        }
    }
    let (cal_res, hot_res, top_res, movie_res) = if is_bgm_in_cooldown() {
        (
            Err("cooldown".to_string()),
            Err("cooldown".to_string()),
            Err("cooldown".to_string()),
            Err("cooldown".to_string()),
        )
    } else {
        tokio::join!(
            bgm_get_json("/calendar"),
            bgm_search_subjects("", "heat", "", "", "", 1, 14),
            bgm_search_subjects("", "rank", "", "", "", 1, 14),
            bgm_search_subjects("", "heat", "剧场版", "", "", 1, 12),
        )
    };
    let mut sections = Vec::new();
    if let Ok(Value::Array(days)) = cal_res {
        let today_id = kazumi_weekday_utc8();
        let today_group = days
            .iter()
            .find(|g| g.get("weekday").and_then(|w| w.get("id")).and_then(|v| v.as_i64()) == Some(today_id))
            .or_else(|| days.first());
        if let Some(tg) = today_group {
            let cn_day = girigiri_val_str(tg.get("weekday").and_then(|w| w.get("cn")));
            let items: Vec<PortalVodItem> = tg
                .get("items")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .map(map_bgm_subject_item)
                        .filter(|i| !i.id.is_empty() && !i.title.is_empty())
                        .take(14)
                        .collect()
                })
                .unwrap_or_default();
            if !items.is_empty() {
                sections.push(PortalHomeSection {
                    title: format!("今日放送（{}）", if cn_day.is_empty() { "今日" } else { &cn_day }),
                    type_id: Some(Value::String("calendar".to_string())),
                    items,
                });
            }
        }
        let mut seen = HashSet::new();
        let mut week_items = Vec::new();
        for day_group in &days {
            if let Some(arr) = day_group.get("items").and_then(|v| v.as_array()) {
                for raw in arr {
                    let item = map_bgm_subject_item(raw);
                    if !item.id.is_empty() && !item.title.is_empty() && seen.insert(item.id.clone()) {
                        week_items.push(item);
                    }
                }
            }
        }
        if !week_items.is_empty() {
            week_items.truncate(18);
            sections.push(PortalHomeSection {
                title: "本週新番時間表".to_string(),
                type_id: Some(Value::String("calendar".to_string())),
                items: week_items,
            });
        }
    }
    if let Ok(hot) = hot_res {
        if !hot.items.is_empty() {
            sections.push(PortalHomeSection {
                title: "熱門動畫".to_string(),
                type_id: Some(Value::String("tv".to_string())),
                items: hot.items,
            });
        }
    }
    if let Ok(top) = top_res {
        if !top.items.is_empty() {
            sections.push(PortalHomeSection {
                title: "高分經典排行".to_string(),
                type_id: Some(Value::String("home".to_string())),
                items: top.items,
            });
        }
    }
    if let Ok(movies) = movie_res {
        if !movies.items.is_empty() {
            sections.push(PortalHomeSection {
                title: "動畫劇場版".to_string(),
                type_id: Some(Value::String("movie".to_string())),
                items: movies.items,
            });
        }
    }
    if sections.is_empty() {
        sections = kazumi_fallback_home_sections().await;
    }
    if !sections.is_empty() {
        if let Ok(mut guard) = kazumi_home_cache().lock() {
            *guard = Some((
                sections.clone(),
                std::time::Instant::now() + std::time::Duration::from_secs(300),
            ));
        }
    }
    Ok(sections)
}

#[tauri::command]
pub async fn fetch_kazumi_category(
    type_id: String,
    page: Option<u32>,
    tag: Option<String>,
    year: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let tid = type_id.trim();
    let tag_val = tag.unwrap_or_default();
    let year_val = year.unwrap_or_default();
    let sort_val = by.unwrap_or_else(|| "heat".to_string());
    let filter_groups = kazumi_filter_groups();

    if tid == "calendar" && tag_val.trim().is_empty() && year_val.trim().is_empty() {
        if let Ok(Value::Array(days)) = bgm_get_json("/calendar").await {
            let mut seen = HashSet::new();
            let mut items = Vec::new();
            for day_group in &days {
                let weekday = girigiri_val_str(day_group.get("weekday").and_then(|w| w.get("cn")));
                if let Some(arr) = day_group.get("items").and_then(|v| v.as_array()) {
                    for raw in arr {
                        let mut item = map_bgm_subject_item(raw);
                        if !item.id.is_empty() && !item.title.is_empty() && seen.insert(item.id.clone()) {
                            if item.status.is_empty() && !weekday.is_empty() {
                                item.status = weekday.clone();
                            }
                            items.push(item);
                        }
                    }
                }
            }
            if !items.is_empty() {
                let total = items.len() as u64;
                return Ok(PortalPageResult {
                    items,
                    current_page: 1,
                    total_pages: 1,
                    total_count: Some(total),
                    filter_groups,
                });
            }
        }
    }

    let category_tag = match tid {
        "tv" => "TV",
        "movie" => "剧场版",
        "ova" => "OVA",
        _ => "",
    };
    if let Ok(mut res) = bgm_search_subjects("", &sort_val, category_tag, &tag_val, &year_val, safe_page, 24).await {
        if !res.items.is_empty() {
            res.filter_groups = filter_groups;
            return Ok(res);
        }
    }
    let mut fallback = kazumi_fallback_category(tid, safe_page, &tag_val, &year_val, &sort_val).await?;
    fallback.filter_groups = filter_groups;
    Ok(fallback)
}

#[tauri::command]
pub async fn search_kazumi(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let q = query.trim();
    if q.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: 1,
            total_pages: 1,
            total_count: Some(0),
            filter_groups: Vec::new(),
        });
    }
    let safe_page = page.unwrap_or(1).max(1);
    if let Ok(res) = bgm_search_subjects(q, "match", "", "", "", safe_page, 24).await {
        if !res.items.is_empty() {
            return Ok(res);
        }
    }
    kazumi_fallback_search(q, safe_page).await
}

#[tauri::command]
pub async fn fetch_kazumi_detail(id: String) -> Result<PortalVodDetail, String> {
    let clean_id = id.trim().trim_start_matches("kzmi_").to_string();
    if clean_id.is_empty() {
        return Err("缺少 Kazumi 條目 ID".to_string());
    }
    if let Ok(guard) = kazumi_detail_cache().lock() {
        if let Some((cached, exp)) = guard.get(&clean_id) {
            if *exp > std::time::Instant::now() {
                return Ok(cached.clone());
            }
        }
    }
    if let Some(giri_id) = clean_id.strip_prefix("giri_") {
        let mut detail = fetch_girigiri_detail(giri_id.to_string()).await?;
        let mut source_groups: Vec<PortalSourceGroup> = detail
            .source_groups
            .into_iter()
            .filter_map(|sg| {
                let eps: Vec<PortalEpisodeLink> = sg
                    .episodes
                    .into_iter()
                    .filter(|e| e.play_path.starts_with("http://") || e.play_path.starts_with("https://"))
                    .collect();
                if eps.is_empty() {
                    None
                } else {
                    Some(PortalSourceGroup {
                        name: format!("[GiriGiri] {}", sg.name),
                        video_key: sg.video_key,
                        episodes: eps,
                    })
                }
            })
            .collect();
        let targets = vec![detail.title.clone()];
        let xifan_groups = kazumi_query_xifan(&targets).await;
        source_groups.extend(xifan_groups);
        detail.id = clean_id.clone();
        detail.source_groups = source_groups;
        detail.related_items = detail.related_items.into_iter().map(to_kazumi_giri_item).collect();
        if let Ok(mut guard) = kazumi_detail_cache().lock() {
            guard.insert(clean_id, (detail.clone(), std::time::Instant::now() + std::time::Duration::from_secs(300)));
        }
        return Ok(detail);
    }
    if let Some(xifan_id) = clean_id.strip_prefix("xifan_") {
        let mut detail = fetch_xifanacg_detail(xifan_id.to_string()).await?;
        let mut source_groups: Vec<PortalSourceGroup> = detail
            .source_groups
            .into_iter()
            .map(|sg| PortalSourceGroup {
                name: format!("[稀飯動漫] {}", sg.name),
                video_key: sg.video_key,
                episodes: sg
                    .episodes
                    .into_iter()
                    .map(|mut e| {
                        if !e.play_path.starts_with("xifan:") {
                            e.play_path = format!("xifan:{}", e.play_path);
                        }
                        e
                    })
                    .collect(),
            })
            .collect();
        let targets = vec![detail.title.clone()];
        let giri_groups = kazumi_query_girigiri(&targets).await;
        source_groups.extend(giri_groups);
        detail.id = clean_id.clone();
        detail.source_groups = source_groups;
        detail.related_items = detail.related_items.into_iter().map(to_kazumi_xifan_item).collect();
        if let Ok(mut guard) = kazumi_detail_cache().lock() {
            guard.insert(clean_id, (detail.clone(), std::time::Instant::now() + std::time::Duration::from_secs(300)));
        }
        return Ok(detail);
    }
    let subj_path = format!("/v0/subjects/{}", urlencoding::encode(&clean_id));
    let rel_path = format!("/v0/subjects/{}/subjects", urlencoding::encode(&clean_id));
    let (subj_res, rel_res) = tokio::join!(
        bgm_get_json(&subj_path),
        bgm_get_json(&rel_path),
    );
    let subject = subj_res?;
    let targets = kazumi_title_variants(&subject);
    let (giri_groups, xifan_groups) = tokio::join!(
        kazumi_query_girigiri(&targets),
        kazumi_query_xifan(&targets),
    );
    let mut source_groups = giri_groups;
    source_groups.extend(xifan_groups);

    let mapped = map_bgm_subject_item(&subject);
    let tags = subject
        .get("tags")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .take(4)
                .filter_map(|t| t.get("name").and_then(|x| x.as_str()).map(|s| s.trim().to_string()))
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>()
                .join(" / ")
        })
        .unwrap_or_default();

    let mut related_items = Vec::new();
    let mut seen_rel = HashSet::from([clean_id.clone()]);
    if let Ok(Value::Array(rels)) = rel_res {
        for rel in &rels {
            if rel.get("type").and_then(|v| v.as_i64()) != Some(2) {
                continue;
            }
            let mut item = map_bgm_subject_item(rel);
            if !item.id.is_empty() && !item.title.is_empty() && seen_rel.insert(item.id.clone()) {
                let rel_label = girigiri_val_str(rel.get("relation"));
                if !rel_label.is_empty() {
                    item.status = rel_label;
                }
                related_items.push(item);
            }
        }
    }
    related_items.truncate(12);

    let out_id = if mapped.id.is_empty() {
        clean_id.clone()
    } else {
        mapped.id
    };
    let detail_out = PortalVodDetail {
        id: out_id,
        title: mapped.title,
        poster_url: mapped.poster_url,
        score: mapped.score,
        category_name: if tags.is_empty() { mapped.category_name } else { tags },
        region: "日本".to_string(),
        year: mapped.year,
        updated_at: girigiri_val_str(subject.get("date")),
        actors: bgm_infobox_value(&subject, &["别名", "配音", "主演"]),
        director: bgm_infobox_value(&subject, &["导演", "监督", "动画制作"]),
        overview: mapped.overview,
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title: "相關動畫".to_string(),
        related_items,
    };
    if let Ok(mut guard) = kazumi_detail_cache().lock() {
        guard.insert(
            clean_id,
            (
                detail_out.clone(),
                std::time::Instant::now() + std::time::Duration::from_secs(300),
            ),
        );
    }
    Ok(detail_out)
}

#[tauri::command]
pub async fn resolve_kazumi_play(path: String) -> Result<PortalPlayResult, String> {
    let raw = path.trim();
    if raw.is_empty() {
        return Err("缺少播放路徑".to_string());
    }
    if let Some(rest) = raw.strip_prefix("xifan:") {
        let parts: Vec<&str> = rest.split(':').collect();
        let ep_id = parts.first().and_then(|s| s.parse::<i64>().ok()).unwrap_or(0);
        let src_id = parts.get(1).and_then(|s| s.parse::<i64>().ok()).unwrap_or(0);
        if ep_id <= 0 || src_id <= 0 {
            return Err("無效的稀飯播放參數".to_string());
        }
        return xifan_issue_playback(ep_id, src_id).await;
    }
    if let Some(rest) = raw.strip_prefix("moonci:") {
        let page_url = if rest.starts_with("http") {
            rest.to_string()
        } else {
            format!("{}/{}", MOONCI_WEB_BASE, rest.trim_start_matches('/'))
        };
        let client = http_client()?;
        let res = client
            .get(&page_url)
            .header(REFERER, format!("{}/", MOONCI_WEB_BASE))
            .send()
            .await
            .map_err(|e| format!("Moonci error: {}", e))?;
        let html = res.text().await.map_err(|e| format!("Moonci read error: {}", e))?;
        let re = Regex::new(r"(?i)player_aaaa\s*=\s*(\{[\s\S]*?\})\s*(?:;|</script>)")
            .map_err(|e| e.to_string())?;
        let caps = re
            .captures(&html)
            .ok_or_else(|| "未解析到 Moonci 播放器參數".to_string())?;
        let info: Value = serde_json::from_str(&caps[1])
            .map_err(|e| format!("Moonci JSON error: {}", e))?;
        let raw_url = girigiri_val_str(info.get("url"));
        let encrypt = info.get("encrypt").and_then(|v| v.as_i64()).unwrap_or(0);
        let decoded = decode_player_url(&raw_url, encrypt);
        if decoded.is_empty() {
            return Err("Moonci 播放地址為空".to_string());
        }
        let is_hls = {
            let lower = decoded.to_lowercase();
            let cut = lower.find(['?', '#']).unwrap_or(lower.len());
            lower[..cut].ends_with(".m3u8")
        };
        return Ok(PortalPlayResult {
            stream_url: decoded,
            referer: format!("{}/", MOONCI_WEB_BASE),
            is_hls,
            lines: Vec::new(),
        });
    }
    let normalized = normalize_girigiri_image_url(raw);
    let is_hls = {
        let lower = normalized.to_lowercase();
        let cut = lower.find(['?', '#']).unwrap_or(lower.len());
        lower[..cut].ends_with(".m3u8") || !lower[..cut].ends_with(".mp4")
    };
    Ok(PortalPlayResult {
        stream_url: normalized,
        referer: format!("{}/", GIRIGIRI_WEB_BASE),
        is_hls,
        lines: Vec::new(),
    })
}

pub fn extract_xifan_id(raw: &str) -> String {
    let clean = raw.trim().trim_start_matches("xfan_").trim();
    if let Ok(re) = Regex::new(r"/anime/(\d+)") {
        if let Some(c) = re.captures(clean) {
            return c[1].to_string();
        }
    }
    clean.to_string()
}

pub fn map_xifan_anime_row(row: &Value, fallback_cat: &str) -> Option<PortalVodItem> {
    let id = girigiri_val_str(row.get("id"));
    if id.is_empty() {
        return None;
    }
    let title = {
        let t = girigiri_val_str(row.get("title"));
        if t.is_empty() { girigiri_val_str(row.get("title_original")) } else { t }
    };
    if title.is_empty() {
        return None;
    }
    let score_num = row.get("bangumi_score").and_then(|v| v.as_f64()).unwrap_or(0.0);
    let current_ep = row.get("current_episodes").and_then(|v| v.as_i64()).unwrap_or(0);
    let total_ep = row.get("total_episodes").and_then(|v| v.as_i64()).unwrap_or(0);
    let is_finished = row.get("is_finished").and_then(|v| v.as_bool()).unwrap_or(false);
    let status = if is_finished {
        if total_ep > 0 {
            format!("全{}話", total_ep)
        } else {
            "已完結".to_string()
        }
    } else if current_ep > 0 {
        format!("更新至第{}話", current_ep)
    } else if total_ep > 0 {
        format!("共{}話", total_ep)
    } else {
        String::new()
    };
    let cat_name = {
        let n = girigiri_val_str(row.get("anime_type").and_then(|a| a.get("name")));
        if !n.is_empty() {
            n
        } else if !fallback_cat.is_empty() {
            fallback_cat.to_string()
        } else {
            girigiri_val_str(row.get("format")).to_uppercase()
        }
    };
    let actors = if let Some(arr) = row.get("actors").and_then(|a| a.as_array()) {
        arr.iter()
            .filter_map(|v| v.as_str().map(|s| s.trim().to_string()))
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" / ")
    } else {
        girigiri_val_str(row.get("actors"))
    };
    Some(PortalVodItem {
        id: id.clone(),
        key: String::new(),
        title,
        detail_url: format!("{}/anime/{}", XIFAN_WEB_BASE, id),
        poster_url: girigiri_val_str(row.get("cover_url")),
        score: if score_num > 0.0 { format!("{:.1}", score_num) } else { String::new() },
        status,
        actors,
        director: girigiri_val_str(row.get("director")),
        category_name: cat_name,
        region: "日本".to_string(),
        year: girigiri_val_str(row.get("release_year")),
        lang: String::new(),
        cid: String::new(),
        overview: girigiri_val_str(row.get("description")),
    })
}

fn xifanacg_filter_groups() -> Vec<PortalFilterGroup> {
    let tags = [
        "奇幻", "科幻", "恋爱", "喜剧", "动作", "日常", "校园", "悬疑", "热血", "冒险",
        "治愈", "异世界", "漫画改", "轻小说改", "原创", "百合", "催泪",
    ];
    let mut tag_opts = vec![PortalFilterOption { label: "全部".to_string(), value: String::new() }];
    for t in tags {
        tag_opts.push(PortalFilterOption { label: t.to_string(), value: t.to_string() });
    }
    let format_opts = vec![
        PortalFilterOption { label: "全部".to_string(), value: String::new() },
        PortalFilterOption { label: "TV".to_string(), value: "tv".to_string() },
        PortalFilterOption { label: "劇場版".to_string(), value: "movie".to_string() },
        PortalFilterOption { label: "OVA".to_string(), value: "ova".to_string() },
        PortalFilterOption { label: "其他".to_string(), value: "other".to_string() },
    ];
    let mut year_opts = vec![PortalFilterOption { label: "全部".to_string(), value: String::new() }];
    for y in (2010..=2026).rev() {
        year_opts.push(PortalFilterOption { label: y.to_string(), value: y.to_string() });
    }
    vec![
        PortalFilterGroup { title: "標籤".to_string(), key: "tag".to_string(), options: tag_opts },
        PortalFilterGroup { title: "形式".to_string(), key: "format".to_string(), options: format_opts },
        PortalFilterGroup { title: "年份".to_string(), key: "year".to_string(), options: year_opts },
    ]
}

#[tauri::command]
pub async fn fetch_xifanacg_home() -> Result<Vec<PortalHomeSection>, String> {
    let (r1, r2, r3, r4, r5) = tokio::join!(
        xifan_rpc_post("search_animes", serde_json::json!({"filter_type_id": 1, "page_number": 1, "items_per_page": 12, "sort_by": "updated_at", "sort_order": "desc"})),
        xifan_rpc_post("search_animes", serde_json::json!({"page_number": 1, "items_per_page": 12, "sort_by": "view_count", "sort_order": "desc"})),
        xifan_rpc_post("search_animes", serde_json::json!({"filter_type_id": 3, "page_number": 1, "items_per_page": 12, "sort_by": "updated_at", "sort_order": "desc"})),
        xifan_rpc_post("search_animes", serde_json::json!({"filter_type_id": 2, "page_number": 1, "items_per_page": 12, "sort_by": "bangumi_score", "sort_order": "desc"})),
        xifan_rpc_post("search_animes", serde_json::json!({"filter_type_id": 4, "page_number": 1, "items_per_page": 12, "sort_by": "updated_at", "sort_order": "desc"})),
    );
    let specs = [
        ("連載新番", "1", r1, "連載新番"),
        ("熱門排行榜", "2", r2, "動漫"),
        ("劇場版", "3", r3, "劇場版"),
        ("高分完結舊番", "2", r4, "完結舊番"),
        ("美漫精選", "4", r5, "美漫"),
    ];
    let mut sections = Vec::new();
    for (title, tid, res, cat) in specs {
        if let Ok(Value::Array(rows)) = res {
            let items: Vec<PortalVodItem> = rows.iter().filter_map(|r| map_xifan_anime_row(r, cat)).collect();
            if !items.is_empty() {
                sections.push(PortalHomeSection {
                    title: title.to_string(),
                    type_id: Some(Value::String(tid.to_string())),
                    items,
                });
            }
        }
    }
    if sections.is_empty() {
        if let Ok(Value::Array(rows)) = xifan_rpc_post(
            "search_animes",
            serde_json::json!({"page_number": 1, "items_per_page": 12, "sort_by": "updated_at", "sort_order": "desc"}),
        )
        .await
        {
            let items: Vec<PortalVodItem> = rows
                .iter()
                .filter_map(|r| map_xifan_anime_row(r, "連載新番"))
                .collect();
            if !items.is_empty() {
                sections.push(PortalHomeSection {
                    title: "連載新番".to_string(),
                    type_id: Some(Value::String("1".to_string())),
                    items,
                });
            }
        }
    }
    Ok(sections)
}

#[tauri::command]
pub async fn fetch_xifanacg_category(
    type_id: String,
    page: Option<u32>,
    tag: Option<String>,
    format: Option<String>,
    year: Option<String>,
    by: Option<String>,
) -> Result<PortalPageResult, String> {
    let safe_page = page.unwrap_or(1).max(1);
    let limit: u64 = 24;
    let sort = by.unwrap_or_else(|| "updated_at".to_string());
    let mut body = serde_json::json!({
        "page_number": safe_page,
        "items_per_page": limit,
        "sort_by": if sort.trim().is_empty() { "updated_at" } else { sort.trim() },
        "sort_order": "desc",
    });
    if let Ok(tid_num) = type_id.trim().parse::<i64>() {
        if tid_num > 0 {
            body["filter_type_id"] = Value::from(tid_num);
        }
    }
    if let Some(t) = tag.map(|s| s.trim().to_string()).filter(|s| !s.is_empty()) {
        body["filter_meta_tags"] = serde_json::json!([t]);
    }
    if let Some(f) = format.map(|s| s.trim().to_string()).filter(|s| !s.is_empty()) {
        body["filter_format"] = Value::from(f);
    }
    if let Some(y) = year.and_then(|s| s.trim().parse::<i64>().ok()) {
        body["filter_release_year"] = Value::from(y);
    }

    let val = xifan_rpc_post("search_animes", body).await?;
    let rows = val.as_array().cloned().unwrap_or_default();
    let total_count = rows
        .first()
        .and_then(|r| r.get("total_count"))
        .and_then(|v| v.as_u64())
        .unwrap_or(rows.len() as u64);
    let items: Vec<PortalVodItem> = rows.iter().filter_map(|r| map_xifan_anime_row(r, "")).collect();
    let total_pages = (((total_count.max(items.len() as u64) + limit - 1) / limit).max(1)) as u32;
    Ok(PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(total_count),
        filter_groups: xifanacg_filter_groups(),
    })
}

#[tauri::command]
pub async fn search_xifanacg(query: String, page: Option<u32>) -> Result<PortalPageResult, String> {
    let q = query.trim();
    if q.is_empty() {
        return Ok(PortalPageResult {
            items: Vec::new(),
            current_page: 1,
            total_pages: 1,
            total_count: Some(0),
            filter_groups: Vec::new(),
        });
    }
    let safe_page = page.unwrap_or(1).max(1);
    let limit: u64 = 24;
    let val = xifan_rpc_post(
        "search_animes",
        serde_json::json!({
            "search_term": q,
            "page_number": safe_page,
            "items_per_page": limit,
            "sort_by": "view_count",
            "sort_order": "desc",
        }),
    )
    .await?;
    let rows = val.as_array().cloned().unwrap_or_default();
    let total_count = rows
        .first()
        .and_then(|r| r.get("total_count"))
        .and_then(|v| v.as_u64())
        .unwrap_or(rows.len() as u64);
    let items: Vec<PortalVodItem> = rows.iter().filter_map(|r| map_xifan_anime_row(r, "")).collect();
    let total_pages = (((total_count.max(items.len() as u64) + limit - 1) / limit).max(1)) as u32;
    Ok(PortalPageResult {
        items,
        current_page: safe_page,
        total_pages,
        total_count: Some(total_count),
        filter_groups: Vec::new(),
    })
}

#[tauri::command]
pub async fn fetch_xifanacg_detail(id: String) -> Result<PortalVodDetail, String> {
    let clean_id = extract_xifan_id(&id);
    let pid = clean_id
        .parse::<i64>()
        .map_err(|_| "無效的稀飯動漫 ID".to_string())?;
    let data = xifan_rpc_post("get_anime_detail", serde_json::json!({ "p_id": pid })).await?;
    let anime = data
        .get("anime")
        .ok_or_else(|| "找不到該動畫詳情".to_string())?;
    let mapped = map_xifan_anime_row(anime, "動漫").ok_or_else(|| "詳情解析失敗".to_string())?;
    let tags = anime
        .get("meta_tags")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .take(5)
                .filter_map(|v| v.as_str().map(|s| s.trim().to_string()))
                .filter(|s| !s.is_empty())
                .collect::<Vec<_>>()
                .join(" / ")
        })
        .unwrap_or_default();
    let sources = sort_xifan_sources(
        data.get("sources")
            .and_then(|s| s.as_array())
            .cloned()
            .unwrap_or_default(),
    );
    let mut source_groups = Vec::new();
    for (s_idx, src) in sources.iter().enumerate() {
        let src_id = src.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
        if src_id <= 0 {
            continue;
        }
        let name = {
            let n = girigiri_val_str(src.get("name"));
            if !n.is_empty() {
                n
            } else {
                let c = girigiri_val_str(src.get("code"));
                if !c.is_empty() { c } else { format!("線路 {}", s_idx + 1) }
            }
        };
        let eps = src
            .get("episodes")
            .and_then(|e| e.as_array())
            .cloned()
            .unwrap_or_default();
        let mut links = Vec::new();
        for (e_idx, ep) in eps.iter().enumerate() {
            let ep_id = ep.get("id").and_then(|v| v.as_i64()).unwrap_or(0);
            if ep_id <= 0 {
                continue;
            }
            let ep_num = girigiri_val_str(ep.get("episode_number"));
            let raw_t = girigiri_val_str(ep.get("title"));
            let label = if !raw_t.is_empty() {
                raw_t
            } else if !ep_num.is_empty() {
                format!("第{}話", ep_num)
            } else {
                format!("第{}話", e_idx + 1)
            };
            links.push(PortalEpisodeLink {
                label,
                play_path: format!("{}:{}", ep_id, src_id),
                sid: src_id.to_string(),
                nid: ep_id.to_string(),
                update_date: String::new(),
            });
        }
        if !links.is_empty() {
            source_groups.push(PortalSourceGroup {
                name,
                video_key: String::new(),
                episodes: links,
            });
        }
    }

    let mut related_items = Vec::new();
    let mut seen_rel = HashSet::from([clean_id.clone()]);
    for key in ["series_seasons", "related"] {
        if let Some(arr) = data.get(key).and_then(|v| v.as_array()) {
            for r in arr {
                if let Some(item) = map_xifan_anime_row(r, "") {
                    if seen_rel.insert(item.id.clone()) {
                        related_items.push(item);
                    }
                }
            }
        }
    }
    related_items.truncate(12);

    Ok(PortalVodDetail {
        id: clean_id,
        title: mapped.title,
        poster_url: mapped.poster_url,
        score: mapped.score,
        category_name: if tags.is_empty() { mapped.category_name } else { tags },
        region: "日本".to_string(),
        year: mapped.year,
        updated_at: girigiri_val_str(anime.get("release_date")),
        actors: mapped.actors,
        director: mapped.director,
        overview: mapped.overview,
        lang: String::new(),
        cid: String::new(),
        source_groups,
        related_title: "系列與相關推薦".to_string(),
        related_items,
    })
}

#[tauri::command]
pub async fn resolve_xifanacg_play(path: String) -> Result<PortalPlayResult, String> {
    let raw = path.trim().trim_start_matches("xifan:");
    let parts: Vec<&str> = raw.split(':').collect();
    let ep_id = parts.first().and_then(|s| s.parse::<i64>().ok()).unwrap_or(0);
    let src_id = parts.get(1).and_then(|s| s.parse::<i64>().ok()).unwrap_or(0);
    if ep_id <= 0 || src_id <= 0 {
        return Err("無效的稀飯動漫播放路徑".to_string());
    }
    xifan_issue_playback(ep_id, src_id).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn md5_matches_rfc1321_vectors() {
        assert_eq!(md5_hex(""), "d41d8cd98f00b204e9800998ecf8427e");
        assert_eq!(md5_hex("abc"), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(
            md5_hex("pub123&a=0&id=5984&priv456"),
            md5_hex("pub123&a=0&id=5984&priv456")
        );
    }

    #[test]
    fn kubb_selector_skips_preroll_ad_bumpers() {
        let info = json!({
            "flvPathList": [
                {
                    "result": "https://cdn.example.com/vod/anon-ad.mp4",
                    "link": "https://ad.example.com",
                    "isHls": false,
                    "duration": 20,
                    "bitrate": 0
                },
                {
                    "result": "https://cdn.example.com/hls/movie/index.m3u8",
                    "link": "",
                    "isHls": true,
                    "duration": 5400,
                    "bitrate": 1200
                }
            ]
        });
        assert_eq!(
            select_kubb_stream_url(&info).as_deref(),
            Some("https://cdn.example.com/hls/movie/index.m3u8")
        );
    }

    #[test]
    fn decodes_maccms_encrypted_urls() {
        assert_eq!(
            decode_player_url("https%3A%2F%2Fcdn.test%2Fplay.m3u8", 1),
            "https://cdn.test/play.m3u8"
        );
        // base64("https%3A%2F%2Fcdn.test%2F2.m3u8")
        assert_eq!(
            decode_player_url("aHR0cHMlM0ElMkYlMkZjZG4udGVzdCUyRjIubTN1OA==", 2),
            "https://cdn.test/2.m3u8"
        );
    }

    #[test]
    fn parses_master_and_media_hls_playlists() {
        let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nlow/index.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2000000\n/hd/index.m3u8\n";
        let info = parse_hls_playlist(master, "https://cdn.example.com/vod/master.m3u8");
        assert!(info.is_master);
        assert_eq!(info.variants[0].bandwidth, 2_000_000);
        assert_eq!(
            info.variants[0].url,
            "https://cdn.example.com/hd/index.m3u8"
        );

        let media =
            "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:5.5,\nseg0.ts\n#EXTINF:4.5,\nseg1.ts\n";
        let minfo = parse_hls_playlist(media, "https://cdn.example.com/hd/index.m3u8");
        assert!(!minfo.is_master);
        assert_eq!(minfo.target_duration, 6);
        assert_eq!(minfo.segments.len(), 2);
        assert_eq!(minfo.segments[0].url, "https://cdn.example.com/hd/seg0.ts");
    }

    #[test]
    fn parses_xiaobao_vod_ids_detail_and_play_streams() {
        assert_eq!(extract_xiaobao_vod_id("xbtv_45210"), "45210");
        assert_eq!(
            extract_xiaobao_vod_id("https://xiaobaotv.tv/movie/detail/45210.html"),
            "45210"
        );
        assert_eq!(
            extract_xiaobao_vod_id("https://xiaobaotv.tv/movie/play/45210-1-2.html"),
            "45210"
        );

        let home_html = r#"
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
        </div>"#;
        let sections = parse_xiaobao_home_html(home_html);
        assert_eq!(sections.len(), 1);
        assert_eq!(sections[0].type_id, Some(json!(2)));
        assert_eq!(sections[0].items.len(), 1);
        assert_eq!(sections[0].items[0].id, "45210");
        assert_eq!(sections[0].items[0].title, "光明之路");
        assert_eq!(sections[0].items[0].poster_url, "https://ibaotv.com/upload/vod/poster.jpg");

        let play_html = r#"<script>var player_aaaa={"url":"https%3A%2F%2Fcdn.xiaobao.test%2Fhls%2Fmaster.m3u8","encrypt":1}</script>"#;
        assert_eq!(
            parse_xiaobao_play_stream_url(play_html).as_deref(),
            Some("https://cdn.xiaobao.test/hls/master.m3u8")
        );
    }

    #[test]
    fn parses_nunuyy_vod_ids_home_category_detail_and_play() {
        assert_eq!(extract_nunuyy_vod_id("nnvod_202620131"), "202620131");
        assert_eq!(
            extract_nunuyy_vod_id("https://www.nunuyy5.com/vod/202620131.html"),
            "202620131"
        );
        assert_eq!(extract_nunuyy_vod_id("202620131-ep1"), "202620131");

        let cat_html = r#"
        <div class="lists-content filter">
          <dl>
            <dt>分类:</dt>
            <dd>
              <a href="/type-tv/" class="curr">全部</a>
              <a href="/type-tv/?genre=ju-qing">剧情</a>
            </dd>
          </dl>
          <dl>
            <dt>年代:</dt>
            <dd>
              <a href="/type-tv/" class="curr">全部</a>
              <a href="/type-tv/?year=2026">2026</a>
            </dd>
          </dl>
        </div>
        <div class="lists-content">
          <ul>
            <li>
              <a href="/vod/202620131.html" class="thumbnail">
                <img data-src="/pic2/202620131.jpg" class="thumb lazy" alt="不夜港">
                <div class="countrie"><span class="orange">2026</span><span class="orange">大陆</span></div>
              </a>
              <h2><a href="/vod/202620131.html">不夜港</a></h2>
              <div class="note"><span>第14集</span></div>
              <footer><span class="rate">6.2</span></footer>
            </li>
          </ul>
        </div>"#;
        let cat = parse_nunuyy_category_html(cat_html, 1);
        assert_eq!(cat.items.len(), 1);
        assert_eq!(cat.items[0].id, "202620131");
        assert_eq!(cat.items[0].title, "不夜港");
        assert_eq!(cat.items[0].poster_url, "https://www.nunuyy5.com/pic2/202620131.jpg");
        assert_eq!(cat.items[0].year, "2026");
        assert_eq!(cat.items[0].region, "大陆");
        assert_eq!(cat.items[0].status, "第14集");
        assert_eq!(cat.items[0].score, "6.2");
        assert_eq!(cat.filter_groups.len(), 2);
        assert_eq!(cat.filter_groups[0].key, "genre");
        assert_eq!(cat.filter_groups[1].key, "year");

        let detail_html = r#"
        <h1 class="product-title">不夜港 <span>(2026)</span></h1>
        <img src="/pic/202620131.jpg" class="thumb detail-img">
        <span class="rate">6.2</span>
        <div class="product-excerpt">导演：<span><a href="javascript:;">张敖</a></span></div>
        <div class="product-excerpt">主演：<span><a href="javascript:;">阳兵卓</a> <a href="javascript:;">田轩宁</a></span></div>
        <div class="product-excerpt">剧情简介：<span>繁城故事</span></div>
        <ul id="eps-ul">
          <li class="play-btn" ep_slug="other"><a href="javascript:;">其他版本</a></li>
          <li class="play-btn" ep_slug="ep1"><a href="javascript:;">第01集</a></li>
        </ul>"#;
        let detail = parse_nunuyy_detail_html(detail_html, "202620131");
        assert_eq!(detail.title, "不夜港");
        assert_eq!(detail.year, "2026");
        assert_eq!(detail.director, "张敖");
        assert_eq!(detail.actors, "阳兵卓, 田轩宁");
        assert_eq!(detail.overview, "繁城故事");
        assert_eq!(detail.source_groups.len(), 1);
        assert_eq!(detail.source_groups[0].episodes.len(), 1);
        assert_eq!(detail.source_groups[0].episodes[0].play_path, "202620131-ep1");

        let play_json = json!({
            "video_plays": [
                { "play_data": "https://pptv.qqqrst.com/bad/index.m3u8", "src_site": "sdzy2" },
                { "play_data": "https%3A%2F%2Fv.fengbao14.com%2Fvideo%2Findex.m3u8", "src_site": "bfzy" }
            ]
        });
        assert_eq!(
            parse_nunuyy_play_json(&play_json).as_deref(),
            Some("https://v.fengbao14.com/video/index.m3u8")
        );

        let mixed_year_html = r#"
        <div class="lists-content">
          <ul>
            <li><a href="/vod/203073913.html"><div class="countrie"><span>2030</span></div></a><h2><a>执行外传</a></h2></li>
            <li><a href="/vod/200713126.html"><div class="countrie"><span>2007</span></div></a><h2><a>大明王朝</a></h2><footer><span class="rate">9.8</span></footer></li>
            <li><a href="/vod/202620546.html"><div class="countrie"><span>2026</span></div></a><h2><a>太平年</a></h2><footer><span class="rate">8.8</span></footer></li>
            <li><a href="/vod/202627840.html"><div class="countrie"><span>2026</span></div></a><h2><a>生命树</a></h2><footer><span class="rate">8.4</span></footer></li>
            <li><a href="/vod/201957352.html"><div class="countrie"><span>2019</span></div></a><h2><a>摩登家庭</a></h2><footer><span class="rate">9.7</span></footer></li>
          </ul>
        </div>"#;
        let sorted_cat = parse_nunuyy_category_html(mixed_year_html, 1);
        let ids: Vec<&str> = sorted_cat.items.iter().map(|i| i.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "202620546",
                "202627840",
                "201957352",
                "200713126",
                "203073913"
            ]
        );
    }

    #[test]
    fn parses_huarenok_vod_ids_home_category_detail_and_play() {
        assert_eq!(extract_huarenok_vod_id("hrok_205646"), "205646");
        assert_eq!(
            extract_huarenok_vod_id("https://huarenok.com/voddetail/205646.html"),
            "205646"
        );
        assert_eq!(
            normalize_huarenok_episode_path("/vodplay/205646-3-1.html"),
            "205646-3-1"
        );
        assert_eq!(
            build_huarenok_category_url("2", 2, "14", "大陆", "2026", "国语", "hits"),
            "https://huarenok.com/vodshow/14/area/%E5%A4%A7%E9%99%86/year/2026/lang/%E5%9B%BD%E8%AF%AD/by/hits/page/2.html"
        );

        let cat_html = r#"
        <div class="ec-casc-list box-width">
          <div class="nav-swiper rel"><div class="filter-text"><span>分类</span></div><ul><li><a href="/vodshow/14.html">大陆剧</a></li></ul></div>
          <div class="nav-swiper rel"><div class="filter-text"><span>年份</span></div><ul><li><a href="/vodshow/2/year/2026.html">2026</a></li></ul></div>
        </div>
        <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/205646.html" title="此刻的生活"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /><span class="public-list-prb">06</span></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/205646.html" title="此刻的生活">此刻的生活</a></div></div>
        <div class="page-tip">共40条数据,当前1/2页</div>"#;
        let cat = parse_huarenok_category_html(cat_html, 1);
        assert_eq!(cat.items.len(), 1);
        assert_eq!(cat.items[0].id, "205646");
        assert_eq!(cat.items[0].title, "此刻的生活");
        assert_eq!(cat.total_pages, 2);
        assert_eq!(cat.filter_groups.len(), 2);

        let detail_html = r#"
        <html><head><title>此刻的生活_豆瓣6.3-华人OK影院</title></head><body>
        <div class="detail-pic"><img data-src="https://static.huarenlivewebsite.top/piccdn/olo/tv/205646_image.jpg" /></div>
        <h1 class="slide-info-title">此刻的生活</h1>
        <div class="slide-info"><a href="/vodsearch/year/2026.html">2026</a><a href="/vodsearch/area/%E5%A4%A7%E9%99%86.html">大陆</a><a href="/vodshow/14/class/%E9%83%BD%E5%B8%82.html">都市</a></div>
        <div class="slide-info"><strong>导演 :</strong><a>胡坤</a></div>
        <div class="slide-info"><strong>演员 :</strong><a>唐嫣</a><a>俞飞鸿</a></div>
        <div id="height_limit">测试剧情简介</div>
        <div class="anthology-tab"><a class="swiper-slide">官方📱</a></div>
        <ul class="anthology-list-play"><li><a href="/vodplay/205646-1-1.html">01</a></li></ul>
        <h2 class="this-name">相关影片</h2>
        <div class="public-list-box"><div class="public-list-div"><a class="public-list-exp" href="/voddetail/204755.html" title="今天是太阳雨"><img src="https://static.huarenlivewebsite.top/piccdn/olo/tv/204755_image.jpg" /></a></div><div class="public-list-button"><a class="time-title" href="/voddetail/204755.html" title="今天是太阳雨">今天是太阳雨</a></div></div>
        </body></html>"#;
        let detail = parse_huarenok_detail_html(detail_html, "hrok_205646");
        assert_eq!(detail.id, "205646");
        assert_eq!(detail.score, "6.3");
        assert_eq!(detail.year, "2026");
        assert_eq!(detail.region, "大陆");
        assert_eq!(detail.director, "胡坤");
        assert_eq!(detail.source_groups[0].episodes[0].play_path, "205646-1-1");
        assert_eq!(detail.related_items.len(), 1);
        assert_eq!(detail.related_items[0].id, "204755");

        let player_html = r##"<script>let ConFig={"MesData":{"episodeList":{"url":[{"from":"高性能","sid":1,"url":[{"nid":1}]},{"from":"超清4K[限免]","sid":3,"url":[{"nid":1}]}]}},"mt":"tok123","ad_duration_ms":22000,"url":""},box=$("#player");</script>"##;
        let (inline, mt, ad_ms, lines) =
            extract_huarenok_player_config(player_html, "205646-1-1").unwrap();
        assert_eq!(inline, "");
        assert_eq!(mt, "tok123");
        assert_eq!(ad_ms, 22000);
        assert_eq!(lines.len(), 2);
        assert_eq!(lines[1].play_path, "205646-3-1");
    }

    #[test]
    fn parses_kkys20_detail_and_play_stream_url() {
        assert_eq!(extract_kkys20_vod_id("kkys_337538"), "337538");
        assert_eq!(
            extract_kkys20_vod_id("https://www.kkys20.com/detail/337538.html"),
            "337538"
        );
        assert_eq!(
            extract_kkys20_vod_id("https://www.kkys20.com/play/337538-4-2118510.html"),
            "337538"
        );
        assert_eq!(
            normalize_kkys20_play_path("337538-4-2118510", "337538"),
            "337538-4-2118510"
        );
        assert_eq!(
            normalize_kkys20_play_path("/play/337538-4-2118510.html", "337538"),
            "337538-4-2118510"
        );
        assert_eq!(build_kkys20_category_path("home", 1), "/");
        assert_eq!(build_kkys20_category_path("2", 3), "/show/2------3.html");
        assert_eq!(
            build_kkys20_category_path_with_filters("1", 2, "剧情", "中国大陆", "国语", "2025", "4"),
            "/show/1-%E5%89%A7%E6%83%85-%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86-%E5%9B%BD%E8%AF%AD-2025-4-2.html"
        );
        assert_eq!(build_kkys20_category_path("new", 1), "/label/new.html");
        assert_eq!(build_kkys20_category_path("new", 2), "/new/2.html");

        let show_html = r##"
        <div class="filter-box fs-margin-section">
          <div class="filter-row">
            <div class="filter-row-side"><strong>类型:</strong></div>
            <div class="filter-row-main">
              <a href="/show/1-----3-1.html" class="filter-item filter-item-active">类型</a>
              <a href="/show/1-%E5%89%A7%E6%83%85----3-1.html" class="filter-item ">剧情</a>
            </div>
          </div>
          <div class="filter-row">
            <div class="filter-row-side"><strong>地区:</strong></div>
            <div class="filter-row-main">
              <a href="/show/1-----3-1.html" class="filter-item filter-item-active">地区</a>
              <a href="/show/1--%E4%B8%AD%E5%9B%BD%E5%A4%A7%E9%99%86---3-1.html" class="filter-item ">大陆</a>
            </div>
          </div>
        </div>
        <a href="/detail/337538.html" class="v-item"><div class="v-item-title">泥面人</div></a>
        <div class="pagenation-box fs-margin-section"><a href="/show/1-----3-2.html" class="page-item-next">下一页</a></div>
        "##;
        let show_res = parse_kkys20_category_html(show_html, 1);
        assert_eq!(show_res.total_pages, 2);
        assert_eq!(show_res.filter_groups.len(), 2);
        assert_eq!(show_res.filter_groups[0].key, "class");
        assert_eq!(show_res.filter_groups[0].options[0].label, "全部");
        assert_eq!(show_res.filter_groups[0].options[1].value, "剧情");
        assert_eq!(show_res.filter_groups[1].key, "area");
        assert_eq!(show_res.filter_groups[1].options[1].label, "大陆");
        assert_eq!(show_res.filter_groups[1].options[1].value, "中国大陆");

        let detail_html = r##"
        <html><head><title>不夜港-可可影視</title></head><body>
        <div class="detail-title"><strong>www.kkys20.com</strong><strong>不夜港</strong></div>
        <div class="detail-pic"><img data-original="https://img.kkys20.com/upload/337538.jpg" /></div>
        <div class="detail-tags"><a class="detail-tags-item" href="/channel/2.html">2026</a><a class="detail-tags-item" href="/search?k=大陆">大陆</a></div>
        <div class="detail-desc">繁城故事</div>
        <div class="detail-info-row"><div class="detail-info-row-side">导演</div><div class="detail-info-row-main">张敖</div></div>
        <div class="detail-info-row"><div class="detail-info-row-side">演员</div><div class="detail-info-row-main">阳兵卓, 田轩宁</div></div>
        <div class="detail-info-row"><div class="detail-info-row-side">类型</div><div class="detail-info-row-main">都市</div></div>
        <div class="detail-info-row"><div class="detail-info-row-side">备注</div><div class="detail-info-row-main">更新至14集</div></div>
        <div class="source-list">
          <a href="#" class="source-item active"><span class="source-item-label">4K</span><span class="source-item-sublabel">APP</span></a>
          <a href="#" class="source-item"><span class="source-item-label">蓝光1</span></a>
        </div>
        <div class="episode-list"><a href="/play/337538-4-2118510.html" class="episode-item"><span>第01集</span></a></div>
        <div class="episode-list"><a href="/play/337538-5-2118510.html" class="episode-item"><span>第01集</span></a></div>
        <div class="section-box fs-margin-section">
          <div class="section-header-title">好片推荐</div>
          <a href="/detail/337538.html" class="v-item"><div class="v-item-title">不夜港</div></a>
          <a href="/detail/4954.html" class="v-item"><div class="v-item-title">可可好片推薦</div></a>
        </div>
        </body></html>"##;
        let detail = parse_kkys20_detail_html(detail_html, "kkys_337538");
        assert_eq!(detail.id, "337538");
        assert_eq!(detail.title, "不夜港");
        assert_eq!(detail.year, "2026");
        assert_eq!(detail.region, "大陆");
        assert_eq!(
            detail.poster_url,
            "https://img.kkys20.com/upload/337538.jpg"
        );
        assert_eq!(detail.overview, "繁城故事");
        assert_eq!(detail.director, "张敖");
        assert_eq!(detail.actors, "阳兵卓, 田轩宁");
        assert_eq!(detail.category_name, "都市");
        assert_eq!(detail.updated_at, "更新至14集");
        assert_eq!(detail.related_title, "好片推薦");
        assert_eq!(detail.related_items.len(), 1);
        assert_eq!(detail.related_items[0].id, "4954");
        assert_eq!(detail.related_items[0].title, "可可好片推薦");
        assert_eq!(detail.source_groups.len(), 2);
        assert_eq!(detail.source_groups[0].name, "4K APP");
        assert_eq!(detail.source_groups[1].name, "蓝光1");
        assert_eq!(detail.source_groups[0].episodes.len(), 1);
        assert_eq!(detail.source_groups[0].episodes[0].label, "第01集");
        assert_eq!(
            detail.source_groups[0].episodes[0].play_path,
            "337538-4-2118510"
        );
        assert_eq!(detail.source_groups[0].episodes[0].sid, "4");
        assert_eq!(detail.source_groups[0].episodes[0].nid, "2118510");
        assert_eq!(
            detail.source_groups[1].episodes[0].play_path,
            "337538-5-2118510"
        );

        // APP-only line: playSource embeds an empty src.
        let app_only_html = r#"<script>const playSource = { src: "", type: "hls" };</script>"#;
        assert_eq!(parse_kkys20_play_stream_url(app_only_html), "");

        let play_html = r#"<script>const playSource = { src: "https://cdn.kkys20.com/hls/337538/index.m3u8", type: "hls" };</script>"#;
        assert_eq!(
            parse_kkys20_play_stream_url(play_html),
            "https://cdn.kkys20.com/hls/337538/index.m3u8"
        );
    }

    #[test]
    fn parses_girigiri_list_and_detail_payloads() {
        assert_eq!(extract_girigiri_vod_id("giri_27117"), "27117");
        assert_eq!(
            extract_girigiri_vod_id("https://ani.girigirilove.com/detail/27117"),
            "27117"
        );
        assert_eq!(extract_girigiri_vod_id("27117-0-2"), "27117");
        assert_eq!(
            normalize_girigiri_image_url("upload/vod/20260702-1/cover.webp"),
            "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp"
        );
        assert_eq!(
            normalize_girigiri_image_url("https://jpg.girigirilove.net/upload/a.webp"),
            "https://jpg.girigirilove.com/upload/a.webp"
        );

        let list_payload = json!({
            "code": 1,
            "info": {
                "total": 48,
                "rows": [
                    {
                        "vod_id": 27117,
                        "vod_name": "我家的弟弟们 &amp; 日常",
                        "vod_pic": "upload/vod/20260702-1/cover.webp",
                        "vod_score": "9.0",
                        "vod_remarks": "更新至22集",
                        "vod_actor": "大空直美",
                        "vod_area": "七月",
                        "vod_year": "2026",
                        "vod_blurb": "溫馨家庭喜劇"
                    }
                ]
            }
        });
        let page = parse_girigiri_list_payload(&list_payload, 1, 24, "日番");
        assert_eq!(page.total_pages, 2);
        assert_eq!(page.items.len(), 1);
        assert_eq!(page.items[0].id, "27117");
        assert_eq!(page.items[0].title, "我家的弟弟们 & 日常");
        assert_eq!(
            page.items[0].poster_url,
            "https://jpg.girigirilove.com/upload/vod/20260702-1/cover.webp"
        );
        assert_eq!(page.items[0].category_name, "日番");

        let detail_payload = json!({
            "code": 1,
            "info": {
                "vod_id": 26861,
                "type_id": 21,
                "vod_name": "鬼灭之刃：无限城篇",
                "vod_pic": "upload/vod/2025/cover.webp",
                "vod_score": "9.5",
                "vod_area": "七月",
                "vod_year": "2025",
                "vod_remarks": "1080P",
                "vod_content": "<p>鬼殺隊决战无限城。</p>",
                "vod_play_from": "chs$$$DB",
                "vod_play_url": "第01集$https://akua.girigirilove.com/chs/01/playlist.m3u8#第02集$https://akua.girigirilove.com/chs/02/playlist.m3u8$$$1080P$https://akua.girigirilove.com/db/01/playlist.m3u8"
            }
        });
        let detail = parse_girigiri_detail_payload(&detail_payload, "giri_26861");
        assert_eq!(detail.id, "26861");
        assert_eq!(detail.category_name, "劇場版");
        assert_eq!(detail.overview, "鬼殺隊决战无限城。");
        assert_eq!(detail.source_groups.len(), 2);
        assert_eq!(detail.source_groups[0].name, "chs");
        assert_eq!(detail.source_groups[0].episodes.len(), 2);
        assert_eq!(
            detail.source_groups[0].episodes[0].play_path,
            "https://akua.girigirilove.com/chs/01/playlist.m3u8"
        );
        assert_eq!(detail.source_groups[1].name, "DB");
    }

    #[test]
    fn maps_bgm_subject_and_scores_kazumi_titles() {
        let subj = json!({
            "id": 400602,
            "name": "葬送のフリーレン",
            "name_cn": "葬送的芙莉莲",
            "date": "2023-09-29",
            "eps": 28,
            "platform": "TV",
            "summary": "<p>勇者一行打倒魔王之後。</p>",
            "rating": { "score": 8.6 },
            "images": { "large": "http://lain.bgm.tv/pic/cover/l/12/34/400602.jpg" }
        });
        let mapped = map_bgm_subject_item(&subj);
        assert_eq!(mapped.id, "400602");
        assert_eq!(mapped.title, "葬送的芙莉莲");
        assert_eq!(mapped.score, "8.6");
        assert_eq!(mapped.year, "2023");
        assert_eq!(mapped.status, "全28話");
        assert_eq!(mapped.poster_url, "https://lain.bgm.tv/pic/cover/l/12/34/400602.jpg");
        assert_eq!(mapped.overview, "勇者一行打倒魔王之後。");

        let variants = kazumi_title_variants(&subj);
        assert!(variants.contains(&"葬送的芙莉莲".to_string()));
        assert!(kazumi_score_title("葬送的芙莉莲", &variants) >= 1000);
        assert!(kazumi_score_title("完全無關的作品", &variants) < 220);
    }

    #[test]
    fn maps_xifan_anime_row_and_ids() {
        assert_eq!(extract_xifan_id("xfan_3252"), "3252");
        assert_eq!(
            extract_xifan_id("https://next.xifanacg.com/anime/3252"),
            "3252"
        );
        let row = json!({
            "id": 3252,
            "title": "葬送的芙莉莲 第二季",
            "cover_url": "https://cdn.example.com/3252.jpg",
            "bangumi_score": 8.7,
            "is_finished": false,
            "current_episodes": 10,
            "total_episodes": 12,
            "release_year": 2026,
            "actors": ["种崎敦美", "市之濑加那"],
            "anime_type": { "id": 1, "name": "连载新番" },
            "description": "魔王倒下之後的旅程。"
        });
        let mapped = map_xifan_anime_row(&row, "").unwrap();
        assert_eq!(mapped.id, "3252");
        assert_eq!(mapped.score, "8.7");
        assert_eq!(mapped.status, "更新至第10話");
        assert_eq!(mapped.category_name, "连载新番");
        assert_eq!(mapped.actors, "种崎敦美 / 市之濑加那");
    }

    #[test]
    fn prefixes_kazumi_fallback_items_without_duplication() {
        let base_item = PortalVodItem {
            id: "27204".to_string(),
            key: String::new(),
            title: "新 乱马1/2 第三季".to_string(),
            detail_url: String::new(),
            poster_url: String::new(),
            score: "8.5".to_string(),
            status: "更新至第1集".to_string(),
            actors: String::new(),
            director: String::new(),
            category_name: "日番".to_string(),
            region: String::new(),
            year: "2026".to_string(),
            lang: String::new(),
            cid: String::new(),
            overview: String::new(),
        };
        let giri = to_kazumi_giri_item(base_item.clone());
        assert_eq!(giri.id, "giri_27204");
        assert_eq!(giri.region, "日本");
        assert_eq!(to_kazumi_giri_item(giri.clone()).id, "giri_27204");

        let xifan = to_kazumi_xifan_item(base_item);
        assert_eq!(xifan.id, "xifan_27204");
        assert_eq!(to_kazumi_xifan_item(xifan).id, "xifan_27204");

        let sorted = sort_xifan_sources(vec![
            json!({ "id": 4, "code": "xfxf1", "name": "稀饭新番主线-1" }),
            json!({ "id": 1, "code": "AL", "name": "稀饭新番主线-2" }),
            json!({ "id": 2, "code": "CS", "name": "稀饭备用-1" }),
        ]);
        let codes: Vec<&str> = sorted
            .iter()
            .filter_map(|s| s.get("code").and_then(|v| v.as_str()))
            .collect();
        assert_eq!(codes, vec!["AL", "CS", "xfxf1"]);
    }
}
