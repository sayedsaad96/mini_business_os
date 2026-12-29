/// Direction analysis for strings drawn on business documents.
///
/// The PDF engine applies the bidi algorithm to every text span on its own.
/// That keeps an Arabic sentence in reading order, but it also reorders the
/// groups of an identifier that sits inside the sentence (`123-456-789` is
/// drawn as `789-456-123`), and it leaves Arabic words untouched on English
/// documents unless the widget itself is marked right-to-left.
library;

import 'package:pdf/widgets.dart' as pw;

bool _isArabic(int rune) =>
    (rune >= 0x0600 && rune <= 0x06FF) ||
    (rune >= 0x0750 && rune <= 0x077F) ||
    (rune >= 0x08A0 && rune <= 0x08FF) ||
    (rune >= 0xFB50 && rune <= 0xFDFF) ||
    (rune >= 0xFE70 && rune <= 0xFEFF);

bool _isLatinLetter(int rune) =>
    (rune >= 0x41 && rune <= 0x5A) ||
    (rune >= 0x61 && rune <= 0x7A) ||
    (rune >= 0x00C0 && rune <= 0x024F);

/// Alphanumerics joined by `-`, `/`, `.` or `:`: tax numbers, phone numbers,
/// references and dates that must be drawn exactly as written.
final RegExp _identifier = RegExp(
  r'[0-9A-Za-z\u0660-\u0669]+(?:[-/.:][0-9A-Za-z\u0660-\u0669]+)+',
);
final RegExp _digit = RegExp(r'[0-9\u0660-\u0669]');

bool containsArabic(String text) => text.runes.any(_isArabic);

/// Whether [text] reads right-to-left even on an English document, i.e. an
/// Arabic letter comes before any Latin letter. Digits do not decide: a
/// quantity followed by an Arabic unit reads as Arabic.
bool startsRightToLeft(String text) {
  for (final rune in text.runes) {
    if (_isArabic(rune)) return true;
    if (_isLatinLetter(rune)) return false;
  }
  return false;
}

/// Splits [text] into consecutive pieces, every identifier in a piece of its
/// own. The engine then lays each identifier out left-to-right regardless of
/// the Arabic text around it.
List<String> isolateIdentifiers(String text) {
  final pieces = <String>[];
  var start = 0;
  for (final match in _identifier.allMatches(text)) {
    if (!_digit.hasMatch(match[0]!)) continue;
    if (match.start > start) pieces.add(text.substring(start, match.start));
    pieces.add(match[0]!);
    start = match.end;
  }
  if (start < text.length) pieces.add(text.substring(start));
  return pieces;
}

/// Directional runs of an English-document string that starts with Latin text
/// and contains Arabic words further on.
List<({String text, bool rtl})> directionalRuns(String text) {
  final runs = <({String text, bool rtl})>[];
  final buffer = StringBuffer();
  var inRtl = false;

  void flush() {
    if (buffer.isNotEmpty) {
      runs.add((text: buffer.toString(), rtl: inRtl));
      buffer.clear();
    }
  }

  for (final rune in text.runes) {
    if (inRtl && _isLatinLetter(rune)) {
      flush();
      inRtl = false;
    } else if (!inRtl && _isArabic(rune)) {
      flush();
      inRtl = true;
    }
    buffer.writeCharCode(rune);
  }
  flush();
  return runs;
}

/// Draws [text] on a document whose reading direction is given by
/// [rtlDocument], with Arabic words shaped and in reading order and
/// identifiers kept as written.
pw.Widget documentText(
  String text, {
  required pw.TextStyle style,
  required bool rtlDocument,
}) {
  if (!containsArabic(text)) {
    // Numbers and Latin words are laid out left-to-right as they are.
    return pw.Text(text, style: style);
  }
  if (rtlDocument || startsRightToLeft(text)) {
    return _rightToLeft(text, style, rtlDocument: rtlDocument);
  }
  return pw.Wrap(
    children: [
      for (final run in directionalRuns(text))
        if (run.rtl)
          _rightToLeft(run.text, style, rtlDocument: false)
        else
          pw.Text(run.text, style: style),
    ],
  );
}

pw.Widget _rightToLeft(
  String text,
  pw.TextStyle style, {
  required bool rtlDocument,
}) {
  return pw.RichText(
    text: pw.TextSpan(
      children: [
        for (final piece in isolateIdentifiers(text))
          pw.TextSpan(text: piece, style: style),
      ],
    ),
    // On an English page the block sits in a left-to-right flow, so it is
    // aligned to the left edge of its cell instead of the page's start.
    textDirection: rtlDocument ? null : pw.TextDirection.rtl,
    textAlign: rtlDocument ? null : pw.TextAlign.left,
  );
}
