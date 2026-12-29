/// Reads back what the `pdf` package drew: every word of every page with its
/// position, font and Unicode text, decoded through the embedded ToUnicode
/// maps. Lets tests assert on the real output instead of trusting the
/// layout engine.
library;

import 'dart:convert';
import 'dart:io';

/// One word as it was drawn. [text] is in visual order, with Arabic letters
/// as presentation forms.
class PdfTextItem {
  const PdfTextItem({
    required this.font,
    required this.size,
    required this.x,
    required this.end,
    required this.y,
    required this.text,
  });

  /// `BaseFont` name of the font that drew the word.
  final String font;
  final double size;

  /// Left and right edges in page points, measured from the page's left.
  final double x;
  final double end;

  /// Baseline in page points, measured from the page's top.
  final double y;
  final String text;

  double get width => end - x;

  /// The word in logical order with Arabic letters un-shaped: the string the
  /// document was given.
  String get logical => logicalWord(text);

  /// Whether every Arabic letter is a presentation form, i.e. the word was
  /// shaped into its joined glyphs before it was drawn.
  bool get isShaped =>
      text.runes.every((r) => r < 0x80 || (r >= 0xFE70 && r <= 0xFEFF));

  @override
  String toString() =>
      '"$text" @${x.toStringAsFixed(1)}'
      '-${end.toStringAsFixed(1)} ($font)';
}

class PdfTextPage {
  const PdfTextPage(this.items, this.fonts);

  /// Words in drawing order.
  final List<PdfTextItem> items;

  /// `BaseFont` names of every font the page references.
  final Set<String> fonts;

  /// Words sharing the baseline of the first drawn word whose logical text
  /// contains [part], ordered from the left edge of the page to the right.
  List<PdfTextItem> lineContaining(String part) {
    final anchor = items.firstWhere((i) => i.logical.contains(part));
    return items.where((i) => (i.y - anchor.y).abs() < 0.6).toList()
      ..sort((a, b) => a.x.compareTo(b.x));
  }

  /// [lineContaining], as logical strings from left to right.
  List<String> lineText(String part) =>
      lineContaining(part).map((i) => i.logical).toList();
}

List<PdfTextPage> readPdfPages(List<int> bytes) {
  final raw = latin1.decode(bytes);
  final objects = <int, _PdfObject>{};
  for (final match in _objectStart.allMatches(raw)) {
    final end = raw.indexOf('endobj', match.end);
    final streamAt = raw.indexOf('stream', match.end);
    final body = raw.substring(match.end, end);
    if (streamAt < 0 || streamAt >= end) {
      objects[int.parse(match.group(1)!)] = _PdfObject(body, null);
      continue;
    }
    final dict = raw.substring(match.end, streamAt);
    final length = int.parse(_length.firstMatch(dict)!.group(1)!);
    var start = streamAt + 'stream'.length;
    while (raw[start] == '\r' || raw[start] == '\n') {
      start++;
    }
    var data = raw.substring(start, start + length);
    if (dict.contains('/FlateDecode')) {
      data = latin1.decode(ZLibDecoder().convert(latin1.encode(data)));
    }
    objects[int.parse(match.group(1)!)] = _PdfObject(dict, data);
  }

  int? reference(String source, String key) {
    final match = RegExp('$key ([0-9]+) 0 R').firstMatch(source);
    return match == null ? null : int.parse(match.group(1)!);
  }

  final root = objects.values.firstWhere((o) => o.dict.contains('/Type/Pages'));
  final pageIds = _references
      .allMatches(_kids.firstMatch(root.dict)!.group(1)!)
      .map((m) => int.parse(m.group(1)!));

  return [
    for (final id in pageIds)
      if (objects[id] != null) _readPage(objects[id]!, objects, reference),
  ];
}

PdfTextPage _readPage(
  _PdfObject page,
  Map<int, _PdfObject> objects,
  int? Function(String, String) reference,
) {
  final height = double.parse(_mediaBox.firstMatch(page.dict)!.group(1)!);
  final fonts = <String, _PdfFont>{};
  final resources = _fontResources.firstMatch(page.dict);
  if (resources != null) {
    for (final entry in _resourceEntry.allMatches(resources.group(1)!)) {
      final dict = objects[int.parse(entry.group(2)!)]!.dict;
      final toUnicode = reference(dict, '/ToUnicode');
      // Composite fonts point at a per-glyph width array; simple fonts carry
      // their widths inline.
      final widthsArray = _widthsArray.firstMatch(dict);
      final inlineWidths = _inlineWidths.firstMatch(dict);
      fonts['/${entry.group(1)}'] = _PdfFont(
        baseFont: _baseFont.firstMatch(dict)!.group(1)!,
        cidFont: dict.contains('/Subtype/Type0'),
        toUnicode: _cMap(toUnicode == null ? null : objects[toUnicode]!.data),
        widths: widthsArray != null
            ? _numbers(objects[int.parse(widthsArray.group(1)!)]!.dict)
            : inlineWidths == null
            ? const []
            : _numbers(inlineWidths.group(1)!),
      );
    }
  }

  final contents = _contents.firstMatch(page.dict)!.group(0)!;
  final stream = _references
      .allMatches(contents)
      .map((m) => objects[int.parse(m.group(1)!)]!.data!)
      .join();

  final items = <PdfTextItem>[];
  final operands = <String>[];
  final array = <String>[];
  var inArray = false;
  final matrices = <List<double>>[
    [1, 0, 0, 1, 0, 0],
  ];
  var ctm = matrices.last;
  _PdfFont? font;
  var size = 0.0;
  var tx = 0.0;
  var ty = 0.0;

  double operand(int index) => double.parse(operands[operands.length - index]);

  void draw() {
    final active = font!;
    final encoded = operands.last;
    final x = ctm[0] * tx + ctm[2] * ty + ctm[4];
    final y = ctm[1] * tx + ctm[3] * ty + ctm[5];
    items.add(
      PdfTextItem(
        font: active.baseFont,
        size: size,
        x: x,
        end: x + active.width(encoded, size),
        y: height - y,
        text: active.decode(encoded),
      ),
    );
  }

  for (final token in _tokens(stream)) {
    if (token == '[') {
      inArray = true;
      array.clear();
      continue;
    }
    if (token == ']') {
      operands.add(array.join());
      inArray = false;
      continue;
    }
    if (inArray) {
      if (_isString(token)) array.add(token);
      continue;
    }
    switch (token) {
      case 'q':
        matrices.add(List.of(ctm));
      case 'Q':
        if (matrices.length > 1) ctm = matrices.removeLast();
      case 'cm':
        ctm = _multiply([
          operand(6),
          operand(5),
          operand(4),
          operand(3),
          operand(2),
          operand(1),
        ], ctm);
        operands.clear();
      case 'BT':
        tx = 0;
        ty = 0;
      case 'Tf':
        size = operand(1);
        font = fonts[operands[operands.length - 2]];
        operands.clear();
      case 'Td':
      case 'TD':
        tx += operand(2);
        ty += operand(1);
        operands.clear();
      case 'Tm':
        tx = operand(2);
        ty = operand(1);
        operands.clear();
      case 'Tj':
      case 'TJ':
        draw();
        operands.clear();
      case _:
        if (double.tryParse(token) != null ||
            token.startsWith('/') ||
            _isString(token)) {
          operands.add(token);
        } else {
          operands.clear();
        }
    }
  }
  return PdfTextPage(items, fonts.values.map((f) => f.baseFont).toSet());
}

/// Presentation forms (U+FE70–U+FEFF) back to base letters.
final Map<int, String> _unshape = {
  for (final (base, first, count) in const [
    (0x0621, 0xFE80, 1), // ء
    (0x0622, 0xFE81, 2), // آ
    (0x0623, 0xFE83, 2), // أ
    (0x0624, 0xFE85, 2), // ؤ
    (0x0625, 0xFE87, 2), // إ
    (0x0626, 0xFE89, 4), // ئ
    (0x0627, 0xFE8D, 2), // ا
    (0x0628, 0xFE8F, 4), // ب
    (0x0629, 0xFE93, 2), // ة
    (0x062A, 0xFE95, 4), // ت
    (0x062B, 0xFE99, 4), // ث
    (0x062C, 0xFE9D, 4), // ج
    (0x062D, 0xFEA1, 4), // ح
    (0x062E, 0xFEA5, 4), // خ
    (0x062F, 0xFEA9, 2), // د
    (0x0630, 0xFEAB, 2), // ذ
    (0x0631, 0xFEAD, 2), // ر
    (0x0632, 0xFEAF, 2), // ز
    (0x0633, 0xFEB1, 4), // س
    (0x0634, 0xFEB5, 4), // ش
    (0x0635, 0xFEB9, 4), // ص
    (0x0636, 0xFEBD, 4), // ض
    (0x0637, 0xFEC1, 4), // ط
    (0x0638, 0xFEC5, 4), // ظ
    (0x0639, 0xFEC9, 4), // ع
    (0x063A, 0xFECD, 4), // غ
    (0x0641, 0xFED1, 4), // ف
    (0x0642, 0xFED5, 4), // ق
    (0x0643, 0xFED9, 4), // ك
    (0x0644, 0xFEDD, 4), // ل
    (0x0645, 0xFEE1, 4), // م
    (0x0646, 0xFEE5, 4), // ن
    (0x0647, 0xFEE9, 4), // ه
    (0x0648, 0xFEED, 2), // و
    (0x0649, 0xFEEF, 2), // ى
    (0x064A, 0xFEF1, 4), // ي
    (0x064B, 0xFE70, 1), // ً
    (0x064C, 0xFE72, 1), // ٌ
    (0x064D, 0xFE74, 1), // ٍ
    (0x064E, 0xFE76, 1), // َ
    (0x064F, 0xFE78, 1), // ُ
    (0x0650, 0xFE7A, 1), // ِ
    (0x0651, 0xFE7C, 1), // ّ
    (0x0652, 0xFE7E, 1), // ْ
  ])
    for (var i = 0; i < count; i++) first + i: String.fromCharCode(base),
  // Lam-alef ligatures stand for two letters.
  0xFEF5: 'لآ',
  0xFEF6: 'لآ',
  0xFEF7: 'لأ',
  0xFEF8: 'لأ',
  0xFEF9: 'لإ',
  0xFEFA: 'لإ',
  0xFEFB: 'لا',
  0xFEFC: 'لا',
};

/// Brackets the bidi algorithm draws mirrored inside right-to-left runs.
const _mirror = {'(': ')', ')': '(', '[': ']', ']': '[', '<': '>', '>': '<'};

/// Restores the logical word behind a drawn right-to-left run: base letters
/// in reading order, brackets un-mirrored, and punctuation that the run
/// leaves on its left side moved back to the end. A word without Arabic
/// letters (a number, an identifier) is returned as drawn.
String logicalWord(String visual) {
  if (!visual.runes.any((r) => _unshape.containsKey(r))) return visual;
  final units = <String>[
    for (final rune in visual.runes.toList().reversed)
      _unmirror(_unshape[rune] ?? String.fromCharCode(rune)),
  ];
  var trailing = 0;
  while (trailing < units.length && _isNeutral(units[trailing])) {
    trailing++;
  }
  if (trailing == units.length) return units.join();
  return [...units.sublist(trailing), ...units.take(trailing)].join();
}

String _unmirror(String unit) => _mirror[unit] ?? unit;

bool _isNeutral(String unit) =>
    unit.length == 1 && double.tryParse(unit) == null && !_isLetter(unit);

bool _isLetter(String unit) {
  final rune = unit.runes.first;
  return (rune >= 0x41 && rune <= 0x5A) ||
      (rune >= 0x61 && rune <= 0x7A) ||
      (rune >= 0x0600 && rune <= 0x6FF) ||
      (rune >= 0x00C0 && rune <= 0x024F);
}

class _PdfObject {
  const _PdfObject(this.dict, this.data);
  final String dict;
  final String? data;
}

class _PdfFont {
  _PdfFont({
    required this.baseFont,
    required this.cidFont,
    required this.toUnicode,
    required this.widths,
  });

  final String baseFont;
  final bool cidFont;
  final Map<int, String> toUnicode;
  final List<double> widths;

  List<int> _codes(String encoded) {
    final bytes = _bytes(encoded);
    if (!cidFont) return bytes;
    return [
      for (var i = 0; i + 1 < bytes.length; i += 2)
        bytes[i] << 8 | bytes[i + 1],
    ];
  }

  String decode(String encoded) =>
      _codes(encoded).map((c) => toUnicode[c] ?? String.fromCharCode(c)).join();

  double width(String encoded, double size) {
    if (widths.isEmpty) return 0;
    final units = _codes(encoded)
        .fold(0.0, (sum, c) => c < widths.length ? sum + widths[c] : sum);
    return units * size / 1000;
  }
}

List<int> _bytes(String encoded) {
  if (encoded.startsWith('<')) {
    final hex = encoded.substring(1, encoded.length - 1);
    return [
      for (var i = 0; i + 1 < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ];
  }
  final body = encoded.substring(1, encoded.length - 1);
  final out = <int>[];
  for (var i = 0; i < body.length; i++) {
    if (body[i] == '\\') {
      i++;
      const escapes = {'n': 10, 'r': 13, 't': 9, 'b': 8, 'f': 12};
      out.add(escapes[body[i]] ?? body.codeUnitAt(i));
    } else {
      out.add(body.codeUnitAt(i));
    }
  }
  return out;
}

Map<int, String> _cMap(String? data) {
  final map = <int, String>{};
  if (data == null) return map;
  for (final match in _bfChar.allMatches(data)) {
    map[int.parse(match.group(1)!, radix: 16)] = String.fromCharCode(
      int.parse(match.group(2)!, radix: 16),
    );
  }
  for (final match in _bfRange.allMatches(data)) {
    final start = int.parse(match.group(1)!, radix: 16);
    final end = int.parse(match.group(2)!, radix: 16);
    final to = int.parse(match.group(3)!, radix: 16);
    for (var c = start; c <= end; c++) {
      map[c] = String.fromCharCode(to + c - start);
    }
  }
  return map;
}

List<double> _numbers(String data) => [
  for (final m in _number.allMatches(data)) double.parse(m.group(0)!),
];

List<double> _multiply(List<double> m, List<double> c) => [
  m[0] * c[0] + m[1] * c[2],
  m[0] * c[1] + m[1] * c[3],
  m[2] * c[0] + m[3] * c[2],
  m[2] * c[1] + m[3] * c[3],
  m[4] * c[0] + m[5] * c[2] + c[4],
  m[4] * c[1] + m[5] * c[3] + c[5],
];

bool _isDelimiter(int c) =>
    c == 0x20 ||
    c == 0x0A ||
    c == 0x0D ||
    c == 0x09 ||
    c == 0 ||
    c == 0x3C || // <
    c == 0x3E || // >
    c == 0x5B || // [
    c == 0x5D || // ]
    c == 0x7B || // {
    c == 0x7D; // }

/// Content-stream tokens: operators, numbers, names and strings. Dictionaries
/// and arrays are split into their delimiters.
Iterable<String> _tokens(String source) sync* {
  var i = 0;
  while (i < source.length) {
    final code = source.codeUnitAt(i);
    if (code == 0x20 || code == 0x0A || code == 0x0D || code == 0x09) {
      i++;
    } else if (code == 0x3C) {
      if (i + 1 < source.length && source.codeUnitAt(i + 1) == 0x3C) {
        yield '<<';
        i += 2;
      } else {
        final end = source.indexOf('>', i);
        yield source.substring(i, end + 1);
        i = end + 1;
      }
    } else if (code == 0x3E) {
      final closed = i + 1 < source.length && source.codeUnitAt(i + 1) == 0x3E;
      yield closed ? '>>' : '>';
      i += closed ? 2 : 1;
    } else if (code == 0x5B || code == 0x5D || code == 0x7B || code == 0x7D) {
      yield source[i];
      i++;
    } else if (code == 0x28) {
      var depth = 1;
      var j = i + 1;
      while (j < source.length && depth > 0) {
        final c = source.codeUnitAt(j);
        if (c == 0x5C) {
          j += 2;
          continue;
        }
        if (c == 0x28) depth++;
        if (c == 0x29) depth--;
        j++;
      }
      yield source.substring(i, j);
      i = j;
    } else {
      var j = i;
      while (j < source.length && !_isDelimiter(source.codeUnitAt(j))) {
        j++;
      }
      yield source.substring(i, j);
      i = j;
    }
  }
}

bool _isString(String token) => token.startsWith('<') || token.startsWith('(');

final _objectStart = RegExp(r'(?<![0-9])([0-9]+) 0 obj');
final _length = RegExp(r'/Length ([0-9]+)');
final _kids = RegExp(r'/Kids ?\[(.*?)\]');
final _references = RegExp(r'([0-9]+) 0 R');
final _mediaBox = RegExp(r'/MediaBox ?\[0 0 [0-9.]+ ([0-9.]+)\]');
final _fontResources = RegExp(r'/Font ?<<(.*?)>>');
final _resourceEntry = RegExp(r'/([A-Za-z0-9]+) ([0-9]+) 0 R');
final _baseFont = RegExp(r'/BaseFont ?/([A-Za-z0-9+_,.-]+)');
final _inlineWidths = RegExp(r'/Widths ?\[([0-9. ]*)\]');
final _widthsArray = RegExp(r'/W ?\[0 ([0-9]+) 0 R\]');
final _contents = RegExp(r'/Contents ?(([0-9]+) 0 R|\[(.*?)\])');
final _bfChar = RegExp(r'<([0-9A-Fa-f]+)> <([0-9A-Fa-f]+)>');
final _bfRange = RegExp(r'<([0-9A-Fa-f]+)> <([0-9A-Fa-f]+)> <([0-9A-Fa-f]+)>');
final _number = RegExp(r'-?[0-9.]+');
