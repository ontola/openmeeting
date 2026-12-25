import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/ui/sign_in.dart';
import 'package:openmeeting/ui/start.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(StartPage(child: child));
    await tester.pumpAndSettle();
  }

  Future<void> accessible(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  testWidgets('signs in with the account', (tester) async {
    final semantics = tester.ensureSemantics();
    var done = 0;
    String? answer;
    await pump(
        tester,
        SignInPage(
            account: 'atomic.place',
            host: 'eemdal.atomic.place',
            withAccount: (_) async => answer,
            withSecret: (_) async => null,
            onDone: () => done++));
    await accessible(tester);
    expect(find.textContaining('eemdal.atomic.place'), findsOneWidget);

    await tester.tap(find.text('Inloggen met atomic.place'));
    await tester.pumpAndSettle();
    expect(done, 0, reason: 'stopped half way');

    answer = 'atomic:agent:ria';
    await tester.tap(find.text('Inloggen met atomic.place'));
    await tester.pumpAndSettle();
    expect(done, 1);
    semantics.dispose();
  });

  testWidgets('says so when a secret key does not work', (tester) async {
    final semantics = tester.ensureSemantics();
    final tried = <String>[];
    await pump(
        tester,
        SignInPage(
            account: 'atomic.place',
            withAccount: (_) async => null,
            withSecret: (secret) async {
              tried.add(secret);
              throw StateError('no');
            },
            onDone: () => fail('not signed in')));
    await tester.tap(find.text('Inloggen met een geheime sleutel'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'geheim');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Inloggen'));
    await tester.pumpAndSettle();
    expect(tried, ['geheim']);
    expect(find.textContaining('lukte niet'), findsOneWidget);
    await accessible(tester);
    semantics.dispose();
  });

  testWidgets('asks which council', (tester) async {
    final semantics = tester.ensureSemantics();
    final given = <String>[];
    var tried = 0;
    await pump(
        tester,
        FindCouncil(
            account: const SizedBox.shrink(),
            onGiven: given.add,
            onTry: () => tried++));
    await tester.tap(find.text('Openen'));
    expect(given, isEmpty);
    await tester.enterText(find.byType(TextField), 'eemdal.atomic.place');
    await tester.tap(find.text('Openen'));
    expect(given, ['eemdal.atomic.place']);
    await accessible(tester);

    // Without an invite there is still a way in.
    await tester.tap(find.text('Testgemeente bekijken'));
    expect(tried, 1);
    semantics.dispose();
  });

  testWidgets('gives the link to find a new council again', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    await pump(
        tester,
        CouncilMade(
            address: 'https://openmeeting.eu/app/#join?server=x',
            onOpen: () => opened++));
    await accessible(tester);
    await tester.tap(find.text('Testgemeente openen'));
    expect(opened, 1);
    semantics.dispose();
  });
}
