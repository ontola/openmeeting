import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createApp } from '../src/app.ts';
import { contrast, PAPER, readable } from '../src/colour.ts';
import { markdown } from '../src/markdown.ts';
import { EXAMPLE_FEED, EXAMPLE_NOW, exampleFeed } from '../voorbeeld/feed.ts';

const app = createApp({ feed: EXAMPLE_FEED }, { fetch: exampleFeed(), now: () => EXAMPLE_NOW });
const get = async (path: string, handle = app) => {
  const response = await handle(new Request(`http://site${path}`));
  return { status: response.status, headers: response.headers, text: await response.text() };
};

test('the front page shows what is coming and what was held', async () => {
  const { status, text } = await get('/');
  assert.equal(status, 200);
  const [, coming, held] = text.split('<h2>');
  assert.match(coming!, /Commissie Ruimte[\s\S]*Gemeenteraad/);
  assert.match(held!, /Commissie Samenleving/);
  assert.match(text, /mailto:griffie@eemdal\.example/);
});

test('times are Dutch times', async () => {
  const { text } = await get('/vergaderingen?maand=2027-01');
  assert.match(text, /woensdag 20 januari 2027<\/time><\/strong> 19:30/);
});

test('every link on the site works', async () => {
  const seen = new Set<string>();
  const queue = ['/', '/zoeken?q=eemdal'];
  while (queue.length > 0) {
    const path = queue.pop()!;
    if (seen.has(path)) continue;
    seen.add(path);
    const { status, text } = await get(path);
    assert.equal(status, 200, path);
    const ids = new Set([...text.matchAll(/ id="([^"]+)"/g)].map((m) => m[1]));
    for (const [, href] of text.matchAll(/href="(\/[^"]*|#[^"]*)"/g)) {
      if (href!.startsWith('#')) assert.ok(ids.has(href!.slice(1)), `${path} ${href}`);
      else queue.push(href!.replaceAll('&amp;', '&').split('#')[0]!);
    }
  }
  assert.ok(seen.size > 20, `${seen.size} pages`);
});

test('the months, and one gremium', async () => {
  const december = await get('/vergaderingen?maand=2026-12&gremium=Gemeenteraad');
  assert.match(december.text, /Vergaderingen in december 2026/);
  assert.match(december.text, /maand=2027-01&amp;gremium=Gemeenteraad/);
  const january = await get('/vergaderingen?maand=2027-01&gremium=Gemeenteraad');
  assert.doesNotMatch(january.text, /<h2><a[^>]*>Commissie Ruimte/);
  // Nonsense falls back to this month and everyone.
  assert.match((await get('/vergaderingen?maand=2027-13&gremium=x')).text, /Vergaderingen in januari 2027/);
});

test('search takes all words, in any order and without accents', async () => {
  assert.match((await get('/zoeken?q=eemdal+OMGEVINGSVISIE')).text, /Raadsvoorstel Omgevingsvisie Eemdal 2040/);
  assert.match((await get('/zoeken?q=zwembadxyz')).text, /0 resultaten/);
  assert.match((await get('/zoeken?q=omgevingsvisi%C3%A9')).text, /Raadsvoorstel Omgevingsvisie/);
});

test('what does not exist, or is broken, is a 404', async () => {
  for (const path of ['/x', '/stuk/x', '/vergadering/%E0%A4%A', '/vergadering/a/b', '/vergaderingen/']) {
    assert.equal((await get(path)).status, 404, path);
  }
});

test('text from the feed and the visitor is never markup', async () => {
  const evil = '"><script>alert(1)</script>';
  const handle = createApp(
    { feed: EXAMPLE_FEED },
    {
      fetch: async (url) =>
        Response.json(
          url.includes('snapshot')
            ? {
                records: [
                  {
                    resourceType: 'Vergadering',
                    resource: { bronidentificatie: evil },
                    data: { naam: evil, locatie: evil, vergadertoelichting: evil, geplandeaanvang: '2027-01-20T18:30:00Z' },
                  },
                ],
              }
            : { organisaties: [{ naam: evil }], publiekspagina: { tekst: evil, contact: evil, kleur: evil } },
        ),
    },
  );
  for (const path of ['/', '/vergaderingen?maand=2027-01', `/vergadering/${encodeURIComponent(evil)}`, `/zoeken?q=${encodeURIComponent(evil)}`, '/toegankelijkheid', '/stijl.css']) {
    const { text, status, headers } = await get(path, handle);
    assert.equal(status, 200, path);
    assert.ok(!text.includes('<script'), path);
    assert.match(headers.get('content-security-policy')!, /default-src 'none'/);
  }
});

test('any colour of a council reads on the page', () => {
  for (const colour of ['#FFFF00', '#FFFFFF', '#000000', '#1F6FA8', '#00FF00', '#808080', 'onzin', undefined]) {
    const accent = readable(colour);
    assert.ok(contrast(accent, PAPER) >= 4.5, `${colour} ${accent}`);
    assert.ok(contrast(accent, '#ffffff') >= 4.5, `${colour} ${accent}`);
  }
  assert.equal(readable('#1F6FA8'), '#1f6fa8'); // already fine: untouched
});

test('a feed that is down on the first visit gives a 503', async () => {
  const handle = createApp({ feed: EXAMPLE_FEED }, { fetch: async () => new Response('', { status: 500 }) });
  assert.equal((await get('/', handle)).status, 503);
});

test('descriptions: headings, lists, bold and safe links', () => {
  const show = (s: string) => markdown(s, 2).text;
  assert.equal(show('**Beslispunten**\n\n1. Een\n2. Twee **vet**'), '<h2>Beslispunten</h2><ol class="list"><li>Een</li><li>Twee <strong>vet</strong></li></ol>');
  assert.equal(show('- a\n  verder\n- b\nNa'), '<ul class="list"><li>a\nverder</li><li>b</li></ul><p class="text">Na</p>');
  assert.equal(show('zie [hier](https://x.nl/a_b_c) en [daar](javascript:x)'), '<p class="text">zie <a href="https://x.nl/a_b_c">hier</a> en [daar](javascript:x)</p>');
  assert.equal(show('2 * 3 * 4 en <b>'), '<p class="text">2 * 3 * 4 en &lt;b&gt;</p>');
  assert.equal(show('12) twaalf'), '<ol class="list" start="12"><li>twaalf</li></ol>');
});
