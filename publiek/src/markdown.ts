import { html, Html } from './html.ts';

/**
 * The little Markdown that descriptions hold: paragraphs, headings (also a
 * bold line by itself), lists, bold, italic and links. A heading becomes an
 * `h<level>`, so it fits under the heading above it. Everything else is text.
 */
export function markdown(source: string, level: 2 | 3 | 4 | 5): Html {
  const blocks: Html[] = [];
  let paragraph: string[] = [];
  let list: { ordered: boolean; start: number; items: string[] } | undefined;

  const flush = () => {
    if (paragraph.length > 0) blocks.push(html`<p class="text">${inline(paragraph.join('\n'))}</p>`);
    paragraph = [];
    if (list) {
      const items = list.items.map((i) => html`<li>${inline(i)}</li>`);
      blocks.push(
        list.ordered
          ? html`<ol class="list"${list.start !== 1 && html` start="${list.start}"`}>${items}</ol>`
          : html`<ul class="list">${items}</ul>`,
      );
    }
    list = undefined;
  };

  for (const raw of source.split(/\r?\n/)) {
    const line = raw.trim();
    const heading = /^#{1,6}\s+(.+?)\s*#*$/.exec(line) ?? /^\*\*([^*]+)\*\*:?$/.exec(line);
    const item = /^(?:([-*•])|(\d{1,4})[.)])\s+(.+)$/.exec(line);
    if (line === '') {
      flush();
    } else if (heading) {
      flush();
      const text = inline(heading[1]!.replaceAll('**', ''));
      blocks.push(new Html(`<h${level}>${text.text}</h${level}>`));
    } else if (item) {
      const ordered = item[2] !== undefined;
      if (!list || list.ordered !== ordered) {
        flush();
        list = { ordered, start: Number(item[2] ?? 1), items: [] };
      }
      list.items.push(item[3]!);
    } else if (list && /^\s/.test(raw)) {
      list.items.push(`${list.items.pop()}\n${line}`);
    } else {
      if (list) flush();
      paragraph.push(line);
    }
  }
  flush();
  return html`${blocks}`;
}

const INLINE = /\*\*(.+?)\*\*|(?<!\w)[*_]([^*_\s](?:[^*_]*[^*_\s])?)[*_](?!\w)|\[([^\]]+)\]\((https:\/\/[^\s)]+)\)/gs;

function inline(text: string): Html {
  const parts: (Html | string)[] = [];
  let at = 0;
  for (const m of text.matchAll(INLINE)) {
    parts.push(text.slice(at, m.index));
    at = m.index + m[0].length;
    if (m[1]) parts.push(html`<strong>${m[1]}</strong>`);
    else if (m[2]) parts.push(html`<em>${m[2]}</em>`);
    else parts.push(html`<a href="${m[4]}">${m[3]}</a>`);
  }
  return html`${[...parts, text.slice(at)]}`;
}
