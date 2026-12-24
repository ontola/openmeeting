// The clerk's screens for the case system, with the accessibility guidelines
// on each.
import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/agenda_item_screen.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/council_settings.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/role.dart';
import 'package:openmeeting/ui/zaak.dart';
import 'package:openmeeting/zaaksysteem.dart';

import 'support/a11y.dart';
import 'support/zgw.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;
  late FakeZgw zgw;
  late String item;
  final keychain = <String, String>{};

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    keychain.clear();
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
      final key = '${(call.arguments as Map)['key']}';
      switch (call.method) {
        case 'read':
          return keychain[key];
        case 'write':
          keychain[key] = '${(call.arguments as Map)['value']}';
        case 'delete':
          keychain.remove(key);
      }
      return null;
    });
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    viewAsClerk.value = true;
    zgw = FakeZgw();
    zaaksysteem.connect = () => zgw.client;
    final m = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Gemeenteraad',
        start: DateTime.now().add(const Duration(days: 9)),
        concept: true);
    item = await c.addItem(m, name: 'Kwartelplein');
  });

  tearDown(() {
    viewAsClerk.value = false;
    zaaksysteem.connect = http.Client.new;
    c.dispose();
    backend.dispose();
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 100));

  Future<void> pumpApp(WidgetTester tester,
      {Size size = const Size(400, 1400), double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await settle(tester);
  }

  Future<void> push(WidgetTester tester, Route<void> route) async {
    tester.state<NavigatorState>(find.byType(Navigator).last).push(route);
    await settle(tester);
  }

  testWidgets('connect the system, link a case, fetch and send back',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    await push(tester, AgendaItemScreen.route(item));
    expect(find.text('Zaak koppelen'), findsNothing);

    // The settings.
    await push(tester, CouncilSettingsScreen.route());
    await tester.ensureVisible(find.text('Zaaksysteem'));
    await tester.tap(find.text('Zaaksysteem'));
    await settle(tester);
    expect(await audit(tester, 'verbinding'), isEmpty);
    Future<void> type(String label, String text) =>
        tester.enterText(find.widgetWithText(TextField, label).first, text);
    await type('Adres van de Zaken API', FakeZgw.zaken);
    await type('Client-ID', 'openmeeting');
    await type('Geheime sleutel', 'geheim');
    await type('RSIN van de gemeente', '12');
    await settle(tester);
    await tester.tap(find.text('Proberen en bewaren'));
    await settle(tester);
    expect(find.text('Een RSIN heeft negen cijfers.'), findsOneWidget);
    expect(keychain, isEmpty);
    await type('RSIN van de gemeente', '002220647');
    zgw.fail = ('GET', 'zaken', 403);
    await tester.tap(find.text('Proberen en bewaren'));
    await settle(tester);
    expect(find.textContaining('geeft geen toegang'), findsOneWidget);
    expect(keychain, isEmpty);
    await tester.tap(find.text('Proberen en bewaren'));
    await settle(tester);
    expect(keychain, hasLength(1));
    // Only on this device: not in what syncs.
    expect(jsonEncode([for (final r in c.all) '${r.props}']),
        isNot(contains('geheim"')));
    Navigator.of(tester.element(find.text('Leeromgeving'))).pop();
    await settle(tester);

    // The case.
    await c.addDoc(item,
        name: 'Besluit', file: PickedFile('besluit.pdf', utf8.encode('een')));
    zgw.add('Raadsvoorstel Kwartelplein');
    zgw.add('Grondprijzen', level: 'vertrouwelijk');
    await settle(tester);
    await tester.tap(find.text('Zaak koppelen'));
    await settle(tester);
    expect(await audit(tester, 'zaak zoeken'), isEmpty);
    await type('Zaaknummer', 'Z1');
    await settle(tester);
    await tester.tap(find.text('Zoeken').last);
    await settle(tester);
    expect(find.textContaining('Er is geen zaak Z1'), findsOneWidget);
    await type('Zaaknummer', 'Z2027-00123');
    await settle(tester);
    await tester.tap(find.text('Zoeken').last);
    await settle(tester);
    await tester.tap(find.text('Koppelen'));
    await settle(tester);
    expect(find.text('Zaak Z2027-00123'), findsOneWidget);
    expect(await audit(tester, 'zaak'), isEmpty);

    // Fetch one of the two.
    await tester.tap(find.text('Grondprijzen'));
    await settle(tester);
    await tester.tap(find.text('Ophalen (1)'));
    await settle(tester);
    expect(c.docs(item).map((d) => d.name),
        ['Besluit', 'Raadsvoorstel Kwartelplein']);

    // Sending needs a kind for the new one.
    FilledButton button() => tester.widget(find.ancestor(
        of: find.text('Terugzetten (2)'),
        matching: find.bySubtype<FilledButton>()));
    expect(button().onPressed, isNull);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await settle(tester);
    expect(find.text('Oud'), findsNothing);
    await tester.tap(find.text('Raadsvoorstel').last);
    await settle(tester);
    await tester.tap(find.text('Terugzetten (2)'));
    await settle(tester);
    expect(find.text('2 stukken staan in de zaak.'), findsOneWidget);
    expect(find.text('Gelijk aan de zaak'), findsNWidgets(2));
    expect(zgw.docs, hasLength(3));
    handle.dispose();
  });

  testWidgets('a system that does not answer says so, and can be tried again',
      (tester) async {
    await zaaksysteem.save(c, FakeZgw.config);
    await c.setZaak(
        item,
        (await zaaksysteem.client(c, FakeZgw.config).find('Z2027-00123'))
            .single);
    zgw.fail = ('GET', 'zaken/1', 503);
    await pumpApp(tester);
    await push(tester, ZaakScreen.route(item));
    expect(find.textContaining('storing'), findsOneWidget);
    await tester.tap(find.text('Opnieuw proberen'));
    await settle(tester);
    expect(find.text('Herinrichting Kwartelplein'), findsOneWidget);
  });

  testWidgets('it fits at 200% on a phone', (tester) async {
    await loadRoboto();
    await zaaksysteem.save(c, FakeZgw.config);
    zgw.add('Raadsvoorstel Kwartelplein');
    await c.addDoc(item,
        name: 'Besluit', file: PickedFile('besluit.pdf', utf8.encode('een')));
    await c.setZaak(
        item,
        (await zaaksysteem.client(c, FakeZgw.config).find('Z2027-00123'))
            .single);
    await pumpApp(tester, size: const Size(360, 3000), textScale: 2);
    await push(tester, ZaakScreen.route(item));
    expect(tester.takeException(), isNull);
    expect(cutOff(), isEmpty);
    await push(tester, ZaaksysteemScreen.route());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a council member does not see it', (tester) async {
    await zaaksysteem.save(c, FakeZgw.config);
    viewAsClerk.value = false;
    await pumpApp(tester);
    await push(tester, AgendaItemScreen.route(item));
    expect(find.text('Zaak koppelen'), findsNothing);
  });
}
