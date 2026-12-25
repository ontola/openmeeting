# Mapping met OpenBesluitvorming en ODS Open Raadsinformatie

OpenMeeting moet uitwisselbaar zijn met OpenBesluitvorming (de woozi-entiteiten
in `openbesluitvorming/schemas`, die de ORI-veldnamen aanhouden) en met de
VNG-standaard ODS Open Raadsinformatie v2 (`ODS-Open-Raadsinformatie/specificatie/openapi.yaml`).
Code: `lib/data/ori.dart` (export van Meeting met agenda en stukken, export van
stemmen, import van Meeting), test: `test/council_test.dart` (round trip met
dezelfde ids, 12 stemmen waarvan 9 voor).

## Regels

1. **Identiteit.** Wat uit ORI komt, houdt zijn id in `oriIdentifier`. Wat hier
   gemaakt is, exporteert met zijn Atomic-subject als id. Een round trip houdt
   dus dezelfde id.
2. **Waardelijsten volgen ODS.** Stemkeuze, documentsoort en vergaderstatus
   gebruiken letterlijk de ODS-waarden. Waar OpenMeeting meer weet (bijlage),
   is dat een extra waarde, geen andere naam.
3. **Status hoort bij Atomic.** Gehouden volgt uit `meetingEndedAt` van de
   Atomic Meeting; alleen `geannuleerd` wordt apart opgeslagen.
4. **Wat van de fractie is, gaat nooit mee.** Opmerkingen staan in de
   fractie-drive en hebben geen ORI-tegenhanger.

5. **Een dossier verwijst, het kopieert niet.** Een `Dossieronderdeel` wijst met
   `about` naar een Meeting, Agendapunt of Stuk. Opnieuw importeren werkt die
   resources bij onder hetzelfde subject, dus het dossier blijft kloppen.
   Van een besloten stuk staat alleen het id in het dossier; geheime stukken en
   vergaderingen van een fractie kunnen er niet in.

## Entiteiten

| OpenMeeting (Atomic) | ORI / OpenBesluitvorming | ODS v2 |
|---|---|---|
| `Meeting` (atomicdata.dev) | `Meeting` | `Vergadering` |
| `Agendapunt` (onder Meeting, of onder Agendapunt) | `Meeting.agenda[]` (`agenda_items[]` voor sub, `parent` bij export) | `Agendapunt` (`subagendapunten`) |
| `Stuk` (ook moties en amendementen, via `docKind`) | `Document`, `agenda[].documents[]` | `InformatieObject` |
| `Stemming` (onder het Stuk) | `VoteEvent` (`vote_event` op elke stem) | `Stemming` |
| `Stem` | `Vote` (`option`, `voter`, `vote_event`) | `Stem` |
| `Gremium` | `Committee` / `Organization` | `Gremium`, `Fractie` (kind fractie) |
| `Raadslid` | `Person` | `NatuurlijkPersoon`, `AanwezigeDeelnemer` |
| `Opmerking` | geen | geen |
| `Dossier`, `Dossieronderdeel` | geen | nog niet gekoppeld (zie Nog open) |
| `Toezegging`, `SchriftelijkeVraag`, `PlanningOnderwerp`, en de afhandeling van een motie | geen | nog niet gekoppeld (zie Nog open) |

## Velden

| OpenMeeting | ORI | ODS v2 |
|---|---|---|
| Meeting `name` | `name` | `naam` |
| `startsAt` / `endsAt` | `start_date` / `end_date` | `geplandeAanvangVergadering` / `geplandeEindeVergadering` |
| `meetingEndedAt` | (status `gehouden`) | `eindeVergadering` |
| `location` | `location` | `locatie` |
| `gremium` | `committee` | `georganiseerdDoorGremium` |
| status (afgeleid, of `meetingStatus`) | `status` | `status` (gepland, gehouden, geannuleerd) |
| Agendapunt `name` | `title` | `agendapuntTitel` |
| `description` | `description` | `agendapuntOmschrijving` |
| `itemNumber` | `number` | `agendapuntKenmerk` |
| `sortOrder` | `order` | `agendapuntvolgnummer` |
| `itemKind` = kop | `is_heading` | (geen) |
| `itemKind` = hamerstuk | `classification: hamerstuk` | `indicatieHamerstuk` |
| `decision` | (geen) | `Besluit.besluittoelichting` |
| Stuk `name` | `name` | `titel` |
| `documentUrl` | `original_url` | `link` |
| `docKind` | `classification` | `informatieobjecttype` |
| Stem `choice` | `option` | `keuzeStemming` |
| Stem `voter` | `voter` (+ `voter_name`, `group_name`) | `aanwezigeDeelnemer` |
| Stemming `voteResult` | (`vote_summary`) | `Besluit.besluitresultaat` |

## Publiceren voor inwoners (ODS-feed)

De griffie zet onder "Gegevens exporteren" een organisatiecode (zoals `gm0342`).
De app maakt dan een drive "<naam> (openbaar)" die iedereen mag lezen, met een
`Feed` erin. Voor elke openbare vergadering, elk agendapunt en elk stuk staat
daar een `FeedEntry` met het record volgens ODS Open Raadsinformatie 0.0.3
(event polling): `resourceType` `Vergadering`, `Agendapunt` of
`Informatieobject`, sleutel (`organisatiecode`, `bronidentificatie`) en `data`.
Code: `lib/data/ods_feed.dart`.

- AtomicServer serveert de feed op `/sync-feed/<id>` (servicedocument),
  `/snapshot` en `/feed` met cursor. Nummering, `contentHash` en intrekken doet
  de server; zie "Publication feeds" in de docs van atomic-server.
- Alleen wat `exportable` is, geen geïmporteerde items (die hebben al een
  `oriIdentifier`) en geen stukken die als concept zijn achtergehouden.
  Concepten, besloten en geheim gaan nooit mee.
- Bestanden worden gekopieerd naar de openbare drive; `bestandsurl` en
  `webpaginalink` wijzen naar die kopie. De bron zelf blijft in de gemeente-drive.
- Wordt iets niet meer openbaar, dan wordt het een `delete` met reden
  `niet_langer_openbaar` en verdwijnt de kopie. Voor persoonsgegevens is er
  `redact`: die haalt ook de eerdere regels weg. De volgorde is vast: eerst
  de redact schrijven terwijl het item nog in de feed staat, dan het item
  vernietigen (dat wist ook zijn eigen geschiedenis). Daarna publiceert de
  app het nooit opnieuw (`redactedKeys` op de feed).
- Zolang de app bij de griffie open is, houdt hij de feed bij (5 seconden na
  een wijziging) en meldt hij OpenBesluitvorming dat er iets nieuws is
  (`POST https://openbesluitvorming.nl/api/ods/ping`, alleen het feedadres).

## Nog open

- De feed wordt alleen bijgewerkt zolang een griffie-app openstaat.

- Export van themadossiers, toezeggingen, schriftelijke vragen en indieners, zodra de velden daarvoor in ODS vaststaan.
- `Fractie` als eigen resource in plaats van tekst op het Raadslid.
- TOOI-waardelijsten.
