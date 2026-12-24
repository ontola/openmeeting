# Zaaksysteem

De griffie koppelt een agendapunt aan een zaak. Stukken uit de zaak komen dan
bij het agendapunt, en stukken gaan terug naar de zaak. Dit werkt met elk
zaaksysteem dat de ZGW-API's van VNG aanbiedt: de Zaken API, de Documenten API
en de Catalogi API, alle drie versie 1.

## Instellen

De beheerder van het zaaksysteem maakt een applicatie aan en geeft de
griffie de adressen, een client-ID en een geheime sleutel. De griffie vult ze
in bij **Instellingen, Koppelingen, Zaaksysteem**.

De applicatie heeft deze rechten nodig:

| API | Rechten |
|---|---|
| Zaken | `zaken.lezen`, `zaken.bijwerken` |
| Documenten | `documenten.lezen`, `documenten.aanmaken`, `documenten.bijwerken`, `documenten.lock` |
| Catalogi | `catalogi.lezen` |

De sleutel blijft in de keychain van het toestel en komt niet in de
gemeente-drive. Elke griffier vult hem dus zelf in. De app praat rechtstreeks
met het zaaksysteem; dat moet vanaf het toestel te bereiken zijn. In de
webversie zit de koppeling niet.

## Wat er gebeurt

**Ophalen.** Een nieuw stuk komt bij het agendapunt, een nieuwe versie bij het
stuk dat er al staat. Openbaarheid volgt de vertrouwelijkheidaanduiding:

| In de zaak | In OpenMeeting |
|---|---|
| `openbaar` | Openbaar |
| `confidentieel`, `geheim`, `zeer_geheim` | Geheim |
| al het andere, of leeg | Besloten |

**Terugzetten.** Een nieuw stuk wordt een informatieobject bij de zaak, een
gewijzigd bestand een nieuwe versie. Besloten wordt `vertrouwelijk`. Geheime
stukken gaan niet terug. Staat er in de zaak een nieuwere versie, dan
overschrijft de app die niet.

De samenhang staat in de beschrijving van het stuk bij de zaak
(`zaakinformatieobject`), een regel per vergadering:

```
Behandeld in: Gemeenteraad, 14 januari 2027, agendapunt 5, Kwartelplein. Besluit: Aangenomen.
```

Is het agendapunt niet openbaar, dan blijven titel en besluit weg. Wat een
ander in de beschrijving schreef, blijft staan.

## Nog niet

- Vanzelf ophalen en terugzetten: de griffie drukt op een knop.
- Een besluit registreren in de Besluiten API.
- Bestanden in delen versturen (`bestandsdelen`). Een zaaksysteem kan daardoor
  een groot bestand weigeren.
- Geprobeerd met Open Zaak, nog niet met een zaaksysteem van een gemeente.

## Proberen

`test/zgw_live_test.dart` draait tegen een echt zaaksysteem met testgegevens;
bovenin staat hoe.
