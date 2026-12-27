import 'dart:convert';

import 'client.dart';

/// Инструменты исследования протокола: отправить любую команду, показать
/// сырой ответ, попробовать эвристику «похоже на посты».
///
/// Нужны там, где раскладка ещё не снята трассой (чтение темы `fj`,
/// профиль `md`/`mp`, избранное). Всё, что здесь угадано, помечено как
/// гипотеза и не должно выдаваться за факт.

/// Разбор аргументов из JSON-подобной строки: `[123, "текст", [1,2]]`.
/// Формат `u` знает только массивы, int32 и строки, поэтому числа с точкой,
/// bool и null отвергаются.
List<Object> parseConsoleArgs(String text) {
  final t = text.trim();
  if (t.isEmpty) return const [];
  final Object? v;
  try {
    v = jsonDecode(t);
  } on FormatException catch (e) {
    throw FormatException('не разобрать аргументы: ${e.message}');
  }
  if (v is! List) {
    throw const FormatException('аргументы должны быть массивом: [1, "a"]');
  }
  return v.map<Object>(_checkU).toList();
}

Object _checkU(Object? v) {
  if (v is int) {
    if (v < -0x80000000 || v > 0x7FFFFFFF) {
      throw FormatException('число вне int32: $v');
    }
    return v;
  }
  if (v is String) return v;
  if (v is List) return v.map<Object>(_checkU).toList();
  throw FormatException('недопустимое значение ${v.runtimeType}: $v');
}

/// Подставляет `{id}`, `{offset}`, `{limit}` в шаблон аргументов и
/// разбирает результат.
List<Object> expandArgsTemplate(
  String template, {
  int id = 0,
  int offset = 0,
  int limit = 20,
}) => parseConsoleArgs(
  template
      .replaceAll('{id}', '$id')
      .replaceAll('{offset}', '$offset')
      .replaceAll('{limit}', '$limit'),
);

/// Читаемый вывод значения с обрезкой длинных строк и глубины.
String prettyU(Object? v, {int maxString = 160, int maxDepth = 8}) {
  final sb = StringBuffer();
  void w(Object? x, int depth, int indent) {
    final pad = '  ' * indent;
    if (x is List) {
      if (x.isEmpty) {
        sb.write('[]');
        return;
      }
      final simple = x.every((e) => e is! List);
      if (simple && x.length <= 12) {
        sb.write('[');
        for (var k = 0; k < x.length; k++) {
          if (k > 0) sb.write(', ');
          w(x[k], depth + 1, indent);
        }
        sb.write(']');
        return;
      }
      if (depth >= maxDepth) {
        sb.write('[…${x.length}]');
        return;
      }
      sb.writeln('[');
      for (var k = 0; k < x.length; k++) {
        sb.write('$pad  ');
        w(x[k], depth + 1, indent + 1);
        sb.writeln(k < x.length - 1 ? ',' : '');
      }
      sb.write('$pad]');
    } else if (x is String) {
      final s = x.length > maxString ? '${x.substring(0, maxString)}…' : x;
      sb.write(jsonEncode(s));
    } else {
      sb.write('$x');
    }
  }

  w(v, 0, 0);
  return sb.toString();
}

/// Ответ как текст для консоли: статус и тело.
String formatResponse(Response r) => 'status ${r.status}\n${prettyU(r.body)}';

/// «Пост», найденный эвристикой. Все поля догаданы по типам значений.
class GuessedPost {
  const GuessedPost({
    required this.id,
    required this.time,
    required this.author,
    required this.text,
    required this.raw,
  });
  final int id, time;
  final String author, text;

  /// Исходная строка ответа, чтобы показать неопознанные поля.
  final List<Object> raw;
}

bool _looksLikeTs(int n) => n >= 946684800 && n <= 4102444800; // 2000..2100

/// Эвристика: ищет в ответе самый длинный список списков, строки которого
/// содержат int (id), правдоподобную метку времени и текст. Автором
/// считается самая короткая непустая строка без пробелов и квадратных
/// скобок, текстом самая длинная строка.
/// Это ГИПОТЕЗА на случай, пока раскладка `fj` не подтверждена трассой.
List<GuessedPost> guessPosts(List<Object> body) {
  List<List<Object>>? best;

  void visit(Object? x) {
    if (x is! List) return;
    final rows = <List<Object>>[
      for (final r in x)
        if (r is List) r.cast<Object>(),
    ];
    if (rows.length >= 1 && rows.length == x.length && rows.every(_postLike)) {
      if (best == null || rows.length > best!.length) best = rows;
    }
    for (final e in x) {
      visit(e);
    }
  }

  visit(body);
  final rows = best;
  if (rows == null) return const [];
  return [for (final r in rows) _toPost(r)];
}

bool _postLike(List<Object> r) {
  final hasInt = r.any((e) => e is int);
  final hasTs = r.any((e) => e is int && _looksLikeTs(e));
  final strings = r.whereType<String>().where((s) => s.isNotEmpty);
  return hasInt && hasTs && strings.isNotEmpty;
}

GuessedPost _toPost(List<Object> r) {
  final strs = r.whereType<String>().toList();
  var text = '';
  for (final s in strs) {
    if (s.length > text.length) text = s;
  }
  String author = '';
  for (final s in strs) {
    if (identical(s, text) || s == text) continue;
    if (s.isEmpty || s.contains(' ') || s.contains('[')) continue;
    if (author.isEmpty || s.length < author.length) author = s;
  }
  final ts =
      r.firstWhere((e) => e is int && _looksLikeTs(e), orElse: () => 0) as int;
  final id = r.firstWhere((e) => e is int, orElse: () => 0) as int;
  return GuessedPost(id: id, time: ts, author: author, text: text, raw: r);
}

/// Варианты раскладки аргументов `fj` для подбора. Реальная раскладка не
/// снята трассой; на `[{id}, {offset}, {limit}]` сервер отвечает статусом 3.
const List<String> fjCandidateTemplates = [
  '[{id}]',
  '[{id}, 0]',
  '[{id}, {offset}]',
  '[{id}, {limit}, {offset}]',
  '[{id}, 0, 0]',
  '[{id}, 0, {offset}, {limit}]',
  '[{id}, {offset}, {limit}, 0]',
  '[{id}, 0, {offset}, {limit}, 0]',
  '[{id}, {offset}, 0]',
  '[{id}, 1]',
  '[{id}, 0, 0, 0]',
  '["{id}"]',
  '["{id}", {offset}, {limit}]',
  '[{id}, "", {offset}]',
];

class ProbeResult {
  const ProbeResult(this.template, this.status, [this.flags = 0]);
  final String template;

  /// Флаги, отправленные в старших битах id запроса.
  final int flags;

  /// Статус ответа или -1, если ответа не было (таймаут/ошибка).
  final int status;
}

/// Перебирает [templates] для читающей команды [cmd], останавливается на
/// первом ответе со статусом 0 и непустым телом. Возвращает всё, что
/// успели попробовать (последний элемент успешный, если подбор удался).
/// Только для читающих команд: изменяющие отвергаются.
Future<List<ProbeResult>> probeTemplates(
  FourpdaClient client,
  String cmd,
  List<String> templates, {
  required int id,
  int offset = 0,
  int limit = 20,
  List<int> flags = const [0],
  Duration pause = const Duration(milliseconds: 250),
  Duration timeout = const Duration(seconds: 8),
}) async {
  if (isMutatingCommand(cmd)) {
    throw ArgumentError('команда $cmd меняет данные, подбор запрещён');
  }
  final out = <ProbeResult>[];
  for (final fl in flags) {
    for (final t in templates) {
      final List<Object> args;
      try {
        args = expandArgsTemplate(t, id: id, offset: offset, limit: limit);
      } on FormatException {
        continue;
      }
      try {
        final r = await client.call(cmd, args, fl, timeout);
        out.add(ProbeResult(t, r.status, fl));
        if (r.ok && r.body.isNotEmpty) return out;
      } on Object {
        out.add(ProbeResult(t, -1, fl));
      }
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
  }
  return out;
}

/// Команды, которые по `docs/PROTOCOL.md` что-то меняют на сервере или
/// аккаунте (отправка сообщений и постов, репутация, жалобы, профиль,
/// регистрация, вход, заметки модерации, ответ на опрос). Консоль не
/// отправляет их без явного разрешения.
const Set<String> mutatingCommands = {
  'qp',
  'mr',
  'ta',
  'fv',
  'fm',
  'mp',
  'mv',
  'mc',
  'mw',
  'ml',
  'ma',
  'ai',
  'tm',
  'ts',
  'td',
  'tc',
  'th',
  'ep',
  'me',
  'mi',
};

bool isMutatingCommand(String cmd) => mutatingCommands.contains(cmd.trim());

/// Тонкая обёртка: отправить произвольную команду и вернуть ответ.
extension ExploreApi on FourpdaClient {
  Future<Response> raw(String cmd, [List<Object> args = const []]) =>
      call(cmd, args);
}
