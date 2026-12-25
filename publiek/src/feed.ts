/**
 * Reads an ODS Open Raadsinformatie feed (event polling 0.0.3): the service
 * document, the snapshot once, and after that only what changed. Everything
 * stays in memory; the feed is the source, so there is nothing to back up.
 */

type Json = Record<string, unknown>;

export interface FeedRecord {
  op?: string;
  resourceType?: string;
  resource?: { bronidentificatie?: string };
  data?: Json;
}

export interface Meeting {
  id: string;
  name: string;
  start: Date;
  end?: Date;
  location: string;
  text: string;
  body: string;
  cancelled: boolean;
  items: Item[];
  /** Documents of the meeting itself, not of an agenda item. */
  docs: Doc[];
}

export interface Item {
  id: string;
  name: string;
  number: string;
  text: string;
  heading: boolean;
  /** Decided without debate. */
  formality: boolean;
  children: Item[];
  docs: Doc[];
}

export interface Doc {
  id: string;
  title: string;
  text: string;
  kind: string;
  date: string;
  url?: string;
  /** Only when [url] is the file itself. */
  format?: string;
  size?: number;
  places: { meeting: Meeting; item?: Item }[];
}

export interface Look {
  name: string;
  color?: string;
  logo?: string;
  text?: string;
  contact?: string;
}

export interface Council {
  look: Look;
  /** By start, oldest first. */
  meetings: Meeting[];
  meeting: Map<string, Meeting>;
  docs: Map<string, Doc>;
}

const str = (v: unknown): string => (typeof v === 'string' ? v.trim() : '');
const obj = (v: unknown): Json =>
  v !== null && typeof v === 'object' && !Array.isArray(v) ? (v as Json) : {};
const ids = (v: unknown): string[] =>
  Array.isArray(v) ? v.map((x) => str(obj(x).bronidentificatie)).filter(Boolean) : [];

/** An address a visitor can safely be sent to. */
export function httpsUrl(v: unknown): string | undefined {
  try {
    const url = new URL(str(v));
    return url.protocol === 'https:' ? url.href : undefined;
  } catch {
    return undefined;
  }
}

function date(v: unknown): Date | undefined {
  const at = new Date(str(v));
  return Number.isNaN(at.getTime()) ? undefined : at;
}

/** The council as the pages show it, from the current records. */
export function build(description: Json, records: Iterable<FeedRecord>): Council {
  const of: Record<string, Map<string, Json>> = {
    Vergadering: new Map(),
    Agendapunt: new Map(),
    Informatieobject: new Map(),
  };
  for (const r of records) {
    const id = str(r.resource?.bronidentificatie);
    if (id && r.data) of[r.resourceType ?? '']?.set(id, r.data);
  }

  const items = new Map<string, Item>();
  const itemsOf = new Map<string, { item: Item; order: number; parent: string }[]>();
  for (const [id, d] of of.Agendapunt!) {
    // Never expected in a public feed; if a source sends one, it stays out.
    if (d.indicatiebesloten === true) continue;
    const item: Item = {
      id,
      name: str(d.agendapuntnaam) || 'Agendapunt',
      number: str(d.volgnummer),
      text: str(d.omschrijving),
      heading: str(d.tussenkop) !== '',
      formality: d.indicatiehamerstuk === true,
      children: [],
      docs: [],
    };
    items.set(id, item);
    const meeting = str(obj(d.vergadering).bronidentificatie);
    const list = itemsOf.get(meeting) ?? [];
    list.push({
      item,
      order: Number.parseFloat(str(d.geplandvolgnummer) || str(d.volgnummer)) || 0,
      parent: str(obj(d.hoofdagendapunt).bronidentificatie),
    });
    itemsOf.set(meeting, list);
  }

  const meeting = new Map<string, Meeting>();
  const meetingOfItem = new Map<string, Meeting>();
  for (const [id, d] of of.Vergadering!) {
    const start = date(d.geplandeaanvang) ?? date(d.geplandedatum);
    if (!start) continue;
    const m: Meeting = {
      id,
      name: str(d.naam) || 'Vergadering',
      start,
      end: date(d.geplandeeinde),
      location: str(d.locatie),
      text: str(d.vergadertoelichting),
      body: str(obj(d.georganiseerddoorgremium).gremiumnaam),
      cancelled: str(d.vergaderstatus) === 'geannuleerd',
      items: [],
      docs: [],
    };
    const own = (itemsOf.get(id) ?? []).sort((a, b) => a.order - b.order);
    const here = new Set(own.map((x) => x.item.id));
    for (const { item, parent } of own) {
      meetingOfItem.set(item.id, m);
      const above = parent !== item.id && here.has(parent) ? items.get(parent) : undefined;
      (above ? above.children : m.items).push(item);
    }
    meeting.set(id, m);
  }

  const docs = new Map<string, Doc>();
  for (const [id, d] of of.Informatieobject!) {
    const file = httpsUrl(d.bestandsurl);
    const doc: Doc = {
      id,
      title: str(d.titel) || 'Stuk',
      text: str(d.omschrijving),
      kind: str(d.informatieobjecttype),
      date: str(d.datumingediend),
      url: file ?? httpsUrl(d.webpaginalink),
      format: file ? str(d.formaat) : undefined,
      size: file && typeof d.omvang === 'number' ? d.omvang : undefined,
      places: [],
    };
    for (const i of ids(d.agendapunten)) {
      const item = items.get(i);
      const m = meetingOfItem.get(i);
      if (!item || !m) continue;
      item.docs.push(doc);
      doc.places.push({ meeting: m, item });
    }
    for (const i of ids(d.vergaderingen)) {
      const m = meeting.get(i);
      if (!m || doc.places.some((p) => p.meeting === m)) continue;
      m.docs.push(doc);
      doc.places.push({ meeting: m });
    }
    docs.set(id, doc);
  }

  const first = obj(Array.isArray(description.organisaties) ? description.organisaties[0] : null);
  const page = obj(description.publiekspagina);
  return {
    look: {
      name: str(first.naam) || 'Raadsinformatie',
      color: str(page.kleur) || undefined,
      logo: httpsUrl(page.logo),
      text: str(page.tekst) || undefined,
      contact: str(page.contact) || undefined,
    },
    meetings: [...meeting.values()].sort((a, b) => a.start.getTime() - b.start.getTime()),
    meeting,
    docs,
  };
}

export type Fetch = (url: string) => Promise<Response>;

const overHttp: Fetch = (url) =>
  fetch(url, { headers: { accept: 'application/json' }, signal: AbortSignal.timeout(20_000) });

/** Follows one feed. Ask [council] on every request; it reads at most once per [every] ms. */
export class FeedReader {
  #url: string;
  #fetch: Fetch;
  #every: number;
  #description: Json = {};
  #records = new Map<string, FeedRecord>();
  #cursor: string | undefined;
  /** Records changed since [#council] was built, also when a read broke off. */
  #dirty = true;
  #council: Council | undefined;
  #checked = -Infinity;
  #busy: Promise<void> | undefined;

  constructor(url: string, { fetch = overHttp, every = 60_000 }: { fetch?: Fetch; every?: number } = {}) {
    this.#url = url;
    this.#fetch = fetch;
    this.#every = every;
  }

  /**
   * The council now. The first call waits for the snapshot. After that a
   * visitor never waits, and keeps seeing the last state when the feed is down.
   */
  async council(): Promise<Council> {
    if (performance.now() - this.#checked >= this.#every) {
      this.#busy ??= this.refresh().finally(() => (this.#busy = undefined));
      if (!this.#council) await this.#busy;
      else this.#busy.catch((e) => console.error(`feed ${this.#url}: ${e}`));
    }
    return this.#council!;
  }

  async refresh(): Promise<void> {
    if (this.#council) this.#checked = performance.now();
    const description = await this.#json(this.#url);
    const feed = str(description.feedUrl) || `${this.#url}/feed`;
    const snapshot = str(description.snapshotUrl) || `${this.#url}/snapshot`;
    if (JSON.stringify(description) !== JSON.stringify(this.#description)) this.#dirty = true;
    this.#description = description;
    if (this.#cursor === undefined || !(await this.#follow(feed))) {
      await this.#start(snapshot);
      await this.#follow(feed);
    }
    if (this.#dirty) this.#council = build(description, this.#records.values());
    this.#dirty = false;
    this.#checked = performance.now();
  }

  /** Reads the snapshot into a new set, so a failure halfway changes nothing. */
  async #start(url: string): Promise<void> {
    const records = new Map<string, FeedRecord>();
    let from: string | undefined;
    let cursor: string | undefined;
    do {
      const page = await this.#json(at(url, cursor));
      from ??= str(page.feedCursor);
      apply(records, page.records);
      cursor = page.hasMore === true ? next(cursor, page.cursor) : undefined;
    } while (cursor);
    this.#records = records;
    this.#cursor = from;
    this.#dirty = true;
  }

  /** Reads the changes since the cursor; false when the feed no longer knows it. */
  async #follow(url: string): Promise<boolean> {
    for (;;) {
      const response = await this.#fetch(at(url, this.#cursor));
      if (response.status === 400 || response.status === 410) return false;
      const page = await read(url, response);
      if (apply(this.#records, page.records)) this.#dirty = true;
      const before = this.#cursor;
      this.#cursor = str(page.cursor) || before;
      if (page.hasMore !== true) return true;
      next(before, this.#cursor);
    }
  }

  async #json(url: string): Promise<Json> {
    return read(url, await this.#fetch(url));
  }
}

async function read(url: string, response: Response): Promise<Json> {
  if (!response.ok) throw new Error(`${url} answered ${response.status}`);
  return obj(await response.json());
}

function at(url: string, cursor: string | undefined): string {
  if (!cursor) return url;
  const u = new URL(url);
  u.searchParams.set('cursor', cursor);
  return u.href;
}

/** A page that says there is more must move on, or we would read forever. */
function next(before: string | undefined, cursor: unknown): string {
  const after = str(cursor);
  if (!after || after === before) throw new Error('the feed says there is more, but gives no next page');
  return after;
}

function apply(records: Map<string, FeedRecord>, rows: unknown): boolean {
  if (!Array.isArray(rows)) return false;
  for (const row of rows as FeedRecord[]) {
    const key = `${row.resourceType}|${row.resource?.bronidentificatie}`;
    if ((row.op ?? 'upsert') === 'upsert') records.set(key, row);
    else records.delete(key); // delete and redact: gone from the pages as well
  }
  return rows.length > 0;
}
