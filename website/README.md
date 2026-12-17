# Website OpenMeeting

Statische landingspagina voor OpenMeeting (Nederlands, doelgroep griffies en
raadsleden). Geen build-stap: `index.html`, `style.css` en `img/`.

De knop "Probeer de demo" opent `demo/`: de web-build van de app, met de
verzonnen gemeente Eemdal in het geheugen (geen server, geen account). Netlify
bouwt die bij elke deploy met `build-demo.sh` (Flutter plus `packages/` van
atomic-server, op dezelfde ref als de store-workflows). `demo/` staat niet in
git. Lokaal: `bash website/build-demo.sh`.

Lokaal bekijken: open `index.html` in een browser, of `python3 -m http.server`
in deze map.

Kleuren komen uit de app (`lib/ui/theme.dart`). De afbeeldingen zijn
screenshots van de web-demo op tabletformaat (1366x1024, `flutter build web`).

Voor livegang nog te bevestigen:

- Domein (vermoedelijk openmeeting.nl). Hosting: Netlify, ingesteld in `../netlify.toml`.
- Contactadres (nu info@ontola.io).
