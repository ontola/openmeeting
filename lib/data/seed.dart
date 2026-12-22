import 'package:atomic_sync/atomic_sync.dart';

import 'models.dart';
import 'council.dart';
import 'ns.dart';

/// Builds the demo municipality, Gemeente Eemdal (fictional), in [store]:
/// gremia, members, meetings around [now] with agendas and documents, a
/// vote, and comments in the caucus drive. Returns where it put everything.
Future<CouncilDrives> seedDemo(Store store, {DateTime? now}) async {
  final s = _Seeder(store, now ?? DateTime.now());
  return s.run();
}

class _Seeder {
  _Seeder(this.store, this.now);
  final Store store;
  final DateTime now;

  late String council;
  late String caucus;
  final Map<String, String> m = {}; // member key -> subject
  final Map<String, String> _names = {}; // member key -> name

  DateTime day(int offset, int hour, [int minute = 0]) {
    final d =
        DateTime(now.year, now.month, now.day).add(Duration(days: offset));
    return DateTime(d.year, d.month, d.day, hour, minute);
  }

  Future<String> make(
      String parent, List<String> isA, Map<String, Object> props) async {
    final r = store.newResource(parent: parent, isA: isA, props: props);
    await r.save();
    return r.subject;
  }

  Future<String> folder(String parent, String name) =>
      make(parent, [Classes.folder], {Props.name: name});

  Future<CouncilDrives> run() async {
    council = (await store.createDrive('Gemeente Eemdal')).subject;
    caucus = (await store.createDrive('Fractie Groen Eemdal')).subject;

    final people = await folder(council, 'Raadsleden en college');
    final gremia = await folder(council, 'Gremia');
    final meetings = await folder(council, 'Vergaderingen');

    // People. Fictional names, fictional local parties.
    const roster = [
      ('sanne', 'Sanne de Vries', 'Groen Eemdal', 'Raadslid'),
      ('thijs', 'Thijs Bakker', 'Groen Eemdal', 'Fractievoorzitter'),
      ('noor', 'Noor el Amrani', 'Groen Eemdal', 'Raadslid'),
      ('henk', 'Henk Mulder', 'Eemdal Lokaal', 'Fractievoorzitter'),
      ('ria', 'Ria van Dijk', 'Eemdal Lokaal', 'Raadslid'),
      ('joost', 'Joost Visser', 'Eemdal Lokaal', 'Raadslid'),
      ('femke', 'Femke Smit', 'Liberaal Eemdal', 'Fractievoorzitter'),
      ('pieter', 'Pieter de Graaf', 'Liberaal Eemdal', 'Raadslid'),
      ('ayse', 'Ayşe Yilmaz', 'Samen Sociaal', 'Fractievoorzitter'),
      ('bram', 'Bram Jansen', 'Samen Sociaal', 'Raadslid'),
      ('marieke', 'Marieke Bos', 'Christelijk Eemdal', 'Fractievoorzitter'),
      ('daan', 'Daan Hendriks', 'Christelijk Eemdal', 'Raadslid'),
      ('lotte', 'Lotte Meijer', '', 'Burgemeester'),
      ('koen', 'Koen van Leeuwen', 'Eemdal Lokaal', 'Wethouder Ruimte'),
      ('esther', 'Esther Kok', '', 'Griffier'),
    ];
    var order = 0;
    for (final (key, name, party, role) in roster) {
      _names[key] = name;
      m[key] = await make(people, [
        OmClass.member
      ], {
        Props.name: name,
        OmProp.party: party,
        OmProp.role: role,
        Props.sortOrder: order++,
      });
    }
    final raadsleden = [
      for (final (key, _, _, role) in roster)
        if (role == 'Raadslid' || role == 'Fractievoorzitter') m[key]!
    ];

    final raad = await make(gremia, [
      OmClass.gremium
    ], {
      Props.name: 'Gemeenteraad',
      OmProp.gremiumKind: 'raad',
      OmProp.color: 'B23A26',
      OmProp.members: raadsleden,
      Props.sortOrder: 0,
    });
    final ruimte = await make(gremia, [
      OmClass.gremium
    ], {
      Props.name: 'Commissie Ruimte',
      OmProp.gremiumKind: 'commissie',
      OmProp.color: '2F6F6A',
      OmProp.members: [
        m['sanne']!,
        m['henk']!,
        m['joost']!,
        m['pieter']!,
        m['bram']!,
        m['daan']!
      ],
      Props.sortOrder: 1,
    });
    final samenleving = await make(gremia, [
      OmClass.gremium
    ], {
      Props.name: 'Commissie Samenleving',
      OmProp.gremiumKind: 'commissie',
      OmProp.color: '7A4E9C',
      OmProp.members: [
        m['sanne']!,
        m['noor']!,
        m['ria']!,
        m['femke']!,
        m['ayse']!,
        m['marieke']!
      ],
      Props.sortOrder: 2,
    });
    await make(gremia, [
      OmClass.gremium
    ], {
      Props.name: 'Commissie Bestuur en Middelen',
      OmProp.gremiumKind: 'commissie',
      OmProp.color: '9C6B1E',
      OmProp.members: [
        m['thijs']!,
        m['henk']!,
        m['femke']!,
        m['ayse']!,
        m['marieke']!
      ],
      Props.sortOrder: 3,
    });
    final fractie = await make(gremia, [
      OmClass.gremium
    ], {
      Props.name: 'Fractie Groen Eemdal',
      OmProp.gremiumKind: 'fractie',
      OmProp.color: '4C7A2A',
      OmProp.members: [m['sanne']!, m['thijs']!, m['noor']!],
      Props.sortOrder: 4,
    });

    // Commissie Ruimte, tonight.
    final cr = await meeting(meetings, ruimte, 'Commissie Ruimte',
        day(0, 19, 30), day(0, 22, 30), 'Raadzaal, gemeentehuis Eemdal');
    var n = 0;
    await item(cr, '1', 'Opening en mededelingen', ItemKindName.kop, n++);
    await item(
        cr, '2', 'Vaststellen van de agenda', ItemKindName.hamerstuk, n++);
    await item(cr, '3', 'Spreekrecht inwoners', ItemKindName.bespreekpunt, n++,
        description:
            'Twee insprekers over het zonnepark De Hooge Weide. Maximaal vijf minuten per inspreker.');
    final visie = await item(
        cr, '4', 'Omgevingsvisie Eemdal 2040', ItemKindName.bespreekpunt, n++,
        description:
            'Het college vraagt de commissie om advies over de ontwerp-omgevingsvisie. '
            'De visie kiest voor bouwen binnen de bestaande kernen, 1.800 woningen tot 2040, '
            'en een groene buffer langs de Eem.');
    final visieVoorstel = await doc(
        visie,
        'Raadsvoorstel Omgevingsvisie Eemdal 2040',
        'voorstel',
        6,
        _visieVoorstel);
    await doc(
        visie,
        'Ontwerp-omgevingsvisie (hoofdrapport)',
        'bijlage',
        84,
        'Het hoofdrapport beschrijft vijf opgaven: wonen, klimaat, bereikbaarheid, landschap en economie. '
            'Hoofdstuk 3 gaat over verdichting rond het station; hoofdstuk 5 over de groene buffer.');
    await doc(
        visie,
        'Reactienota participatie',
        'bijlage',
        22,
        '412 reacties zijn verwerkt. De meest genoemde zorgen: verkeer op de Dorpsstraat, '
            'het verdwijnen van volkstuinen en de hoogte van nieuwbouw bij het station.');
    final fiets = await item(cr, '5', 'Krediet fietsparkeren stationsgebied',
        ItemKindName.bespreekpunt, n++,
        description:
            'Krediet van € 1,2 miljoen voor een bewaakte fietsenstalling met 900 plekken.');
    await doc(
        fiets,
        'Raadsvoorstel krediet fietsparkeren',
        'voorstel',
        4,
        'Het college stelt voor een krediet van € 1.200.000 beschikbaar te stellen. '
            'De provincie draagt € 400.000 bij. Exploitatie kost jaarlijks € 85.000.');
    await doc(fiets, 'Variantenstudie stalling', 'bijlage', 18,
        'Drie varianten zijn onderzocht: ondergronds, in de plint van het nieuwe stationsgebouw en een losse stalling op het Stationsplein.');
    final zon = await item(
        cr, '6', 'Zonnepark De Hooge Weide', ItemKindName.bespreekpunt, n++,
        description:
            'Verklaring van geen bedenkingen voor een zonnepark van 14 hectare. '
            'Omwonenden vragen om meer afstand en een lokaal eigendomsaandeel van 50 procent.');
    final zonVoorstel = await doc(
        zon,
        'Raadsvoorstel verklaring van geen bedenkingen',
        'voorstel',
        5,
        'De initiatiefnemer biedt 25 procent lokaal eigendom aan via de energiecoöperatie. '
            'De afstand tot de dichtstbijzijnde woning is 180 meter.');
    await doc(zon, 'Brief Bewonersvereniging Hooge Weide', 'ingekomen_stuk', 3,
        'De bewoners vragen om 300 meter afstand, een landschapsplan en 50 procent lokaal eigendom.');
    await item(cr, '7', 'Rondvraag en sluiting', ItemKindName.kop, n++);

    // Fractievergadering, Monday-ish.
    final fv = await meeting(meetings, fractie,
        'Fractievergadering Groen Eemdal', day(3, 20), day(3, 22), 'Online');
    n = 0;
    await item(
        fv, '1', 'Terugblik commissie Ruimte', ItemKindName.bespreekpunt, n++);
    await item(
        fv, '2', 'Standpunt begroting 2027', ItemKindName.bespreekpunt, n++,
        description:
            'Algemene beschouwingen: wie zegt wat, welke amendementen dienen we in?');

    // A geheime commissie: its own drive, read by its members only, with the
    // gremium, its meeting and its stukken in it. Pieter (not a member) never
    // loads it, so for him it does not exist.
    final stiekemDrive = (await store.createDrive('Commissie Stiekem')).subject;
    final stiekemLeden = [m['sanne']!, m['henk']!, m['femke']!, m['esther']!];
    final stiekem = await make(stiekemDrive, [
      OmClass.gremium
    ], {
      Props.name: 'Commissie Stiekem',
      OmProp.gremiumKind: 'commissie',
      OmProp.secrecy: 'geheim',
      OmProp.gremiumDrive: LinkValue(stiekemDrive),
      OmProp.color: '3A3A3A',
      OmProp.members: stiekemLeden,
      Props.sortOrder: 5,
    });
    final drive = await store.getResource(stiekemDrive);
    drive.set(Props.read, stiekemLeden);
    await drive.save();
    for (final who in stiekemLeden) {
      final card = await store.getResource(who);
      card.set(OmProp.secretDrives, [stiekemDrive]);
      await card.save();
    }
    final stk = await meeting(stiekemDrive, stiekem, 'Commissie Stiekem',
        day(2, 17), day(2, 18, 30), 'Burgemeesterskamer');
    n = 0;
    await item(stk, '1', 'Opening', ItemKindName.kop, n++);
    final dossier = await item(stk, '2', 'Vertrouwelijke grondaankoop Eemoever',
        ItemKindName.bespreekpunt, n++,
        description:
            'Het college informeert de commissie over de onderhandelingen. '
            'Geheimhouding op grond van artikel 25 Gemeentewet.');
    await doc(
        dossier,
        'Vertrouwelijke notitie grondaankoop Eemoever',
        'mededeling',
        3,
        'Stand van de onderhandelingen en de financiële ruimte.');

    // Gemeenteraad, next week.
    final gr = await meeting(meetings, raad, 'Gemeenteraad', day(7, 20),
        day(7, 23, 30), 'Raadzaal, gemeentehuis Eemdal');
    n = 0;
    await item(gr, '1', 'Opening', ItemKindName.kop, n++);
    await item(gr, '2', 'Vaststellen van de agenda en de besluitenlijst',
        ItemKindName.hamerstuk, n++);
    final hamer = await item(
        gr,
        '3',
        'Hamerstuk: Verordening Burgerlijke Staat 2027',
        ItemKindName.hamerstuk,
        n++);
    await doc(
        hamer,
        'Raadsvoorstel Verordening Burgerlijke Staat',
        'voorstel',
        3,
        'Technische wijziging: trouwlocaties op aanvraag, tarieven geïndexeerd.');
    final begroting = await item(
        gr, '4', 'Programmabegroting 2027', ItemKindName.bespreekpunt, n++,
        description:
            'Algemene beschouwingen, amendementen en de stemming over de begroting.');
    final begrotingDoc = await doc(
        begroting,
        'Programmabegroting 2027',
        'voorstel',
        212,
        'Sluitende begroting met een overschot van € 312.000. De OZB stijgt met 3,9 procent. '
            'Nieuw beleid: jeugdzorg (€ 1,4 mln), onderhoud wegen (€ 0,8 mln), klimaatadaptatie (€ 0,5 mln).');
    await doc(
        begroting,
        'Amendement: klimaatadaptatie naar € 0,8 miljoen',
        'amendement',
        1,
        'Verhoogt het budget voor klimaatadaptatie met € 300.000, gedekt uit het begrotingsoverschot. '
            'De wateroverlast van september liet zien dat € 0,5 miljoen te weinig is.');
    await doc(begroting, 'Technische vragen en antwoorden', 'bijlage', 31,
        '64 technische vragen van vijf fracties, met de antwoorden van het college.');
    await item(gr, '5', 'Sluiting', ItemKindName.kop, n++);

    // An event members can sign up for.
    await make(meetings, [
      AtomicNs.meeting
    ], {
      Props.name: 'Werkbezoek Zonnepark De Hooge Weide',
      OmProp.calendarKind: CalendarKind.evenement.name,
      OmProp.gremium: LinkValue(raad),
      OmProp.startsAt: day(3, 14),
      OmProp.endsAt: day(3, 16, 30),
      OmProp.location: 'Verzamelen bij het gemeentehuis',
      Props.description: 'Rondleiding over het terrein met de initiatiefnemer '
          'en omwonenden. Trek stevige schoenen aan.',
      OmProp.signUp: true,
    });

    // Commissie Samenleving, last week, ended.
    final cs = await meeting(meetings, samenleving, 'Commissie Samenleving',
        day(-6, 19, 30), day(-6, 22), 'Raadzaal, gemeentehuis Eemdal',
        ended: true);
    n = 0;
    final jeugd = await item(cs, '1', 'Inkoop jeugdzorg 2027 tot 2031',
        ItemKindName.bespreekpunt, n++,
        description: 'Regionale inkoop met zes gemeenten.',
        decision: 'Rijp voor de raad als bespreekstuk.');
    await doc(jeugd, 'Raadsvoorstel inkoop jeugdzorg', 'voorstel', 9,
        'Eemdal koopt samen met de regio in, met een budgetplafond per aanbieder.');
    final bieb = await item(cs, '2', 'Evaluatie bibliotheekvoorziening',
        ItemKindName.bespreekpunt, n++,
        decision:
            'Besproken; de commissie vraagt om een vervolg in het voorjaar.');
    await recording(
        cs,
        'Commissie Samenleving',
        [
          (0.0, 40.0, 'Opening', null),
          (40.0, 330.0, '1 Inkoop jeugdzorg 2027 tot 2031', jeugd),
          (330.0, 560.0, '2 Evaluatie bibliotheekvoorziening', bieb),
          (560.0, 596.0, 'Sluiting', null),
        ],
        _samenlevingTranscript,
        const [
          (0.0, 'femke'),
          (62.0, 'koen'),
          (88.0, 'sanne'),
          (140.0, 'henk'),
          (196.0, 'bram'),
          (225.0, 'koen'),
          (285.0, 'pieter'),
          (312.0, 'femke'),
          (356.0, 'koen'),
          (384.0, 'marieke'),
          (412.0, 'noor'),
          (440.0, 'koen'),
          (470.0, 'joost'),
          (500.0, 'koen'),
          (530.0, 'femke'),
        ]);

    // Raad three weeks ago, with a vote on a motion.
    final oud = await meeting(meetings, raad, 'Gemeenteraad', day(-20, 20),
        day(-20, 23), 'Raadzaal, gemeentehuis Eemdal',
        ended: true);
    n = 0;
    final speel = await item(oud, '1', 'Motie: speeltuin Eemdorp blijft',
        ItemKindName.bespreekpunt, n++,
        decision: 'Motie aangenomen.');
    final speelMotie = await doc(
        speel,
        'Motie Speeltuin Eemdorp blijft',
        'motie',
        1,
        'De speeltuin is de enige in Eemdorp-Noord en wordt veel gebruikt.\n\n'
            'Verzoekt het college de speeltuin te behouden en het onderhoud in de begroting op te nemen.');
    final stemming = await make(speelMotie, [
      OmClass.vote
    ], {
      Props.name: 'Stemming over Motie Speeltuin Eemdorp blijft',
      OmProp.about: LinkValue(speelMotie),
      OmProp.openedAt: day(-20, 21, 40),
      OmProp.closedAt: day(-20, 21, 42),
      OmProp.voteResult: 'Aangenomen, 9 voor, 3 tegen',
    });
    var i = 0;
    for (final key in [
      'sanne',
      'thijs',
      'noor',
      'henk',
      'ria',
      'joost',
      'femke',
      'pieter',
      'ayse',
      'bram',
      'marieke',
      'daan'
    ]) {
      await make(stemming, [
        OmClass.ballot
      ], {
        Props.name: 'Stem',
        OmProp.voter: LinkValue(m[key]!),
        OmProp.choice: (key == 'femke' || key == 'pieter' || key == 'joost')
            ? 'tegen'
            : 'voor',
        Props.sortOrder: i++,
      });
    }

    // What the council waits for: the carried motion and toezeggingen.
    final motie = await store.getResource(speelMotie);
    motie.set(OmProp.submitters, [m['sanne']!, m['ayse']!]);
    motie.set(OmProp.followUpStatus, FollowUpStatus.loopt.name);
    motie.set(OmProp.responsible, LinkValue(m['koen']!));
    motie.set(OmProp.dueDate, day(40, 0));
    motie.set(OmProp.followUpNote,
        'Het onderhoud is opgenomen in de ontwerpbegroting.');
    await motie.save();
    Future<void> toezegging(String item, String name, String who, DateTime due,
            {FollowUpStatus status = FollowUpStatus.open,
            String note = '',
            DateTime? settled}) =>
        make(item, [
          OmClass.commitment
        ], {
          Props.name: name,
          OmProp.followUpStatus: status.name,
          OmProp.responsible: LinkValue(m[who]!),
          OmProp.dueDate: due,
          if (note.isNotEmpty) OmProp.followUpNote: note,
          if (settled != null) OmProp.settledAt: settled,
        });
    await toezegging(
        speel,
        'De raad krijgt een overzicht van het onderhoud aan alle speeltuinen',
        'koen',
        day(-2, 0));
    await toezegging(
        jeugd,
        'De raad ontvangt de cijfers over de wachttijden per aanbieder',
        'koen',
        day(24, 0));
    await toezegging(
        bieb,
        'De bezoekcijfers van de bibliotheek komen als bijlage bij het verslag',
        'koen',
        day(-3, 0),
        status: FollowUpStatus.afgedaan,
        note: 'Verstuurd met de raadsinformatiebrief.',
        settled: day(-4, 0));

    // Written questions, and what is planned for the coming years.
    final vragen = await folder(council, 'Schriftelijke vragen');
    Future<String> vraag(String name, String text, List<String> by, DateTime at,
            DateTime due,
            {String answer = '', DateTime? settled}) =>
        make(vragen, [
          OmClass.question
        ], {
          Props.name: name,
          Props.description: text,
          OmProp.submittedAt: at,
          OmProp.submitters: [for (final k in by) m[k]!],
          OmProp.responsible: LinkValue(m['koen']!),
          OmProp.dueDate: due,
          OmProp.followUpStatus: settled == null
              ? FollowUpStatus.open.name
              : FollowUpStatus.afgedaan.name,
          if (answer.isNotEmpty) OmProp.followUpNote: answer,
          if (settled != null) OmProp.settledAt: settled,
        });
    await vraag(
        'Verkeersveiligheid rond de basisschool',
        '1. Kent het college de klachten over de Schoolstraat?\n'
            '2. Wat doet het college om het halen en brengen veiliger te maken?',
        ['bram'],
        day(-10, 0),
        day(20, 0));
    await vraag(
        'Wachtlijst volkstuinen',
        '1. Hoeveel inwoners staan op de wachtlijst?\n'
            '2. Ziet het college ruimte voor nieuwe tuinen?',
        ['noor', 'marieke'],
        day(-48, 0),
        day(-18, 0),
        answer: 'Er staan 64 inwoners op de wachtlijst. Bij de omgevingsvisie '
            'zoekt het college ruimte voor 30 tuinen.',
        settled: day(-21, 0));
    final planning = await folder(council, 'Langetermijnagenda');
    Future<String> gepland(String name, int months, PlanKind kind,
            String gremium, String who) =>
        make(planning, [
          OmClass.planned
        ], {
          Props.name: name,
          OmProp.plannedFor: DateTime(now.year, now.month + months),
          OmProp.planKind: kind.name,
          OmProp.gremium: LinkValue(gremium),
          OmProp.responsible: LinkValue(m[who]!),
        });
    await gepland('Kadernota', 5, PlanKind.besluit, raad, 'lotte');
    await gepland('Evaluatie inkoop jeugdzorg', 14, PlanKind.informatie,
        samenleving, 'koen');
    final warmte = await gepland(
        'Warmteprogramma Eemdal', 3, PlanKind.bespreking, ruimte, 'koen');

    // Themadossiers: one subject followed across meetings.
    final dossiers = await folder(council, 'Dossiers');
    Future<String> themadossier(String parent, String name, String description,
            {String terms = ''}) =>
        make(parent, [
          OmClass.dossier
        ], {
          Props.name: name,
          Props.description: description,
          if (terms.isNotEmpty) OmProp.searchTerms: terms,
        });
    Future<void> part(String dossier, String about) =>
        make(dossier, [OmClass.dossierEntry], {OmProp.about: LinkValue(about)});
    final groen = await themadossier(dossiers, 'Groen en spelen in Eemdorp',
        'Hoe de raad beslist over groen, speelplekken en ruimte om buiten te zijn in Eemdorp.',
        terms: 'speeltuin OR volkstuinen OR groen');
    await part(groen, speel);
    await part(groen, visie);
    await make(groen, [
      OmClass.dossierEntry
    ], {
      Props.name: 'Inloopavond met bewoners',
      Props.description:
          'Zestig bewoners spraken in buurthuis De Schakel over de toekomst van de speeltuin.',
      OmProp.eventDate: day(-34, 19, 30),
    });
    final zonnepark = await themadossier(dossiers, 'Energietransitie',
        'Opwek van zon en wind, het warmtenet en energie besparen in Eemdal.',
        terms: 'zonnepark OR warmtenet OR windmolen');
    final hoogeWeide = await themadossier(zonnepark, 'Zonnepark De Hooge Weide',
        'Het zonnepark van 14 hectare ten noorden van Eemdorp.');
    await part(hoogeWeide, zon);
    await part(zonnepark, warmte);
    final jeugdzorg = await themadossier(
        dossiers, 'Jeugdzorg', 'Inkoop, budget en kwaliteit van de jeugdzorg.');
    await part(jeugdzorg, jeugd);
    await part(jeugdzorg, begroting);

    // Comments in the caucus drive.
    await comment(zonVoorstel, 'thijs', now.subtract(const Duration(hours: 26)),
        'Ik wil vragen of 50 procent lokaal eigendom haalbaar is. Steunen jullie dat?');
    await comment(zonVoorstel, 'noor', now.subtract(const Duration(hours: 25)),
        'Ja. En vraag ook naar het landschapsplan, dat ontbreekt in het voorstel.');
    await comment(
        visieVoorstel,
        'thijs',
        now.subtract(const Duration(hours: 5)),
        '[@id="${m['sanne']}" label="Sanne de Vries"], kun je bij beslispunt 1 de volkstuinen meenemen? Veel mails over gehad.');
    await comment(begrotingDoc, 'noor', now.subtract(const Duration(hours: 3)),
        'De OZB-stijging van 3,9 procent: steunen we die, of willen we een amendement?');

    return CouncilDrives(council: council, caucus: caucus, me: m['sanne']!);
  }

  Future<String> meeting(String folder, String gremium, String name,
      DateTime start, DateTime end, String location,
      {bool ended = false}) {
    return make(folder, [
      AtomicNs.meeting
    ], {
      Props.name: name,
      OmProp.gremium: LinkValue(gremium),
      OmProp.startsAt: start,
      OmProp.endsAt: end,
      OmProp.location: location,
      if (ended) AtomicNs.meetingEndedAt: end,
    });
  }

  Future<String> item(
      String meeting, String number, String name, String kind, int order,
      {String? description, String? decision}) {
    return make(meeting, [
      OmClass.agendaItem
    ], {
      Props.name: name,
      OmProp.itemNumber: number,
      OmProp.itemKind: kind,
      Props.sortOrder: order,
      if (description != null) Props.description: description,
      if (decision != null) OmProp.decision: decision,
    });
  }

  /// A demo recording of [meeting]. The video is a public test stream (Big
  /// Buck Bunny), not a council meeting; the chapters and transcript are
  /// made up, so the player, CC and the agenda link can be tried out.
  Future<String> recording(
      String meeting,
      String name,
      List<(double, double, String, String?)> chapters,
      List<(double, double, String)> transcript,
      [List<(double, String)> speakers = const []]) {
    return make(meeting, [
      OmClass.recording
    ], {
      Props.name: 'Opname $name',
      OmProp.mediaType: 'video',
      OmProp.streamUrl: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
      OmProp.mediaUrl:
          'https://archive.org/download/BigBuckBunny_124/Content/big_buck_bunny_720p_surround.mp4',
      OmProp.durationSeconds: 596,
      OmProp.transcriptKind: 'asr',
      OmProp.chapters: JsonValue.encode([
        for (final (start, end, title, item) in chapters)
          Chapter(start: start, end: end, title: title, item: item).toJson()
      ]),
      OmProp.segments: JsonValue.encode([
        for (final (start, end, text) in transcript)
          Segment(start: start, end: end, text: text).toJson()
      ]),
      if (speakers.isNotEmpty)
        OmProp.speakers: JsonValue.encode([
          for (final (start, key) in speakers)
            Speaker(start: start, name: _names[key]!, member: m[key]).toJson()
        ]),
    });
  }

  int _docs = 0;
  Future<String> doc(
      String item, String name, String kind, int pages, String summary) {
    return make(item, [
      OmClass.document
    ], {
      Props.name: name,
      OmProp.docKind: kind,
      OmProp.pages: pages,
      Props.description: summary,
      Props.sortOrder: _docs++,
    });
  }

  Future<void> comment(String doc, String who, DateTime at, String body) async {
    await make(caucus, [
      OmClass.comment
    ], {
      Props.name: 'Opmerking',
      OmProp.about: LinkValue(doc),
      OmProp.author: LinkValue(m[who]!),
      OmProp.body: body,
      OmProp.postedAt: at,
    });
  }
}

abstract final class ItemKindName {
  static const kop = 'kop';
  static const hamerstuk = 'hamerstuk';
  static const bespreekpunt = 'bespreekpunt';
}

const _visieVoorstel = '''
**Beslispunten**

1. De ontwerp-omgevingsvisie Eemdal 2040 vrijgeven voor zienswijzen.
2. Het college opdracht geven de visie na de zienswijzenperiode ter vaststelling aan de raad voor te leggen.

**Samenvatting**

De omgevingsvisie vervangt de structuurvisie uit 2013. Ze legt vast waar Eemdal tot 2040 bouwt, waar niet, en hoe de gemeente omgaat met klimaat en bereikbaarheid. Het college kiest voor verdichting binnen de kernen en een groene buffer langs de Eem.

**Financiën**

De visie zelf heeft geen directe financiële gevolgen. Uitwerkingen komen als programma's naar de raad.
''';

/// Made-up speech recognition, as a supplier publishes it: lower case, little
/// punctuation, no speakers.
const _samenlevingTranscript = <(double, double, String)>[
  (
    2,
    20,
    'goedenavond allemaal welkom bij de commissie samenleving ik open de vergadering'
  ),
  (
    20,
    40,
    'er zijn geen afmeldingen de agenda wordt vastgesteld zoals voorgesteld'
  ),
  (
    40,
    62,
    'dan agendapunt een de inkoop jeugdzorg voor de jaren twee duizend zevenentwintig tot en met eenendertig'
  ),
  (
    62,
    88,
    'het college stelt voor om samen met zes gemeenten in de regio in te kopen met een budgetplafond per aanbieder'
  ),
  (
    88,
    115,
    'voorzitter groen eemdal is blij met de regionale aanpak maar wij maken ons zorgen over de wachtlijsten'
  ),
  (
    115,
    140,
    'kan de wethouder toezeggen dat de wachttijd voor ambulante hulp onder de acht weken blijft'
  ),
  (
    140,
    168,
    'eemdal lokaal vraagt wat er gebeurt als een aanbieder het plafond in september al bereikt'
  ),
  (
    168,
    196,
    'dan moeten kinderen toch geholpen worden dat kan niet wachten tot het nieuwe jaar'
  ),
  (
    196,
    225,
    'samen sociaal steunt het voorstel en vraagt om een evaluatie na het eerste jaar'
  ),
  (
    225,
    255,
    'de wethouder zegt toe dat de commissie elk kwartaal een overzicht krijgt van de wachttijden'
  ),
  (
    255,
    285,
    'over het budgetplafond er is een hardheidsclausule zodat urgente zorg altijd doorgaat'
  ),
  (
    285,
    312,
    'liberaal eemdal vraagt naar de kosten van de regionale inkooporganisatie'
  ),
  (
    312,
    330,
    'de voorzitter concludeert dat het voorstel rijp is voor de raad als bespreekstuk'
  ),
  (330, 356, 'agendapunt twee de evaluatie van de bibliotheekvoorziening'),
  (
    356,
    384,
    'het aantal leden is gestegen maar de vestiging in eemdorp is maar twee dagen open'
  ),
  (
    384,
    412,
    'christelijk eemdal pleit voor langere openingstijden in de kernen met vrijwilligers'
  ),
  (
    412,
    440,
    'groen eemdal vraagt of de bibliotheek een rol kan krijgen bij de taalhuizen'
  ),
  (
    440,
    470,
    'de wethouder komt in het voorjaar met een vervolgvoorstel inclusief de taalhuizen'
  ),
  (
    470,
    500,
    'eemdal lokaal wil weten of de bibliobus blijft rijden in de buitengebieden'
  ),
  (
    500,
    530,
    'de bibliobus blijft tot in ieder geval twee duizend zevenentwintig'
  ),
  (
    530,
    560,
    'de commissie vraagt om een vervolg in het voorjaar daarmee is dit punt besproken'
  ),
  (560, 590, 'ik dank iedereen voor de inbreng en sluit de vergadering'),
];
