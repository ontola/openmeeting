import { createApp } from './app.ts';
import { serve } from './node.ts';

const { FEED, TOEGANKELIJKHEIDSVERKLARING, PRIVACYVERKLARING, PORT } = process.env;
if (!FEED) {
  console.error('Zet FEED op het adres van de openbare lijst, zoals https://…/sync-feed/…');
  process.exit(1);
}
const port = Number(PORT ?? 8080);
await serve(
  createApp({
    feed: FEED.replace(/\/+$/, ''),
    toegankelijkheidsverklaring: TOEGANKELIJKHEIDSVERKLARING || undefined,
    privacyverklaring: PRIVACYVERKLARING || undefined,
  }),
  port,
);
console.log(`Publieke pagina op http://localhost:${port}`);
