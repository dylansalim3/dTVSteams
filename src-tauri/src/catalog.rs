use std::collections::{HashMap, HashSet};
use std::sync::{LazyLock, Mutex};
use std::time::{Duration, Instant};

use regex::Regex;
use scraper::{Html, Selector};
use serde::{Deserialize, Serialize};

const USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
const KNOWN_LOCATIONS: &[&str] = &[
    "台北",
    "新北",
    "基隆",
    "桃園",
    "新竹",
    "苗栗",
    "台中",
    "彰化",
    "南投",
    "雲林",
    "嘉義",
    "台南",
    "高雄",
    "屏東",
    "宜蘭",
    "花蓮",
    "台東",
    "澎湖",
    "金門",
    "馬祖",
    "綠島",
    "蘭嶼",
    "小琉球",
    "日本",
    "韓國",
    "泰國",
    "越南",
    "馬來西亞",
    "新加坡",
    "峇里島",
    "沖繩",
    "北海道",
    "東京",
    "大阪",
    "京都",
    "首爾",
    "曼谷",
    "關西",
    "紐西蘭",
];

static DATE_REGEX: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\d{4}-\d{2}-\d{2}").unwrap());
static STREAM_ATTR_REGEX: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r#"(?i)<(?:source|video)[^>]+src=['"]([^'"]+)['"]"#).unwrap());

static STREAM_CACHE: LazyLock<Mutex<HashMap<String, (String, Instant)>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogPart {
    pub label: String,
    pub stream_url: String,
    pub fallback_stream_url: String,
    pub url: String,
    pub duration: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogEpisode {
    pub id: String,
    pub title: String,
    pub date: String,
    pub url: String,
    pub show_id: String,
    pub show_name: String,
    pub overview: String,
    pub tags: Vec<String>,
    pub duration: String,
    pub backdrop: String,
    pub poster: String,
    pub parts: Vec<CatalogPart>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChannelPageResponse {
    pub ok: bool,
    pub show: String,
    pub page: u32,
    pub total_pages: u32,
    pub episodes: Vec<CatalogEpisode>,
}

pub fn show_meta(show_id: &str) -> (&'static str, &'static str) {
    match show_id.trim() {
        "hunger_games" => ("hunger_games", "飢餓遊戲"),
        "all_stars" => ("all_stars", "全明星運動會"),
        "super_ent" => ("super_ent", "小明星大跟班"),
        "hot_shop" => ("hot_shop", "11點熱吵店"),
        "entertainment_100" => ("entertainment_100", "娛樂百分百"),
        "variety_gathering" => ("variety_gathering", "綜藝大集合"),
        "master_chef" => ("master_chef", "型男大主廚"),
        "variety_new_era" => ("variety_new_era", "綜藝新時代"),
        "hi_come_in" => ("hi_come_in", "嗨! 營業中"),
        "guo_guang" => ("guo_guang", "國光幫幫忙"),
        "queen" => ("queen", "女人我最大"),
        "wto_sisters" => ("wto_sisters", "WTO姐妹會"),
        "super_taste" => ("super_taste", "食尚玩家"),
        "all_star_guide" => ("all_star_guide", "全民星攻略"),
        "dee_girls_talk" => ("dee_girls_talk", "小姐不熙娣"),
        _ => ("mr_player", "綜藝玩很大"),
    }
}

pub fn build_channel_page_url(show_id: &str, page: u32) -> String {
    let safe_page = page.max(1);
    let (norm_id, show_name) = show_meta(show_id);
    let slug = match norm_id {
        "entertainment_100" => "yu-le-bai-fen-bai",
        "variety_gathering" => "variety-gathering",
        "master_chef" => "xing-nan-da-zhu-chu",
        "hi_come_in" => "來吧-營業中",
        "guo_guang" => "guo-guang-bang-bang-mang",
        "queen" => "queen",
        "wto_sisters" => "wto",
        "super_taste" => "super-taste",
        _ => show_name,
    };
    if norm_id == "mr_player" {
        format!(
            "https://srgoideas.com/%e7%b6%9c%e8%97%9d%e7%8e%a9%e5%be%88%e5%a4%a7-2026-11-08-%e5%8f%b0%e5%8c%97-%e6%90%97%e8%9b%8b%e9%ac%bc%e5%88%b0%e4%bd%a0%e5%ae%b6/?lcp_page0={}#lcp_instance_0",
            safe_page
        )
    } else if safe_page <= 1 {
        format!(
            "https://srgoideas.com/category/variety-show/{}/",
            urlencoding::encode(slug)
        )
    } else {
        format!(
            "https://srgoideas.com/category/variety-show/{}/page/{}/",
            urlencoding::encode(slug),
            safe_page
        )
    }
}

fn decode_entities(input: &str) -> String {
    input
        .replace("&amp;", "&")
        .replace("&#038;", "&")
        .replace("&#8211;", "-")
        .replace("&ndash;", "-")
        .replace("&#8212;", "-")
        .replace("&mdash;", "-")
        .replace("&#8217;", "'")
        .replace("&rsquo;", "'")
        .replace("&quot;", "\"")
        .replace("&#8220;", "\"")
        .replace("&#8221;", "\"")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
}

fn extract_location(title: &str) -> String {
    KNOWN_LOCATIONS
        .iter()
        .find(|loc| title.contains(**loc))
        .map(|s| (*s).to_string())
        .unwrap_or_default()
}

fn build_overview(show_id: &str, location: &str) -> String {
    match show_id {
        "hunger_games" => "飢餓遊戲全員挑戰飢餓指數與高難度關卡！充飢美食與殘酷淘汰賽全面引爆！".to_string(),
        "all_stars" => "紅藍兩隊頂尖對決！挑戰各項體育極限，爭奪榮譽總冠軍！".to_string(),
        "super_ent" => "憲哥與Sandy父女聯手主持！麻辣話題與演藝圈八卦獨家大揭密！".to_string(),
        "hot_shop" => "沈玉琳與Melody瘋狂開講！熱門辛辣話題、生活爆笑日常大解密！".to_string(),
        "mr_player" => format!(
            "玩很大全員前進{}展開精采冒險！黃隊與黑隊宿命對決，爆笑遊戲與緊張刺激的命運金球爭奪戰！",
            if location.is_empty() { "台灣" } else { location }
        ),
        _ => format!("{}精彩節目，歡迎收看！", show_meta(show_id).1),
    }
}

pub fn parse_episodes_html(html: &str, show_id: &str) -> Vec<CatalogEpisode> {
    let (norm_id, show_name) = show_meta(show_id);
    let doc = Html::parse_document(html);
    let selector = Selector::parse("ul.lcp_catlist a, .entry-title a, article h2 a").unwrap();

    let filter_keyword = if norm_id == "mr_player" {
        "玩很大"
    } else {
        show_name
    };

    let mut episodes = Vec::new();
    let mut seen = HashSet::new();

    for anchor in doc.select(&selector) {
        let Some(href) = anchor.value().attr("href") else {
            continue;
        };
        let raw_url = decode_entities(href).trim().to_string();
        let raw_title = decode_entities(&anchor.text().collect::<Vec<_>>().join(" "))
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");

        if !raw_url.starts_with("http") || raw_title.is_empty() || !seen.insert(raw_url.clone()) {
            continue;
        }
        if !raw_title.contains(filter_keyword) {
            continue;
        }

        let date = DATE_REGEX
            .find(&raw_title)
            .map(|m| m.as_str().to_string())
            .unwrap_or_default();
        let location = extract_location(&raw_title);
        let clean_url = if raw_url.ends_with('/') {
            raw_url.clone()
        } else {
            format!("{}/", raw_url)
        };

        let mut tags = Vec::new();
        if !location.is_empty() {
            tags.push(location.clone());
        }
        tags.push(show_name.to_string());
        tags.push("熱門推薦".to_string());

        episodes.push(CatalogEpisode {
            id: raw_url.clone(),
            title: raw_title,
            date,
            url: raw_url,
            show_id: norm_id.to_string(),
            show_name: show_name.to_string(),
            overview: build_overview(norm_id, &location),
            tags,
            duration: "1小時 45分".to_string(),
            backdrop: "./media/thumb-default.svg".to_string(),
            poster: "./media/thumb-default.svg".to_string(),
            parts: vec![
                CatalogPart {
                    label: "Part 1".to_string(),
                    stream_url: String::new(),
                    fallback_stream_url: String::new(),
                    url: clean_url.clone(),
                    duration: "35分".to_string(),
                },
                CatalogPart {
                    label: "Part 2".to_string(),
                    stream_url: String::new(),
                    fallback_stream_url: String::new(),
                    url: format!("{}2/", clean_url),
                    duration: "35分".to_string(),
                },
                CatalogPart {
                    label: "Part 3".to_string(),
                    stream_url: String::new(),
                    fallback_stream_url: String::new(),
                    url: format!("{}3/", clean_url),
                    duration: "35分".to_string(),
                },
            ],
        });
    }

    episodes
}

pub fn parse_parts_html(html: &str, base_url: &str) -> Vec<CatalogPart> {
    let doc = Html::parse_document(html);
    let li_sel = Selector::parse("ul.contentlist li").unwrap();
    let a_sel = Selector::parse("a").unwrap();

    let clean_base = if base_url.trim().is_empty() {
        "https://srgoideas.com/"
    } else {
        base_url.trim()
    };

    let resolve_part_url = |raw_href: &str| -> String {
        let h = decode_entities(raw_href).trim().to_string();
        if h.starts_with("http://") || h.starts_with("https://") {
            return h;
        }
        if h.starts_with('/') {
            return format!("https://srgoideas.com{}", h);
        }
        if let Ok(parsed) = reqwest::Url::parse(clean_base) {
            if let Ok(joined) = parsed.join(&h) {
                return joined.to_string();
            }
        }
        clean_base.to_string()
    };

    let mut out = Vec::new();
    for (idx, li) in doc.select(&li_sel).enumerate() {
        if let Some(a) = li.select(&a_sel).next() {
            let label = decode_entities(&a.text().collect::<Vec<_>>().join(" "))
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ");
            let href = a.value().attr("href").unwrap_or("");
            let resolved = if href.trim().is_empty() {
                clean_base.to_string()
            } else {
                resolve_part_url(href)
            };
            if !label.is_empty() {
                out.push(CatalogPart {
                    label,
                    stream_url: String::new(),
                    fallback_stream_url: String::new(),
                    url: resolved,
                    duration: "35分".to_string(),
                });
            }
        } else {
            let label = decode_entities(&li.text().collect::<Vec<_>>().join(" "))
                .split_whitespace()
                .collect::<Vec<_>>()
                .join(" ");
            if !label.is_empty() {
                let fallback_url = if idx == 0 {
                    clean_base.to_string()
                } else {
                    let slash_base = if clean_base.ends_with('/') {
                        clean_base.to_string()
                    } else {
                        format!("{}/", clean_base)
                    };
                    format!("{}{}/", slash_base, idx + 1)
                };
                out.push(CatalogPart {
                    label,
                    stream_url: String::new(),
                    fallback_stream_url: String::new(),
                    url: fallback_url,
                    duration: "35分".to_string(),
                });
            }
        }
    }
    out
}

pub fn extract_stream_url_from_html(html: &str) -> Option<String> {
    let doc = Html::parse_document(html);
    for css in [
        "#playerdiv video source",
        "video source",
        "source[src]",
        "video[src]",
    ] {
        if let Ok(sel) = Selector::parse(css) {
            if let Some(el) = doc.select(&sel).next() {
                if let Some(src) = el.value().attr("src") {
                    let clean = decode_entities(src).trim().to_string();
                    if !clean.is_empty() {
                        return Some(clean);
                    }
                }
            }
        }
    }

    STREAM_ATTR_REGEX
        .captures(html)
        .and_then(|c| c.get(1))
        .map(|m| decode_entities(m.as_str()).trim().to_string())
        .filter(|s| !s.is_empty())
}

pub fn http_client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .user_agent(USER_AGENT)
        .timeout(Duration::from_secs(20))
        .build()
        .map_err(|e| format!("Failed to build HTTP client: {}", e))
}

pub async fn resolve_stream_url_cached(
    page_url: &str,
    force_refresh: bool,
) -> Result<String, String> {
    let key = page_url.trim().to_string();
    if key.is_empty() {
        return Err("Missing pageUrl".to_string());
    }

    if !force_refresh {
        if let Ok(guard) = STREAM_CACHE.lock() {
            if let Some((cached, ts)) = guard.get(&key) {
                if ts.elapsed() < Duration::from_secs(30 * 60) {
                    return Ok(cached.clone());
                }
            }
        }
    }

    let client = http_client()?;
    let res = client
        .get(&key)
        .header(reqwest::header::REFERER, "https://srgoideas.com/")
        .send()
        .await
        .map_err(|e| format!("Request failed for {}: {}", key, e))?;

    if !res.status().is_success() {
        return Err(format!("Upstream HTTP {} for {}", res.status(), key));
    }

    let html = res
        .text()
        .await
        .map_err(|e| format!("Failed reading upstream HTML: {}", e))?;

    let stream_url = match extract_stream_url_from_html(&html) {
        Some(url) => url,
        None => {
            let endpoint = srgo_player_endpoint(&key, &html)
                .ok_or_else(|| "No video source found on episode page".to_string())?;
            let player = client
                .get(endpoint)
                .header(reqwest::header::REFERER, &key)
                .header(reqwest::header::ACCEPT, "application/json")
                .send()
                .await
                .and_then(reqwest::Response::error_for_status)
                .map_err(|err| format!("Unable to load the episode player: {err}"))?
                .json::<serde_json::Value>()
                .await
                .map_err(|err| format!("Unable to read the episode player: {err}"))?;
            player["html"]
                .as_str()
                .and_then(extract_srgo_player_stream)
                .ok_or_else(|| "No video source found in episode player".to_string())?
        }
    };

    if let Ok(mut guard) = STREAM_CACHE.lock() {
        guard.insert(key, (stream_url.clone(), Instant::now()));
    }

    Ok(stream_url)
}

fn srgo_player_endpoint(page_url: &str, html: &str) -> Option<reqwest::Url> {
    let page = reqwest::Url::parse(page_url).ok()?;
    if !matches!(page.host_str(), Some("srgoideas.com" | "www.srgoideas.com")) {
        return None;
    }
    let document = Html::parse_document(html);
    let selector = Selector::parse(".dynamic-stream-player[data-post-id][data-part]").ok()?;
    let player = document.select(&selector).next()?;
    let post_id: u64 = player.value().attr("data-post-id")?.parse().ok()?;
    let part: u32 = player.value().attr("data-part")?.parse().ok()?;
    page.join(&format!("/wp-json/stream/v1/player/{post_id}/{part}")).ok()
}

fn extract_srgo_player_stream(html: &str) -> Option<String> {
    static BACKUP: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r#"\bconst\s+backupUrl\s*=\s*("(?:[^"\\]|\\.)*")"#).unwrap()
    });
    BACKUP
        .captures(html)
        .and_then(|captures| serde_json::from_str::<String>(&captures[1]).ok())
        .filter(|url| url.starts_with("https://") || url.starts_with("http://"))
        .map(|url| decode_entities(&url))
        .or_else(|| extract_stream_url_from_html(html))
}

#[tauri::command]
pub async fn fetch_channel_page(show_id: String, page: u32) -> Result<ChannelPageResponse, String> {
    let (norm_id, _) = show_meta(&show_id);
    let safe_page = page.max(1);
    let target_url = build_channel_page_url(norm_id, safe_page);

    let client = http_client()?;
    let res = client
        .get(&target_url)
        .header(reqwest::header::REFERER, "https://srgoideas.com/")
        .send()
        .await
        .map_err(|e| format!("Failed to fetch catalog: {}", e))?;

    if !res.status().is_success() {
        return Err(format!("Upstream catalog HTTP {}", res.status()));
    }

    let html = res
        .text()
        .await
        .map_err(|e| format!("Failed reading catalog HTML: {}", e))?;
    let episodes = parse_episodes_html(&html, norm_id);

    Ok(ChannelPageResponse {
        ok: true,
        show: norm_id.to_string(),
        page: safe_page,
        total_pages: 64,
        episodes,
    })
}

#[tauri::command]
pub async fn resolve_part_stream(
    page_url: String,
    force_refresh: Option<bool>,
) -> Result<String, String> {
    resolve_stream_url_cached(&page_url, force_refresh.unwrap_or(false)).await
}

#[tauri::command]
pub async fn fetch_episode_parts(episode_url: String) -> Result<Vec<CatalogPart>, String> {
    let clean = episode_url.trim().to_string();
    if clean.is_empty() {
        return Err("Missing episodeUrl".to_string());
    }
    let client = http_client()?;
    let res = client
        .get(&clean)
        .header(reqwest::header::REFERER, "https://srgoideas.com/")
        .send()
        .await
        .map_err(|e| format!("Failed fetching parts for {}: {}", clean, e))?;

    if !res.status().is_success() {
        return Err(format!("Upstream parts HTTP {}", res.status()));
    }
    let html = res
        .text()
        .await
        .map_err(|e| format!("Failed reading parts HTML: {}", e))?;
    Ok(parse_parts_html(&html, &clean))
}

/// A YouTube/Dailymotion player embedded in a catalog page. srgoideas
/// publishes shows such as 全民星攻略 only this way, so there is no direct
/// stream to play; the UI shows the provider's own player instead.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogEmbed {
    pub provider: String,
    pub video_id: String,
    pub watch_url: String,
    pub embed_url: String,
}

static DAILYMOTION_ID: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r#"dailymotion\.com/(?:embed/video/|video/|player/[^"'\s<>]*?[?&](?:amp;)?video=)([A-Za-z0-9]+)"#).unwrap()
});
static YOUTUBE_ID: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?:youtube(?:-nocookie)?\.com/(?:embed/|watch\?v=)|youtu\.be/)([A-Za-z0-9_-]{11})").unwrap()
});

pub fn parse_embed_html(html: &str) -> Option<CatalogEmbed> {
    let doc = Html::parse_document(html);
    let player = Selector::parse("#playerdiv").unwrap();
    let scope = doc
        .select(&player)
        .next()
        .map(|el| el.html())
        .unwrap_or_else(|| html.to_string());
    if let Some(id) = DAILYMOTION_ID.captures(&scope).and_then(|c| c.get(1)) {
        let id = id.as_str();
        return Some(CatalogEmbed {
            provider: "dailymotion".into(),
            video_id: id.into(),
            watch_url: format!("https://www.dailymotion.com/video/{id}"),
            embed_url: format!("https://geo.dailymotion.com/player.html?video={id}"),
        });
    }
    YOUTUBE_ID.captures(&scope).and_then(|c| c.get(1)).map(|id| {
        let id = id.as_str();
        CatalogEmbed {
            provider: "youtube".into(),
            video_id: id.into(),
            watch_url: format!("https://www.youtube.com/watch?v={id}"),
            embed_url: format!("https://www.youtube-nocookie.com/embed/{id}"),
        }
    })
}

#[tauri::command]
pub async fn resolve_part_embed(page_url: String) -> Result<Option<CatalogEmbed>, String> {
    let clean = page_url.trim().to_string();
    if !clean.contains("srgoideas.com") {
        return Ok(None);
    }
    let res = http_client()?
        .get(&clean)
        .header(reqwest::header::REFERER, "https://srgoideas.com/")
        .send()
        .await
        .map_err(|e| format!("Failed fetching {}: {}", clean, e))?;
    if !res.status().is_success() {
        return Ok(None);
    }
    let html = res.text().await.map_err(|e| e.to_string())?;
    Ok(parse_embed_html(&html))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_lcp_and_entry_title_episodes() {
        let html = r#"
        <html><body>
          <ul class="lcp_catlist">
            <li><a href="https://srgoideas.com/mr-player-2026-11-08/">綜藝玩很大 2026-11-08 台北 搗蛋鬼到你家</a></li>
            <li><a href="https://srgoideas.com/other-link/">廣告連結</a></li>
          </ul>
        </body></html>
        "#;
        let eps = parse_episodes_html(html, "mr_player");
        assert_eq!(eps.len(), 1);
        assert_eq!(eps[0].date, "2026-11-08");
        assert_eq!(eps[0].parts.len(), 3);
        assert_eq!(
            eps[0].parts[1].url,
            "https://srgoideas.com/mr-player-2026-11-08/2/"
        );
        assert!(eps[0].tags.contains(&"台北".to_string()));
    }

    #[test]
    fn extracts_playerdiv_stream_and_decodes_amp() {
        let html = r#"
        <div id="playerdiv">
          <video controls>
            <source src="https://cdn.example.com/video.mp4?token=abc&amp;exp=999" type="video/mp4" />
          </video>
        </div>
        "#;
        let extracted = extract_stream_url_from_html(html);
        assert_eq!(
            extracted.as_deref(),
            Some("https://cdn.example.com/video.mp4?token=abc&exp=999")
        );
    }

    #[test]
    fn builds_expected_show_urls() {
        assert!(build_channel_page_url("mr_player", 2).contains("lcp_page0=2"));
        assert_eq!(
            build_channel_page_url("hunger_games", 1),
            "https://srgoideas.com/category/variety-show/%E9%A3%A2%E9%A4%93%E9%81%8A%E6%88%B2/"
        );
        assert!(build_channel_page_url("hot_shop", 3).ends_with("/page/3/"));
    }

    #[test]
    fn expanded_shows_use_their_own_catalog_and_episode_identity() {
        for (id, name, slug) in [
            ("entertainment_100", "娛樂百分百", "yu-le-bai-fen-bai"),
            ("variety_gathering", "綜藝大集合", "variety-gathering"),
            ("master_chef", "型男大主廚", "xing-nan-da-zhu-chu"),
            ("variety_new_era", "綜藝新時代", "綜藝新時代"),
            ("hi_come_in", "嗨! 營業中", "來吧-營業中"),
            ("guo_guang", "國光幫幫忙", "guo-guang-bang-bang-mang"),
            ("queen", "女人我最大", "queen"),
            ("wto_sisters", "WTO姐妹會", "wto"),
            ("super_taste", "食尚玩家", "super-taste"),
            ("all_star_guide", "全民星攻略", "全民星攻略"),
            ("dee_girls_talk", "小姐不熙娣", "小姐不熙娣"),
        ] {
            let expected = format!("https://srgoideas.com/category/variety-show/{}/page/2/", urlencoding::encode(slug));
            assert_eq!(build_channel_page_url(id, 2), expected);
            let html = format!(r#"<h2 class="entry-title"><a href="https://srgoideas.com/episode/">{} 2026-12-01</a></h2>"#, name);
            let episodes = parse_episodes_html(&html, id);
            assert_eq!(episodes.len(), 1, "{}", id);
            assert_eq!(episodes[0].show_id, id);
            assert_eq!(episodes[0].show_name, name);
            assert!(!episodes[0].overview.contains("玩很大"));
        }
    }

    #[test]
    fn parses_youtube_and_dailymotion_embeds_in_player_only() {
        let yt = parse_embed_html(r#"<div id="playerdiv"><iframe src="https://www.youtube.com/embed/aV3ojhw0Cn0?autoplay=1&#038;rel=0"></iframe></div>"#).unwrap();
        assert_eq!(yt.watch_url, "https://www.youtube.com/watch?v=aV3ojhw0Cn0");
        let dm = parse_embed_html(r#"<div id="playerdiv"><span data-iframe="&lt;iframe src=&quot;https://geo.dailymotion.com/player/xtv3w.html?video=k38AeJsGmWKi5NCAS84&quot;&gt;"></span></div>"#).unwrap();
        assert_eq!(dm.provider, "dailymotion");
        assert_eq!(dm.video_id, "k38AeJsGmWKi5NCAS84");
        assert!(parse_embed_html(r#"<div id="playerdiv"><video src="a.mp4"></video></div><aside><iframe src="https://www.youtube.com/embed/aV3ojhw0Cn0"></iframe></aside>"#).is_none());
    }

    #[test]
    fn parses_contentlist_parts_and_resolves_urls() {
        let html = r#"
        <ul class="contentlist">
          <li>Part 1</li>
          <li><a href="/ep-test/2/">Part 2</a></li>
        </ul>
        "#;
        let parts = parse_parts_html(html, "https://srgoideas.com/ep-test/");
        assert_eq!(parts.len(), 2);
        assert_eq!(parts[0].label, "Part 1");
        assert_eq!(parts[0].url, "https://srgoideas.com/ep-test/");
        assert_eq!(parts[1].label, "Part 2");
        assert_eq!(parts[1].url, "https://srgoideas.com/ep-test/2/");
    }
}
