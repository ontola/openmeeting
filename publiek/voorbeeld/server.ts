import { createApp } from '../src/app.ts';
import { serve } from '../src/node.ts';
import { EXAMPLE_FEED, exampleFeed } from './feed.ts';

const port = Number(process.env.PORT ?? 8080);
await serve(createApp({ feed: EXAMPLE_FEED }, { fetch: exampleFeed(new Date()) }), port);
console.log(`Voorbeeldgemeente Eemdal op http://localhost:${port}`);
