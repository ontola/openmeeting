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

## Nog open

- Export van themadossiers, toezeggingen, schriftelijke vragen en indieners, zodra de velden daarvoor in ODS vaststaan.
- Import van stemmen (export bestaat).
- Upsert op `oriIdentifier`, zodat herhaald importeren niet dubbelt.
- `Fractie` als eigen resource in plaats van tekst op het Raadslid.
- TOOI-waardelijsten.
