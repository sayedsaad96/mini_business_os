import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_locale_state.dart';

/// Persists the user's language choice (`ar` or `en`) across restarts.
abstract interface class LocaleStorage {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureLocaleStorage implements LocaleStorage {
  static const _storage = FlutterSecureStorage();
  static const _key = 'ui.locale';

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
}

class LocaleCubit extends Cubit<Locale> {
  final LocaleStorage? storage;

  LocaleCubit({this.storage, Locale initialLocale = const Locale('ar')})
    : super(initialLocale) {
    AppLocaleState.setLanguageCode(state.languageCode);
    final saved = storage;
    if (saved != null) {
      _restore(saved);
    }
  }

  bool get isArabic => state.languageCode != 'en';

  Future<void> _restore(LocaleStorage storage) async {
    try {
      final value = await storage.read();
      if (isClosed) return;
      final decoded = _decode(value);
      AppLocaleState.setLanguageCode(decoded.languageCode);
      emit(decoded);
    } catch (_) {
      // Keep default Arabic locale when storage is unavailable.
    }
  }

  void setLocale(Locale locale) {
    final normalized = locale.languageCode == 'en'
        ? const Locale('en')
        : const Locale('ar');
    if (normalized == state) return;
    AppLocaleState.setLanguageCode(normalized.languageCode);
    emit(normalized);
    final saved = storage;
    if (saved != null) {
      saved.write(normalized.languageCode).catchError((Object _) {});
    }
  }

  void toggle() =>
      setLocale(isArabic ? const Locale('en') : const Locale('ar'));

  static Locale _decode(String? value) =>
      value == 'en' ? const Locale('en') : const Locale('ar');
}
