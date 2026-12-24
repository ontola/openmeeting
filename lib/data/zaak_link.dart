part of 'council.dart';

/// How a document here and in the case stand to each other.
enum ZaakDocState {
  /// Only in the case.
  toFetch,

  /// The case has a newer version.
  newerThere,

  /// Only here, or changed here.
  toSend,

  /// Changed on both sides.
  both,

  /// The case does not say where it was discussed or decided yet.
  toDescribe,
  same,

  /// Only here, and it cannot go: see [ZaakDocRow.blocked].
  stays,
}

/// A document of an agenda item, of its case, or of both.
class ZaakDocRow {
  const ZaakDocRow(this.state, {this.doc, this.there, this.blocked});
  final ZaakDocState state;
  final Doc? doc;
  final ZaakDocument? there;

  /// Why [doc] does not go to the case.
  final String? blocked;

  String get name => doc?.name ?? there!.name;
}

/// Agenda items that belong to a case in the municipality's case system. The
/// documents of the case come to the agenda, and go back with where they
/// were discussed and what was decided.
extension ZaakLink on Council {
  /// The number of the case [item] belongs to.
  String? zaakNumber(String item) =>
      resource(item)?.getString(OmProp.caseNumber);

  String? zaakUrl(String item) => resource(item)?.getString(OmProp.caseUrl);

  /// Whether [doc] is in the case system, in this case or another.
  bool inZaaksysteem(Doc doc) => doc.r.getString(OmProp.caseDocument) != null;

  /// Makes [item] belong to [zaak], or to none.
  Future<void> setZaak(String item, Zaak? zaak) async {
    final r = _all[item];
    if (r == null) return;
    if (zaak == null) {
      r.remove(OmProp.caseUrl);
      r.remove(OmProp.caseNumber);
    } else {
      r.set(OmProp.caseUrl, zaak.url);
      r.set(OmProp.caseNumber, zaak.number);
    }
    await _save(r);
  }

  /// The documents of [item] beside those in its case, [there].
  List<ZaakDocRow> zaakRows(String item, List<ZaakDocument> there) {
    final here = docs(item, withHeld: true);
    final byUrl = {for (final d in there) d.url: d};
    final known = <String>{};
    final rows = <ZaakDocRow>[];
    for (final d in here) {
      final match = byUrl[d.r.getString(OmProp.caseDocument)];
      if (match != null) known.add(match.url);
      final blocked = _keepsHere(d);
      final changed = d.file != d.r.getLink(OmProp.caseFile);
      final newer = match != null && match.version > _caseVersion(d);
      rows.add(ZaakDocRow(
          newer
              ? (changed && blocked == null
                  ? ZaakDocState.both
                  : ZaakDocState.newerThere)
              : blocked != null
                  ? ZaakDocState.stays
                  : match == null || changed
                      ? ZaakDocState.toSend
                      : _zaakNote(item, match.note) != match.note
                          ? ZaakDocState.toDescribe
                          : ZaakDocState.same,
          doc: d,
          there: match,
          blocked: blocked));
    }
    return [
      ...rows,
      for (final d in there)
        if (!known.contains(d.url)) ZaakDocRow(ZaakDocState.toFetch, there: d)
    ];
  }

  static int _caseVersion(Doc d) =>
      switch (d.r.get(OmProp.caseDocumentVersion)) {
        final IntegerValue v => v.value,
        final FloatValue v => v.value.round(),
        _ => 0,
      };

  String? _keepsHere(Doc d) => secrecyOfDoc(d) == Secrecy.geheim
      ? 'Geheim: gaat niet naar het zaaksysteem'
      : d.r.isA(Classes.documentV2)
          ? 'In de app geschreven, nog zonder bestand'
          : d.file == null
              ? 'Heeft geen bestand'
              : null;

  /// Brings [from] of the case to [item], in that order: a new document, or
  /// a new version of the one that is here. What is not openbaar in the case
  /// is not openbaar here either. With [heldBack] a new one stays with the
  /// clerks until it is published.
  Future<void> fetchFromZaak(
      ZgwClient client, String item, List<ZaakDocument> from,
      {bool heldBack = false}) async {
    for (final d in from) {
      if (d.size > maxFileSize) {
        throw ZgwException('${d.name} is groter dan 64 MB.');
      }
      final bytes = await client.download(d);
      final file = PickedFile(d.filename.isEmpty ? d.name : d.filename, bytes,
          mimetype: d.mimetype.isEmpty ? null : d.mimetype);
      final here = docs(item, withHeld: true)
          .where((h) => h.r.getString(OmProp.caseDocument) == d.url)
          .firstOrNull;
      final String subject;
      if (here == null) {
        subject = await addDoc(item,
            name: d.name,
            kind: _kindOf(d.name),
            secrecy: d.secrecy,
            heldBack: heldBack,
            file: file);
      } else {
        // It became less openbaar in the case: first close it here.
        if (d.secrecy.index > secrecyOfDoc(here).index) {
          await setDocSecrecy(here.subject, d.secrecy);
        }
        subject = here.subject;
        await attachFile(subject, file);
      }
      await _setCaseDocument(subject, d);
    }
  }

  /// Puts [doc] of [item] in its case: as a new document of the kind [type],
  /// or as a new version of the one that is there. Doing it again after it
  /// stopped halfway goes on where it was.
  Future<void> sendToZaak(ZgwClient client, String item, Doc doc,
      {required List<ZaakDocument> there, required String type}) async {
    final zaak = zaakUrl(item);
    final blocked = _keepsHere(doc);
    if (zaak == null || blocked != null) {
      throw ZgwException('${doc.name}: ${blocked ?? 'geen zaak'}.');
    }
    var url = doc.r.getString(OmProp.caseDocument);
    if (url == null || doc.file != doc.r.getLink(OmProp.caseFile)) {
      final info = fileOf(doc);
      final bytes = await fileBytes(doc.file!);
      if (info == null || bytes == null) {
        throw ZgwException(
            'Het bestand van ${doc.name} staat nog niet op dit apparaat.');
      }
      final file = PickedFile(info.filename, bytes, mimetype: info.mimetype);
      final ZaakDocument sent;
      if (url == null) {
        sent = await client.create(file,
            name: doc.name, type: type, secrecy: secrecyOfDoc(doc));
      } else {
        if ((await client.document(url)).version > _caseVersion(doc)) {
          throw ZgwException('In de zaak staat een nieuwere versie van '
              '${doc.name}. Haal die eerst op.');
        }
        sent = await client.update(url, file);
      }
      url = sent.url;
      await _setCaseDocument(doc.subject, sent);
    }
    final match = there.where((d) => d.url == url).firstOrNull;
    final note = _zaakNote(item, match?.note ?? '');
    if (match == null) {
      await client.link(zaak, url, name: doc.name, note: note);
    } else if (note != match.note) {
      await client.describe(match.relation, note);
    }
  }

  Future<void> _setCaseDocument(String doc, ZaakDocument there) async {
    final r = _all[doc]!;
    r.set(OmProp.caseDocument, there.url);
    r.set(OmProp.caseDocumentVersion, there.version);
    r.set(OmProp.caseFile, LinkValue(r.getLink(OmProp.file)!));
    await _save(r);
  }

  /// [note], the description of a document in the case, with where [item]
  /// was discussed and what was decided. One line per meeting; what somebody
  /// else wrote stays. Of an item that is not openbaar only the place.
  String _zaakNote(String item, String note) {
    final i = this.item(item);
    final m = i == null ? null : meetingOf(i);
    if (i == null || m == null) return note;
    String line(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
    final open = secrecyOfItem(i) == Secrecy.openbaar;
    final day = DateFormat('d MMMM y', 'nl').format(m.startsAt);
    final start = 'Behandeld in: ${line(m.name)}, $day, ';
    final now = '${start}agendapunt ${i.number}'
        '${open ? ', ${line(i.name)}' : ''}.'
        '${open && i.decision.isNotEmpty ? ' Besluit: ${line(i.decision)}' : ''}';
    final lines = note.isEmpty ? <String>[] : note.split('\n');
    final at = lines.indexWhere((l) => l.startsWith(start));
    at < 0 ? lines.add(now) : lines[at] = now;
    return lines.join('\n');
  }

  static DocKind _kindOf(String name) {
    final n = name.toLowerCase();
    if (n.contains('initiatiefvoorstel')) return DocKind.initiatiefvoorstel;
    if (n.contains('raadsvoorstel') || n.contains('collegevoorstel')) {
      return DocKind.voorstel;
    }
    if (n.contains('besluit')) return DocKind.besluitvormingsstuk;
    if (n.contains('amendement')) return DocKind.amendement;
    if (RegExp(r'\bmotie\b').hasMatch(n)) return DocKind.motie;
    return DocKind.bijlage;
  }
}
