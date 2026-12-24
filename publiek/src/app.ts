import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { readable } from './colour.ts';
import { FeedReader, type Fetch } from './feed.ts';
import * as pages from './pages.ts';
import type { Context, Page, Site } from './pages.ts';

const css = readFileSync(new URL('./style.css', import.meta.url), 'utf8');
const stylesheet = (colour: string | undefined) => `:root { --accent: ${readable(colour)}; }\n${css}`;

const HEADERS = {
  // No scripts at all. The logo comes from the council's own server.
  'content-security-policy':
    "default-src 'none'; style-src 'self'; img-src https: data:; form-action 'self'; base-uri 'none'; frame-ancestors 'self'",
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
};

const answer = (body: string, type: string, status = 200, cache = 'public, max-age=60') =>
  new Response(body, {
    status,
    headers: { ...HEADERS, 'content-type': `${type}; charset=utf-8`, 'cache-control': cache },
  });

/**
 * The public site of one council, as a function from request to response, so
 * it runs in Node (server.ts) and on any host that speaks Request/Response.
 */
export function createApp(site: Site, options: { fetch?: Fetch; every?: number; now?: () => Date } = {}) {
  const reader = new FeedReader(site.feed, options);
  const now = options.now ?? (() => new Date());

  return async (request: Request): Promise<Response> => {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return answer('Alleen GET', 'text/plain', 405, 'no-store');
    }
    let council;
    try {
      council = await reader.council();
    } catch (e) {
      console.error(`feed ${site.feed}: ${e}`);
      return answer(
        '<!doctype html><html lang="nl"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Even niet bereikbaar</title><main><h1>Even niet bereikbaar</h1><p>De vergaderingen zijn nu niet op te halen. Probeer het over een paar minuten opnieuw.</p></main></html>',
        'text/html',
        503,
        'no-store',
      );
    }
    const url = new URL(request.url);
    const sheet = stylesheet(council.look.color);
    const version = createHash('sha256').update(sheet).digest('hex').slice(0, 12);
    if (url.pathname === '/stijl.css') return answer(sheet, 'text/css', 200, 'public, max-age=86400');

    const context: Context = { council, site, now: now(), style: `/stijl.css?v=${version}` };
    const page = route(url, context);
    return answer(pages.layout(page, context), 'text/html', page.status);
  };
}

function route(url: URL, c: Context): Page {
  const [first = '', id, ...rest] = url.pathname.slice(1).split('/');
  if (rest.length > 0) return pages.missing();
  if (id === undefined) {
    if (first === '') return pages.home(c);
    if (first === 'vergaderingen') return pages.meetings(c, url.searchParams);
    if (first === 'zoeken') return pages.find(c, url.searchParams);
    if (first === 'toegankelijkheid') return pages.accessibility(c);
    return pages.missing();
  }
  let key: string;
  try {
    key = decodeURIComponent(id);
  } catch {
    return pages.missing();
  }
  if (first === 'vergadering') return pages.meeting(c, key);
  if (first === 'stuk') return pages.doc(c, key);
  return pages.missing();
}
