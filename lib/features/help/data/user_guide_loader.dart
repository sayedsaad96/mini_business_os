import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/models/user_guide_models.dart';

class UserGuideLoader {
  UserGuideLoader({this.bundle});

  static const String assetPath = 'assets/catalog/guide_content.json';

  final AssetBundle? bundle;
  static UserGuideDocument? _cachedDefault;

  Future<UserGuideDocument> load() async {
    if (bundle == null && _cachedDefault != null) {
      return _cachedDefault!;
    }
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final document = UserGuideDocument.fromJson(decoded);
    if (bundle == null) {
      _cachedDefault = document;
    }
    return document;
  }

  static void clearCache() => _cachedDefault = null;
}
