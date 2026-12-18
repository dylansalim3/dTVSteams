function extractStreamUrl(html) {
  const match =
    html.match(/id=["']playerdiv["'][\s\S]*?<video[\s\S]*?<source[^>]+src=['"]([^'"]+)['"]/i) ||
    html.match(/<video[\s\S]*?<source[^>]+src=['"]([^'"]+)['"]/i) ||
    html.match(/<source[^>]+src=['"]([^'"]+)['"]/i) ||
    html.match(/<video[^>]+src=['"]([^'"]+)['"]/i);
  return match?.[1].trim().replace(/&amp;/g, "&") || null;
}

export async function resolveSrgoStream(html, pageUrl, headers = {}) {
  const embedded = extractStreamUrl(html);
  if (embedded) return embedded;

  const page = new URL(pageUrl);
  if (page.hostname !== "srgoideas.com" && page.hostname !== "www.srgoideas.com") return null;
  const player = html.match(/<div\b[^>]*class=["'][^"']*\bdynamic-stream-player\b[^"']*["'][^>]*>/i)?.[0];
  if (!player) return null;
  const postId = player.match(/\bdata-post-id=["'](\d+)["']/i)?.[1];
  const part = player.match(/\bdata-part=["'](\d+)["']/i)?.[1];
  if (!postId || !part) return null;

  const response = await fetch(new URL(`/wp-json/stream/v1/player/${postId}/${part}`, page), {
    headers: { ...headers, Accept: "application/json", Referer: page.href },
    signal: AbortSignal.timeout(8000),
  });
  if (!response.ok) return null;
  const data = await response.json();
  if (typeof data?.html !== "string") return null;
  // The provider's primary CDN URL can be missing even when its backup works.
  const backup = data.html.match(/\bconst\s+backupUrl\s*=\s*("(?:[^"\\]|\\.)*")/i)?.[1];
  if (backup) {
    try {
      const url = JSON.parse(backup);
      if (/^https?:\/\//i.test(url)) return url.replace(/&amp;/g, "&");
    } catch {}
  }
  return extractStreamUrl(data.html);
}

const DAILYMOTION_ID = /dailymotion\.com\/(?:embed\/video\/|video\/|player\/[^"'\s<>]*?[?&](?:amp;)?video=)([A-Za-z0-9]+)/;
const YOUTUBE_ID = /(?:youtube(?:-nocookie)?\.com\/(?:embed\/|watch\?v=)|youtu\.be\/)([A-Za-z0-9_-]{11})/;

/** Returns the markup of `#playerdiv`, so sidebar embeds are ignored. */
function playerDivHtml(html) {
  const start = html.search(/<div\b[^>]*\bid=["']playerdiv["']/i);
  if (start < 0) return null;
  const tags = /<(\/?)div\b[^>]*>/gi;
  tags.lastIndex = start;
  let depth = 0;
  for (let m = tags.exec(html); m; m = tags.exec(html)) {
    depth += m[1] ? -1 : 1;
    if (depth === 0) return html.slice(start, tags.lastIndex);
  }
  return html.slice(start);
}

/**
 * Finds a YouTube/Dailymotion player in the page's #playerdiv. srgoideas
 * publishes shows such as 全民星攻略 only this way, so there is no direct
 * stream; the client shows the provider's own player instead.
 */
export function parseEmbed(html) {
  const scope = playerDivHtml(html) ?? html;
  const dm = scope.match(DAILYMOTION_ID)?.[1];
  if (dm) {
    return {
      provider: "dailymotion",
      videoId: dm,
      watchUrl: `https://www.dailymotion.com/video/${dm}`,
      embedUrl: `https://geo.dailymotion.com/player.html?video=${dm}`,
    };
  }
  const yt = scope.match(YOUTUBE_ID)?.[1];
  if (yt) {
    return {
      provider: "youtube",
      videoId: yt,
      watchUrl: `https://www.youtube.com/watch?v=${yt}`,
      embedUrl: `https://www.youtube-nocookie.com/embed/${yt}`,
    };
  }
  return null;
}
