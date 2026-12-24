# Publieke pagina

De site waarop inwoners zien welke vergaderingen er zijn, met de agenda en de
stukken, in de huisstijl van de gemeente. Zonder inloggen. De app (Flutter) is
voor griffie en raadsleden; dit is een losse, eenvoudige weergave van wat
openbaar is.

De pagina's zijn gewone HTML, zonder JavaScript, zodat ze werken met een
schermlezer, het toetsenbord, een oude browser en een zoekmachine.

## Proberen

Node 22.18 of nieuwer. Installeren is niet nodig om hem te draaien.

```sh
npm run voorbeeld       # de fictieve gemeente Eemdal, http://localhost:8080
```

## Voor een gemeente

```sh
FEED=https://<server>/sync-feed/<id> npm start
```

| Variabele | Wat |
| --- | --- |
| `FEED` | Adres van de openbare lijst. De griffie vindt het in de app bij **Gegevens exporteren**, **Publiceren voor inwoners** |
| `TOEGANKELIJKHEIDSVERKLARING` | Link naar de verklaring van de gemeente (optioneel) |
| `PRIVACYVERKLARING` | Link naar de privacyverklaring (optioneel) |
| `PORT` | Standaard 8080 |

Of als container: `docker build -t openmeeting-publiek publiek`. Er is geen
database: alles komt uit de feed en staat in het geheugen. TLS en het domein
van de gemeente regelt de proxy ervoor.

De naam, het logo, de hoofdkleur, de tekst bovenaan en het e-mailadres voor
vragen stelt de griffie zelf in de app in. Een te lichte kleur wordt donkerder
gemaakt tot tekst leesbaar is (contrast 4,5:1).

## Hoe het werkt

De site leest de feed volgens ODS Open Raadsinformatie (event polling 0.0.3),
die atomic-server aanbiedt: één keer alles (`/snapshot`), daarna hooguit elke
minuut wat er veranderde (`/feed`). Wat de griffie intrekt, verdwijnt dan van
de site. Is de feed even weg, dan blijft de laatste stand staan. Een andere
bron met zo'n feed werkt ook; die mist alleen de huisstijl
(`publiekspagina` in het servicedocument is een eigen toevoeging).

- `src/feed.ts` leest de feed, `src/pages.ts` maakt de pagina's.
- `src/app.ts` is een functie van `Request` naar `Response`; `src/server.ts`
  draait die in Node.

## Testen

```sh
npm ci
npm run check         # types
npm test
npm run test:a11y     # in Chromium: axe, 320 px breed, tekst op 200%, toetsenbord
```

De laatste test vindt alleen wat een computer kan zien. Voor een
toegankelijkheidsverklaring is nog een ronde met een schermlezer en een
onafhankelijke toets nodig.

## Nog niet

Besluiten, stemuitslagen, opnames en de live uitzending staan nog niet in de
feed en dus ook niet op de site. Zoeken kijkt in titels en toelichtingen, niet
in de tekst van de bestanden.
