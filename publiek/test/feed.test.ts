import assert from 'node:assert/strict';
import { test } from 'node:test';
import { build, FeedReader, type FeedRecord } from '../src/feed.ts';

const FEED = 'https://raad.example/sync-feed/x';
const vergadering = (id: string, data: object = {}): FeedRecord => ({
  op: 'upsert',
  resourceType: 'Vergadering',
  resource: { bronidentificatie: id },
  data: { naam: id, geplandeaanvang: '2027-01-20T18:30:00Z', ...data },
});
const agendapunt = (id: string, meeting: string, data: object = {}): FeedRecord => ({
  resourceType: 'Agendapunt',
  resource: { bronidentificatie: id },
  data: { agendapuntnaam: id, vergadering: { bronidentificatie: meeting }, ...data },
});
const stuk = (id: string, data: object = {}): FeedRecord => ({
  resourceType: 'Informatieobject',
  resource: { bronidentificatie: id },
  data: { titel: id, ...data },
});
const ref = (id: string) => ({ bronidentificatie: id });

/** A feed whose log grows, with small pages. */
class Source {
  log: FeedRecord[] = [];
  calls: string[] = [];
  down = false;
  description: object = { organisaties: [{ naam: 'Gemeente Test' }] };
  fetch = async (address: string): Promise<Response> => {
    const url = new URL(address);
    this.calls.push(url.pathname.split('/').at(-1)!);
    if (this.down) return new Response('', { status: 502 });
    const cursor = url.searchParams.get('cursor');
    if (url.pathname.endsWith('/snapshot')) {
      const now = new Map<string, FeedRecord>();
      for (const r of this.log) {
        const key = `${r.resourceType}|${r.resource!.bronidentificatie}`;
        if ((r.op ?? 'upsert') === 'upsert') now.set(key, r);
        else now.delete(key);
      }
      const all = [...now.values()];
      const from = Number(cursor ?? 0);
      return Response.json({
        records: all.slice(from, from + 2),
        feedCursor: `s${this.log.length}`,
        cursor: `${from + 2}`,
        hasMore: from + 2 < all.length,
      });
    }
    if (url.pathname.endsWith('/feed')) {
      const from = Number(cursor?.slice(1));
      if (!cursor?.startsWith('s') || from > this.log.length) return new Response('', { status: 400 });
      const to = Math.min(from + 2, this.log.length);
      return Response.json({ records: this.log.slice(from, to), cursor: `s${to}`, hasMore: to < this.log.length });
    }
    return Response.json(this.description);
  };
}

test('reads the snapshot in pages, then only what changed', async () => {
  const source = new Source();
  source.log = ['a', 'b', 'c', 'd', 'e'].map((id) => vergadering(id));
  const reader = new FeedReader(FEED, { fetch: source.fetch, every: 0 });
  assert.equal((await reader.council()).meetings.length, 5);
  assert.equal(source.calls.filter((c) => c === 'snapshot').length, 3);

  source.calls = [];
  source.log.push(vergadering('a', { naam: 'Nieuwe naam' }), { ...vergadering('b'), op: 'delete', data: undefined }, { ...vergadering('c'), op: 'redact', data: undefined });
  await reader.refresh();
  const council = await reader.council();
  assert.deepEqual(council.meetings.map((m) => m.name).sort(), ['Nieuwe naam', 'd', 'e']);
  assert.ok(!source.calls.includes('snapshot'));
});

test('starts again when the feed no longer knows the cursor', async () => {
  const source = new Source();
  source.log = ['a', 'b', 'c'].map((id) => vergadering(id));
  const reader = new FeedReader(FEED, { fetch: source.fetch, every: 0 });
  await reader.council();
  source.log = [vergadering('z')];
  await reader.refresh();
  assert.deepEqual((await reader.council()).meetings.map((m) => m.id), ['z']);
});

test('keeps the last state while the feed is down, and fails when there is none', async () => {
  const source = new Source();
  source.log = [vergadering('a')];
  const reader = new FeedReader(FEED, { fetch: source.fetch, every: 0 });
  await reader.council();
  source.down = true;
  await assert.rejects(reader.refresh());
  assert.equal((await reader.council()).meetings.length, 1);
  await assert.rejects(new FeedReader(FEED, { fetch: source.fetch }).council());
});

test('a feed that never ends is an error, not a loop', async () => {
  const fetch = async (url: string) =>
    Response.json(url.includes('snapshot') ? { records: [], cursor: 'x', hasMore: true } : {});
  await assert.rejects(new FeedReader(FEED, { fetch }).council(), /no next page/);
});

test('puts items under each other in order, and documents where they belong', () => {
  const c = build({}, [
    vergadering('m'),
    agendapunt('twee', 'm', { geplandvolgnummer: '2' }),
    agendapunt('een', 'm', { geplandvolgnummer: '1' }),
    agendapunt('sub', 'm', { geplandvolgnummer: '3', hoofdagendapunt: ref('een') }),
    agendapunt('wees', 'm', { geplandvolgnummer: '4', hoofdagendapunt: ref('onbekend') }),
    agendapunt('dicht', 'm', { indicatiebesloten: true }),
    stuk('bij punt', { agendapunten: [ref('sub')], vergaderingen: [ref('m')] }),
    stuk('bij vergadering', { vergaderingen: [ref('m'), ref('weg')] }),
    stuk('bij besloten punt', { agendapunten: [ref('dicht')] }),
  ]);
  const m = c.meeting.get('m')!;
  assert.deepEqual(m.items.map((i) => i.id), ['een', 'twee', 'wees']);
  assert.deepEqual(m.items[0]!.children.map((i) => i.id), ['sub']);
  assert.deepEqual(m.items[0]!.children[0]!.docs.map((d) => d.id), ['bij punt']);
  assert.deepEqual(m.docs.map((d) => d.id), ['bij vergadering']);
  assert.equal(c.docs.get('bij punt')!.places.length, 1);
  assert.equal(c.docs.get('bij besloten punt')!.places.length, 0);
});

test('only https addresses become links', () => {
  const c = build({ publiekspagina: { logo: 'http://x.nl/l.png' } }, [
    stuk('a', { bestandsurl: 'javascript:alert(1)', webpaginalink: 'https://raad.example/a' }),
    stuk('b', { bestandsurl: 'http://raad.example/b.pdf' }),
  ]);
  assert.equal(c.docs.get('a')!.url, 'https://raad.example/a');
  assert.equal(c.docs.get('b')!.url, undefined);
  assert.equal(c.look.logo, undefined);
});
