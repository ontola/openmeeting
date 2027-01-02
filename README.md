# OpenMeeting

**Open source raadsinformatie voor de tablet van elk raadslid.** Vergaderingen,
agenda's, stukken en stemmingen op één plek, ook zonder netwerk. Voor griffies
die af willen van lock-in en voor raadsleden die hun stukken willen lezen,
annoteren en bespreken met de fractie. De data staat in open standaarden (ORI
en ODS), en een gemeente kan beginnen naast het raadsinformatiesysteem dat ze
nu heeft.

Website: **[openmeeting.eu](https://openmeeting.eu)** · Demo aanvragen: [info@ontola.io](mailto:info@ontola.io?subject=Demo%20OpenMeeting)

![Een raadsvoorstel als PDF op de tablet, met een gemarkeerd beslispunt, een onderstreept bedrag en een notitie op die plek. Rechts de reacties van de fractie.](website/img/tablet-pdf.webp)

![Een commissievergadering op de tablet: links de agenda, rechts het gekozen agendapunt met de stukken.](website/img/tablet-vergadering.webp)

## Wat het doet

- **Agenda en stukken** per vergadering, met bijlagen, ook offline.
- **Aantekeningen in de PDF**: markeren, onderstrepen, schrijven met de pen en
  een notitie op een plek in het stuk, voor uzelf, de fractie of personen die u
  kiest. Opslaan als PDF met de aantekeningen die u kiest, ook om af te drukken,
  en een overzicht van alles waar u iets bij schreef.
  Komt er een nieuwe versie van het stuk, dan gaan aantekeningen mee waar de
  tekst gelijk is gebleven. De rest blijft op de vorige versie staan.
- **Bewaard**: stukken en agendapunten markeren, voor uzelf en voor de fractie.
- **Word, Excel en PowerPoint** lezen in de app, zonder de opmaak van het
  origineel.
- **Stemmen** op voorstellen en moties, elke stem digitaal ondertekend.
- **Fractieoverleg** bij elk stuk, alleen zichtbaar voor de eigen fractie.
- **Agenda voorbereiden** (griffie): een vergadering begint als concept dat
  alleen de griffie ziet. Meerdere stukken tegelijk toevoegen, agendapunten
  verslepen en samenvoegen, deelnemers kiezen, zien wat nog ontbreekt en dan
  publiceren. Met vergaderreeksen, een standaardagenda per gremium en punten
  overnemen uit een andere vergadering. Een stuk kan op meer agenda's staan,
  zonder kopie. Een vergadering is openbaar, besloten of geheim; geheim is
  alleen te zien voor de deelnemers en de griffie.
  Een los stuk kan ook concept blijven, of zonder agendapunt bij de vergadering
  staan.
- **Besluitenlijst**: na afloop per agendapunt het besluit, met de uitslag van
  de stemmingen.
- **Zoeken** door vergaderingen, agendapunten, stukken en opmerkingen, ook in
  de tekst van geüploade PDF-, Word-, Excel- en PowerPoint-bestanden. Je vindt alleen wat je mag
  lezen. Van scans en foto's herkent het toestel van de griffie zelf de tekst (Android,
  iOS en macOS); het beeld gaat daarvoor nergens heen.
  De tekst van geïmporteerde stukken wordt na het laden op de achtergrond opgehaald.
- **Wie is wie**: raadsleden en fracties met hun stemgedrag en wat ze
  indienden.
- **Geheimhouding** (griffie): een register van alles wat geheim is, met
  grondslag, motivering en termijn. Een termijn die voorbij is, valt op; opheffen
  blijft een besluit.
- **Beheer** (griffie): leden, fracties en gremia toevoegen, wijzigen, blokkeren
  en verwijderen, en per persoon zien wat er is vastgelegd.
- **Huisstijl** (griffie): het logo en de hoofdkleur van de gemeente, en foto's bij
  de profielen. Een te lichte kleur maakt de app leesbaar.
- **Logboek** (griffie): wie wat heeft gewijzigd en wanneer, doorzoekbaar en op
  te slaan als bestand.
- **Archiefpakket** (griffie): de gehouden vergaderingen van een jaar met hun
  openbare stukken, en bij elk stuk de metadata in MDTO.
- **Zaaksysteem** (griffie): stukken ophalen uit een zaak en terugzetten, met
  vergadering, agendapunt en besluit, via de ZGW-API's. Geprobeerd met Open Zaak;
  zie [docs/ZAAKSYSTEEM.md](docs/ZAAKSYSTEEM.md).
- **Publieke pagina** voor inwoners: de openbare vergaderingen, agenda's en
  stukken op een eenvoudige site in de huisstijl van de gemeente, zonder
  inloggen. Zie [publiek/README.md](publiek/README.md).
- **Export**: alles wat openbaar is als tabellen (CSV), JSON of XML.
- **Kalender**: ook aankondigingen en evenementen, met aan- en afmelden. Een
  bijeenkomst zet je met een agendabestand in je eigen agenda. Of abonneer je
  agenda-app (Google, Outlook, Apple) op je vergaderingen, dan komt elke
  wijziging er vanzelf in. Dat vraagt een server.
- **Stukken**: alle stukken per soort, gremium en periode. Elk overzicht gaat mee
  naar Excel, Word of CSV, alleen met wat openbaar is.
- **Themadossiers**: de griffie bundelt een onderwerp over vergaderingen heen in
  één tijdlijn, met besluiten, stukken, stemmingen en het fragment in de opname.
- **Moties, toezeggingen en schriftelijke vragen** volgen tot ze zijn afgedaan:
  wie het uitvoert, de termijn, de voortgang en hoe het is afgedaan. Met een
  overzicht van alles wat is ingediend, op datum of indiener.
- **Langetermijnagenda** met geplande onderwerpen, komende vergaderingen en
  termijnen. De overzichten zijn op te slaan voor Excel (alleen wat openbaar is).
- **Elke gemeente openen**: de app laadt de echte vergaderingen van ruim 330
  gemeenten, provincies en waterschappen via
  [openbesluitvorming.nl](https://openbesluitvorming.nl).

## Proberen

OpenMeeting is in **bèta**. De app staat nog niet publiek in de App Store of
Google Play, alleen in interne testkanalen (TestFlight en Play intern). Wilt u
hem proberen voor uw raad, vraag dan een demo aan via
[info@ontola.io](mailto:info@ontola.io?subject=Demo%20OpenMeeting). Zelf
bouwen kan met de stappen onder [Ontwikkelen](#ontwikkelen).

## Alternatieven

De meeste gemeenten gebruiken een van deze systemen:

- **[iBabs](https://www.ibabs.com)** en **[NotuBiz](https://www.notubiz.nl)**
  (met de app NotuBox): de twee grote leveranciers, compleet met webcast,
  publieksportaal en jarenlange ervaring bij gemeenten. Geschikt als u één
  leverancier voor alles zoekt.
- **[Parlaeus](https://www.parlaeus.nl)**: raadsinformatie met een app om
  stukken online en offline te lezen en te annoteren.

OpenMeeting verschilt doordat de broncode open is (EUPL-1.2), de data in open
standaarden staat en altijd exporteerbaar is, en u kunt beginnen met één
fractie of commissie naast uw huidige systeem. Webcast en een volledig
griffieproces zijn nog niet af; zie [Nog niet af](#nog-niet-af).

## Feedback

In de app staat **Feedback geven** bovenaan bij Vergaderingen (telefoon) en in
de zijbalk (tablet): een vrij bericht en optioneel een e-mailadres, en het
formulier toont wat meegaat (scherm, appversie, platform). Bugs en ideeën
kunnen ook in de [GitHub-issues](https://github.com/ontola/openmeeting/issues).
Beveiligingsproblemen of iets vertrouwelijks graag niet in een issue, maar naar
[info@ontola.io](mailto:info@ontola.io). Wat de app verwerkt staat op
[openmeeting.eu/privacy.html](https://openmeeting.eu/privacy.html).

## Ontwikkelen

Een raadsinformatie-app voor raadsleden, als dunne Flutter-schil om
[Atomic Server](https://github.com/ontola/atomic-server). Alle data
(vergaderingen, agenda's, stukken, stemmen en fractie-opmerkingen)
zijn Atomic-resources; sync, rechten, offline en ondertekende commits komen
van Atomic.

- Mapping met OpenBesluitvorming en ODS Open Raadsinformatie: [docs/ORI-MAPPING.md](docs/ORI-MAPPING.md)
- Historie overzetten uit een ander systeem, en het pakket voor leveranciers: [docs/MIGRATIE.md](docs/MIGRATIE.md)
- Toegankelijkheid (WCAG 2.2 AA): [docs/TOEGANKELIJKHEID.md](docs/TOEGANKELIJKHEID.md)
- Ontologie (klassen en eigenschappen): [ontology/openmeeting.json](ontology/openmeeting.json)

### Draaien

De app verwacht atomic-server naast deze map (`../atomic-server`), voor de
packages `atomic_sync`, `atomic_sync_flutter`, `atomic_sync_ui` en
`atomic_embed`.

Check in `../atomic-server` de branch `develop` uit; daar staat alles wat de
app nodig heeft.

```sh
flutter run -d <telefoon>                                      # lokale Atomic-node
flutter run -d <telefoon> --dart-define=OM_SERVER=https://…   # met sync
flutter run -d chrome                                          # demo in het geheugen
./scripts/build_web_bridge.sh                                  # eenmalig, voor de webversie met inloggen
flutter run -d chrome --dart-define=OM_WEB=true                # inloggen in de browser
flutter test
# op een echte node, twee keer (schrijven, dan na herstart controleren):
flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=write
flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=check
```

Op telefoon, tablet en desktop draait de app op een lokale Atomic-node
(`lib/boot_node.dart`): een database op het toestel en een agent die elke
wijziging ondertekent. Inloggen, uitloggen, workspaces, apparaten en de server
gaan via de gedeelde Atomic-accountknop (`AtomicAccountButton` uit
`atomic_sync_flutter`), rechtsboven op de telefoon en onderaan de zijbalk op
de tablet. De eerste keer per agent komt de demogemeente in echte drives op
het toestel. Op het web draait de demo in het geheugen (`lib/boot_demo.dart`),
of met `OM_WEB=true` de app zelf.

### In de browser

De webversie waarin je inlogt staat op [openmeeting.eu/app](https://openmeeting.eu/app/).
Netlify bouwt haar bij elke wijziging op `main` (`website/build-demo.sh`).

Met `--dart-define=OM_WEB=true` is de webbuild de app zelf
(`lib/boot_web.dart`): dezelfde schermen, rechtstreeks op de server van de
gemeente. Een lid logt in met atomic.place of met de geheime sleutel van een
toestel en opent dan de uitnodiging van de griffie. Wie de app al gebruikt met
hetzelfde account, vult alleen het adres van de server in; een webversie voor
één gemeente krijgt dat adres mee met `OM_SERVER`.

Wie nog geen uitnodiging heeft, kan een fictieve testgemeente bekijken (in het
geheugen) of er een op de eigen server zetten: vul het adres in en kies
**Testgemeente aanmaken**. Wie dat doet, is er de griffie en kan anderen
uitnodigen. De server moet nieuwe drives van dat account aannemen.

- Er blijft niets van de gemeente in de browser staan: alleen de sleutel (die
  de pagina kan gebruiken, maar niet uitlezen), welke gemeente open was en de
  laatste zoekopdrachten. Uitloggen haalt dat weg. Zonder verbinding werkt de
  webversie niet.
- Nog alleen in de app: samen schrijven aan moties, meedoen aan een gesprek,
  pushmeldingen en een gemeente laden van openbesluitvorming.nl.
- `OM_WEB_APP=https://…` in een build voor toestellen laat uitnodigingen in de
  webversie openen. In de app kun je dezelfde link plakken.
- De browser praat met de server via `atomic_sync_web` uit atomic-server.
  `scripts/build_web_bridge.sh` zet het JavaScript-deel in `web/atomic/`.

### Een gemeente op een server

De server van een gemeente is een atomic.place Cloud Server. Zo komt een
gemeente erop:

1. De griffie logt in met het atomic.place-account dat eigenaar is van de
   Cloud Server: accountknop, **Sign in with atomic.place**. Daarmee tekent
   het toestel als dat account. Eerst inloggen, dan pas de gemeente laden: een
   Cloud Server neemt alleen nieuwe drives aan van zijn eigenaar.
2. In hetzelfde paneel, bij **Devices**, **Connect by address** met het adres
   van de Cloud Server.
3. De griffie laadt de gemeente (van openbesluitvorming.nl of de demo) en kiest
   bij **Leden en rollen** voor **Op de server zetten**. Alles wat op het
   toestel klaarstaat gaat dan naar de server, en de app onthoudt de server bij
   de gemeente.
4. Daarna staat bij elk lid een uitnodigingslink (eenmalig, twee weken geldig).
   Het lid opent die in OpenMeeting en krijgt de drives die het mag lezen.

Een ander accountportaal (een testomgeving) kies je met
`--dart-define=OM_ACCOUNT=https://…`. De sessie van het account staat in de
keychain; andere onderdelen van de app halen haar op met `omAccountClient()`
uit `lib/account.dart`.

### Gemeente kiezen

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

### Opbouw

- `lib/data/` werkt alleen op `atomic_sync` en is zonder Rust te testen met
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

### Drives

| Drive | Wie leest | Wat erin staat | Kleur in de app |
|---|---|---|---|
| Gemeente | raadsleden | gremia, vergaderingen, agenda, stukken, stemmingen | papier |
| Concept | alleen de griffie | vergaderingen die nog niet gepubliceerd zijn | geel |
| Fractie | alleen de fractie | opmerkingen bij stukken | groen, slotje |

### Fouten en feedback naar GlitchTip

Feedback en onverwerkte fouten gaan naar het project `openmeeting` op onze
eigen GlitchTip-server, `monitor.ontola.io` (Hetzner, Duitsland;
`lib/reporting.dart`). GlitchTip spreekt het protocol van Sentry, dus de app
gebruikt de Sentry-SDK. Bij een fout: foutmelding, stacktrace, release,
toestel en OS; geen URL's, tikken, logregels, schermafbeeldingen of gebruiker. Alleen builds met
`--dart-define=SENTRY_DSN=...` rapporteren; de TestFlight- en Play-workflows
zetten die, met `SENTRY_ENVIRONMENT` `testflight` of `play-internal`. Een
debugbuild is altijd `development`.

### Nog niet af

- **Ontologie op de server.** `ontology/openmeeting.json` moet als defaults of
  plugin in Atomic Server geladen worden voordat de lokale node met
  OpenMeeting-eigenschappen naar een server synct.
- Webcast. De [publieke pagina](publiek/README.md) voor inwoners toont nog geen
  besluiten, stemuitslagen en opnames.
- Wie pas na het geheim maken van een vergadering of stuk een account koppelt,
  ziet het niet vanzelf; de griffie stelt de deelnemers dan opnieuw in.

## Licentie

OpenMeeting is open source onder de [European Union Public Licence 1.2](LICENSE)
(EUPL-1.2). Copyright Ontola.
