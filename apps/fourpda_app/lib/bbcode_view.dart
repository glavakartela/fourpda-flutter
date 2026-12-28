import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'common.dart';
import 'theme_engine.dart';

/// Рисует BBCode и HTML-дерево форума 4PDA:
/// форматирование, цвета (`#hex`, CSS, `rgb`), размеры (`1..7`, `px`, `pt`, `%`),
/// заголовки (`h1`..`h6`), выравнивание (`left`/`center`/`right`/`justify`),
/// ссылки и внутренние теги (`user`/`topic`/`post`/`forum`/`news`/`snapback`),
/// картинки и превью с открытием оригинала, вложения, видео (`youtube`/`video`),
/// цитаты (с переходом к посту), спойлеры, код (с кнопкой копирования),
/// списки, таблицы, оффтоп, блоки модератора/куратора/заметок.
class BbcodeView extends StatefulWidget {
  const BbcodeView(
    this.source, {
    super.key,
    this.style,
    this.attachmentUrls = const [],
  }) : nodes = null;

  /// Уже готовое дерево (например, пост, разобранный из HTML сайта).
  const BbcodeView.nodes(
    List<BbNode> this.nodes, {
    super.key,
    this.style,
    this.attachmentUrls = const [],
  }) : source = '';

  final String source;
  final List<BbNode>? nodes;
  final TextStyle? style;

  /// URL картинок для тегов `[attachment]` (у новостей и QMS приходят отдельным
  /// списком; индексация в `[attachment="1:dummy"]` начинается с 1).
  final List<String> attachmentUrls;

  @override
  State<BbcodeView> createState() => _BbcodeViewState();
}

class _BbcodeViewState extends State<BbcodeView> {
  late List<BbNode> _tree = widget.nodes ?? parseBbcode(widget.source);
  final List<TapGestureRecognizer> _recs = [];

  @override
  void didUpdateWidget(BbcodeView old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source || !identical(old.nodes, widget.nodes)) {
      _tree = widget.nodes ?? parseBbcode(widget.source);
    }
  }

  void _disposeRecs() {
    for (final r in _recs) {
      r.dispose();
    }
    _recs.clear();
  }

  @override
  void dispose() {
    _disposeRecs();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecs();
    final base = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.bodyMedium).merge(widget.style);
    final r = _Renderer(
      context: context,
      recs: _recs,
      attachmentUrls: widget.attachmentUrls,
    );
    return r.blocks(_tree, _Ctx(base, TextAlign.start));
  }
}

class _Ctx {
  const _Ctx(this.style, this.align);
  final TextStyle style;
  final TextAlign align;
  _Ctx withStyle(TextStyle s) => _Ctx(s, align);
  _Ctx withAlign(TextAlign a) => _Ctx(style, a);
}

const Set<String> _blockNames = {
  'quote',
  'spoiler',
  'sp',
  'hide',
  'cut',
  'more',
  'code',
  'codebox',
  'php',
  'html',
  'sql',
  'list',
  'numlist',
  'ul',
  'ol',
  'center',
  'left',
  'right',
  'justify',
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'table',
  'hr',
  'img',
  'gallery',
  'attachment',
  'youtube',
  'video',
  'rutube',
  'vk',
  'vimeo',
  'coub',
  'media',
  'audio',
  'indent',
  'mod',
  'ex',
  'cur',
  'note',
  'warning',
  'info',
  'tip',
  'mergetime',
};

const Set<String> _styleNames = {
  'b',
  'strong',
  'i',
  'em',
  'u',
  'ins',
  's',
  'strike',
  'del',
  'tt',
  'mono',
  'kbd',
  'mark',
  'color',
  'size',
  'font',
  'background',
  'offtop',
};

bool _hasBlock(BbNode n) {
  if (n is! BbTag) return false;
  if (_blockNames.contains(n.name)) return true;
  return n.children.any(_hasBlock);
}

class _Renderer {
  _Renderer({
    required this.context,
    required this.recs,
    required this.attachmentUrls,
  });

  final BuildContext context;
  final List<TapGestureRecognizer> recs;
  final List<String> attachmentUrls;
  int _attachmentIndex = 0;

  ThemeData get theme => Theme.of(context);
  ColorScheme get cs => theme.colorScheme;
  FourpdaThemeExt get ext => FourpdaThemeExt.of(context);

  // ------------------------------------------------------------- блоки

  Widget blocks(List<BbNode> nodes, _Ctx ctx) {
    final out = <Widget>[];
    var inline = <InlineSpan>[];

    void flush() {
      if (inline.isEmpty) return;
      final spans = inline;
      inline = <InlineSpan>[];
      final onlySpace = spans.every(
        (s) =>
            s is TextSpan &&
            s.children == null &&
            (s.text ?? '').trim().isEmpty,
      );
      if (onlySpace) return;
      out.add(
        Text.rich(
          TextSpan(children: spans, style: ctx.style),
          textAlign: ctx.align,
        ),
      );
    }

    for (final n in nodes) {
      if (n is BbTag && _hasBlock(n)) {
        flush();
        out.add(_block(n, ctx));
      } else {
        inline.add(_inline(n, ctx.style));
      }
    }
    flush();
    if (out.isEmpty) return const SizedBox.shrink();
    if (out.length == 1) return out.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var k = 0; k < out.length; k++) ...[
          if (k > 0) const SizedBox(height: 6),
          out[k],
        ],
      ],
    );
  }

  Widget _block(BbTag t, _Ctx ctx) {
    switch (t.name) {
      case 'center':
        return blocks(t.children, ctx.withAlign(TextAlign.center));
      case 'left':
        return blocks(t.children, ctx.withAlign(TextAlign.start));
      case 'right':
        return blocks(t.children, ctx.withAlign(TextAlign.end));
      case 'justify':
        return blocks(t.children, ctx.withAlign(TextAlign.justify));
      case 'p':
        return blocks(t.children, ctx);
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final scale = switch (t.name) {
          'h1' => 1.5,
          'h2' => 1.35,
          'h3' => 1.2,
          'h4' => 1.1,
          _ => 1.05,
        };
        final fs = (ctx.style.fontSize ?? 14) * scale;
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: blocks(
            t.children,
            ctx.withStyle(
              ctx.style.copyWith(fontSize: fs, fontWeight: FontWeight.bold),
            ),
          ),
        );
      case 'indent':
        return Padding(
          padding: const EdgeInsets.only(left: 20),
          child: blocks(t.children, ctx),
        );
      case 'hr':
        return const Divider(height: 12);
      case 'img':
        return _imageTag(t);
      case 'gallery':
        return blocks(t.children, ctx);
      case 'attachment':
        return _attachment(t);
      case 'youtube':
      case 'video':
      case 'rutube':
      case 'vk':
      case 'vimeo':
      case 'coub':
      case 'media':
      case 'audio':
        return _media(t);
      case 'quote':
        return _quote(t, ctx);
      case 'spoiler':
      case 'sp':
      case 'hide':
      case 'cut':
      case 'more':
        return _spoiler(t, ctx);
      case 'code':
      case 'codebox':
      case 'php':
      case 'html':
      case 'sql':
        return _code(t);
      case 'list':
      case 'numlist':
      case 'ul':
      case 'ol':
        return _list(t, ctx);
      case 'table':
        return _table(t, ctx);
      case 'mod':
      case 'ex':
      case 'cur':
      case 'note':
      case 'warning':
      case 'info':
      case 'tip':
        return _staffBox(t, ctx);
      case 'mergetime':
        return _mergetime(t);
      case 'url':
      case 'email':
        final href = _href(t);
        // Если внутри `[url=...]` только `[img]`, клик открывает саму ссылку, а не просмотрщик.
        if (href != null &&
            t.children.length == 1 &&
            t.children.first is BbTag &&
            (t.children.first as BbTag).name == 'img') {
          return _imageTag(
            t.children.first as BbTag,
            onTapOverride: () => openLink(context, href),
          );
        }
        return InkWell(
          onTap: href == null ? null : () => openLink(context, href),
          child: blocks(t.children, ctx),
        );
      default:
        if (_styleNames.contains(t.name)) {
          return blocks(t.children, ctx.withStyle(_style(t, ctx.style)));
        }
        return blocks(t.children, ctx);
    }
  }

  Widget _imageTag(BbTag t, {VoidCallback? onTapOverride}) {
    final inner = t.plainText.trim();
    final arg = (t.arg ?? '').trim();
    // [img=fullUrl]thumbUrl[/img] (из HTML-поста) или [img=https://...]
    String displayRaw;
    String? fullRaw;
    if (inner.isNotEmpty) {
      displayRaw = inner;
      if (arg.startsWith('http') ||
          arg.startsWith('//') ||
          arg.startsWith('/')) {
        fullRaw = arg;
      }
    } else if (arg.isNotEmpty) {
      displayRaw = arg;
    } else {
      return const SizedBox.shrink();
    }
    return _image(displayRaw, fullUrl: fullRaw, onTapOverride: onTapOverride);
  }

  Widget _image(String raw, {String? fullUrl, VoidCallback? onTapOverride}) {
    final url = normalizeImageUrl(raw);
    final full = fullUrl == null ? null : normalizeImageUrl(fullUrl);
    if (!url.startsWith('http')) {
      return Text(url.isEmpty ? '[img]' : url);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap:
            onTapOverride ??
            () => showImageViewer(context, full ?? url, downloadUrl: full),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: NetImage(url, fallbackUrl: full, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }

  Widget _attachment(BbTag t) {
    final arg = (t.arg ?? '').trim();
    final m = RegExp(r'^(\d+)(?::(.*))?$').firstMatch(arg);

    // В новостях 4PDA `[attachment="1:dummy"]` ссылается на 1-based индекс в `attachmentUrls`.
    if (m != null && attachmentUrls.isNotEmpty) {
      final idx = int.tryParse(m.group(1)!) ?? 0;
      if (idx >= 1 && idx <= attachmentUrls.length) {
        return _image(attachmentUrls[idx - 1]);
      }
    }
    final seq = _attachmentIndex++;
    if (seq < attachmentUrls.length) return _image(attachmentUrls[seq]);

    // Форумное вложение `[attachment=12345:filename.ext]`.
    if (m != null) {
      final id = m.group(1)!;
      final name = (m.group(2) ?? t.plainText).trim();
      final display =
          (name.isNotEmpty && name != 'dummy') ? name : 'attachment_$id';
      final url =
          'https://4pda.to/forum/dl/post/$id/${Uri.encodeComponent(display)}';
      if (RegExp(
        r'\.(?:jpe?g|png|gif|webp|bmp)$',
        caseSensitive: false,
      ).hasMatch(display)) {
        return _image(url);
      }
      return ActionChip(
        avatar: const Icon(Icons.download_outlined, size: 16),
        label: Text(display, overflow: TextOverflow.ellipsis),
        onPressed: () => openAttachmentInApp(context, url, filename: display),
      );
    }
    final label =
        t.plainText.trim().isNotEmpty
            ? t.plainText.trim()
            : (arg.isNotEmpty ? arg : 'вложение');
    return Chip(
      avatar: const Icon(Icons.attach_file, size: 16),
      label: Text(label, overflow: TextOverflow.ellipsis),
    );
  }

  String? _extractYoutubeId(String raw) {
    final t = raw.trim();
    if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(t)) return t;
    final m = RegExp(
      r'(?:youtube\.com/(?:watch\?v=|embed/|shorts/)|youtu\.be/)([A-Za-z0-9_-]{11})',
    ).firstMatch(t);
    return m?.group(1);
  }

  Widget _media(BbTag t) {
    final raw =
        t.plainText.trim().isNotEmpty
            ? t.plainText.trim()
            : (t.arg ?? '').trim();
    if (raw.isEmpty) return const SizedBox.shrink();

    final ytId =
        (t.name == 'youtube' || raw.contains('youtu'))
            ? _extractYoutubeId(raw)
            : null;
    final targetUrl =
        ytId != null
            ? 'https://www.youtube.com/watch?v=$ytId'
            : raw.startsWith('http')
            ? raw
            : raw.startsWith('//')
            ? 'https:$raw'
            : 'https://$raw';
    final label = switch (t.name) {
      'youtube' => 'YouTube видео',
      'audio' => 'Аудио',
      _ => 'Видео (${t.name})',
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onTap: () => openLink(context, targetUrl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ytId != null)
              Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: NetImage(
                      'https://i.ytimg.com/vi/$ytId/hqdefault.jpg',
                      width: double.infinity,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                ],
              ),
            ListTile(
              dense: true,
              leading: Icon(
                t.name == 'audio'
                    ? Icons.audiotrack_outlined
                    : Icons.play_circle_outline,
              ),
              title: Text(label),
              subtitle: Text(
                targetUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quote(BbTag t, _Ctx ctx) {
    final m = parseQuoteMeta(t);
    final head = [
      if (m.author != null && m.author!.isNotEmpty) m.author!,
      if (m.date != null && m.date!.isNotEmpty) m.date!,
    ].join(', ');
    final qBorder = ext.quoteBorder(cs);
    final qText = ext.quoteText(cs);
    final qCtx =
        qText != null ? ctx.withStyle(ctx.style.copyWith(color: qText)) : ctx;
    final qRadius = BorderRadius.circular(ext.resolvedQuoteRadius);
    return ClipRRect(
      borderRadius: qRadius,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: ext.quoteBg(cs),
          border: Border(
            left: BorderSide(
              color: qBorder,
              width: ext.resolvedQuoteBorderWidth,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (head.isNotEmpty || m.postId != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: InkWell(
                  onTap:
                      m.postId != null
                          ? () => openLink(context, topicUrl(postId: m.postId))
                          : null,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          head.isNotEmpty ? head : 'Цитата #${m.postId}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: qBorder,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (m.postId != null)
                        Icon(Icons.north_east, size: 14, color: qBorder),
                    ],
                  ),
                ),
              ),
            blocks(t.children, qCtx),
          ],
        ),
      ),
    );
  }

  Widget _spoiler(BbTag t, _Ctx ctx) {
    final arg = (t.arg ?? '').trim();
    final title =
        arg.isNotEmpty
            ? (t.name == 'hide' && RegExp(r'^\d+$').hasMatch(arg)
                ? 'Скрытый текст ($arg)'
                : arg)
            : (t.name == 'hide' ? 'Скрытый текст' : 'Спойлер');
    final headerColor = ext.spoilerHeader(cs);
    return Container(
      decoration: BoxDecoration(
        color: ext.spoilerBg(cs),
        border: Border.all(color: ext.spoilerBorder(cs)),
        borderRadius: BorderRadius.circular(ext.resolvedSpoilerRadius),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(color: headerColor),
          ),
          children: [blocks(t.children, ctx)],
        ),
      ),
    );
  }

  Widget _code(BbTag t) {
    final text = t.plainText.replaceAll(RegExp(r'^\r?\n'), '');
    final cBorder = ext.codeBorder(cs);
    final cText = ext.codeText(cs);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: ext.codeBg(cs),
        border: cBorder != null ? Border.all(color: cBorder) : null,
        borderRadius: BorderRadius.circular(ext.resolvedCodeRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                t.name == 'code' || t.name == 'codebox'
                    ? 'Код'
                    : t.name.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(color: cs.outline),
              ),
              InkWell(
                onTap: () => copyText(context, text, 'Код скопирован'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy, size: 14, color: ext.linkColor(cs)),
                      const SizedBox(width: 4),
                      Text(
                        'Копировать',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: ext.linkColor(cs),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              text,
              style: TextStyle(
                fontFamily: ext.monoFontFamily ?? 'monospace',
                fontFamilyFallback: const [
                  'monospace',
                  'Courier New',
                  'Courier',
                ],
                fontSize: 12.5,
                height: 1.3,
                color: cText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BbTag t, _Ctx ctx) {
    final ordered =
        t.name == 'numlist' ||
        t.name == 'ol' ||
        (t.arg != null && t.arg!.isNotEmpty);
    final kind = (t.arg ?? '').trim();
    final head = <BbNode>[];
    final items = <BbTag>[];
    for (final c in t.children) {
      if (c is BbTag && (c.name == '*' || c.name == 'li')) {
        items.add(c);
      } else if (items.isEmpty) {
        head.add(c);
      }
    }
    String marker(int i) {
      if (!ordered) return '•';
      if (kind == 'a') return '${String.fromCharCode(0x61 + i % 26)}.';
      if (kind == 'A') return '${String.fromCharCode(0x41 + i % 26)}.';
      return '${i + 1}.';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (head.isNotEmpty) blocks(head, ctx),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 24, child: Text(marker(i), style: ctx.style)),
                Expanded(child: blocks(items[i].children, ctx)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _table(BbTag t, _Ctx ctx) {
    final rows = <List<BbTag>>[];
    void collectRows(List<BbNode> nodes) {
      for (final r in nodes) {
        if (r is BbTag && r.name == 'tr') {
          rows.add([
            for (final c in r.children)
              if (c is BbTag && (c.name == 'td' || c.name == 'th')) c,
          ]);
        } else if (r is BbTag &&
            (r.name == 'thead' || r.name == 'tbody' || r.name == 'tfoot')) {
          collectRows(r.children);
        }
      }
    }

    collectRows(t.children);
    if (rows.isEmpty) return blocks(t.children, ctx);
    final width = rows.map((r) => r.length).fold<int>(0, math.max);
    if (width == 0) return blocks(t.children, ctx);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: cs.outlineVariant),
        children: [
          for (final r in rows)
            TableRow(
              children: [
                for (var c = 0; c < width; c++)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child:
                        c < r.length
                            ? ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 260),
                              child: blocks(
                                r[c].children,
                                r[c].name == 'th'
                                    ? ctx.withStyle(
                                      ctx.style.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                    : ctx,
                              ),
                            )
                            : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _staffBox(BbTag t, _Ctx ctx) {
    final (defaultLabel, color) = switch (t.name) {
      'mod' => ('Модератор', cs.errorContainer.withValues(alpha: 0.45)),
      'ex' => ('Внимание', cs.tertiaryContainer.withValues(alpha: 0.55)),
      'cur' => ('Куратор', cs.secondaryContainer.withValues(alpha: 0.55)),
      'warning' => ('Предупреждение', cs.errorContainer.withValues(alpha: 0.4)),
      'info' => ('Информация', cs.primaryContainer.withValues(alpha: 0.4)),
      'tip' => ('Совет', cs.secondaryContainer.withValues(alpha: 0.45)),
      _ => ('Заметка', cs.surfaceContainerHighest.withValues(alpha: 0.7)),
    };
    final label =
        (t.arg != null && t.arg!.trim().isNotEmpty)
            ? t.arg!.trim()
            : defaultLabel;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          blocks(t.children, ctx),
        ],
      ),
    );
  }

  Widget _mergetime(BbTag t) {
    final ts = int.tryParse(t.plainText.trim()) ?? 0;
    return Text(
      ts > 0 ? 'Сообщение дополнено ${fmtTime(ts)}' : 'Сообщение дополнено',
      style: theme.textTheme.labelSmall?.copyWith(color: cs.outline),
    );
  }

  // ------------------------------------------------------------ строки

  String? _href(BbTag t) {
    final a = t.arg;
    final raw =
        (a != null && a.trim().isNotEmpty) ? a.trim() : t.plainText.trim();
    if (raw.isEmpty) return null;
    if (t.name == 'email') {
      return raw.startsWith('mailto:') ? raw : 'mailto:$raw';
    }
    if (t.name == 'user' || t.name == 'member') {
      final id = int.tryParse(raw);
      return id != null ? userProfileUrl(id) : null;
    }
    if (t.name == 'topic') {
      final id = int.tryParse(raw);
      return id != null ? topicUrl(topicId: id) : null;
    }
    if (t.name == 'post') {
      final id = int.tryParse(raw);
      return id != null ? topicUrl(postId: id) : null;
    }
    if (t.name == 'forum') {
      final id = int.tryParse(raw);
      return id != null
          ? 'https://4pda.to/forum/index.php?showforum=$id'
          : null;
    }
    if (t.name == 'news') {
      final id = int.tryParse(raw);
      return id != null ? newsArticleUrl(id) : null;
    }
    if (t.name == 'devdb') {
      return raw.startsWith('http') ? raw : 'https://4pda.to/devdb/$raw';
    }
    if (raw.startsWith('//')) return 'https:$raw';
    if (raw.startsWith('/')) return 'https://4pda.to$raw';
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(raw)) {
      return 'https://$raw';
    }
    return raw;
  }

  double _luminance(int argb) => Color(argb).computeLuminance();

  /// Цвет из BBCode, если он читается на текущем фоне; иначе null.
  Color? _safeColor(String? arg) {
    final argb = parseBbColor(arg);
    if (argb == null) return null;
    final bg = _luminance(cs.surface.toARGB32());
    final fg = _luminance(argb);
    final hi = math.max(bg, fg), lo = math.min(bg, fg);
    final ratio = (hi + 0.05) / (lo + 0.05);
    return ratio < 2.2 ? null : Color(argb);
  }

  TextStyle _style(BbTag t, TextStyle base) {
    switch (t.name) {
      case 'b':
      case 'strong':
        return base.copyWith(fontWeight: FontWeight.bold);
      case 'i':
      case 'em':
        return base.copyWith(fontStyle: FontStyle.italic);
      case 'u':
      case 'ins':
        return base.copyWith(decoration: _deco(base, TextDecoration.underline));
      case 's':
      case 'strike':
      case 'del':
        return base.copyWith(
          decoration: _deco(base, TextDecoration.lineThrough),
        );
      case 'tt':
      case 'mono':
      case 'kbd':
        return base.copyWith(
          fontFamily: ext.monoFontFamily ?? 'monospace',
          backgroundColor: ext.codeBg(cs),
          color: ext.codeText(cs) ?? base.color,
        );
      case 'mark':
        return base.copyWith(
          backgroundColor: cs.tertiaryContainer,
          color: cs.onTertiaryContainer,
        );
      case 'color':
        final c = _safeColor(t.arg);
        return c == null ? base : base.copyWith(color: c);
      case 'background':
        final bg = parseBbColor(t.arg);
        return bg == null ? base : base.copyWith(backgroundColor: Color(bg));
      case 'size':
        final fs = base.fontSize ?? 14;
        return base.copyWith(fontSize: fs * bbSizeScale(t.arg));
      case 'font':
        final f = (t.arg ?? '').trim();
        return f.isEmpty ? base : base.copyWith(fontFamily: f);
      case 'offtop':
        return base.copyWith(
          fontSize: (base.fontSize ?? 14) * 0.85,
          color: cs.outline,
        );
      default:
        return base;
    }
  }

  TextDecoration _deco(TextStyle base, TextDecoration add) {
    final cur = base.decoration;
    if (cur == null || cur == TextDecoration.none) return add;
    return TextDecoration.combine([cur, add]);
  }

  InlineSpan _inline(
    BbNode n,
    TextStyle base, [
    GestureRecognizer? rec,
    bool parseSmileys = true,
  ]) {
    switch (n) {
      case BbText(:final text):
        if (!parseSmileys) return TextSpan(text: text, recognizer: rec);
        final parts = splitSmileys(text);
        if (parts.length == 1 && parts.first is BbText) {
          return TextSpan(text: text, recognizer: rec);
        }
        return TextSpan(
          children: [for (final p in parts) _inline(p, base, rec, false)],
        );
      case BbTag():
        return _inlineTag(n, base, rec);
    }
  }

  InlineSpan _inlineTag(BbTag t, TextStyle base, GestureRecognizer? outer) {
    switch (t.name) {
      case 'br':
        return const TextSpan(text: '\n');
      case 'smiley':
        final url = normalizeImageUrl(t.plainText.trim());
        final code = (t.arg ?? '').trim();
        if (!url.startsWith('http')) {
          return TextSpan(text: code.isEmpty ? ':)' : code, recognizer: outer);
        }
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 24, maxWidth: 64),
              child: NetImage(
                url,
                height: 22,
                fit: BoxFit.scaleDown,
                placeholder: const SizedBox(width: 18, height: 18),
                errorWidget: Text(code.isEmpty ? ':)' : code, style: base),
              ),
            ),
          ),
        );
      case 'anchor':
        return TextSpan(
          children: [for (final c in t.children) _inline(c, base, outer)],
        );
      case 'url':
      case 'email':
      case 'user':
      case 'member':
      case 'topic':
      case 'post':
      case 'forum':
      case 'news':
      case 'devdb':
        final href = _href(t);
        final link = base.copyWith(
          color: ext.linkColor(cs),
          decoration: _deco(base, TextDecoration.underline),
        );
        GestureRecognizer? rec = outer;
        if (href != null) {
          final r =
              TapGestureRecognizer()..onTap = () => openLink(context, href);
          recs.add(r);
          rec = r;
        }
        final kids =
            t.children.isEmpty
                ? <InlineSpan>[TextSpan(text: href ?? '', recognizer: rec)]
                : [for (final c in t.children) _inline(c, link, rec, false)];
        return TextSpan(style: link, children: kids);
      case 'sub':
      case 'sup':
        final small = (base.fontSize ?? 14) * 0.75;
        final childStyle = base.copyWith(fontSize: small);
        return WidgetSpan(
          alignment:
              t.name == 'sub'
                  ? PlaceholderAlignment.bottom
                  : PlaceholderAlignment.top,
          child: Text.rich(
            TextSpan(
              style: childStyle,
              children: [
                for (final c in t.children) _inline(c, childStyle, outer),
              ],
            ),
          ),
        );
      case 'abbr':
      case 'acronym':
      case 'ac':
        final tip = (t.arg ?? '').trim();
        final label = t.plainText;
        if (tip.isEmpty) {
          return TextSpan(
            children: [for (final c in t.children) _inline(c, base, outer)],
          );
        }
        return WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Tooltip(
            message: tip,
            child: Text(
              label,
              style: base.copyWith(
                decoration: TextDecoration.underline,
                decorationStyle: TextDecorationStyle.dotted,
              ),
            ),
          ),
        );
      case 'snapback':
        final rawId =
            t.plainText.trim().isNotEmpty
                ? t.plainText.trim()
                : (t.arg ?? '').trim();
        final pid = int.tryParse(rawId);
        GestureRecognizer? rec = outer;
        if (pid != null && pid > 0) {
          final r =
              TapGestureRecognizer()
                ..onTap = () => openLink(context, topicUrl(postId: pid));
          recs.add(r);
          rec = r;
        }
        return TextSpan(
          text: rawId.isEmpty ? ' ↗ ' : ' ↗#$rawId ',
          style: base.copyWith(
            color: pid != null ? cs.primary : cs.outline,
            fontWeight: FontWeight.w600,
          ),
          recognizer: rec,
        );
      case 'td':
      case 'th':
      case 'tr':
      case 'thead':
      case 'tbody':
      case 'tfoot':
      case 'li':
      case '*':
        return TextSpan(
          children: [for (final c in t.children) _inline(c, base, outer)],
        );
      default:
        final s = _style(t, base);
        return TextSpan(
          style: s,
          children: [for (final c in t.children) _inline(c, s, outer)],
        );
    }
  }
}
