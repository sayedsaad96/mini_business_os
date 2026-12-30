import 'package:flutter/services.dart';

/// Use the same glyph widths as the application for Arabic and mixed text.
Future<void> loadLayoutFonts() async {
  final font = FontLoader('Cairo');
  for (final face in ['Regular', 'SemiBold', 'Bold', 'ExtraBold']) {
    font.addFont(rootBundle.load('assets/fonts/Cairo-$face.ttf'));
  }
  await font.load();
}
