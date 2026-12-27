import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import 'common.dart';

/// Рисует BBCode форума: жирный/курсив/подчёркнутый/зачёркнутый, цвета,
/// размеры, шрифты, ссылки (в том числе внутренние ссылки 4PDA), картинки,
/// цитаты, спойлеры, код, списки, таблицы, выравнивание, оффтоп,
/// сообщения модераторов и кураторов, вложения.
///
/// Разбор лежит в `fourpda_protocol` (`parseBbcode`), здесь только отрисовка.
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

  /// URL картинок для тегов `[attachment]` по порядку появления (у новостей
  /// приходят отдельным списком).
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
  'hide',
  'code',
  'codebox',
  'php',
  'html',
  'sql',
  'list',
  'numlist',
  'center',
  'left',
  'right',
  'table',
  'hr',
  'img',
  'attachment',
  'indent',
  'mod',
  'ex',
  'cur',
  'mergetime',
};

const Set<String> _styleNames = {
  'b',
  'i',
  'u',
  's',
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
      case 'indent':
        return Padding(
          padding: const EdgeInsets.only(left: 20),
          child: blocks(t.children, ctx),
        );
      case 'hr':
        return const Divider(height: 12);
      case 'img':
        return _image(t.plainText.trim());
      case 'attachment':
        return _attachment(t);
      case 'quote':
        return _quote(t, ctx);
      case 'spoiler':
      case 'hide':
        return _spoiler(t, ctx);
      case 'code':
      case 'codebox':
      case 'php':
      case 'html':
      case 'sql':
        return _code(t);
      case 'list':
      case 'numlist':
        return _list(t, ctx);
      case 'table':
        return _table(t, ctx);
      case 'mod':
      case 'ex':
      case 'cur':
        return _staffBox(t, ctx);
      case 'mergetime':
        return _mergetime(t);
      case 'url':
      case 'email':
        // ссылка, внутри которой блок (обычно картинка): тап по всему блоку
        final href = _href(t);
        return InkWell(
          onTap: href == null ? null : () => openLink(context, href),
          child: blocks(t.children, ctx),
        );
      default:
        if (_styleNames.contains(t.name)) {
          // стилевой тег с блоком внутри: стиль несём вниз
          return blocks(t.children, ctx.withStyle(_style(t, ctx.style)));
        }
        return blocks(t.children, ctx);
    }
  }

  Widget _image(String raw) {
    final url = normalizeImageUrl(raw);
    if (!url.startsWith('http')) {
      return Text(url.isEmpty ? '[img]' : url);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: () => showImageViewer(context, url),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: NetImage(url, fit: BoxFit.contain),
        ),
      ),
    );
  }

  Widget _attachment(BbTag t) {
    final i = _attachmentIndex++;
    if (i < attachmentUrls.length) return _image(attachmentUrls[i]);
    final arg = (t.arg ?? '').trim();
    final m = RegExp(r'^(\d+)(?::(.*))?$').firstMatch(arg);
    if (m != null) {
      final id = m.group(1)!;
      final name = (m.group(2) ?? t.plainText).trim();
      final display = name.isNotEmpty ? name : 'attachment_$id';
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

  Widget _quote(BbTag t, _Ctx ctx) {
    final m = parseQuoteMeta(t);
    final head = [
      if (m.author != null && m.author!.isNotEmpty) m.author!,
      if (m.date != null && m.date!.isNotEmpty) m.date!,
    ].join(', ');
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        border: Border(left: BorderSide(color: cs.primary, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (head.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                head,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          blocks(t.children, ctx),
        ],
      ),
    );
  }

  Widget _spoiler(BbTag t, _Ctx ctx) {
    final title =
        (t.arg != null && t.arg!.trim().isNotEmpty) ? t.arg!.trim() : 'Спойлер';
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cs.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(title, style: theme.textTheme.labelLarge),
          children: [blocks(t.children, ctx)],
        ),
      ),
    );
  }

  Widget _code(BbTag t) {
    final text = t.plainText.replaceAll(RegExp(r'^\r?\n'), '');
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SelectableText(
          text,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontFamilyFallback: ['Courier New', 'Courier'],
            fontSize: 12.5,
            height: 1.3,
          ),
        ),
      ),
    );
  }

  Widget _list(BbTag t, _Ctx ctx) {
    final ordered = t.name == 'numlist' || (t.arg != null && t.arg!.isNotEmpty);
    final kind = (t.arg ?? '').trim();
    final head = <BbNode>[];
    final items = <BbTag>[];
    for (final c in t.children) {
      if (c is BbTag && c.name == '*') {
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
    for (final r in t.children) {
      if (r is BbTag && r.name == 'tr') {
        rows.add([
          for (final c in r.children)
            if (c is BbTag && (c.name == 'td' || c.name == 'th')) c,
        ]);
      }
    }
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
    final label = switch (t.name) {
      'mod' => 'Модератор',
      'ex' => 'Куратор',
      _ => 'Куратор',
    };
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer.withValues(alpha: 0.5),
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
    if (t.name == 'email')
      return raw.startsWith('mailto:') ? raw : 'mailto:$raw';
    if (raw.startsWith('//')) return 'https:$raw';
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(raw))
      return 'https://$raw';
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
        return base.copyWith(fontWeight: FontWeight.bold);
      case 'i':
        return base.copyWith(fontStyle: FontStyle.italic);
      case 'u':
        return base.copyWith(decoration: _deco(base, TextDecoration.underline));
      case 's':
        return base.copyWith(
          decoration: _deco(base, TextDecoration.lineThrough),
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

  /// [rec] получает только листовой текст: в Flutter обработчик нажатия на
  /// родительском TextSpan не срабатывает на текст дочерних спанов.
  InlineSpan _inline(BbNode n, TextStyle base, [GestureRecognizer? rec]) {
    switch (n) {
      case BbText(:final text):
        return TextSpan(text: text, recognizer: rec);
      case BbTag():
        return _inlineTag(n, base, rec);
    }
  }

  InlineSpan _inlineTag(BbTag t, TextStyle base, GestureRecognizer? outer) {
    switch (t.name) {
      case 'url':
      case 'email':
        final href = _href(t);
        final link = base.copyWith(
          color: cs.primary,
          decoration: _deco(base, TextDecoration.underline),
        );
        GestureRecognizer? rec = outer;
        if (href != null) {
          final r =
              TapGestureRecognizer()..onTap = () => openLink(context, href);
          recs.add(r);
          rec = r;
        }
        // у ссылки без текста показываем сам адрес
        final kids =
            t.children.isEmpty
                ? <InlineSpan>[TextSpan(text: href ?? '', recognizer: rec)]
                : [for (final c in t.children) _inline(c, link, rec)];
        return TextSpan(style: link, children: kids);
      case 'sub':
      case 'sup':
        final small = (base.fontSize ?? 14) * 0.75;
        return WidgetSpan(
          alignment:
              t.name == 'sub'
                  ? PlaceholderAlignment.bottom
                  : PlaceholderAlignment.top,
          child: Text(t.plainText, style: base.copyWith(fontSize: small)),
        );
      case 'snapback':
        return TextSpan(
          text: ' ↗${t.plainText.trim()} ',
          style: base.copyWith(color: cs.outline),
          recognizer: outer,
        );
      case 'td':
      case 'th':
      case 'tr':
      case '*':
        // потерянные табличные теги вне таблицы и пункты вне списка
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
