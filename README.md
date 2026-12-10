# OpenMeeting

Een raadsinformatie-app voor raadsleden, als dunne Flutter-schil om
[Atomic Server](https://github.com/ontola/atomic-server). Alle data
(vergaderingen, agenda's, stukken, stemmen en fractie-opmerkingen)
zijn Atomic-resources; sync, rechten, offline en ondertekende commits komen
van Atomic.

- Mapping met OpenBesluitvorming en ODS Open Raadsinformatie: [docs/ORI-MAPPING.md](docs/ORI-MAPPING.md)
- Toegankelijkheid (WCAG 2.2 AA): [docs/TOEGANKELIJKHEID.md](docs/TOEGANKELIJKHEID.md)
- Ontologie (klassen en eigenschappen): [ontology/openmeeting.json](ontology/openmeeting.json)

## Draaien

De app verwacht atomic-server naast deze map (`../atomic-server`), voor de
packages `atomic_store` en `atomic_store_flutter`.

```sh
flutter run -d <telefoon>                                      # lokale Atomic-node
flutter run -d <telefoon> --dart-define=OM_SERVER=https://…   # met sync
flutter run -d chrome                                          # demo in het geheugen
flutter test
# op een echte node, twee keer (schrijven, dan na herstart controleren):
flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=write
flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=check
```

Op telefoon, tablet en desktop draait de app op een lokale Atomic-node
(`lib/boot_node.dart`): een database op het toestel en een agent die elke
wijziging ondertekent. Inloggen, uitloggen, workspaces, apparaten en de server
gaan via de gedeelde Atomic-accountknop (`AtomicAccountButton` uit
`atomic_store_flutter`), rechtsboven op de telefoon en onderaan de zijbalk op
de tablet. De eerste keer per agent komt de demogemeente in echte drives op
het toestel. Op het web draait de demo in het geheugen (`lib/boot_demo.dart`).

## Gemeente kiezen

Bij de eerste start (en later via het gemeente-icoon bij Vergaderingen) kies je
**Demogemeente Eemdal (offline)** of een van de ruim 330 gemeenten, provincies
en waterschappen van [openbesluitvorming.nl](https://openbesluitvorming.nl).
De app laadt dan de vergaderingen van de afgelopen vier weken en alles wat
komt, met agenda's, stukken en de moties met hun stemmingen per raadslid
(waar de gemeente die publiceert). De tekst van een stuk wordt opgehaald als je
het opent. Alles komt via de ORI-mapping (`lib/data/ori.dart`) in de
gemeente-drive, met de ORI-ids; opnieuw laden werkt bij in plaats van te
verdubbelen. Je fractie kies je uit de partijen in de stemmingen.

De publieke API kent geen commissies: de titel van een vergadering
(Gemeenteraad, Commissie Ruimte) is het gremium. Op het web blijft het Eemdal,
want de API staat geen verzoeken uit de browser toe (geen CORS).

De demo is de fictieve Gemeente Eemdal, gezien door raadslid Sanne de Vries.
Bij een stuk staat in de demo **Openen (griffie)** en **Sluiten (griffie)**:
daarmee speel je de griffie die een stemming opent en sluit.

## Wat de app doet (bewust minimaal)

1. **Vergaderingen** met agendapunten en stukken.
2. **Stemmen** op stukken: voor, tegen of onthouden, elke stem een ondertekende
   commit; wijzigen kan tot de stemming sluit.
3. **Zoeken** in vergaderingen, agendapunten, stukken en opmerkingen.
4. **Opmerkingen** bij stukken, alleen voor de eigen fractie (in de
   fractie-drive).

Moties opstellen, de zaal-modus, spreekverzoeken, toezeggingen en eigen notities
zijn latere stappen.

## Opbouw

- `lib/data/` werkt alleen op `atomic_store` en is zonder Rust te testen met
  `InMemoryBackend`.
  - `council.dart`: alles wat een raadslid ziet, live, en elke handeling als
    één ondertekende commit.
  - `models.dart`, `ns.dart`: getypeerde weergaven en de URL's.
  - `seed.dart`: de demogemeente.
  - `obv.dart`: laden uit openbesluitvorming.nl (test met een opname in
    `test/fixtures/`).
  - `ori.dart`: export en import in het ORI-formaat ([docs/ORI-MAPPING.md](docs/ORI-MAPPING.md)).
- `lib/ui/`: de schermen. Vergaderingen, Vergadering (op tablet met het
  agendapunt ernaast), Agendapunt, Stuk (met stemming en opmerkingen), Zoeken.

## Twee drives

| Drive | Wie leest | Wat erin staat | Kleur in de app |
|---|---|---|---|
| Gemeente | raadsleden | gremia, vergaderingen, agenda, stukken, stemmingen | papier |
| Fractie | alleen de fractie | opmerkingen bij stukken | groen, slotje |

## Nog niet af

- **Ontologie op de server.** `ontology/openmeeting.json` moet als defaults of
  plugin in Atomic Server geladen worden voordat de lokale node met
  OpenMeeting-eigenschappen naar een server synct.
- PDF-weergave, meldingen, griffie-rol met eigen rechten.

## Licentie

OpenMeeting is open source onder de [European Union Public Licence 1.2](LICENSE)
(EUPL-1.2). Copyright Ontola.
