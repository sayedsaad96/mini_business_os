import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'business_document_service.dart';

/// Renders receipt text with Flutter's font shaping before sending ESC/POS
/// raster commands, avoiding assumptions about a printer's code page.
class RasterEscPosReceiptBuilder {
  const RasterEscPosReceiptBuilder({this.width = 576});
  final int width;

  Future<Uint8List> build(BusinessDocumentSnapshot snapshot) async {
    final source = const EscPosReceiptBuilder().build(snapshot);
    final text = <int>[];
    for (var i = 0; i < source.length; i++) {
      if (source[i] == 0x1b && i + 1 < source.length) {
        final command = source[++i];
        if (command == 0x61 && i + 1 < source.length) i++;
      } else if (source[i] == 0x1d &&
          i + 2 < source.length &&
          source[i + 1] == 0x56) {
        i += 2;
      } else {
        text.add(source[i]);
      }
    }
    final output = <int>[0x1b, 0x40, 0x1b, 0x61, 0];
    final bytesPerRow = (width + 7) ~/ 8;
    for (final line in utf8.decode(text).split('\n')) {
      final painter = TextPainter(
        text: TextSpan(
          text: line.isEmpty ? ' ' : line,
          style: const TextStyle(
            fontFamily: 'Cairo',
            color: Color(0xff000000),
            fontSize: 24,
          ),
        ),
        textDirection: RegExp(r'[\u0600-\u06ff]').hasMatch(line)
            ? TextDirection.rtl
            : TextDirection.ltr,
      )..layout(maxWidth: width.toDouble());
      final height = painter.height.ceil().clamp(1, 65535);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(const Color(0xffffffff), ui.BlendMode.src);
      painter.paint(canvas, ui.Offset.zero);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      painter.dispose();
      if (data == null) throw StateError('Could not render receipt');
      final rgba = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      output.addAll([
        0x1d,
        0x76,
        0x30,
        0,
        bytesPerRow & 255,
        bytesPerRow >> 8,
        height & 255,
        height >> 8,
      ]);
      for (var y = 0; y < height; y++) {
        for (var xByte = 0; xByte < bytesPerRow; xByte++) {
          var bits = 0;
          for (var bit = 0; bit < 8; bit++) {
            final x = xByte * 8 + bit;
            if (x < width) {
              final index = (y * width + x) * 4;
              if (rgba[index] + rgba[index + 1] + rgba[index + 2] < 384) {
                bits |= 0x80 >> bit;
              }
            }
          }
          output.add(bits);
        }
      }
    }
    output.addAll([0x0a, 0x0a, 0x1d, 0x56, 0]);
    return Uint8List.fromList(output);
  }
}
