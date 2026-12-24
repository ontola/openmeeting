import { readFileSync } from 'node:fs';
import type { Fetch, FeedRecord } from '../src/feed.ts';

/** The week the example was made for: the raad meets on 27 January 2027. */
export const EXAMPLE_NOW = new Date('2027-01-20T14:00:00Z');
export const EXAMPLE_FEED = 'https://eemdal.example/sync-feed/voorbeeld';

const WEEK = 7 * 24 * 3_600_000;
const DATE = /^\d{4}-\d{2}-\d{2}(T[\d:.]+Z)?$/;

/**
 * A feed that answers from vergaderingen.json: the demo council of the app,
 * fictional Eemdal, as `Ods.records` publishes it. Moved whole weeks so that
 * the agenda is always about [now].
 */
export function exampleFeed(now: Date = EXAMPLE_NOW): Fetch {
  const { description, records } = JSON.parse(
    readFileSync(new URL('./vergaderingen.json', import.meta.url), 'utf8'),
    (_, v) => (typeof v === 'string' && DATE.test(v) ? move(v) : v),
  ) as { description: object; records: FeedRecord[] };
  function move(v: string): string {
    const shift = Math.floor((now.getTime() - EXAMPLE_NOW.getTime()) / WEEK) * WEEK;
    const moved = new Date(Date.parse(v) + shift).toISOString();
    return v.length === 10 ? moved.slice(0, 10) : moved;
  }
  return async (url) =>
    Response.json(
      url.includes('/snapshot')
        ? { records, feedCursor: 'c1', hasMore: false }
        : url.includes('/feed?')
          ? { records: [], cursor: 'c1', hasMore: false }
          : description,
    );
}
