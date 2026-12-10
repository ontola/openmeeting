import 'models.dart';

/// What a new caucus document starts from: its fixed layout, in Markdown
/// (headings, paragraphs, lists), written into the document's body.
class DraftTemplate {
  const DraftTemplate({
    required this.id,
    required this.label,
    required this.hint,
    required this.kind,
    required this.text,
  });

  final String id;
  final String label;

  /// One line under the label in the picker.
  final String hint;

  /// What it becomes when filed: a motie, an amendement, or [DocKind.bijlage].
  final DocKind kind;

  /// The body, with `{titel}`, `{gemeente}`, `{datum}`, `{fractie}` and
  /// `{voorstel}` filled in by [fill].
  final String text;

  /// [text] for a document called [title].
  String fill({
    required String title,
    String municipality = '',
    String party = '',
    String meetingDate = '',
    String proposal = '',
  }) =>
      text
          .replaceAll('{titel}', title)
          .replaceAll('{gemeente}', municipality.isEmpty ? '...' : municipality)
          .replaceAll('{datum}', meetingDate.isEmpty ? '...' : meetingDate)
          .replaceAll('{fractie}', party.isEmpty ? '...' : party)
          .replaceAll('{voorstel}', proposal.isEmpty ? '...' : proposal);
}

/// The templates offered for a new document, the empty one first.
const draftTemplates = [
  DraftTemplate(
    id: 'leeg',
    label: 'Leeg document',
    hint: 'Een eigen opzet, notities of een spreektekst',
    kind: DocKind.bijlage,
    text: '',
  ),
  DraftTemplate(
    id: 'motie',
    label: 'Motie',
    hint: 'Constaterende dat, overwegende dat, verzoekt het college',
    kind: DocKind.motie,
    text:
        '''De raad van de gemeente {gemeente}, in vergadering bijeen op {datum},

gehoord de beraadslaging,

## Constaterende dat

- wat je hebt vastgesteld

## Overwegende dat

- waarom dat ertoe doet

## Verzoekt het college

- wat het college moet doen

en gaat over tot de orde van de dag.

Ingediend door: {fractie}
''',
  ),
  DraftTemplate(
    id: 'amendement',
    label: 'Amendement',
    hint: 'Een wijziging van het ontwerpbesluit',
    kind: DocKind.amendement,
    text:
        '''De raad van de gemeente {gemeente}, in vergadering bijeen op {datum},

gelet op het raadsvoorstel {voorstel},

besluit het ontwerpbesluit als volgt te wijzigen:

## Wijziging

- de tekst die vervalt
- de tekst die ervoor in de plaats komt

## Toelichting

Waarom deze wijziging nodig is.

Ingediend door: {fractie}
''',
  ),
  DraftTemplate(
    id: 'vragen',
    label: 'Schriftelijke vragen',
    hint: 'Vragen aan het college',
    kind: DocKind.bijlage,
    text: '''Aan het college van burgemeester en wethouders van {gemeente}

## Inleiding

Waar de vragen over gaan.

## Vragen

1. Eerste vraag
2. Tweede vraag

Ingediend door: {fractie}
''',
  ),
  DraftTemplate(
    id: 'spreektekst',
    label: 'Spreektekst',
    hint: 'De inbreng van de fractie bij een agendapunt',
    kind: DocKind.bijlage,
    text: '''## Standpunt van {fractie}

## Vragen aan de wethouder

- eerste vraag

## Voorstellen

- moties of amendementen die we indienen
''',
  ),
];
