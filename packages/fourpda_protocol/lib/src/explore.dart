import 'dart:convert';

import 'client.dart';

/// Protocol exploration utilities: send raw commands, inspect responses,
/// and heuristically extract post-like rows.
///
/// Used where layouts lack packet traces (`fj` topics, `md`/`mp` profiles,
/// favorites). Guessed fields are hypotheses and not guaranteed facts.

/// Parses arguments from a JSON-like string: `[123, "text", [1,2]]`.
/// The `u` format only supports lists, int32, and strings; floats, bools,
/// and nulls are rejected.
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

/// Substitutes `{id}`, `{offset}`, `{limit}` in [template] and parses the result.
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

/// Human-readable formatting with string and depth truncation.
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

/// Formats a response for console display (status and body).
String formatResponse(Response r) => 'status ${r.status}\n${prettyU(r.body)}';

/// Post record inferred heuristically by value types.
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

  /// Raw response row for displaying unidentified fields.
  final List<Object> raw;
}

bool _looksLikeTs(int n) => n >= 946684800 && n <= 4102444800; // 2000..2100

/// Heuristically finds the longest list of rows containing an int (id),
/// a plausible timestamp, and text. Shortest spaceless non-bracket string
/// is treated as author; longest string as text. Hypothesis until `fj` is traced.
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

/// Candidate `fj` argument layouts for probing. Actual layout is untraced;
/// `[{id}, {offset}, {limit}]` returns status 3.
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

  /// Flags sent in the high bits of the request ID.
  final int flags;

  /// Response status, or -1 on timeout/error.
  final int status;
}

/// Probes [templates] for read-only command [cmd], stopping at the first
/// status 0 response with a non-empty body. Rejects mutating commands.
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

/// Commands that mutate server or account state per `docs/PROTOCOL.md`
/// (posting, reputation, reports, profile, auth, moderation, polls).
/// The console blocks them unless explicitly allowed.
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

/// Thin wrapper to send an arbitrary command and return its response.
extension ExploreApi on FourpdaClient {
  Future<Response> raw(String cmd, [List<Object> args = const []]) =>
      call(cmd, args);
}
