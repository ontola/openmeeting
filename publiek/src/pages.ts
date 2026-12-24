import { day, longDate, month, monthLabel, shortDate, time } from './dates.ts';
import type { Council, Doc, Item, Meeting } from './feed.ts';
import { html, type Html } from './html.ts';
import { markdown } from './markdown.ts';
import { search } from './search.ts';

/** What belongs to the site and not to the feed; see README.md. */
export interface Site {
  /** Address of the feed (ODS service document). */
  feed: string;
  /** Link to the council's official accessibility statement. */
  toegankelijkheidsverklaring?: string;
  /** Link to the council's privacy statement. */
  privacyverklaring?: string;
}

export interface Context {
  council: Council;
  site: Site;
  now: Date;
  /** Address of the stylesheet, which changes with its content. */
  style: string;
}

export interface Page {
  title: string;
  /** Which entry of the main navigation this is. */
  nav?: string;
  body: Html;
  status?: number;
}

const meetingUrl = (m: Meeting, item?: Item) =>
  `/vergadering/${encodeURIComponent(m.id)}${item ? `#${anchor(item)}` : ''}`;
const docUrl = (d: Doc) => `/stuk/${encodeURIComponent(d.id)}`;
const anchor = (i: Item) => `punt-${encodeURIComponent(i.id)}`;

const NAV: [string, string][] = [
  ['/', 'Overzicht'],
  ['/vergaderingen', 'Vergaderingen'],
  ['/zoeken', 'Zoeken'],
];

export function layout(page: Page, c: Context): string {
  const { look } = c.council;
  const title = page.title === look.name ? `Vergaderingen van ${look.name}` : `${page.title} - ${look.name}`;
  return html`<!doctype html>
<html lang="nl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<link rel="stylesheet" href="${c.style}">
<link rel="icon" href="${look.logo ?? 'data:,'}">
</head>
<body>
<a class="skip" href="#inhoud">Naar de inhoud</a>
<header>
<div class="wrap"><a class="brand" href="/">${look.logo && html`<img src="${look.logo}" alt="">`}<span>${look.name}</span></a></div>
<nav class="bar" aria-label="Hoofdmenu"><div class="wrap"><ul>
${NAV.map(([href, label]) => html`<li><a href="${href}"${page.nav === href && html` aria-current="page"`}>${label}</a></li>`)}
</ul></div></nav>
</header>
<main id="inhoud" tabindex="-1" class="wrap">
${page.body}
</main>
<footer><div class="wrap"><ul>
${look.contact && html`<li>Vragen? Mail <a href="mailto:${look.contact}">${look.contact}</a></li>`}
<li><a href="/toegankelijkheid">Toegankelijkheid</a></li>
${c.site.privacyverklaring && html`<li><a href="${c.site.privacyverklaring}">Privacyverklaring</a></li>`}
</ul></div></footer>
</body>
</html>`.text;
}

/** Over, or begun so long ago that it must be. */
function past(m: Meeting, now: Date): boolean {
  const end = m.end && m.end > m.start ? m.end.getTime() : m.start.getTime() + 4 * 3_600_000;
  return end <= now.getTime();
}

const times = (m: Meeting) =>
  html`${time(m.start)}${m.end && m.end > m.start && html` tot ${time(m.end)}`} uur`;

function meetingList(meetings: Meeting[], heading: 'h2' | 'h3'): Html {
  return html`<ul class="meetings">${meetings.map(
    (m) => html`<li>
<div class="when"><strong><time datetime="${day(m.start)}">${longDate(m.start)}</time></strong> ${times(m)}</div>
<div class="what">${
      heading === 'h2'
        ? html`<h2><a href="${meetingUrl(m)}">${m.name}</a></h2>`
        : html`<h3><a href="${meetingUrl(m)}">${m.name}</a></h3>`
    }
${m.cancelled && html`<p><span class="tag stop">Gaat niet door</span></p>`}
${m.location && html`<p>${m.location}</p>`}
${m.body && m.body !== m.name && html`<p class="muted">${m.body}</p>`}</div>
</li>`,
  )}</ul>`;
}

const searchForm = (query = '') => html`<form action="/zoeken" role="search">
<div class="field"><label for="q">Zoek in vergaderingen, agendapunten en stukken</label>
<input type="search" id="q" name="q" value="${query}" maxlength="200"></div>
<button>Zoeken</button>
</form>`;

export function home({ council, now }: Context): Page {
  const coming = council.meetings.filter((m) => !past(m, now));
  const recent = council.meetings.filter((m) => past(m, now)).reverse();
  return {
    title: council.look.name,
    nav: '/',
    body: html`<h1>Vergaderingen van ${council.look.name}</h1>
${council.look.text && markdown(council.look.text, 2)}
${searchForm()}
<h2>Komende vergaderingen</h2>
${coming.length > 0 ? meetingList(coming.slice(0, 6), 'h3') : html`<p>Er staan nu geen vergaderingen gepland.</p>`}
${recent.length > 0 && html`<h2>Laatst gehouden</h2>${meetingList(recent.slice(0, 4), 'h3')}`}
<p class="pages"><a href="/vergaderingen">Alle vergaderingen per maand</a></p>`,
  };
}

export function meetings({ council, now }: Context, params: URLSearchParams): Page {
  const bodies = [...new Set(council.meetings.map((m) => m.body).filter(Boolean))].sort((a, b) =>
    a.localeCompare(b, 'nl'),
  );
  const asked = params.get('gremium') ?? '';
  const body = bodies.includes(asked) ? asked : '';
  const all = council.meetings.filter((m) => !body || m.body === body);
  const current = month(now);
  const wanted = params.get('maand') ?? '';
  const chosen = /^[12]\d{3}-(0[1-9]|1[0-2])$/.test(wanted) ? wanted : current;

  // Only months that hold something, plus this month and the chosen one.
  const filled = [...new Set(all.map((m) => month(m.start)))];
  const before = filled.filter((m) => m < chosen).at(-1);
  const after = filled.find((m) => m > chosen);
  const options = [...new Set([...council.meetings.map((m) => month(m.start)), current, chosen])].sort().reverse();
  const link = (m: string) =>
    `/vergaderingen?${new URLSearchParams({ maand: m, ...(body ? { gremium: body } : {}) })}`;
  const shown = all.filter((m) => month(m.start) === chosen);
  const heading = `Vergaderingen in ${monthLabel(chosen)}`;
  return {
    title: body ? `${heading}, ${body}` : heading,
    nav: '/vergaderingen',
    body: html`<h1>${heading}</h1>
<form action="/vergaderingen">
<div class="field"><label for="maand">Maand</label><select id="maand" name="maand">
${options.map((m) => html`<option value="${m}"${m === chosen && html` selected`}>${monthLabel(m)}</option>`)}
</select></div>
${
  bodies.length > 1 &&
  html`<div class="field"><label for="gremium">Wie vergadert</label><select id="gremium" name="gremium">
<option value="">Iedereen</option>
${bodies.map((b) => html`<option value="${b}"${b === body && html` selected`}>${b}</option>`)}
</select></div>`
}
<button>Tonen</button>
</form>
${
  shown.length > 0
    ? meetingList(shown, 'h2')
    : html`<p>Geen vergaderingen in ${monthLabel(chosen)}${body && html` van ${body}`}.</p>`
}
<nav class="pages" aria-label="Andere maanden">
${before && html`<a href="${link(before)}" rel="prev">Eerder: ${monthLabel(before)}</a>`}
${after && html`<a href="${link(after)}" rel="next">Later: ${monthLabel(after)}</a>`}
</nav>`,
  };
}

const KINDS: Record<string, string> = {
  voorstel: 'Voorstel',
  besluitvormingsstuk: 'Besluitvormingsstuk',
  ingekomen_stuk: 'Ingekomen stuk',
  mededeling: 'Mededeling',
  motie: 'Motie',
  amendement: 'Amendement',
  initiatiefvoorstel: 'Initiatiefvoorstel',
  bijlage: 'Bijlage',
};

/** "PDF, 1,2 MB", for a link to a file. */
function fileFacts(d: Doc): string {
  const known: Record<string, string> = {
    'application/pdf': 'PDF',
    'application/msword': 'Word',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'Word',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'Excel',
    'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'PowerPoint',
    'text/html': 'webpagina',
  };
  const size =
    d.size === undefined
      ? ''
      : d.size < 1_000_000
        ? `${Math.max(1, Math.round(d.size / 1000))} kB`
        : `${(d.size / 1_000_000).toLocaleString('nl-NL', { maximumFractionDigits: 1 })} MB`;
  return [known[d.format ?? ''] ?? '', size].filter(Boolean).join(', ');
}

const docList = (docs: Doc[]) => html`<ul class="docs">${docs.map((d) => {
  const kind = KINDS[d.kind];
  return html`<li><a href="${docUrl(d)}">${d.title}</a>${kind && html` <span class="muted">${kind}</span>`}</li>`;
})}</ul>`;

function agendaItem(item: Item, level: 3 | 4): Html {
  const name = html`${item.number && html`${item.number}. `}${item.name}`;
  return html`<li id="${anchor(item)}"${item.heading && html` class="head"`}>
${level === 3 ? html`<h3>${name}</h3>` : html`<h4>${name}</h4>`}
${item.formality && html`<p class="muted">Hamerstuk: besluit zonder bespreking</p>`}
${item.text && markdown(item.text, level === 3 ? 4 : 5)}
${item.docs.length > 0 && docList(item.docs)}
${item.children.length > 0 && html`<ol>${item.children.map((c) => agendaItem(c, 4))}</ol>`}
</li>`;
}

export function meeting(c: Context, id: string): Page {
  const m = c.council.meeting.get(id);
  if (!m) return missing();
  return {
    title: `${m.name}, ${shortDate(m.start)}`,
    body: html`<p class="crumbs"><a href="/vergaderingen?maand=${month(m.start)}">Vergaderingen in ${monthLabel(month(m.start))}</a></p>
<h1>${m.name}</h1>
${m.cancelled && html`<p><span class="tag stop">Deze vergadering gaat niet door</span></p>`}
<dl class="facts">
<dt>Datum</dt><dd><time datetime="${day(m.start)}">${longDate(m.start)}</time></dd>
<dt>Tijd</dt><dd>${times(m)}</dd>
${m.location && html`<dt>Plaats</dt><dd>${m.location}</dd>`}
${m.body && m.body !== m.name && html`<dt>Wie vergadert</dt><dd>${m.body}</dd>`}
</dl>
${m.text && markdown(m.text, 2)}
<h2>Agenda</h2>
${
  m.items.length > 0
    ? html`<ol class="agenda">${m.items.map((i) => agendaItem(i, 3))}</ol>`
    : html`<p>Er is geen agenda gepubliceerd.</p>`
}
${m.docs.length > 0 && html`<h2>Andere stukken bij deze vergadering</h2>${docList(m.docs)}`}`,
  };
}

export function doc(c: Context, id: string): Page {
  const d = c.council.docs.get(id);
  if (!d) return missing();
  const facts = fileFacts(d);
  const date = Date.parse(d.date);
  return {
    title: d.title,
    body: html`<h1>${d.title}</h1>
<dl class="facts">
${KINDS[d.kind] && html`<dt>Soort</dt><dd>${KINDS[d.kind]}</dd>`}
${!Number.isNaN(date) && html`<dt>Datum</dt><dd>${shortDate(new Date(date))}</dd>`}
</dl>
${d.text && markdown(d.text, 2)}
${
  d.url
    ? html`<p><a href="${d.url}">${d.format ? 'Open het bestand' : 'Open het stuk'}${facts && ` (${facts})`}</a></p>`
    : !d.text && html`<p>Bij dit stuk is geen bestand gepubliceerd.</p>`
}
${
  d.places.length > 0 &&
  html`<h2>Op de agenda van</h2>
<ul class="meetings">${d.places.map(
    ({ meeting: m, item }) => html`<li>
<div class="when"><strong><time datetime="${day(m.start)}">${longDate(m.start)}</time></strong></div>
<div class="what"><a href="${meetingUrl(m, item)}">${m.name}</a>${item && html`<p>${item.name}</p>`}</div>
</li>`,
  )}</ul>`
}`,
  };
}

const PER_PAGE = 20;

export function find({ council }: Context, params: URLSearchParams): Page {
  const query = (params.get('q') ?? '').trim().slice(0, 200);
  if (!query) return { title: 'Zoeken', nav: '/zoeken', body: html`<h1>Zoeken</h1>${searchForm()}` };
  const hits = search(council, query);
  const last = Math.max(1, Math.ceil(hits.length / PER_PAGE));
  const page = Math.min(last, Math.max(1, Number.parseInt(params.get('pagina') ?? '', 10) || 1));
  const link = (n: number) => `/zoeken?${new URLSearchParams({ q: query, pagina: `${n}` })}`;
  const count = hits.length === 1 ? '1 resultaat' : `${hits.length} resultaten`;
  return {
    title: `Zoeken naar ${query}, ${count}${last > 1 ? `, pagina ${page} van ${last}` : ''}`,
    nav: '/zoeken',
    body: html`<h1>Zoeken</h1>${searchForm(query)}
<h2>${count} voor “${query}”${last > 1 && html`, pagina ${page} van ${last}`}</h2>
${
  hits.length > 0
    ? html`<ul class="meetings">${hits.slice((page - 1) * PER_PAGE, page * PER_PAGE).map(({ meeting: m, item, doc: d }) => {
        const on = m ?? d!.places[0]?.meeting;
        return html`<li>
<div class="when"><strong>${d ? (KINDS[d.kind] ?? 'Stuk') : item ? 'Agendapunt' : 'Vergadering'}</strong> ${on && shortDate(on.start)}</div>
<div class="what"><a href="${d ? docUrl(d) : meetingUrl(m!, item)}">${d?.title ?? item?.name ?? m!.name}</a>
${(d || item) && on && html`<p class="muted">${on.name}</p>`}</div>
</li>`;
      })}</ul>`
    : html`<p>Probeer een ander woord, of minder woorden. Zoeken kijkt in titels en toelichtingen, niet in de bestanden zelf.</p>`
}
${
  last > 1 &&
  html`<nav class="pages" aria-label="Pagina's met resultaten">
${page > 1 && html`<a href="${link(page - 1)}" rel="prev">Vorige pagina</a>`}
${page < last && html`<a href="${link(page + 1)}" rel="next">Volgende pagina</a>`}
</nav>`
}`,
  };
}

export function accessibility({ council, site }: Context): Page {
  const { contact } = council.look;
  return {
    title: 'Toegankelijkheid',
    body: html`<h1>Toegankelijkheid</h1>
<p>Iedereen moet deze site kunnen gebruiken. Hij is gemaakt volgens de richtlijnen WCAG 2.2, niveau AA. U kunt alles bedienen met het toetsenbord, de tekst vergroten en een schermlezer gebruiken.</p>
${
  site.toegankelijkheidsverklaring
    ? html`<p>Hoe toegankelijk de site is, staat in de <a href="${site.toegankelijkheidsverklaring}">toegankelijkheidsverklaring van ${council.look.name}</a>.</p>`
    : html`<p>De site is automatisch getest. Een onafhankelijk onderzoek is nog niet gedaan.</p>`
}
<h2>Bestanden</h2>
<p>De stukken zelf, zoals PDF-bestanden, komen van de gemeente of van anderen. Niet elk bestand is goed te lezen met een schermlezer.</p>
<h2>Werkt iets niet?</h2>
${
  contact
    ? html`<p>Mail <a href="mailto:${contact}">${contact}</a>. Schrijf erbij op welke pagina u was. U kunt ook vragen om een stuk in een andere vorm.</p>`
    : html`<p>Neem contact op met ${council.look.name}. U kunt ook vragen om een stuk in een andere vorm.</p>`
}`,
  };
}

export function missing(): Page {
  return {
    title: 'Pagina niet gevonden',
    status: 404,
    body: html`<h1>Pagina niet gevonden</h1>
<p>Deze pagina bestaat niet, of wat erop stond is niet meer openbaar.</p>
<p><a href="/vergaderingen">Naar alle vergaderingen</a></p>`,
  };
}
