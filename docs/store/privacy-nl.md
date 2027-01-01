# Conceptantwoorden voor de privacyformulieren

Dit concept hoort bij de eerste interne mobiele bèta. De demogemeente gebruikt een database op het toestel. In een gekoppelde omgeving gaan ondertekende wijzigingen naar de gemeentelijke Atomic-server en kunnen gekoppelde apparaten gegevens synchroniseren. Een aan het toestel gekoppelde agent identificeert de auteur van een wijziging. Openbare vergaderinformatie komt van openbesluitvorming.nl. Bijlagen, miniaturen en opnamen kunnen van de oorspronkelijke aanbieder komen.

## Gegevens en doeleinden

| Handeling | Gegevens en ontvanger | Doel en keuze |
| --- | --- | --- |
| Werken in de lokale demo | Fictieve raadsleden, documenten en eigen wijzigingen staan lokaal. Bij de gemeentekiezer kan de app de lijst met gemeenten ophalen. | De demo gebruiken kan offline. |
| Aansluiten op een gemeente | Naam of gekozen weergavenaam, agent-ID, lidmaatschap en fractie. De server en bevoegde gebruikers krijgen de identiteit en de ondertekende bijdragen. Bij het koppelen van apparaten kunnen een node-ID en apparaatnaam worden uitgewisseld. | Identiteit, toegangsrechten en synchronisatie. De gebruiker kiest voor koppeling. |
| Schrijven, annoteren, stemmen | Documenten en bijlagen, opmerkingen, annotaties, stemmen en auteurschap. Bij synchronisatie komen ze bij de geconfigureerde server en gebruikers met toegang tot de betreffende drive. Fractie en stemgedrag kunnen politieke opvattingen onthullen. | Vergaderfunctie. De gebruiker bepaalt of die inhoud wordt toegevoegd. |
| Openbare informatie lezen of een externe opname afspelen | De informatie- of media-aanbieder ontvangt de opgevraagde URL en netwerkgegevens, zoals het IP-adres. | De gekozen gemeente, het document of de opname laden. |
| Fouten en feedback (builds met `SENTRY_DSN`) | Bij een onverwerkte fout: de foutmelding, stacktrace, appversie, platform en toestelgegevens (model, besturingssysteem) en wanneer de app naar de achtergrond ging. Geen inhoud, URL's, tikken, logregels, schermafbeeldingen of gebruikers-ID. Bij feedback: de vrije tekst, een optioneel e-mailadres en scherm, appversie en platform, zichtbaar in het formulier. Ontvanger: Ontola zelf, op een eigen GlitchTip-server (`monitor.ontola.io`) bij Hetzner in Duitsland; Hetzner is verwerker. Bewaartermijn 90 dagen, in back-ups hooguit twee weken langer. Eerder geïnstalleerde versies blijven naar Sentry (Functional Software, Inc., VS) sturen, tot ze zijn bijgewerkt. | Fouten oplossen en de app verbeteren. Feedback is optioneel; het e-mailadres alleen om te antwoorden. |
| Deelnemen aan een gesprek | Microfoon en camera worden voor een gesprek gevraagd. Deelnemers ontvangen de ingeschakelde media. De WebRTC-verbinding gebruikt openbare signaleringsrelays om deelnemers te vinden. Daarbij worden ook verbindingsgegevens uitgewisseld. | Bellen is optioneel. Beoordeel logbewaring bij de feitelijke aanbieders. |

## Google Play Data safety

- **Advertenties en tracking:** nee. De basisversie bevat geen advertentie- of analysefunctie. Het doel van bovenstaande verwerking is de werking van de app.
- **Crashlogs en diagnostiek:** ja, *App info and performance / Crash logs* en *Diagnostics*, doel *App functionality*, niet gedeeld, niet aan de gebruiker gekoppeld. Feedback met e-mailadres: *Personal info / Email address* en *App activity / Other user-generated content*, optioneel, doel *Developer communications*.
- **Verzameld:** ga voor gekoppeld gebruik uit van ja. Beoordeel onder *Personal info* de naam, gebruikers-ID en politieke opvattingen, onder *Messages* opmerkingen die tussen personen worden uitgewisseld, onder *Files and docs* gedeelde documenten en onder *App activity* overige gebruikersinhoud. Beoordeel onder *Device or other IDs* de node-ID bij apparaatkoppeling. Kies bij deze functies *App functionality* en waar van toepassing *Account management*. De lokale demo maakt synchronisatie optioneel.
- **Audio en video:** beoordeel *Audio files* en *Photos and videos* voor de actieve belroute. Google vraagt ook naar tijdelijke verwerking buiten het toestel. Kies tijdelijk uitsluitend waar verwerking alleen in het geheugen plaatsvindt voor de duur van het verzoek. Beoordeel afzonderlijk of de definitie van eind-tot-eindversleuteling van toepassing is op de media en wie toegang heeft tot signaleringsgegevens.
- **Gedeeld:** stel per ontvanger vast of de overdracht op uitdrukkelijk verzoek aan een herkenbare ontvanger plaatsvindt, of dat de ontvanger uitsluitend verwerker is. Controleer dit apart voor gemeentelijke hosting, externe informatie- en media-aanbieders en openbare relays. Bevestig het antwoord met de beheerder voordat het formulier wordt ingediend.
- **Versleuteling en verwijdering:** bevestig ‘alle gegevens versleuteld tijdens transport’ pas na controle van alle toegestane eindpunten. Het uitnodigingspad accepteert ook HTTP. Leg vast hoe een gebruiker verwijdering bij de gemeente kan aanvragen en welke wettelijke bewaartermijnen gelden voor stukken en besluiten. Vul de werkelijke contact- of verwijder-URL in.

Een app die uitsluitend in de interne testtrack actief is, is vrijgesteld van het Play-formulier. Gebruik het concept bij het voorbereiden van een volgende track. [Definities en uitzonderingen van Google](https://support.google.com/googleplay/android-developer/answer/10787469?hl=nl)

## Apple App Privacy

- **Tracking:** nee. **Doel:** *App Functionality*. Voor deze versie zijn er geen advertentie-, analyse- of marketingdoeleinden.
- **Aan de gebruiker gekoppeld:** als de ontwikkelaar of een partner bij opgeslagen gegevens kan, declareer voor gekoppeld gebruik *Contact Info / Name*, *Identifiers / User ID*, *User Content / Emails or Text Messages* voor berichten, *Other User Content* voor stukken en bijdragen, en *Sensitive Info* voor aan personen gekoppelde politieke voorkeur of fractie. Beoordeel *Device ID* voor een herleidbare node-ID. Ondertekende bijdragen zijn aan de agent of het lid gekoppeld.
- **Diagnostiek en feedback:** *Diagnostics / Crash Data* en *Other Diagnostic Data*, niet gekoppeld, doel *App Functionality*. Feedback: *Contact Info / Email Address* (optioneel) en *User Content / Customer Support*, doel *App Functionality*. Dezelfde typen staan in `ios/Runner/PrivacyInfo.xcprivacy`.
- **Alleen lokaal of kortstondig:** lokale gegevens tellen niet mee als verzameld. Bij bellen bepaalt toegang en bewaring buiten het toestel of *Audio Data* en *Photos or Videos* meetellen. Beoordeel ook opgeslagen verbindingslogs bij providers. Leg per ontvanger vast wat toegankelijk blijft nadat het verzoek is afgehandeld.
- Bevestig wie de gemeentenode beheert, welke toegang Ontola en dienstverleners hebben en hoe lang gegevens bewaard worden. Leg de antwoorden en de publieke privacy- en support-URL bij de betreffende build vast. [Toelichting van Apple](https://developer.apple.com/app-store/app-privacy-details/)

## Bij een wijziging van de bèta

Herzie deze antwoorden bij een wijziging van de app of de gedeelde Atomic-code. Bij pushmeldingen (PR #3) horen onder meer de registratie-ID, meldingsinhoud en diensten van Firebase, APNs of UnifiedPush die de uitgebrachte configuratie gebruikt. Controleer bij accountintegratie en LiveKit (PR's #1, #4 en #5) welke organisatie account-, gespreks- en verbindingsgegevens kan lezen en bewaren.
