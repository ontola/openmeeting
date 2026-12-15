# OpenMeeting in de stores

## Naam

OpenMeeting

## Ondertitel voor de App Store

Je raadstukken bij de hand

## Korte beschrijving voor Google Play

Bereid je raadsvergadering voor met agenda's, stukken en fractieopmerkingen.

## Beschrijving

Welke stukken horen bij het volgende agendapunt? Open in OpenMeeting de vergadering en je hebt de agenda, bijlagen en bespreking bij elkaar. Lees een raadsvoorstel op je telefoon of tablet en zet een aantekening bij de passage die je wilt bespreken.

In Documenten schrijf je aan een motie, amendement, vraag of spreektekst. Je kunt je concept aan een agendapunt koppelen. Bij een opmerking zie je voor wie die bedoeld is. Met Zoeken vind je een vergadering, agendapunt of stuk terug.

Wil je eerst rondkijken? Kies Demogemeente Eemdal. De fictieve vergaderingen en voorbeeldstukken staan op je toestel. Je kunt ook openbare vergaderinformatie ophalen voor een gemeente die op openbesluitvorming.nl publiceert. Welke documenten en stemuitslagen je daar vindt, hangt af van wat de gemeente beschikbaar stelt.

## Trefwoorden voor de App Store

gemeenteraad,vergadering,agenda,raadsstukken,motie,amendement,griffie,fractie

## Wat te testen

1. Kies bij de eerste start **Demogemeente Eemdal (offline)**. Open **Vergaderingen**, kies een vergadering, een agendapunt en een stuk met een PDF. Zoom in en zet een aantekening bij een passage. Open het stuk opnieuw en kijk of je aantekening er nog staat.
2. Open **Documenten** en kies **Nieuw document**. Maak een testmotie, wijzig een regel tekst, sluit de editor en open het concept opnieuw. Controleer of de tekst bewaard is.
3. Probeer op twee testtoestellen bij dezelfde testvergadering **Deelnemen**. Zet camera en microfoon aan. Controleer op de iPhone de Nederlandse toelichting en op Android de systeemmelding. Probeer ook weigeren, ga terug naar de agenda en verbreek het gesprek. Gebruik fictieve inhoud.
4. Vermeld bij feedback de versie, het buildnummer, het toestel en de handeling waarbij het misging. Laat vertrouwelijke stukken, persoonsgegevens en uitnodigingslinks buiten de melding.

## Notitie voor de reviewer

OpenMeeting is een raadsinformatie-app met een Nederlandstalige interface. Kies **Demogemeente Eemdal (offline)** om de vergaderingen, voorbeeld-PDF's en documenteditor zonder organisatieaccount te bekijken. Deelnemen aan een gezamenlijk gesprek of werken in de omgeving van een gemeente vergt een bereikbare verbinding en, voor afgeschermde inhoud, toegang tot die omgeving.

Voor een latere externe review verzorgt de beheerder zo nodig een uitnodiging of testaccount op een afzonderlijke server met fictieve stukken. Vul de actuele toegang alleen in het beveiligde reviewformulier in.

## Interne builds via GitHub

Gebruik [Android](https://github.com/ontola/openmeeting/actions/workflows/android-play.yml)
of [TestFlight](https://github.com/ontola/openmeeting/actions/workflows/ios-testflight.yml)
op `main` met de standaardversie van Atomic Server. De app-ID op beide platforms
is `io.ontola.openmeeting`. Alleen de vastgelegde dependency en de bijbehorende
hoofdbranch kunnen naar de interne test. Controleer bij een groene build of
de uploadstap is uitgevoerd. Een ongetekende build of debug-AAB volstaat niet.

Bij aanpassingen aan Atomic Server moeten de standaardversie en de controle op
de commit in beide workflows samen worden bijgewerkt. Controleer eerst of de
lokale paden uit `pubspec.yaml` nog bestaan en test de nieuwe combinatie.
