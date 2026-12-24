# Overzetten uit een ander systeem

De griffie haalt de historie van de raad op via Instellingen, "Overzetten uit een ander systeem". Code: `lib/data/migration.dart` (het overzetten en de controle), `lib/data/migration_source.dart` (de bronnen) en `lib/ui/migration_screen.dart`.

## Bronnen

| Bron | Wat komt mee | Wanneer |
|---|---|---|
| openbesluitvorming.nl | alle openbare vergaderingen van een gemeente, ook uit NotuBiz, iBabs, GemeenteOplossingen en Parlaeus | altijd te proberen, zonder medewerking van de leverancier |
| Een pakket (zip) | alles wat de leverancier erin zet, ook besloten en geheim | voor de definitieve overgang |

Allebei leveren ze vergaderingen in het ORI-formaat ([ORI-MAPPING.md](ORI-MAPPING.md)). Een nieuwe leverancier vraagt dus een ander pakket en geen andere app.

## Hoe het gaat

1. **Bron kiezen**, eventueel vanaf een jaar.
2. **Gremia koppelen.** De app toont hoe de vergaderingen in de bron heten en stelt een gremium voor. Testvergaderingen gaan standaard niet mee. Er is dan nog niets veranderd.
3. **Overzetten**, met of zonder bestanden. De app moet open blijven. Na drie vergaderingen of twaalf bestanden achter elkaar die mislukken stopt het vanzelf, en daarna kun je verdergaan.
4. **Controle.** De app leest alles terug en telt het naast de bron: vergaderingen, agendapunten, stukken, bestanden, opnames en stemmingen. Ook staat er wat niet klopt, bijvoorbeeld een stuk bij het verkeerde agendapunt. De hele lijst is op te slaan.

## Opnieuw overzetten

Dat kan zo vaak als nodig is, bijvoorbeeld een keer als proef en nog eens op de dag van de overgang.

- Wat er al is krijgt geen kopie: alles houdt het id uit de bron (`oriIdentifier`).
- Bestanden die er al staan worden niet opnieuw opgehaald. Bij een nieuwe versie in de bron blijft de vorige bewaard.
- Wat de griffie in OpenMeeting heeft gewijzigd blijft zoals het is.
- Wat de bron sindsdien besloten of geheim maakte, wordt hier ook gesloten. Openbaar maken doet de app nooit vanzelf.
- Wat de griffie hier heeft weggegooid en wat nog in de bron staat, komt terug.

## Het pakket

Een zip met:

```
migratie.json
vergaderingen/<naam>.json      één bestand per vergadering
bestanden/...                  de stukken, in elke indeling
```

`migratie.json`:

```json
{"format": "openmeeting-migratie", "version": 1, "organization": "Gemeente Voorbeeld"}
```

Een vergadering:

```json
{
  "id": "meeting:123",
  "name": "Raadsvergadering",
  "committee": {"name": "Gemeenteraad"},
  "start_date": "2019-03-07T19:30:00Z",
  "end_date": "2019-03-07T22:10:00Z",
  "location": "Raadzaal",
  "status": "gehouden",
  "secrecy": "openbaar",
  "documents": [],
  "agenda": [
    {
      "id": "item:1",
      "number": "1",
      "title": "Zwembad",
      "description": "",
      "secrecy": "openbaar",
      "documents": [
        {
          "id": "doc:9",
          "name": "Voorstel zwembad",
          "classification": "voorstel",
          "secrecy": "openbaar",
          "file": "bestanden/9.pdf",
          "file_name": "voorstel-zwembad.pdf",
          "sha256": "..."
        }
      ],
      "agenda_items": []
    }
  ],
  "motions": [
    {
      "id": "motie:4",
      "name": "Motie duikplank",
      "motion_type": "motie",
      "agenda_item": "item:1",
      "secrecy": "openbaar",
      "result": "aangenomen",
      "file": "bestanden/motie-4.pdf",
      "votes": [
        {"voter": "persoon:7", "voter_name": "A. Voorbeeld", "group_name": "Lokaal", "option": "voor"}
      ]
    }
  ],
  "recordings": [
    {
      "id": "opname:2",
      "media_url": "https://voorbeeld.nl/raad.mp4",
      "chapters": [{"title": "Zwembad", "start_seconds": 95, "agenda_item": "item:1"}]
    }
  ]
}
```

- Verplicht: `id` en `start_date` van een vergadering, en een `id` op elk onderdeel. Een id is uniek in het hele pakket en hetzelfde in elk volgend pakket. Alleen een stuk dat op meer agendapunten staat, heeft daar steeds hetzelfde id.
- `sha256` is de controlesom van het bestand. Klopt die niet, dan meldt de controle het bestand als beschadigd.
- Knip grote pakketten per jaar. Pakketten na elkaar inlezen kan.

### Openbaar, besloten en geheim

`secrecy` is `openbaar`, `besloten` of `geheim`, op de vergadering, het agendapunt, het stuk en de motie. De app is hier streng:

- Zonder `secrecy` is iets **besloten**. Met een onbekend woord is het **geheim**.
- Een onderdeel is nooit opener dan waar het onder hangt.
- Besloten stukken staan in de besloten drive, voor raad, college en griffie.
- Geheime stukken zijn alleen leesbaar voor de griffie, tot die de lezers kiest. Een oud systeem zegt zelden betrouwbaar wie een geheim stuk nu nog mag lezen.
- Is een agendapunt minder openbaar dan zijn vergadering, dan staat op de agenda alleen "Besloten agendapunt" of "Geheim agendapunt". De echte titel en toelichting staan als tekst bij de afgeschermde stukken.

## Personen

Een stem wordt gekoppeld aan het raadslid met hetzelfde id of dezelfde naam. Is er geen, dan maakt de app een kaart zonder account. Wie langer dan een jaar geleden stemde heet "Voormalig raadslid" en krijgt nergens toegang.

## Wat niet meekomt

- **Video's.** Alleen het adres, de hoofdstukken en het transcript komen mee. Stopt het oude systeem, dan moeten de video's eerst ergens anders staan.
- **Toezeggingen, schriftelijke vragen, themadossiers en ledenlijsten** zitten niet in het formaat.
- **Bestanden zonder bron.** Die staan met naam in de controle.
