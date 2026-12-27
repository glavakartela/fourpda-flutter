import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'l10n.dart';

/// Сервис автоматического перевода постов, статей, отзывов и QMS без API-ключей.
///
/// Использует публичный Google Translate GTX с резервным переходом на MyMemory
/// и кэшированием в памяти, чтобы повторно не переводить просмотренные посты.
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

  /// Переводит [text] на язык [targetLang]. Возвращает кэшированный результат,
  /// если фраза уже переводилась.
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
      if (_cache.length >= 500) {
        _cache.remove(_cache.keys.first);
      }
      _cache[key] = res;
      return res;
    });
    _inFlight[key] = future;
    future.whenComplete(() => _inFlight.remove(key));
    return future;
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

/// Извлекает читаемый текст из дерева [BbNode] для перевода (сохраняя абзацы,
/// пропуская код, картинки и голые URL).
String bbNodesToPlainText(List<BbNode> nodes) {
  final sb = StringBuffer();
  void walk(List<BbNode> list) {
    for (final n in list) {
      switch (n) {
        case BbText(:final text):
          sb.write(text);
        case BbTag(:final name, :final children):
          if (name == 'img' ||
              name == 'attachment' ||
              name == 'smiley' ||
              name == 'snapback' ||
              name == 'hr' ||
              name == 'mergetime') {
            continue;
          }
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

/// Блок автоматического или ручного перевода текста (для постов, новостей,
/// комментариев, QMS и отзывов DevDB).
class AutoTranslateBlock extends StatefulWidget {
  const AutoTranslateBlock({
    super.key,
    required this.sourceText,
    this.showManualButton = true,
    this.compact = false,
  });

  final String sourceText;
  final bool showManualButton;
  final bool compact;

  @override
  State<AutoTranslateBlock> createState() => _AutoTranslateBlockState();
}

class _AutoTranslateBlockState extends State<AutoTranslateBlock> {
  bool _manualOpen = false;
  bool _dismissedAuto = false;
  String? _translated;
  String? _translatedLang;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    AppL10n.instance.addListener(_onL10nChanged);
    _maybeAutoTranslate();
  }

  @override
  void didUpdateWidget(AutoTranslateBlock old) {
    super.didUpdateWidget(old);
    if (old.sourceText != widget.sourceText) {
      _translated = null;
      _error = null;
      _dismissedAuto = false;
      _maybeAutoTranslate();
    }
  }

  @override
  void dispose() {
    AppL10n.instance.removeListener(_onL10nChanged);
    super.dispose();
  }

  void _onL10nChanged() {
    if (!mounted) return;
    final target = AppL10n.instance.resolvedTargetLang;
    if (_translatedLang != target) {
      _translated = null;
      _error = null;
      _dismissedAuto = false;
    }
    setState(() {});
    _maybeAutoTranslate();
  }

  bool get _isVisible {
    if (widget.sourceText.trim().isEmpty) return false;
    if (_manualOpen) return true;
    return AppL10n.instance.shouldAutoTranslate && !_dismissedAuto;
  }

  void _maybeAutoTranslate() {
    if (_isVisible && _translated == null && !_loading) {
      _runTranslate();
    }
  }

  Future<void> _runTranslate() async {
    final text = widget.sourceText.trim();
    if (text.isEmpty) return;
    final target = AppL10n.instance.resolvedTargetLang;
    // Если интерфейс русский и перевод вызван вручную, переводим на английский,
    // а если текст латиницей — на русский!
    final effectiveTarget =
        target == 'ru'
            ? (RegExp(r'[А-Яа-яЁё]').hasMatch(text) ? 'en' : 'ru')
            : target;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await TranslationService.instance.translate(
        text,
        targetLang: effectiveTarget,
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

  void _toggleManual() {
    if (_isVisible) {
      setState(() {
        _manualOpen = false;
        _dismissedAuto = true;
      });
    } else {
      setState(() {
        _manualOpen = true;
        _dismissedAuto = false;
      });
      if (_translated == null && !_loading) {
        _runTranslate();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.sourceText.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final visible = _isVisible;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (visible)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.secondaryContainer.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.translate, size: 14, color: cs.primary),
                    const SizedBox(width: 6),
                    Text(
                      '${tr('translated_label')} (${AppL10n.instance.resolvedTargetLang.toUpperCase()})',
                      style: t.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _toggleManual,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          tr('hide_translation'),
                          style: t.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (_loading)
                  Row(
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text(tr('translating'), style: t.textTheme.bodySmall),
                    ],
                  )
                else if (_error != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('translation_error'),
                          style: t.textTheme.bodySmall?.copyWith(
                            color: cs.error,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _runTranslate,
                        child: Text(tr('retry')),
                      ),
                    ],
                  )
                else if (_translated != null)
                  SelectableText(_translated!, style: t.textTheme.bodyMedium),
              ],
            ),
          )
        else if (widget.showManualButton)
          Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: _toggleManual,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: widget.compact ? 2 : 4,
                  horizontal: 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.translate,
                      size: widget.compact ? 13 : 15,
                      color: cs.primary,
                    ),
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
      ],
    );
  }
}
