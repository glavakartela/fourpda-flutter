import 'client.dart';
import 'content.dart';

/// Client-side search over forum index (`fi`), forum topics (`fs`), and news (`sl`).
/// Matches titles, descriptions, authors, tags, and leads (not full-text post search).

/// Lowercases text, folds Cyrillic yo (U+0451) to ye (U+0435), and collapses whitespace.
String normalizeText(String s) =>
    s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'\s+'), ' ').trim();

List<String> queryTokens(String query) {
  final n = normalizeText(query);
  return n.isEmpty ? const [] : n.split(' ');
}

final RegExp _wordRe = RegExp(r'[a-zа-я0-9]+');
final RegExp _digitsRe = RegExp(r'^\d+$');
final RegExp _cyrRe = RegExp(r'^[а-я]+$');

List<String> _words(String s) => [
  for (final m in _wordRe.allMatches(normalizeText(s))) m.group(0)!,
];

/// Checks if a query token matches a text word: exact match for digits, prefix
/// match otherwise (allowing a 1-char Russian stem drop for 5+ Cyrillic chars).
bool _wordMatches(String token, String w) {
  if (_digitsRe.hasMatch(token)) return w == token;
  if (w.startsWith(token)) return true;
  return token.length >= 5 &&
      _cyrRe.hasMatch(token) &&
      w.startsWith(token.substring(0, token.length - 1));
}

/// Match relevance score (0 = no match, higher is better). Requires all tokens
/// via [_wordMatches]; contiguous phrases and preserved order boost the score.
int matchScore(String haystack, String query) {
  final qt = queryTokens(query);
  if (qt.isEmpty) return 0;
  final hw = _words(haystack);
  // First matching word positions.
  final pos = <int>[];
  for (final t in qt) {
    var found = -1;
    for (var i = 0; i < hw.length; i++) {
      if (_wordMatches(t, hw[i])) {
        found = i;
        break;
      }
    }
    if (found < 0) return 0;
    pos.add(found);
  }
  var score = 10;
  // Contiguous phrase bonus.
  for (var st = 0; st + qt.length <= hw.length; st++) {
    var ok = true;
    for (var k = 0; k < qt.length; k++) {
      if (!_wordMatches(qt[k], hw[st + k])) {
        ok = false;
        break;
      }
    }
    if (ok) {
      score += 20;
      if (st == 0) score += 5;
      break;
    }
  }
  var ordered = true;
  for (var k = 1; k < pos.length; k++) {
    if (pos[k] <= pos[k - 1]) ordered = false;
  }
  if (ordered) score += 5;
  return score;
}

/// Returns true if all query words match (see [matchScore]).
bool matchesQuery(String haystack, String query) =>
    matchScore(haystack, query) > 0;

/// Searches the forum index, excluding category headers.
List<ForumIndexEntry> searchForumIndex(
  List<ForumIndexEntry> all,
  String query,
) {
  final scored = <(int, ForumIndexEntry)>[
    for (final e in all)
      if (!e.isHeader) (matchScore(e.name, query), e),
  ]..removeWhere((x) => x.$1 == 0);
  // Sort by descending score, preserving original order on ties.
  final order = {for (var i = 0; i < scored.length; i++) scored[i].$2: i};
  scored.sort((a, b) {
    final c = b.$1.compareTo(a.$1);
    return c != 0 ? c : order[a.$2]!.compareTo(order[b.$2]!);
  });
  return [for (final x in scored) x.$2];
}

class TopicHit {
  const TopicHit(this.topic, this.forumId, this.forumTitle, [this.score = 0]);
  final TopicRow topic;
  final int forumId, score;
  final String forumTitle;
}

class ScanProgress {
  const ScanProgress(this.scanned, this.total, this.forumTitle);

  /// Scanned topic count and known total across opened forums.
  final int scanned, total;
  final String forumTitle;
}

/// Streams matching topics from [forumId] page by page. Canceling the stream
/// stops scanning; [deep] recurses into subforums up to [maxDepth].
Stream<TopicHit> scanForumTopics(
  FourpdaClient client,
  int forumId,
  String query, {
  int pageSize = 50,
  int maxTopicsPerForum = 5000,
  bool deep = false,
  int maxDepth = 2,
  void Function(ScanProgress)? onProgress,
}) async* {
  if (queryTokens(query).isEmpty) return;
  final seen = <int>{};
  var scanned = 0, total = 0;

  Stream<TopicHit> walk(int id, int depth) async* {
    if (!seen.add(id)) return;
    var offset = 0;
    var counted = false;
    while (true) {
      final page = await client.forumPage(id, offset: offset, limit: pageSize);
      if (!counted) {
        total += page.totalTopics;
        counted = true;
      }
      for (final t in page.topics) {
        scanned++;
        // Weight title matches higher than description or author matches.
        final inTitle = matchScore(t.title, query);
        final sc =
            inTitle > 0
                ? inTitle + 20
                : matchScore('${t.description} ${t.lastAuthor}', query);
        if (sc > 0) {
          yield TopicHit(t, id, page.title, sc);
        }
      }
      onProgress?.call(ScanProgress(scanned, total, page.title));
      offset += page.topics.length;
      if (page.topics.isEmpty || !page.hasMore || offset >= maxTopicsPerForum) {
        if (deep && depth < maxDepth) {
          for (final s in page.subforums) {
            yield* walk(s.id, depth + 1);
          }
        }
        return;
      }
    }
  }

  yield* walk(forumId, 0);
}

/// Streams news items matching title, lead, author, or tags.
Stream<NewsItem> scanNews(
  FourpdaClient client,
  String query, {
  int pageSize = 30,
  int maxPages = 20,
}) async* {
  if (queryTokens(query).isEmpty) return;
  var offset = 0;
  for (var p = 0; p < maxPages; p++) {
    final page = await client.newsList(offset: offset, limit: pageSize);
    for (final n in page.items) {
      final hay =
          '${n.title} ${n.lead} ${n.author} '
          '${n.tags.map((t) => t.name).join(' ')}';
      if (matchesQuery(hay, query)) yield n;
    }
    offset += page.items.length;
    if (page.items.isEmpty || offset >= page.total) return;
  }
}
