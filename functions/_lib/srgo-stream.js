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
