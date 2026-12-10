import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../data/models.dart';
import '../data/ns.dart';
import 'common.dart';
import 'pdf_screen.dart';
import 'theme.dart';

/// The first page of [doc], small, as openbesluitvorming.nl shows it in
/// search results and agenda items. A document loaded from there gets the
/// page image it renders (cached for good, quick on a phone); any other PDF
/// is rendered here with pdfrx, an uploaded image is shown small, any other
/// file gets the icon of its kind. Nothing: the document icon.
class DocThumb extends StatelessWidget {
  const DocThumb({super.key, required this.doc, this.width = 44});
  final Doc doc;
  final double width;

  /// Off in widget tests, whose engine has no PDFium: the thumbnail then
  /// shows the document icon.
  @visibleForTesting
  static bool renderPdfs = true;

  /// Page 1 as a JPEG from openbesluitvorming.nl, for a document that came
  /// from there (its ORI id is `document:…`).
  static Uri? obvPage(Doc doc, {double scale = 2}) {
    final id = doc.text(OmProp.oriIdentifier);
    if (!id.startsWith('document:')) return null;
    return Uri.parse('https://openbesluitvorming.nl/api/entities/'
        '${Uri.encodeComponent(id)}/pdf/page/1${scale >= 2 ? '?scale=2' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final height = width * 1.414;
    final fallback = Center(
        child: Icon(Icons.description_outlined,
            color: om.muted, size: width * 0.5));
    Widget page;
    final image = obvPage(doc);
    final file = doc.file == null ? null : context.council.fileOf(doc);
    if (file != null && !file.isPdf) {
      final icon = Center(
          child: Icon(fileIcon(file.mimetype),
              color: om.muted, size: width * 0.5));
      page = file.isImage
          ? FileBytes(
              file: file.subject,
              waiting: icon,
              builder: (context, bytes) => Image.memory(bytes,
                  fit: BoxFit.cover,
                  cacheWidth: (width * 3).round(),
                  errorBuilder: (c, e, s) => icon))
          : icon;
    } else if (image != null) {
      page = Image.network(image.toString(),
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          errorBuilder: (c, e, s) => fallback);
    } else {
      final source = renderPdfs ? pdfSourceOf(context, doc) : null;
      Widget builder(BuildContext context, PdfDocument? d) => d == null
          ? fallback
          : PdfPageView(
              document: d,
              pageNumber: 1,
              maximumDpi: 72,
              alignment: Alignment.topCenter,
              // Flat paper: no drop shadow of its own inside the frame.
              decoration: const BoxDecoration(color: Colors.white));
      final uri = source?.uri;
      final asset = source?.asset;
      final file = source?.file;
      page = file != null
          ? FileBytes(
              file: file,
              waiting: fallback,
              builder: (context, bytes) => PdfDocumentViewBuilder(
                  documentRef: PdfDocumentRefData(bytes, sourceName: file),
                  builder: builder,
                  errorBuilder: (c, e, s) => fallback))
          : uri != null
              ? PdfDocumentViewBuilder.uri(uri,
                  builder: builder, errorBuilder: (c, e, s) => fallback)
              : asset != null
                  ? PdfDocumentViewBuilder.asset(asset,
                      builder: builder, errorBuilder: (c, e, s) => fallback)
                  : fallback;
    }
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        // Square, like paper, with a hairline edge.
        border: Border.all(color: om.line, width: 0.5),
      ),
      child: ExcludeSemantics(child: page),
    );
  }
}
