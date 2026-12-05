use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};

use regex::Regex;
use reqwest::header::{HeaderMap, HeaderValue, ACCEPT, ACCEPT_LANGUAGE, CONTENT_TYPE, ORIGIN, REFERER};
use scraper::{ElementRef, Html, Selector};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::catalog::http_client;

pub const DUBOKU_BASE: &str = "https://www.dbku.tv";
pub const DBKK_BASE: &str = "https://www.dbkk.cc";
pub const KUBB_WEB_BASE: &str = "https://www.kubb.tv";
pub const KUBB_M10_BASE: &str = "https://m10.kubb.tv";
pub const KUBB_RANK_BASE: &str = "https://rankv21.kubb.tv";
pub const XIAOBAO_BASE: &str = "https://www.xiaobaotv.tv";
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
pub struct PortalPlayResult {
    pub stream_url: String,
    pub referer: String,
    pub is_hls: bool,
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
            });
        }
    }
    Err("無法解析 Kubb 串流位址".to_string())
}

// ---------- Xiaobao TV Client & Parsers ----------

pub fn extract_xiaobao_vod_id(input: &str) -> String {
    let trimmed = input.trim();
    if let Some(rest) = trimmed.strip_prefix("xbtv_") {
        if rest.chars().all(|c| c.is_ascii_digit()) && !rest.is_empty() {
            return rest.to_string();
        }
    }
    if let Some(c) = Regex::new(r"/movie/detail/(\d+)\.html")
        .ok()
        .and_then(|r| r.captures(trimmed))
    {
        return c[1].to_string();
    }
    if let Some(c) = Regex::new(r"/movie/play/(\d+)-\d+-\d+\.html")
        .ok()
        .and_then(|r| r.captures(trimmed))
    {
        return c[1].to_string();
    }
    trimmed.to_string()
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
        if href.is_empty() || !href.contains("/movie/detail/") {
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
            detail_url: resolve_abs(href, XIAOBAO_BASE),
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
    let re_type = Regex::new(r"/movie/(?:type|show)/(\d+)").unwrap();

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
        let type_id = re_type
            .captures(more_href)
            .and_then(|c| c[1].parse::<i64>().ok())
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
    let re_type = Regex::new(r"/movie/(?:type|show)/(\d+)").unwrap();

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
        let type_id = re_type
            .captures(more_href)
            .and_then(|c| c[1].parse::<i64>().ok())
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
            if href.is_empty() || !href.contains("/movie/detail/") {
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
                detail_url: resolve_abs(href, XIAOBAO_BASE),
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
                Regex::new(r"/movie/show/(\d+)")
                    .ok()
                    .and_then(|r| r.captures(href))
                    .map(|c| c[1].to_string())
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
        if href.is_empty() || !href.contains("/movie/detail/") {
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
            detail_url: resolve_abs(href, XIAOBAO_BASE),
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
    let re_xb_play = Regex::new(r"/movie/play/\d+-(\d+)-(\d+)\.html").unwrap();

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
                if let Some(c) = re_xb_play.captures(href) {
                    if seen_eps.insert(href.to_string()) {
                        eps.push(PortalEpisodeLink {
                            label,
                            play_path: href.to_string(),
                            sid: c[1].to_string(),
                            nid: c[2].to_string(),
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
        .get(format!("{}/label/new.html", XIAOBAO_BASE))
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
    let mut segments = vec![format!("{}/movie/show/{}", XIAOBAO_BASE, effective_id)];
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
        format!("{}/search.html?wd={}", XIAOBAO_BASE, urlencoding::encode(trimmed))
    } else {
        format!(
            "{}/search/page/{}/wd/{}.html",
            XIAOBAO_BASE,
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
    let url = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_string()
    } else if trimmed.starts_with('/') {
        format!("{}{}", XIAOBAO_BASE, trimmed)
    } else {
        format!("{}/movie/detail/{}.html", XIAOBAO_BASE, clean_id)
    };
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
    } else if trimmed.starts_with('/') {
        format!("{}{}", XIAOBAO_BASE, trimmed)
    } else {
        format!("{}/movie/play/{}.html", XIAOBAO_BASE, trimmed)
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
    })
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
        assert_eq!(info.variants[0].url, "https://cdn.example.com/hd/index.m3u8");

        let media = "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:5.5,\nseg0.ts\n#EXTINF:4.5,\nseg1.ts\n";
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
        assert_eq!(sections[0].items[0].poster_url, "https://www.xiaobaotv.tv/upload/vod/poster.jpg");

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
        assert_eq!(ids, vec!["202620546", "202627840", "201957352", "200713126", "203073913"]);
    }
}
