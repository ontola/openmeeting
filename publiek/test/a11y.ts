/** WCAG 2.2 A and AA, as far as a browser can check it by itself. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import type { AddressInfo } from 'node:net';
import { after, before, test } from 'node:test';
import { chromium, type Browser, type Page } from 'playwright';
import { createApp } from '../src/app.ts';
import { serve } from '../src/node.ts';
import { EXAMPLE_FEED, EXAMPLE_NOW, exampleFeed } from '../voorbeeld/feed.ts';

const axe = readFileSync(createRequire(import.meta.url).resolve('axe-core/axe.min.js'), 'utf8');
const PATHS = [
  '/',
  '/vergaderingen',
  '/vergaderingen?maand=2026-11',
  '/vergadering/eemdal-66',
  '/stuk/eemdal-68',
  '/zoeken',
  '/zoeken?q=eemdal',
  '/zoeken?q=niets',
  '/toegankelijkheid',
  '/bestaat-niet',
];

let browser: Browser;
let base: string;
let stop: () => void;

before(async () => {
  const feed = exampleFeed();
  const all = JSON.parse(await (await feed(`${EXAMPLE_FEED}/snapshot`)).text()).records as {
    resourceType: string;
    resource: { bronidentificatie: string };
    data: { agendapunten: unknown[] };
  }[];
  // The meeting with the longest agenda, and every document.
  const longest = all
    .filter((r) => r.resourceType === 'Vergadering')
    .sort((a, b) => b.data.agendapunten.length - a.data.agendapunten.length)[0]!;
  PATHS.push(`/vergadering/${longest.resource.bronidentificatie}`);
  for (const r of all) {
    if (r.resourceType === 'Informatieobject') PATHS.push(`/stuk/${r.resource.bronidentificatie}`);
  }
  const server = await serve(createApp({ feed: EXAMPLE_FEED }, { fetch: feed, now: () => EXAMPLE_NOW }), 0);
  base = `http://localhost:${(server.address() as AddressInfo).port}`;
  stop = () => server.close();
  browser = await chromium.launch();
});
after(async () => {
  await browser?.close();
  stop?.();
});

const overflow = (page: Page) =>
  page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);

for (const width of [320, 1280]) {
  test(`no WCAG errors, and nothing off the page, at ${width} px`, async () => {
    // axe is added from outside the page, whose own policy allows no scripts.
    const context = await browser.newContext({ viewport: { width, height: 800 }, bypassCSP: true });
    const page = await context.newPage();
    for (const path of PATHS) {
      await page.goto(base + path);
      await page.addScriptTag({ content: axe });
      const found = await page.evaluate(async () => {
        const result = await (globalThis as any).axe.run(document, {
          runOnly: ['wcag2a', 'wcag2aa', 'wcag21a', 'wcag21aa', 'wcag22aa', 'best-practice'],
        });
        return result.violations.map((v: any) => `${v.id}: ${v.nodes.map((n: any) => n.html).join(' | ')}`);
      });
      assert.deepEqual(found, [], path);
      assert.ok((await overflow(page)) <= 0, `${path} scrolls sideways`);

      // 1.4.4 and 1.4.12: text at 200% and with wide spacing still fits.
      if (width === 1280) {
        await page.addStyleTag({
          content:
            'html{font-size:200%!important}*{line-height:1.5!important;letter-spacing:.12em!important;word-spacing:.16em!important}',
        });
        assert.ok((await overflow(page)) <= 0, `${path} scrolls sideways with large text`);
      }
    }
    await context.close();
  });
}

test('works with the keyboard, without scripts', async () => {
  const context = await browser.newContext({ javaScriptEnabled: true });
  const page = await context.newPage();
  await page.goto(base);
  await page.keyboard.press('Tab');
  const focus = () => page.evaluate(() => document.activeElement?.textContent?.trim());
  assert.equal(await focus(), 'Naar de inhoud');
  assert.ok(await page.locator('.skip').isVisible());
  await page.keyboard.press('Enter');
  await page.keyboard.press('Tab');
  assert.equal(await page.evaluate(() => document.activeElement?.id), 'q');
  await page.keyboard.type('omgevingsvisie');
  await page.keyboard.press('Enter');
  await page.waitForURL('**/zoeken?q=omgevingsvisie');
  assert.match(await page.title(), /^Zoeken naar omgevingsvisie, \d+ resulta/);
  assert.equal(await page.locator('script').count(), 0);
  await context.close();
});

test('everything that takes the focus shows it', async () => {
  const page = await browser.newPage();
  await page.goto(`${base}/vergaderingen`);
  const count = await page.locator('a, button, input, select').count();
  for (let i = 0; i < count; i++) {
    await page.keyboard.press('Tab');
    const outline = await page.evaluate(() => {
      const style = getComputedStyle(document.activeElement!);
      return `${style.outlineStyle} ${Number.parseFloat(style.outlineWidth) >= 2}`;
    });
    assert.equal(outline, 'solid true');
  }
  await page.close();
});
