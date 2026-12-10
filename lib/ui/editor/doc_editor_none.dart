import 'package:flutter/material.dart';

import '../../data/council.dart';

/// No editor in a browser: the document opens in the app.
class DocEditor extends StatelessWidget {
  const DocEditor({super.key, required this.subject, required this.writing});
  final String subject;
  final CoWriting? writing;

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
              'Samen schrijven aan een document werkt in de app op je tablet of telefoon.',
              textAlign: TextAlign.center),
        ),
      );
}
