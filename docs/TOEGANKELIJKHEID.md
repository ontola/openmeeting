# Toegankelijkheid van OpenMeeting

Stand van 22 december 2026. Doel: WCAG 2.2 niveau AA (EN 301 549) voor de
app van raadsleden en griffie, met een WCAG-EM-rapport.

Het openbare deel (inwoners die een vergadering volgen) heeft een
eigen site van gewone HTML, met eigen tests: [publiek/](../publiek/README.md).
Dit document gaat over de app zelf.

## Kort

We kunnen nog **niet** zeggen dat OpenMeeting aan AA voldoet. Wat een
widgettest kan zien, is op bijna elk scherm getest en hersteld. Dat is een
deel van de succescriteria. Of de app echt werkt met een screenreader, moet
een mens op een toestel nagaan, en een onafhankelijke toets is nog niet
gedaan.

## Wat automatisch getest wordt

De tests draaien bij elke testrun, met een nagebootste video en een
nagebootste PDF.

- `test/a11y_test.dart`: de hoofdschermen. Vergaderingen, een vergadering,
  een agendapunt, Zoeken, Documenten en Voor jou.
- `test/a11y_screens_test.dart` en `test/a11y_fits_test.dart`: 80 andere
  schermen, vensters en toestanden. Kalender, opname, stuk met stemming, PDF,
  reacties, zoekresultaten, meldingen, dossiers, afhandeling, ingediende
  stukken, langetermijnagenda en de schermen van de griffie. De lijst staat
  in `test/support/screens.dart`; zet een nieuw scherm daarbij.
- `test/a11y_reader_test.dart`: het PDF-scherm en de opname bedienen met het
  toetsenbord en met de acties die een screenreader gebruikt.
- `test/theme_test.dart`: het contrast van elke kleur op elk vlak waar die
  voorkomt.

De schermen worden getest op telefoonbreedte (400 px) en op desktop
(1280 px), licht en donker.

| Succescriterium | Wat de test doet | Stand |
| --- | --- | --- |
| 1.3.1 Info en relaties | Elk scherm heeft een kop, of een naam als het een venster is | Slaagt |
| 1.3.4 Weergavestand | Elk scherm past op een telefoon op zijn kant | Slaagt |
| 1.4.3 Contrast (minimum) | Flutter `textContrastGuideline` op alle tekst, en 4,5:1 voor de kleuren zelf | Slaagt |
| 1.4.4 Tekst herschalen | Tekst op 200%, op telefoon en desktop: niets loopt van het scherm, en wat eerst paste wordt niet afgekapt | Slaagt, zie de grenzen hieronder |
| 1.4.10 Herschikken | Elk scherm past in een venster van 320 px breed | Slaagt in de app, niet getest als browserzoom |
| 1.4.11 Contrast van niet-tekst | Rand van invoervelden en focusring minstens 3:1 | Slaagt |
| 2.1.1 Toetsenbord | Notitie op een PDF openen, en spoelen in een opname | Slaagt |
| 2.4.3 Focusvolgorde | Tab gaat eerst door de navigatie, dan de kop van de pagina, dan de lijst vanaf vandaag | Slaagt op het hoofdscherm |
| 2.4.7 Focus zichtbaar | Een ring om wat de focus heeft, ook om een rij zo breed als het scherm | Slaagt |
| 2.5.1 en 2.5.7 Gebaren en slepen | Inzoomen met knoppen, en een notitie bij de pagina zonder een plek aan te wijzen | Slaagt, tekenen uitgezonderd |
| 2.5.8 Doelgrootte (minimum) | `androidTapTargetGuideline` (48 dp, strenger dan de 24 px van AA) | Slaagt; de weekkalender op een telefoon op 24 px |
| 4.1.2 Naam, rol, waarde | Elk tikdoel heeft een naam en een rol, elk invoerveld en elke schuif een naam die blijft staan | Slaagt |

"Slaagt" betekent: deze test slaagt. Het is geen oordeel over het hele
succescriterium.

### Grenzen van de test

- Flutter begrenst zelf hoe groot de tekst in de bovenbalk en de
  navigatiebalk wordt (ongeveer 130%). De naam van een vergadering staat bij
  grote tekst daarom ook in de pagina. Of dit genoeg is voor 1.4.4, moet de
  externe toets beoordelen.
- In de week- en maandkalender past een naam niet altijd in het vakje. De
  volledige naam staat in de lijst en in de naam die een screenreader krijgt.
- Twee vergaderingen tegelijk zijn in de weekkalender op een telefoon smaller
  dan 24 px. De lijst en de dagkalender zijn dan het alternatief.
- Een test ziet namen, rollen en acties, niet wat VoiceOver of TalkBack
  ervan maakt.

## Wat hersteld is

December 2026:

- **Screenreader.** Koppen op elk scherm. Rijen, kalenderblokken en
  notities op een PDF zijn knoppen met een naam. Velden houden hun naam als
  er iets in staat. Zoekresultaten, fouten en "De stemming is open" zijn
  aangemerkt als melding die vanzelf wordt voorgelezen.
- **PDF.** Zoomen kan met knoppen, niet alleen met twee vingers. Een notitie
  kan bij de hele pagina, zonder te wijzen. Notities zijn te bereiken en te
  openen met het toetsenbord. De paginaknop blijft staan bij gebruik van een
  screenreader.
- **Opname.** De ondertiteling staat onder in beeld en kan uit. De schuif
  zegt waar je bent ("1 minuut 40 seconden van 10 minuten"). De knoppen met
  "10" sprongen 15 seconden; dat is nu 10.
- **Grote tekst en smalle schermen.** Knoppenrijen, stemknoppen, rollen,
  dialogen en de bediening van de opname lopen door op een volgende regel.
- **Kleur.** Kleuren voor labels, waarschuwingen en randen zijn donkerder in
  licht en lichter in donker. De gekozen tab en de eigen stem zijn niet meer
  alleen aan een lichte tint te zien.
- **Focus.** Rijen zo breed als het scherm kregen op een telefoon of in een
  smal venster geen ring. Nu wel.

November 2026:

- Schermlezers zagen de navigatie links niet meer zodra je op een breed
  scherm een vergadering opende. Elke tab is nu een eigen gebied.
- De kop van een vergadering liep van het scherm bij grote tekst.
- Er is een duidelijke focusring in de huiskleur, alleen bij gebruik van het
  toetsenbord.
- Tab begint bij de navigatie, en loopt de lijst van vandaag naar later,
  daarna de eerdere dagen.

## Wat nog openstaat

### Alleen aan te tonen door mensen

1. **Screenreader op een echt toestel.** Nog niet gedaan. Zie de ronde
   hieronder.
2. **Externe toets met WCAG-EM-rapport.** Een onafhankelijk bureau toetst een
   steekproef van schermen en schrijft het rapport. Daarna een
   toegankelijkheidsverklaring op toegankelijkheidsverklaring.nl. Pas dan
   kunnen we iets zeggen over conformiteit.
3. **Gebruikers met een beperking.** Een test met raadsleden die zelf een
   hulpmiddel gebruiken, laat zien wat geen richtlijn vindt.

### Nog te bouwen of te onderzoeken

4. **Videogesprek.** De gesprekspagina en het kleine gespreksvenster komen
   uit een gedeeld pakket en zitten niet in deze tests.
5. **De editor voor moties.** Die draait als webpagina in de app en is hier
   niet getest: toetsenbord, werkbalk en voorlezen.
6. **Tekenen in een PDF** (2.5.7). Vrij tekenen kan alleen met slepen, en een
   screenreader leest een tekening niet voor. Een notitie is het alternatief.
7. **De inhoud van PDF's.** Of een screenreader een stuk goed voorleest,
   hangt af van hoe het bestand is gemaakt en van de PDF-weergave. Niet
   getest.
8. **Kwaliteit van de ondertiteling** (1.2.2). Die komt uit
   spraakherkenning, met fouten in namen en leestekens. Voor AA moet iemand
   de tekst nalopen. Beschrijving van het beeld (1.2.5) is er niet.
9. **Flutter op het web.** Flutter tekent in een canvas. In de browser
   werken zoeken op de pagina, eigen tekstafstand (1.4.12) en herschikken
   bij 400% zoom (1.4.10) slecht. Advies: de app als native app aanbieden
   (iOS, Android, macOS, Windows) en het web alleen voor de openbare site.

## De ronde met een screenreader

Met VoiceOver op een iPad of iPhone en met TalkBack op Android, elk ongeveer
een uur. Zet het scherm uit of kijk weg. Noteer per stap: gelukt, gelukt met
moeite, niet gelukt, en wat je hoorde.

1. Open de vergadering van vandaag en vind agendapunt 2.
2. Open een stuk, ga naar pagina 3 en maak een notitie bij die pagina.
3. Open een notitie van een ander en reageer erop.
4. Stem in een open stemming, en hoor terug wat je stemde.
5. Zoek een stuk op een woord, en hoor hoeveel resultaten er zijn.
6. Kijk een opname terug: ga naar een spreker, spoel 10 seconden terug.
7. Zet per e-mail melden aan.
8. Als griffie: maak een vergadering, voeg een agendapunt toe, verplaats het
   zonder te slepen en publiceer.
9. Neem deel aan een gesprek en verlaat het weer.

Herhaal stap 1, 2, 4 en 8 met alleen een toetsenbord, en stap 1 tot en met 6
met de grootste tekst van het toestel.

## Opzet van het WCAG-EM-rapport

1. Reikwijdte: de app van raadsleden en griffie, native op iPad, Android,
   macOS en Windows, versie en datum.
2. Verkenning: rollen (raadslid, griffie, fractie), kernprocessen
   (vergadering voorbereiden, stuk lezen en annoteren, deelnemen,
   terugkijken, motie schrijven), gebruikte techniek.
3. Steekproef: de schermen uit de test hierboven, plus het videogesprek en de
   editor, en een willekeurige aanvulling.
4. Toetsing per succescriterium, met de automatische uitkomsten hierboven als
   bewijs voor wat een test kan zien.
5. Uitkomst per criterium, met herstelplan en termijn (herstel binnen drie
   maanden).
