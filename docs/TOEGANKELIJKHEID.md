# Toegankelijkheid van OpenMeeting

Stand van 20 november 2026. Doel: WCAG 2.2 niveau AA (EN 301 549) voor de
app van raadsleden en griffie, met een WCAG-EM-rapport.

Het openbare deel (inwoners die een vergadering volgen) krijgt een gewone
HTML-site via OpenBesluitvorming. Dit document gaat over de app zelf.

## Kort

We kunnen nog **niet** zeggen dat OpenMeeting AA is. Wat een test kan zien,
is getest en hersteld. Wat een mens met een screenreader moet doen, en de
externe toets, staan nog open.

## Wat automatisch getest wordt

`test/a11y_test.dart` draait bij elke testrun. Het loopt door de
hoofdschermen: Vergaderingen, een vergadering, een agendapunt, Zoeken,
Documenten en Voor jou. Dat op telefoonbreedte (400 px) en op desktop
(1280 px), licht en donker.

| Succescriterium | Wat de test doet | Stand |
| --- | --- | --- |
| 1.4.3 Contrast (minimum) | Flutter `textContrastGuideline` op alle tekst | Slaagt |
| 2.5.8 Doelgrootte (minimum) | `androidTapTargetGuideline` (48 dp, strenger dan de 24 px van AA) | Slaagt |
| 4.1.2 Naam, rol, waarde | `labeledTapTargetGuideline`: elk tikdoel heeft een naam | Slaagt |
| 1.4.4 Tekst herschalen | Alle schermen met tekst op 200%, zonder afgekapte inhoud | Slaagt |
| 2.4.3 Focusvolgorde | Tab gaat eerst door de navigatie, dan de kop van de pagina, dan de lijst vanaf vandaag | Slaagt |
| 2.4.7 Focus zichtbaar | Na elke Tab staat de focus op het scherm, met een ring eromheen | Slaagt |

## Wat hersteld is

- Schermlezers zagen de navigatie links niet meer zodra je op een breed
  scherm een vergadering opende. Elke tab is nu een eigen gebied.
- De kop van een vergadering liep van het scherm bij grote tekst. Naam en
  labels lopen nu door op een volgende regel.
- Material laat de focus maar heel licht zien, op het papierkleurige vlak
  bijna niet. Er is nu een duidelijke ring in de huiskleur, alleen bij
  gebruik van het toetsenbord.
- De eerste Tab ging de pagina in, naar een eerdere vergadering die net
  boven het scherm stond, en de navigatie kwam als laatste. Nu begint Tab
  bij de navigatie, en loopt de lijst van vandaag naar later, daarna de
  eerdere dagen.

## Wat nog openstaat

1. **Screenreader op een echt toestel.** VoiceOver (iPad, Mac) en TalkBack
   (Android) door de hoofdroutes: vergadering openen, stuk lezen, notitie
   maken, stemmen, deelnemen. Dit kan alleen een mens; een test ziet de
   voorleesvolgorde en de meldingen niet goed.
2. **Schermen buiten de test.** De opname met video en transcript, het
   PDF-scherm met tekenen, dialogen (notitie, stemming) en zoeken met
   resultaten. Die vragen nep-video en PDF in de test, of een handmatige
   controle.
3. **Ondertiteling bij opnames** (1.2.2). Het transcript bestaat al; het moet
   als ondertitel onder de video komen.
4. **Bewegen, slepen en tekenen** (2.5.7). Tekenen in een PDF heeft geen
   alternatief zonder slepen. Een notitie op een plek in het stuk werkt wel
   zonder slepen; dat moet in het rapport staan als alternatief.
5. **Flutter op het web.** Flutter tekent in een canvas. In de browser
   werken zoeken op de pagina, eigen tekstafstand (1.4.12) en herschikken
   bij 400% zoom (1.4.10) slecht. Advies: de app als native app aanbieden
   (iOS, Android, macOS, Windows) en het web alleen voor de openbare site.
6. **WCAG-EM-rapport en externe toets.** Een onafhankelijk bureau toetst een
   steekproef van schermen en schrijft het rapport. Daarna een
   toegankelijkheidsverklaring op toegankelijkheidsverklaring.nl.

## Opzet van het WCAG-EM-rapport

1. Reikwijdte: de app van raadsleden en griffie, native op iPad, Android,
   macOS en Windows, versie en datum.
2. Verkenning: rollen (raadslid, griffie, fractie), kernprocessen
   (vergadering voorbereiden, stuk lezen en annoteren, deelnemen,
   terugkijken, motie schrijven), gebruikte techniek.
3. Steekproef: de schermen uit de test hierboven, plus de schermen uit punt 2
   van de open lijst, en een willekeurige aanvulling.
4. Toetsing per succescriterium, met de automatische uitkomsten hierboven als
   bewijs voor wat een test kan zien.
5. Uitkomst per criterium, met herstelplan en termijn (herstel binnen drie
   maanden).
