# Website OpenMeeting

Statische landingspagina voor OpenMeeting (Nederlands, doelgroep griffies en
raadsleden). Geen build-stap: `index.html`, `style.css` en `img/`.

De knop "Probeer de demo" opent `demo/`: de web-build van de app, met de
verzonnen gemeente Eemdal in het geheugen (geen server, geen account). Netlify
bouwt die bij elke deploy met `build-demo.sh` (Flutter plus `packages/` van
atomic-server, op dezelfde ref als de store-workflows). `demo/` staat niet in
git. Lokaal: `bash website/build-demo.sh`.

`app/` is dezelfde app, maar waarin je inlogt en op de server van je gemeente
werkt. Hetzelfde script bouwt die, met ook het JavaScript-deel uit `browser/`
van atomic-server.

Lokaal bekijken: open `index.html` in een browser, of `python3 -m http.server`
in deze map.

Kleuren komen uit de app (`lib/ui/theme.dart`). De afbeeldingen zijn
screenshots van de web-demo op tabletformaat (1366x1024, `flutter build web`).

Live op <https://openmeeting.eu/> (ook <https://openmeeting.netlify.app/>; Netlify, ingesteld in
`../netlify.toml`; publiceert bij elke wijziging in `website/` op `main`).
`privacy.html` beschrijft wat site en app verwerken en hoe je feedback geeft;
werk die bij als de app iets nieuws verstuurt.

Nog te doen:

- Contactadres bevestigen (nu info@ontola.io).
- Bezoekmeting: nog geen. Kies eerst het dashboard; de privacypagina zegt nu
  dat de site geen bezoek meet.
- Een start- of downloadlink zodra de app buiten de interne test komt.
