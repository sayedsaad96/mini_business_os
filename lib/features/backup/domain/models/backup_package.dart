import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';
import 'backup_manifest.dart';

class BackupPackage extends Equatable {
  final BackupManifest manifest;
  final Map<String, List<Map<String, dynamic>>> data;

  const BackupPackage({
    required this.manifest,
    required this.data,
  });

  Map<String, dynamic> toJson() {
    return {
      'manifest': manifest.toJson(),
      'data': data,
    };
  }

  factory BackupPackage.fromJson(Map<String, dynamic> json) {
    final manifest =
        BackupManifest.fromJson(json['manifest'] as Map<String, dynamic>);
    final dataRaw = json['data'] as Map<String, dynamic>;

    final data = dataRaw.map((tableName, rowsRaw) {
      final rows = (rowsRaw as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      return MapEntry(tableName, rows);
    });

    return BackupPackage(
      manifest: manifest,
      data: data,
    );
  }

  static String computeChecksum(Map<String, List<Map<String, dynamic>>> data) {
    final jsonString = jsonEncode(data);
    final bytes = utf8.encode(jsonString);
    return sha256.convert(bytes).toString();
  }

  bool verifyChecksum() {
    final computed = computeChecksum(data);
    return computed == manifest.checksum;
  }

  String serialize() {
    return jsonEncode(toJson());
  }

  @override
  List<Object?> get props => [manifest, data];
}
