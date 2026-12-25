import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app.dart' show OmMark;
import 'theme.dart';

/// A bare app around the screens shown before a council is open.
class StartPage extends StatelessWidget {
  const StartPage({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OpenMeeting',
        debugShowCheckedModeBanner: false,
        locale: const Locale('nl'),
        supportedLocales: const [Locale('nl')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: omTheme(Brightness.light),
        darkTheme: omTheme(Brightness.dark),
        home: Scaffold(body: SafeArea(child: child)),
      );
}

class StartMessage extends StatelessWidget {
  const StartMessage(
      {super.key, required this.text, required this.account, this.actions = const []});
  final String text;
  final Widget account;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const OmMark(size: 64),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            account,
            ...actions,
          ]),
        ),
      );
}
