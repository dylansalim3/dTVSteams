import { test } from 'vitest';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { SHOW_CHANNELS } from '../src/react/channels.ts';
import { onRequestGet } from '../functions/api/episodes.js';

test('every show channel ships a real poster icon (no generic thumbnail fallback)', () => {
  for (const ch of SHOW_CHANNELS) {
    assert.match(ch.poster, /^\.\/media\/shows\/[a-z0-9_]+\.jpg$/, `${ch.id} poster should be a show icon`);
    assert.equal(fs.existsSync(new URL(`../public/${ch.poster.slice(2)}`, import.meta.url)), true, `${ch.id} icon missing on disk`);
    assert.equal(fs.existsSync(new URL(`../flutter_app/assets/media/shows/${ch.id}.jpg`, import.meta.url)), true, `${ch.id} flutter icon missing`);
    assert.equal(fs.existsSync(new URL(`../tv-app/src/main/res/drawable/show_${ch.id}.jpg`, import.meta.url)), true, `${ch.id} tv drawable missing`);
  }
});

test('new shows fetch their own category and return matching episodes', async () => {
  const originalFetch = globalThis.fetch;
  try {
    for (const [id, name, slug] of [
      ['entertainment_100', '娛樂百分百', 'yu-le-bai-fen-bai'],
      ['variety_gathering', '綜藝大集合', 'variety-gathering'],
      ['master_chef', '型男大主廚', 'xing-nan-da-zhu-chu'],
      ['variety_new_era', '綜藝新時代', '綜藝新時代'],
      ['hi_come_in', '嗨! 營業中', '來吧-營業中'],
      ['guo_guang', '國光幫幫忙', 'guo-guang-bang-bang-mang'],
      ['queen', '女人我最大', 'queen'],
      ['wto_sisters', 'WTO姐妹會', 'wto'],
      ['super_taste', '食尚玩家', 'super-taste'],
      ['all_star_guide', '全民星攻略', '全民星攻略'],
      ['dee_girls_talk', '小姐不熙娣', '小姐不熙娣'],
    ]) {
      let fetchedUrl;
      globalThis.fetch = async (url) => {
        fetchedUrl = url;
        return new Response(`<h2 class="entry-title"><a href="https://srgoideas.com/episode/">${name} 2026-12-01</a></h2>`);
      };
      const response = await onRequestGet({ request: new Request(`https://example.com/api/episodes?show=${id}&page=2`) });
      const data = await response.json();
      assert.equal(fetchedUrl, `https://srgoideas.com/category/variety-show/${encodeURIComponent(slug)}/page/2/`);
      assert.equal(data.show, id);
      assert.equal(data.episodes[0].showName, name);
      assert.doesNotMatch(data.episodes[0].overview, /玩很大/);
    }
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('category listings use episode headings without pulling in sidebar links', async () => {
  const originalFetch = globalThis.fetch;
  try {
    globalThis.fetch = async () => new Response(`
      <h1 class="entry-title"><a href="https://srgoideas.com/queen-episode/">女人我最大 2026-12-10</a></h1>
      <aside><a href="https://srgoideas.com/queen-sidebar/">女人我最大 unrelated sidebar</a></aside>`);
    const response = await onRequestGet({ request: new Request('https://example.com/api/episodes?show=queen') });
    const data = await response.json();
    assert.deepEqual(data.episodes.map((episode) => episode.title), ['女人我最大 2026-12-10']);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
