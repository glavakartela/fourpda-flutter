import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:path_provider/path_provider.dart';

Directory? _mobileDir;

/// Initializes the local config directory on mobile platforms.
/// Desktop uses standard directories (`XDG_CONFIG_HOME`, `APPDATA`, `Application Support`).
Future<void> initLocalStore() async {
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      _mobileDir = await getApplicationSupportDirectory();
    } catch (_) {
      _mobileDir = null;
    }
  }
}

/// Returns a file inside the app config directory (`fourpda_app/<name>`).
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

/// Local favorites: topics starred inside the app.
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
      // ignore corrupted file on startup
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
      // directory unavailable: stay in memory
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

/// "Remember login": stores member ID and login_key (never the password) with
/// owner-only permissions (chmod 600 on Linux/macOS). Sign-out deletes the key.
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

/// Persists UI layout preferences ([AppLayout]) across launches.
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

/// Caches the last working server endpoint to skip probing on startup.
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
