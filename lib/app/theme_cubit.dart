import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

/// Persists the user's theme preference so it survives restarts.
abstract interface class ThemeModeStorage {
  Future<String?> read();
  Future<void> write(String value);
}

class SecureThemeModeStorage implements ThemeModeStorage {
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  static const _key = 'ui.themeMode';
}

/// Holds the active [ThemeMode] and toggles it from the app bar.
class ThemeCubit extends Cubit<ThemeMode> {
  final ThemeModeStorage? storage;

  ThemeCubit({this.storage}) : super(ThemeMode.light) {
    final saved = storage;
    if (saved != null) {
      _restore(saved);
    }
  }

  Future<void> _restore(ThemeModeStorage storage) async {
    try {
      final value = await storage.read();
      if (isClosed) return;
      emit(_decode(value));
    } catch (_) {
      // Preference stays light when storage is unavailable (e.g. tests).
    }
  }

  void setMode(ThemeMode mode) {
    if (mode == state) return;
    emit(mode);
    final saved = storage;
    if (saved != null) {
      saved.write(_encode(mode)).catchError((Object _) {});
    }
  }

  void toggle() {
    setMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }

  static String _encode(ThemeMode mode) => mode.name;

  static ThemeMode _decode(String? value) => switch (value) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      };
}
