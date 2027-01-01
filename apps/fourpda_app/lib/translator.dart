import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'bbcode_view.dart';
import 'l10n.dart';

/// Tags whose contents must not be translated (code, images, smileys, media).
const Set<String> _nonTranslatableTags = {
  'code',
  'codebox',
  'php',
  'html',
  'sql',
  'img',
  'attachment',
  'smiley',
  'snapback',
  'youtube',
  'video',
  'rutube',
  'vk',
  'vimeo',
  'coub',
  'media',
  'audio',
  'mergetime',
  'hr',
};

final RegExp _hasLettersRe = RegExp(
  r'[A-Za-zА-Яа-яЁёІіЇїЄєҐґ\u4E00-\u9FFF\u3040-\u30FF]',
);
final RegExp _pureUrlRe = RegExp(
  r'^\s*(?:https?://|www\.|mailto:)\S+\s*$',
  caseSensitive: false,
);

bool _isTranslatableText(String s) {
  final t = s.trim();
  if (t.length < 2) return false;
  if (_pureUrlRe.hasMatch(t)) return false;
  return _hasLettersRe.hasMatch(t);
}

/// Keyless auto-translation service for posts, articles, reviews, and QMS.
///
/// [translateBbNodes] translates only text leaves and spoiler titles while
/// preserving BBCode structure, tags, smileys, and lists.
class TranslationService {
  TranslationService._();
  static final TranslationService instance = TranslationService._();

  final Map<String, String> _cache = {};
  final Map<String, Future<String>> _inFlight = {};
  final HttpClient _http =
      HttpClient()
        ..connectionTimeout = const Duration(seconds: 12)
        ..idleTimeout = const Duration(seconds: 15)
        ..maxConnectionsPerHost = 4;

  static String _googleLangCode(String code) => switch (code) {
    'zh' => 'zh-CN',
    _ => code,
  };

  /// Translates plain [text] to [targetLang] with caching.
  Future<String> translate(
    String text, {
    required String targetLang,
    String sourceLang = 'auto',
  }) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return Future.value('');
    final key = '$targetLang|$cleaned';
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    final running = _inFlight[key];
    if (running != null) return running;

    final future = _translateChunked(
      cleaned,
      targetLang: targetLang,
      sourceLang: sourceLang,
    ).then((res) {
      if (_cache.length >= 600) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = res;
      return res;
    });
    _inFlight[key] = future;
    future.whenComplete(() => _inFlight.remove(key));
    return future;
  }

  /// Translates a [BbNode] tree while preserving BBCode structure and smileys:
  /// isolates smiley codes first, then translates only text leaves and spoiler titles.
  Future<List<BbNode>> translateBbNodes(
    List<BbNode> nodes, {
    required String targetLang,
    String sourceLang = 'auto',
  }) async {
    // 1. Isolate smileys before translation so Google Translate does not mangle them.
    List<BbNode> prepSmileys(List<BbNode> list) {
      final out = <BbNode>[];
      for (final n in list) {
        switch (n) {
          case BbText(:final text):
            out.addAll(splitSmileys(text));
          case BbTag(:final name, :final arg, :final children):
            if (_nonTranslatableTags.contains(name) ||
                name == 'url' ||
                name == 'email') {
              out.add(n);
            } else {
              out.add(BbTag(name, arg, prepSmileys(children)));
            }
        }
      }
      return out;
    }

    final prepped = prepSmileys(nodes);
    final segments = <String>[];
    final masks = <List<String>>[];

    String maskTokens(String s, List<String> saved) {
      // Protect stray [bbcode] fragments and URLs inside plain text.
      return s.replaceAllMapped(
        RegExp(r'\[/?[a-zA-Z0-9_*]+(?:=[^\]]*)?\]|https?://\S+'),
        (m) {
          final idx = saved.length;
          saved.add(m.group(0)!);
          return '⦉$idx⦊';
        },
      );
    }

    String unmaskTokens(String s, List<String> saved) {
      if (saved.isEmpty) return s;
      return s.replaceAllMapped(RegExp(r'⦉\s*(\d+)\s*⦊'), (m) {
        final idx = int.tryParse(m.group(1)!) ?? -1;
        return (idx >= 0 && idx < saved.length) ? saved[idx] : m.group(0)!;
      });
    }

    void collect(List<BbNode> list) {
      for (final n in list) {
        switch (n) {
          case BbText(:final text):
            if (_isTranslatableText(text)) {
              final saved = <String>[];
              final masked = maskTokens(text.trim(), saved);
              segments.add(masked);
              masks.add(saved);
            }
          case BbTag(:final name, :final arg, :final children):
            if (_nonTranslatableTags.contains(name)) continue;
            if ((name == 'spoiler' || name == 'sp' || name == 'hide') &&
                arg != null &&
                _isTranslatableText(arg)) {
              final saved = <String>[];
              segments.add(maskTokens(arg.trim(), saved));
              masks.add(saved);
            }
            collect(children);
        }
      }
    }

    collect(prepped);
    if (segments.isEmpty) return prepped;

    final translated = await _translateBatch(
      segments,
      targetLang: targetLang,
      sourceLang: sourceLang,
    );

    var cursor = 0;
    String nextTranslated(String original) {
      if (cursor >= translated.length) return original;
      final idx = cursor++;
      final t = unmaskTokens(translated[idx], masks[idx]);
      // Preserve leading/trailing whitespace so adjacent formatting stays separated.
      final lead = RegExp(r'^\s*').firstMatch(original)?.group(0) ?? '';
      final trail = RegExp(r'\s*$').firstMatch(original)?.group(0) ?? '';
      return '$lead$t$trail';
    }

    List<BbNode> rebuild(List<BbNode> list) {
      return [
        for (final n in list)
          switch (n) {
            BbText(:final text) =>
              _isTranslatableText(text) ? BbText(nextTranslated(text)) : n,
            BbTag(:final name, :final arg, :final children) =>
              _nonTranslatableTags.contains(name)
                  ? n
                  : BbTag(
                    name,
                    (name == 'spoiler' || name == 'sp' || name == 'hide') &&
                            arg != null &&
                            _isTranslatableText(arg)
                        ? nextTranslated(arg).trim()
                        : arg,
                    rebuild(children),
                  ),
          },
      ];
    }

    return rebuild(prepped);
  }

  /// Batch-translates text segments with per-segment caching.
  Future<List<String>> _translateBatch(
    List<String> segments, {
    required String targetLang,
    String sourceLang = 'auto',
  }) async {
    final results = List<String?>.filled(segments.length, null);
    final missingIdx = <int>[];
    for (var i = 0; i < segments.length; i++) {
      final cached = _cache['$targetLang|${segments[i]}'];
      if (cached != null) {
        results[i] = cached;
      } else {
        missingIdx.add(i);
      }
    }
    if (missingIdx.isEmpty) {
      return [for (final r in results) r ?? ''];
    }
    if (missingIdx.length == 1) {
      final idx = missingIdx.first;
      results[idx] = await translate(
        segments[idx],
        targetLang: targetLang,
        sourceLang: sourceLang,
      );
      return [for (final r in results) r ?? ''];
    }

    // Batch up to 1200 chars with `⟦0⟧` markers into one request;
    // fall back to per-segment translation if markers are altered.
    final groups = <List<int>>[];
    var cur = <int>[];
    var curLen = 0;
    for (final idx in missingIdx) {
      final len = segments[idx].length + 12;
      if (cur.isNotEmpty && curLen + len > 1200) {
        groups.add(cur);
        cur = <int>[];
        curLen = 0;
      }
      cur.add(idx);
      curLen += len;
    }
    if (cur.isNotEmpty) groups.add(cur);

    for (final grp in groups) {
      if (grp.length == 1) {
        final idx = grp.first;
        results[idx] = await translate(
          segments[idx],
          targetLang: targetLang,
          sourceLang: sourceLang,
        );
        continue;
      }
      final joined = [
        for (var k = 0; k < grp.length; k++) '⟦$k⟧ ${segments[grp[k]]}',
      ].join('\n');
      try {
        final raw = await _translateSingle(joined, targetLang, sourceLang);
        final parsed = _splitMarked(raw, grp.length);
        if (parsed != null) {
          for (var k = 0; k < grp.length; k++) {
            final idx = grp[k];
            results[idx] = parsed[k];
            if (_cache.length >= 600) _cache.remove(_cache.keys.first);
            _cache['$targetLang|${segments[idx]}'] = parsed[k];
          }
          continue;
        }
      } catch (_) {}

      // Fallback: translate segments in this group individually.
      for (final idx in grp) {
        results[idx] = await translate(
          segments[idx],
          targetLang: targetLang,
          sourceLang: sourceLang,
        );
      }
    }
    return [
      for (var i = 0; i < segments.length; i++) results[i] ?? segments[i],
    ];
  }

  static List<String>? _splitMarked(String raw, int count) {
    final matches = RegExp(r'⟦\s*(\d+)\s*⟧').allMatches(raw).toList();
    if (matches.length != count) return null;
    final out = <String>[];
    for (var i = 0; i < count; i++) {
      if (int.tryParse(matches[i].group(1)!) != i) return null;
      final start = matches[i].end;
      final end = i + 1 < count ? matches[i + 1].start : raw.length;
      out.add(raw.substring(start, end).trim());
    }
    return out;
  }

  Future<String> _translateChunked(
    String text, {
    required String targetLang,
    required String sourceLang,
  }) async {
    const maxChunk = 1400;
    if (text.length <= maxChunk) {
      return _translateSingle(text, targetLang, sourceLang);
    }
    final chunks = <String>[];
    final buf = StringBuffer();
    for (final line in text.split('\n')) {
      if (buf.length + line.length + 1 > maxChunk && buf.isNotEmpty) {
        chunks.add(buf.toString());
        buf.clear();
      }
      if (line.length > maxChunk) {
        for (var i = 0; i < line.length; i += maxChunk) {
          chunks.add(line.substring(i, (i + maxChunk).clamp(0, line.length)));
        }
      } else {
        if (buf.isNotEmpty) buf.writeln();
        buf.write(line);
      }
    }
    if (buf.isNotEmpty) chunks.add(buf.toString());

    final translated = <String>[];
    for (final c in chunks) {
      translated.add(await _translateSingle(c, targetLang, sourceLang));
    }
    return translated.join('\n');
  }

  Future<String> _translateSingle(
    String text,
    String targetLang,
    String sourceLang,
  ) async {
    try {
      final res = await _googleTranslate(text, targetLang, sourceLang);
      if (res.isNotEmpty) return res;
    } catch (_) {}
    final res = await _myMemoryTranslate(text, targetLang, sourceLang);
    if (res.isNotEmpty) return res;
    throw Exception(tr('translation_error'));
  }

  Future<String> _googleTranslate(
    String text,
    String targetLang,
    String sourceLang,
  ) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': sourceLang,
      'tl': _googleLangCode(targetLang),
      'dt': 't',
      'q': text,
    });
    final req = await _http.getUrl(uri).timeout(const Duration(seconds: 12));
    req.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (compatible; FourPDAApp/0.2)',
    );
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is List && decoded.isNotEmpty && decoded[0] is List) {
      final sb = StringBuffer();
      for (final seg in decoded[0] as List) {
        if (seg is List && seg.isNotEmpty && seg[0] is String) {
          sb.write(seg[0] as String);
        }
      }
      return sb.toString().trim();
    }
    return '';
  }

  Future<String> _myMemoryTranslate(
    String text,
    String targetLang,
    String sourceLang,
  ) async {
    final src = sourceLang == 'auto' ? 'ru' : sourceLang;
    final uri = Uri.https('api.mymemory.translated.net', '/get', {
      'q': text.length > 500 ? text.substring(0, 500) : text,
      'langpair': '$src|${_googleLangCode(targetLang)}',
    });
    final req = await _http.getUrl(uri).timeout(const Duration(seconds: 12));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(body);
    if (decoded is Map && decoded['responseData'] is Map) {
      final t = (decoded['responseData'] as Map)['translatedText'];
      if (t is String) return t.trim();
    }
    return '';
  }
}

/// Extracts readable plain text from a [BbNode] tree (for language detection and search).
String bbNodesToPlainText(List<BbNode> nodes) {
  final sb = StringBuffer();
  void walk(List<BbNode> list) {
    for (final n in list) {
      switch (n) {
        case BbText(:final text):
          sb.write(text);
        case BbTag(:final name, :final children):
          if (_nonTranslatableTags.contains(name)) continue;
          if (name == 'p' ||
              name == 'quote' ||
              name == 'spoiler' ||
              name == 'list' ||
              name == '*') {
            if (sb.isNotEmpty && !sb.toString().endsWith('\n')) sb.writeln();
            walk(children);
            if (!sb.toString().endsWith('\n')) sb.writeln();
          } else {
            walk(children);
          }
      }
    }
  }

  walk(nodes);
  return sb
      .toString()
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String _pickEffectiveTarget(String plainText) {
  final target = AppL10n.instance.resolvedTargetLang;
  if (target != 'ru') return target;
  // If target is Russian and manual translation is triggered on Russian text, translate to English.
  return RegExp(r'[А-Яа-яЁё]').hasMatch(plainText) ? 'en' : 'ru';
}

/// BBCode widget with inline auto-translation that preserves markup.
///
/// When enabled, translates in place and shows a compact "Show original" /
/// "Show translation" toggle above the content.
class TranslatableBbcodeView extends StatefulWidget {
  const TranslatableBbcodeView({
    super.key,
    this.source,
    this.nodes,
    this.style,
    this.attachmentUrls = const [],
    this.showManualTrigger = true,
  }) : assert(source != null || nodes != null);

  final String? source;
  final List<BbNode>? nodes;
  final TextStyle? style;
  final List<String> attachmentUrls;
  final bool showManualTrigger;

  @override
  State<TranslatableBbcodeView> createState() => _TranslatableBbcodeViewState();
}

class _TranslatableBbcodeViewState extends State<TranslatableBbcodeView> {
  late List<BbNode> _origNodes = widget.nodes ?? parseBbcode(widget.source!);
  late String _plain = bbNodesToPlainText(_origNodes);

  List<BbNode>? _translatedNodes;
  String? _translatedLang;
  bool _showTranslated = false;
  bool _userSwitchedOriginal = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    AppL10n.instance.addListener(_onL10nChanged);
    _syncAuto();
  }

  @override
  void didUpdateWidget(TranslatableBbcodeView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || !identical(old.nodes, widget.nodes)) {
      _origNodes = widget.nodes ?? parseBbcode(widget.source!);
      _plain = bbNodesToPlainText(_origNodes);
      _translatedNodes = null;
      _translatedLang = null;
      _userSwitchedOriginal = false;
      _error = null;
      _syncAuto();
    }
  }

  @override
  void dispose() {
    AppL10n.instance.removeListener(_onL10nChanged);
    super.dispose();
  }

  void _onL10nChanged() {
    if (!mounted) return;
    final desired = _pickEffectiveTarget(_plain);
    if (_translatedLang != desired) {
      _translatedNodes = null;
      _translatedLang = null;
      _userSwitchedOriginal = false;
      _error = null;
    }
    _syncAuto();
    setState(() {});
  }

  void _syncAuto() {
    final auto = AppL10n.instance.shouldAutoTranslateText(_plain);
    if (auto && !_userSwitchedOriginal) {
      _showTranslated = true;
      if (_translatedNodes == null && !_loading) {
        _runTranslate();
      }
    } else if (!auto && !_showTranslated) {
      _showTranslated = false;
    }
  }

  Future<void> _runTranslate() async {
    if (!_isTranslatableText(_plain)) return;
    final target = _pickEffectiveTarget(_plain);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await TranslationService.instance.translateBbNodes(
        _origNodes,
        targetLang: target,
      );
      if (!mounted) return;
      setState(() {
        _translatedNodes = res;
        _translatedLang = target;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _toggle() {
    if (_showTranslated) {
      setState(() {
        _showTranslated = false;
        _userSwitchedOriginal = true;
      });
    } else {
      setState(() {
        _showTranslated = true;
        _userSwitchedOriginal = false;
      });
      if (_translatedNodes == null && !_loading) {
        _runTranslate();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canTranslate = _isTranslatableText(_plain);
    final showingTranslated = _showTranslated && _translatedNodes != null;
    final t = Theme.of(context);
    final cs = t.colorScheme;

    Widget? topBar;
    if (canTranslate) {
      if (_loading) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 6),
              Text(
                tr('translating'),
                style: t.textTheme.labelSmall?.copyWith(color: cs.primary),
              ),
            ],
          ),
        );
      } else if (_error != null && _showTranslated) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('translation_error'),
                style: t.textTheme.labelSmall?.copyWith(color: cs.error),
              ),
              InkWell(
                onTap: _runTranslate,
                child: Text(
                  tr('retry'),
                  style: t.textTheme.labelSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (showingTranslated) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.translate, size: 14, color: cs.primary),
                  const SizedBox(width: 4),
                  Text(
                    '${tr('translated_label')} (${(_translatedLang ?? AppL10n.instance.resolvedTargetLang).toUpperCase()})',
                    style: t.textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _toggle,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tr('show_original'),
                    style: t.textTheme.labelSmall?.copyWith(
                      color: cs.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (_translatedNodes != null ||
          AppL10n.instance.shouldAutoTranslateText(_plain)) {
        // User switched to original: show "Show translation" toggle on top.
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _toggle,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.translate, size: 13, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      tr('show_translation'),
                      style: t.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      } else if (widget.showManualTrigger) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 1, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.translate, size: 13, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      tr('translate'),
                      style: t.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (topBar != null) topBar,
        BbcodeView.nodes(
          showingTranslated ? _translatedNodes! : _origNodes,
          style: widget.style,
          attachmentUrls: widget.attachmentUrls,
        ),
      ],
    );
  }
}

/// Plain text with inline auto-translation and a "Show original" toggle on top
/// (for DevDB reviews, titles, etc.).
class TranslatableTextView extends StatefulWidget {
  const TranslatableTextView(
    this.text, {
    super.key,
    this.style,
    this.selectable = true,
    this.showManualTrigger = true,
  });

  final String text;
  final TextStyle? style;
  final bool selectable;
  final bool showManualTrigger;

  @override
  State<TranslatableTextView> createState() => _TranslatableTextViewState();
}

class _TranslatableTextViewState extends State<TranslatableTextView> {
  String? _translated;
  String? _translatedLang;
  bool _showTranslated = false;
  bool _userSwitchedOriginal = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    AppL10n.instance.addListener(_onL10nChanged);
    _syncAuto();
  }

  @override
  void didUpdateWidget(TranslatableTextView old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _translated = null;
      _translatedLang = null;
      _userSwitchedOriginal = false;
      _error = null;
      _syncAuto();
    }
  }

  @override
  void dispose() {
    AppL10n.instance.removeListener(_onL10nChanged);
    super.dispose();
  }

  void _onL10nChanged() {
    if (!mounted) return;
    final desired = _pickEffectiveTarget(widget.text);
    if (_translatedLang != desired) {
      _translated = null;
      _translatedLang = null;
      _userSwitchedOriginal = false;
      _error = null;
    }
    _syncAuto();
    setState(() {});
  }

  void _syncAuto() {
    final auto = AppL10n.instance.shouldAutoTranslateText(widget.text);
    if (auto && !_userSwitchedOriginal) {
      _showTranslated = true;
      if (_translated == null && !_loading) {
        _runTranslate();
      }
    } else if (!auto && !_showTranslated) {
      _showTranslated = false;
    }
  }

  Future<void> _runTranslate() async {
    if (!_isTranslatableText(widget.text)) return;
    final target = _pickEffectiveTarget(widget.text);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await TranslationService.instance.translate(
        widget.text,
        targetLang: target,
      );
      if (!mounted) return;
      setState(() {
        _translated = res;
        _translatedLang = target;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  void _toggle() {
    if (_showTranslated) {
      setState(() {
        _showTranslated = false;
        _userSwitchedOriginal = true;
      });
    } else {
      setState(() {
        _showTranslated = true;
        _userSwitchedOriginal = false;
      });
      if (_translated == null && !_loading) {
        _runTranslate();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canTranslate = _isTranslatableText(widget.text);
    final showing = _showTranslated && _translated != null;
    final t = Theme.of(context);
    final cs = t.colorScheme;

    Widget? topBar;
    if (canTranslate) {
      if (_loading) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 6),
              Text(
                tr('translating'),
                style: t.textTheme.labelSmall?.copyWith(color: cs.primary),
              ),
            ],
          ),
        );
      } else if (_error != null && _showTranslated) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: InkWell(
            onTap: _runTranslate,
            child: Text(
              '${tr('translation_error')} · ${tr('retry')}',
              style: t.textTheme.labelSmall?.copyWith(color: cs.error),
            ),
          ),
        );
      } else if (showing) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${tr('translated_label')} (${(_translatedLang ?? AppL10n.instance.resolvedTargetLang).toUpperCase()})',
                style: t.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _toggle,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tr('show_original'),
                    style: t.textTheme.labelSmall?.copyWith(
                      color: cs.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (_translated != null ||
          AppL10n.instance.shouldAutoTranslateText(widget.text)) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: _toggle,
              child: Text(
                tr('show_translation'),
                style: t.textTheme.labelSmall?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
      } else if (widget.showManualTrigger) {
        topBar = Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: _toggle,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.translate, size: 13, color: cs.primary),
                  const SizedBox(width: 4),
                  Text(
                    tr('translate'),
                    style: t.textTheme.labelSmall?.copyWith(color: cs.primary),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    final display = showing ? _translated! : widget.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (topBar != null) topBar,
        widget.selectable
            ? SelectableText(display, style: widget.style)
            : Text(display, style: widget.style),
      ],
    );
  }
}

/// Lightweight auto-translated text without toggle buttons (for topic titles,
/// news headlines, forum sections, statuses, and profile fields).
class AutoTranslatedText extends StatefulWidget {
  const AutoTranslatedText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<AutoTranslatedText> createState() => _AutoTranslatedTextState();
}

class _AutoTranslatedTextState extends State<AutoTranslatedText> {
  String? _translated;
  String? _lang;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    AppL10n.instance.addListener(_onL10n);
    _maybeTranslate();
  }

  @override
  void didUpdateWidget(AutoTranslatedText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _translated = null;
      _lang = null;
      _maybeTranslate();
    }
  }

  @override
  void dispose() {
    AppL10n.instance.removeListener(_onL10n);
    super.dispose();
  }

  void _onL10n() {
    if (!mounted) return;
    final desired = _pickEffectiveTarget(widget.text);
    if (_lang != desired) {
      _translated = null;
      _lang = null;
    }
    setState(() {});
    _maybeTranslate();
  }

  Future<void> _maybeTranslate() async {
    if (!AppL10n.instance.shouldAutoTranslateText(widget.text)) return;
    if (_translated != null || _loading) return;
    final target = _pickEffectiveTarget(widget.text);
    _loading = true;
    try {
      final res = await TranslationService.instance.translate(
        widget.text,
        targetLang: target,
      );
      if (mounted) {
        setState(() {
          _translated = res;
          _lang = target;
        });
      }
    } catch (_) {
      // Keep original text on failure.
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showTranslated =
        _translated != null &&
        AppL10n.instance.shouldAutoTranslateText(widget.text);
    return Text(
      showTranslated ? _translated! : widget.text,
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
