import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';

Directory? _mobileDir;

/// Инициализация каталога локальных настроек на мобильных платформах.
/// На ПК используются стандартные каталоги (`XDG_CONFIG_HOME`, `APPDATA`,
/// `Application Support`), поэтому тест без платформенных каналов работает
/// сразу.
Future<void> initLocalStore() async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      _mobileDir = await getApplicationSupportDirectory();
    } catch (_) {
      _mobileDir = null;
    }
  }
}

/// Файл в каталоге настроек приложения (`fourpda_app/<name>`).
File? appConfigFile(String name) {
  if (_mobileDir != null) {
    return File('${_mobileDir!.path}/$name');
  }
  final env = Platform.environment;
  String? base;
  if (Platform.isWindows) {
    base = env['APPDATA'];
  } else if (Platform.isMacOS) {
    base =
        env['HOME'] == null
            ? null
            : '${env['HOME']}/Library/Application Support';
  } else if (Platform.isLinux) {
    base =
        env['XDG_CONFIG_HOME'] ??
        (env['HOME'] == null ? null : '${env['HOME']}/.config');
  }
  return base == null ? null : File('$base/fourpda_app/$name');
}

class FavTopic {
  const FavTopic(this.id, this.title);
  final int id;
  final String title;
}

/// Локальное избранное: темы, отмеченные звёздочкой в приложении.
class LocalFavorites extends ChangeNotifier {
  LocalFavorites._();
  static final LocalFavorites instance = LocalFavorites._();

  final List<FavTopic> _items = [];
  List<FavTopic> get items => List.unmodifiable(_items);

  bool has(int id) => _items.any((e) => e.id == id);

  File? _file() => appConfigFile('favorites.json');

  Future<void> load() async {
    try {
      final f = _file();
      if (f == null || !f.existsSync()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is List) {
        _items
          ..clear()
          ..addAll([
            for (final e in j)
              if (e is Map && e['id'] is int && e['title'] is String)
                FavTopic(e['id'] as int, e['title'] as String),
          ]);
        notifyListeners();
      }
    } catch (_) {
      // повреждённый файл не должен мешать запуску
    }
  }

  Future<void> _save() async {
    try {
      final f = _file();
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode([
          for (final e in _items) {'id': e.id, 'title': e.title},
        ]),
      );
    } catch (_) {
      // нет доступа к каталогу: остаёмся в памяти
    }
  }

  void toggle(int id, String title) {
    final i = _items.indexWhere((e) => e.id == id);
    if (i >= 0) {
      _items.removeAt(i);
    } else {
      _items.insert(0, FavTopic(id, title));
    }
    notifyListeners();
    _save();
  }
}

class SavedLogin {
  const SavedLogin(this.memberId, this.loginKey);
  final int memberId;
  final String loginKey;
}

/// «Запомнить вход»: хранится member id и ключ входа (login_key), но не
/// пароль. Файл читает только владелец (chmod 600 на Linux и macOS).
/// «Выйти» удаляет сохранённый ключ.
class SessionStore {
  static Future<SavedLogin?> load() async {
    try {
      final f = appConfigFile('session.json');
      if (f == null || !f.existsSync()) return null;
      final j = jsonDecode(await f.readAsString());
      if (j is Map && j['id'] is int && j['key'] is String) {
        final key = j['key'] as String;
        if (key.length == 32) return SavedLogin(j['id'] as int, key);
      }
    } catch (_) {}
    return null;
  }

  static Future<void> save(int memberId, String loginKey) async {
    try {
      final f = appConfigFile('session.json');
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({'id': memberId, 'key': loginKey}));
      if (Platform.isLinux || Platform.isMacOS) {
        await Process.run('chmod', ['600', f.path]);
      }
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final f = appConfigFile('session.json');
      if (f != null && f.existsSync()) await f.delete();
    } catch (_) {}
  }
}

/// Сохранение настроек интерфейса ([AppLayout]) между запусками.
class LayoutStore {
  static Future<AppLayout?> load() async {
    try {
      final f = appConfigFile('layout.json');
      if (f == null || !f.existsSync()) return null;
      return AppLayout.fromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(AppLayout layout) async {
    try {
      final f = appConfigFile('layout.json');
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(layout.toJson()));
    } catch (_) {}
  }
}

/// Последний успешный адрес сервера, чтобы не ждать перебор при каждом запуске.
class EndpointStore {
  static Future<Endpoint?> load() async {
    try {
      final f = appConfigFile('endpoint.json');
      if (f == null || !f.existsSync()) return null;
      return Endpoint.tryFromJson(jsonDecode(await f.readAsString()));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Endpoint endpoint) async {
    try {
      final f = appConfigFile('endpoint.json');
      if (f == null) return;
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(endpoint.toJson()));
    } catch (_) {}
  }
}
