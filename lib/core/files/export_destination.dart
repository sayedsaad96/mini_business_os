import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart' as share;

enum ExportResult { saved, shared, cancelled }

typedef ExportHandler = Future<ExportResult> Function(
  String name,
  String mimeType,
  Uint8List bytes,
);

/// Delivers an in-memory file through the system save dialog or share sheet.
class ExportDestination {
  final ExportHandler? _handler;
  const ExportDestination() : _handler = null;
  const ExportDestination.forTesting(this._handler);

  Future<ExportResult> deliver({
    required String name,
    required String mimeType,
    required Uint8List bytes,
    Future<void> Function()? beforeRelease,
  }) async {
    if (_handler case final handler?) {
      await beforeRelease?.call();
      return handler(name, mimeType, bytes);
    }
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      final extension = name.split('.').last;
      final location = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: [
          XTypeGroup(label: extension.toUpperCase(), extensions: [extension]),
        ],
      );
      if (location == null) {
        return ExportResult.cancelled;
      }
      await beforeRelease?.call();
      await XFile.fromData(
        bytes,
        mimeType: mimeType,
        name: name,
      ).saveTo(location.path);
      return ExportResult.saved;
    }
    await beforeRelease?.call();
    final result = await share.SharePlus.instance.share(
      share.ShareParams(
        files: [share.XFile.fromData(bytes, mimeType: mimeType, name: name)],
        fileNameOverrides: [name],
      ),
    );
    return result.status == share.ShareResultStatus.dismissed
        ? ExportResult.cancelled
        : ExportResult.shared;
  }
}
