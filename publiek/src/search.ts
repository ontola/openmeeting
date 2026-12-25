import type { Council, Doc, Item, Meeting } from './feed.ts';

export interface Hit {
  meeting?: Meeting;
  item?: Item;
  doc?: Doc;
  at: number;
}

const plain = (s: string): string => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

/** Everything that holds all the words of [query], newest first. */
export function search(council: Council, query: string): Hit[] {
  const words = plain(query).split(/\s+/).filter(Boolean);
  if (words.length === 0) return [];
  const matches = (...parts: string[]) => {
    const text = plain(parts.join(' '));
    return words.every((w) => text.includes(w));
  };
  const hits: Hit[] = [];
  for (const meeting of council.meetings) {
    const at = meeting.start.getTime();
    if (matches(meeting.name, meeting.body, meeting.text)) hits.push({ meeting, at });
    const visit = (item: Item) => {
      if (matches(item.name, item.text)) hits.push({ meeting, item, at });
      item.children.forEach(visit);
    };
    meeting.items.forEach(visit);
  }
  for (const doc of council.docs.values()) {
    if (!matches(doc.title, doc.text)) continue;
    const at = Math.max(...doc.places.map((p) => p.meeting.start.getTime()), Date.parse(doc.date) || 0);
    hits.push({ doc, at });
  }
  return hits.sort((a, b) => b.at - a.at);
}
