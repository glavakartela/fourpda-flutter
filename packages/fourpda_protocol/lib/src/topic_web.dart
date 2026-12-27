import 'dart:io';

import 'bbcode.dart';
import 'cp1251.dart';
import 'smileys.dart';
import 'web.dart';

/// Чтение тем через сайт: страница `showtopic=ID&st=OFFSET` -> посты.
///
/// Посты на сайте приходят уже готовым HTML (а не BBCode), поэтому HTML
/// переводится в то же дерево [BbNode], что и BBCode, и рисуется тем же
/// виджетом. Разметка сверена с реальными страницами (см. `test/fixtures`).

// ------------------------------------------------------------------- HTML

sealed class HtmlNode {
  const HtmlNode();
}

final class HtmlText extends HtmlNode {
  const HtmlText(this.text);
  final String text;
}

final class HtmlEl extends HtmlNode {
  HtmlEl(this.name, this.attrs) : children = [];
  final String name;
  final Map<String, String> attrs;
  final List<HtmlNode> children;

  String get cls => attrs['class'] ?? '';
  bool hasClass(String c) => cls.split(RegExp(r'\s+')).contains(c);
}

const Set<String> _voidTags = {
  'br',
  'img',
  'hr',
  'input',
  'meta',
  'link',
  'area',
  'base',
  'col',
  'wbr',
};

final RegExp _tokenRe = RegExp(
  r'<!--.*?-->|<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:"[^"]*"|'
  "'[^']*'"
  r'|[^>"'
  "'"
  r'])*)>|[^<]+|<',
  dotAll: true,
);

final RegExp _attrRe = RegExp(
  r'([a-zA-Z_:][\w:.-]*)(?:\s*=\s*(?:"([^"]*)"|'
  "'([^']*)'"
  r'|([^\s"'
  "'"
  r'>]+)))?',
);

/// Терпимый разбор фрагмента HTML: незакрытые теги закрываются, лишние
/// закрывающие игнорируются, `script` и `style` вырезаются.
List<HtmlNode> parseHtmlFragment(String html) {
  final root = HtmlEl('#root', {});
  final stack = <HtmlEl>[root];
  for (final m in _tokenRe.allMatches(html)) {
    final tok = m.group(0)!;
    if (tok.startsWith('<!--')) continue;
    final name = m.group(2);
    if (name == null) {
      if (tok == '<') {
        _addText(stack.last, '<');
      } else {
        _addText(stack.last, tok);
      }
      continue;
    }
    final lower = name.toLowerCase();
    if (m.group(1) == '/') {
      var k = stack.length - 1;
      while (k > 0 && stack[k].name != lower) {
        k--;
      }
      if (k > 0) {
        stack.removeRange(k, stack.length);
      }
      continue;
    }
    final attrs = <String, String>{};
    for (final a in _attrRe.allMatches(m.group(3) ?? '')) {
      attrs[a.group(1)!.toLowerCase()] = htmlUnescape(
        a.group(2) ?? a.group(3) ?? a.group(4) ?? '',
      );
    }
    final el = HtmlEl(lower, attrs);
    stack.last.children.add(el);
    final selfClosed = tok.endsWith('/>');
    if (!_voidTags.contains(lower) && !selfClosed) stack.add(el);
  }
  // script и style: содержимое не нужно
  void strip(HtmlEl e) {
    e.children.removeWhere(
      (c) => c is HtmlEl && (c.name == 'script' || c.name == 'style'),
    );
    for (final c in e.children) {
      if (c is HtmlEl) strip(c);
    }
  }

  strip(root);
  return root.children;
}

void _addText(HtmlEl el, String t) => el.children.add(HtmlText(t));

const Map<String, String> _entities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'laquo': '«',
  'raquo': '»',
  'ndash': '–',
  'mdash': '—',
  'hellip': '…',
  'bull': '•',
  'middot': '·',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'deg': '°',
  'plusmn': '±',
  'times': '×',
  'euro': '€',
  'rarr': '→',
  'larr': '←',
  'uarr': '↑',
  'darr': '↓',
  'hearts': '♥',
  'check': '✓',
};

/// Подстановка HTML-сущностей (именованных и числовых).
String htmlUnescape(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x')) {
      final v = int.tryParse(e.substring(2), radix: 16);
      return v == null || v > 0x10FFFF ? m.group(0)! : String.fromCharCode(v);
    }
    if (e.startsWith('#')) {
      final v = int.tryParse(e.substring(1));
      return v == null || v > 0x10FFFF ? m.group(0)! : String.fromCharCode(v);
    }
    return _entities[e] ?? m.group(0)!;
  });
}

/// Весь текст внутри (без тегов); `<br>` даёт перевод строки.
String htmlPlainText(List<HtmlNode> nodes) {
  final sb = StringBuffer();
  void walk(List<HtmlNode> l) {
    for (final n in l) {
      switch (n) {
        case HtmlText(:final text):
          sb.write(htmlUnescape(text));
        case HtmlEl(:final name, :final children):
          if (name == 'br') {
            sb.write('\n');
          } else {
            walk(children);
          }
      }
    }
  }

  walk(nodes);
  return sb.toString();
}

// ------------------------------------------------------- HTML -> BbNode

/// Адрес из `href`/`src`: `//host/..` и `/path` приводятся к https://4pda.to,
/// устаревший домен `4pda.ru` переписывается на `4pda.to`, а `http://` на
/// хостах 4PDA обновляется до `https://` (на Android 9+ cleartext запрещён).
String? resolveSiteUrl(String? raw) {
  var u = (raw ?? '').trim();
  if (u.isEmpty || u.startsWith('#')) return null;
  final low = u.toLowerCase();
  if (low.startsWith('javascript:') || low.startsWith('data:')) return null;
  if (u.startsWith('//')) u = 'https:$u';
  if (u.startsWith('/')) u = 'https://4pda.to$u';
  u = u.replaceFirstMapped(
    RegExp(
      r'^https?://((?:[\w-]+\.)?)4pda\.(?:to|ru)(?=[/?#]|$)',
      caseSensitive: false,
    ),
    (m) => 'https://${m.group(1)!}4pda.to',
  );
  return u;
}

final RegExp _shortImage = RegExp(
  r'^[A-Za-z0-9_-]{10,}\.(?:jpe?g|png|gif|webp|svg|bmp)$',
  caseSensitive: false,
);

/// Относительный путь аватара из атрибута `data-av="01/2397201-22612756.png"`.
final RegExp _relativeAvatarPath = RegExp(
  r'^\d{1,3}/[A-Za-z0-9_.-]+\.(?:jpe?g|png|gif|webp|bmp)$',
  caseSensitive: false,
);

/// Это «короткое имя файла» из протокола (`3fSV63z0...jpg`) без адреса.
bool isShortImageName(String s) => _shortImage.hasMatch(s.trim());

/// Известный URL стандартной пустой аватарки 4PDA (серая пешка).
bool isBlankAvatarUrl(String url) {
  final low = url.toLowerCase();
  return low.contains('as6yrkvipllhbyviyz0bfq8zbbvbad9wy') ||
      low.contains('av-blank') ||
      low.contains('noavatar') ||
      low.contains('p_online') ||
      low.contains('p_offline');
}

/// Кодирует строку в `application/x-www-form-urlencoded` в кодировке
/// Windows-1251 (как ожидает форум IPB на 4PDA).
String encodeFormCp1251(String s) {
  final sb = StringBuffer();
  for (final r in s.runes) {
    if (r == 0x20) {
      sb.write('+');
    } else if ((r >= 0x30 && r <= 0x39) ||
        (r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        r == 0x2D ||
        r == 0x2E ||
        r == 0x5F ||
        r == 0x7E) {
      sb.writeCharCode(r);
    } else if (r < 0x80) {
      sb.write('%${r.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    } else {
      final idx = cp1251High.indexOf(r);
      if (idx >= 0) {
        final b = 0x80 + idx;
        sb.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      } else {
        // Не-cp1251 символы (эмодзи и т. п.) кодируем как HTML-сущность `&#NNNN;`.
        final ent = '&#$r;';
        for (final c in ent.codeUnits) {
          sb.write('%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
        }
      }
    }
  }
  return sb.toString();
}

/// Адрес картинки: протокол отдаёт только имя файла (`https://4pda.to/s/<имя>`),
/// а `data-av` в постах — относительный путь (`https://4pda.to/static/forum/uploads/<путь>`).
String? siteImageUrl(String? raw) {
  final u = (raw ?? '').trim();
  if (u.isEmpty) return null;
  if (isShortImageName(u)) return 'https://4pda.to/s/$u';
  if (_relativeAvatarPath.hasMatch(u)) {
    return 'https://4pda.to/static/forum/uploads/$u';
  }
  return resolveSiteUrl(u);
}

/// pt -> размер BBCode 1..7 (8/10/12/14/18/24/36 pt, как в IPB).
int _sizeFromCss(String v) {
  final m = RegExp(r'([\d.]+)\s*(pt|px)?').firstMatch(v);
  if (m == null) return 3;
  var n = double.tryParse(m.group(1)!) ?? 12;
  if (m.group(2) == 'px') n = n * 0.75; // px -> pt
  if (n <= 8.5) return 1;
  if (n <= 10.5) return 2;
  if (n <= 12.5) return 3;
  if (n <= 15) return 4;
  if (n <= 20) return 5;
  if (n <= 28) return 6;
  return 7;
}

/// HTML поста в дерево [BbNode] (то же, что даёт `parseBbcode`).
List<BbNode> htmlToBb(List<HtmlNode> nodes) {
  final out = _convertList(nodes);
  return _normalize(out, top: true);
}

List<BbNode> _convertList(List<HtmlNode> nodes) {
  final out = <BbNode>[];
  for (final n in nodes) {
    out.addAll(_convert(n));
  }
  return out;
}

BbNode _wrap(String name, String? arg, List<BbNode> kids) =>
    BbTag(name, arg, kids);

List<BbNode> _convert(HtmlNode n) {
  switch (n) {
    case HtmlText(:final text):
      final t = htmlUnescape(text).replaceAll(RegExp(r'[ \t\r\n\f]+'), ' ');
      return t.isEmpty ? const [] : [BbText(t)];
    case HtmlEl():
      return _convertEl(n);
  }
}

List<BbNode> _convertEl(HtmlEl e) {
  final kids = _convertList(e.children);
  switch (e.name) {
    case 'br':
      return [const BbText('\n')];
    case 'hr':
      return [BbTag('hr', null, [])];
    case 'p':
      return kids.isEmpty ? const [] : [_wrap('p', null, kids)];
    case 'h1':
    case 'h2':
    case 'h3':
    case 'h4':
    case 'h5':
    case 'h6':
      return [_wrap(e.name, null, kids)];
    case 'blockquote':
      return [_wrap('quote', null, kids)];
    case 'pre':
      return [
        _wrap('code', null, [BbText(htmlPlainText(e.children))]),
      ];
    case 'code':
      return [_wrap('tt', null, kids)];
    case 'b':
    case 'strong':
      return [_wrap('b', null, kids)];
    case 'i':
    case 'em':
      return [_wrap('i', null, kids)];
    case 'u':
    case 'ins':
      return [_wrap('u', null, kids)];
    case 's':
    case 'strike':
    case 'del':
      return [_wrap('s', null, kids)];
    case 'sub':
      return [_wrap('sub', null, kids)];
    case 'sup':
      return [_wrap('sup', null, kids)];
    case 'center':
      return [_wrap('center', null, kids)];
    case 'iframe':
      final src = resolveSiteUrl(e.attrs['src']);
      if (src == null) return const [];
      if (src.contains('youtube.com') || src.contains('youtu.be')) {
        return [
          _wrap('youtube', null, [BbText(src)]),
        ];
      }
      return [
        _wrap('video', null, [BbText(src)]),
      ];
    case 'video':
    case 'audio':
      final src = resolveSiteUrl(e.attrs['src']);
      if (src != null) {
        return [
          _wrap(e.name, null, [BbText(src)]),
        ];
      }
      return kids;
    case 'font':
      var r = kids;
      final size = e.attrs['size'];
      if (size != null && int.tryParse(size) != null) {
        r = [_wrap('size', size, r)];
      }
      final color = e.attrs['color'];
      if (color != null && color.isNotEmpty) r = [_wrap('color', color, r)];
      return r;
    case 'span':
      return _span(e, kids);
    case 'a':
      return _anchor(e, kids);
    case 'img':
      return _image(e);
    case 'ul':
      return [_wrap('list', null, kids)];
    case 'ol':
      return [_wrap('list', '1', kids)];
    case 'li':
      return [_wrap('*', null, kids)];
    case 'table':
      if ((e.attrs['id'] ?? '').startsWith('ipb-attach')) {
        return _unwrapTable(kids);
      }
      return [_wrap('table', null, kids)];
    case 'tr':
      return [_wrap('tr', null, kids)];
    case 'td':
      return [_wrap('td', null, kids)];
    case 'th':
      return [_wrap('th', null, kids)];
    case 'div':
      return _div(e, kids);
    default:
      return kids;
  }
}

/// Табличная обёртка вложений (`table > tr > td`) не нужна: остаётся содержимое.
List<BbNode> _unwrapTable(List<BbNode> nodes) {
  final out = <BbNode>[];
  for (final n in nodes) {
    if (n is BbTag && (n.name == 'tr' || n.name == 'td' || n.name == 'th')) {
      out.addAll(_unwrapTable(n.children));
    } else {
      out.add(n);
    }
  }
  return out;
}

List<BbNode> _span(HtmlEl e, List<BbNode> kids) {
  if (e.hasClass('edit') || e.hasClass('post-edit-reason')) {
    return [_wrap('offtop', null, kids)];
  }
  if (e.hasClass('searchlite')) {
    return [_wrap('mark', null, kids)];
  }
  final style = e.attrs['style'] ?? '';
  var r = kids;
  final fs = RegExp(r'font-size\s*:\s*([^;]+)').firstMatch(style)?.group(1);
  if (fs != null) r = [_wrap('size', '${_sizeFromCss(fs)}', r)];
  final color = RegExp(
    r'(?:^|;)\s*color\s*:\s*([^;]+)',
  ).firstMatch(style)?.group(1);
  if (color != null) r = [_wrap('color', color.trim(), r)];
  final bg = RegExp(
    r'background(?:-color)?\s*:\s*([^;]+)',
  ).firstMatch(style)?.group(1);
  if (bg != null) r = [_wrap('background', bg.trim(), r)];
  if (RegExp(r'font-weight\s*:\s*bold').hasMatch(style))
    r = [_wrap('b', null, r)];
  if (RegExp(r'font-style\s*:\s*italic').hasMatch(style))
    r = [_wrap('i', null, r)];
  if (RegExp(r'text-decoration\s*:\s*underline').hasMatch(style)) {
    r = [_wrap('u', null, r)];
  }
  if (RegExp(r'text-decoration\s*:\s*line-through').hasMatch(style)) {
    r = [_wrap('s', null, r)];
  }
  return r;
}

List<BbNode> _anchor(HtmlEl e, List<BbNode> kids) {
  final href = resolveSiteUrl(e.attrs['href']);
  if (href == null) return kids;

  // Значок snapback (`<a href="...findpost&pid=ID"><img alt="*"></a>`) -> кликабельный `[snapback]`.
  final hasSnapImg = e.children.any(
    (c) =>
        c is HtmlEl && c.name == 'img' && (c.attrs['alt'] ?? '').trim() == '*',
  );
  if (hasSnapImg) {
    final pidM = RegExp(r'(?:pid|[?&]p)=(\d+)').firstMatch(href);
    if (pidM != null) {
      return [
        BbTag('snapback', null, [BbText(pidM.group(1)!)]),
      ];
    }
    return const [];
  }

  // Миниатюра вложения (`<a href="full"><img class="attach" src="thumb"></a>`):
  // если href ведёт на картинку или `dl/post/` с картинкой — открываем просмотрщик,
  // иначе оборачиваем картинку в `[url=href]` (например, кнопка скачивания / ссылка).
  final imgs =
      e.children.whereType<HtmlEl>().where((c) => c.name == 'img').toList();
  if (imgs.isNotEmpty && htmlPlainText(e.children).trim().isEmpty) {
    final img = imgs.first;
    final thumbSrc = resolveSiteUrl(img.attrs['data-src'] ?? img.attrs['src']);
    if (thumbSrc != null) {
      final hrefIsImage =
          img.hasClass('attach') ||
          RegExp(
            r'\.(?:jpe?g|png|gif|webp|bmp)(?:$|\?)',
            caseSensitive: false,
          ).hasMatch(href);
      if (hrefIsImage) {
        return [
          BbTag('img', href, [BbText(thumbSrc)]),
        ];
      }
      return [
        BbTag('url', href, [
          BbTag('img', null, [BbText(thumbSrc)]),
        ]),
      ];
    }
  }

  // Ссылка без текста и без картинок ничего не показывает.
  if (htmlPlainText(e.children).trim().isEmpty &&
      !e.children.any(
        (c) => c is HtmlEl && c.name == 'img' && _image(c).isNotEmpty,
      )) {
    return const [];
  }
  return [_wrap('url', href, kids)];
}

List<BbNode> _image(HtmlEl e) {
  final emoid = (e.attrs['emoid'] ?? '').trim();
  final alt = (e.attrs['alt'] ?? e.attrs['title'] ?? '').trim();
  final titleAttr = (e.attrs['title'] ?? '').trim();
  final style = (e.attrs['style'] ?? '').toLowerCase();
  // Внутри закрытых спойлеров 4PDA кладёт адрес картинки в `data-src`!
  final rawSrc =
      (e.attrs['data-src'] ?? '').trim().isNotEmpty
          ? e.attrs['data-src']
          : e.attrs['src'];
  final src = resolveSiteUrl(rawSrc);
  if (src == null) return const [];
  // служебные значки: «*», «Прикрепленный файл»
  if (alt == '*' || alt == 'Прикрепленный файл') return const [];

  final w = int.tryParse(e.attrs['width'] ?? '');
  final h = int.tryParse(e.attrs['height'] ?? '');
  final lowSrc = src.toLowerCase();
  final isKnownCode =
      emoid.isNotEmpty ||
      fourpdaSmileys.containsKey(alt) ||
      fourpdaSmileys.containsKey(titleAttr);
  final isSmiley =
      isKnownCode ||
      lowSrc.contains('style_emoticons') ||
      lowSrc.contains('/emoticons/') ||
      src.contains('/as6yuPiz0p3HexBT/') ||
      e.hasClass('emoticon') ||
      e.hasClass('smiley') ||
      (!e.hasClass('attach') &&
          !e.hasClass('linked-image') &&
          ((w != null && w <= 48 && (h == null || h <= 48)) ||
              (style.contains('vertical-align') && lowSrc.endsWith('.gif')) ||
              (alt.toLowerCase().endsWith('.gif') &&
                  lowSrc.contains('/s/')))) ||
      (alt.startsWith(':') && alt.endsWith(':') && alt.length <= 24);
  if (isSmiley) {
    final code =
        emoid.isNotEmpty
            ? emoid
            : (alt.isNotEmpty && !alt.toLowerCase().endsWith('.gif')
                ? alt
                : ':)');
    return [
      BbTag('smiley', code, [BbText(src)]),
    ];
  }
  return [
    BbTag('img', null, [BbText(src)]),
  ];
}

List<BbNode> _div(HtmlEl e, List<BbNode> kids) {
  if (e.hasClass('post-block')) return _postBlock(e);
  // Классическая IPB-разметка цитат/кода (в т. ч. в результатах поиска постов)
  if (e.hasClass('quotetop')) {
    return [_wrap('b', null, kids), const BbText('\n')];
  }
  if (e.hasClass('quotemain')) {
    return [_wrap('quote', null, kids)];
  }
  if (e.hasClass('codetop')) {
    return const [];
  }
  if (e.hasClass('codemain') ||
      e.hasClass('sqlmain') ||
      e.hasClass('htmlmain')) {
    return [
      _wrap('code', null, [BbText(htmlPlainText(e.children))]),
    ];
  }
  if (e.hasClass('sp-wrap')) {
    final headEl = _child(e, 'sp-head');
    final bodyEl = _child(e, 'sp-body');
    final headText =
        headEl == null ? '' : htmlPlainText(headEl.children).trim();
    final bodyKids = bodyEl == null ? kids : _convertList(bodyEl.children);
    return [_wrap('spoiler', headText.isEmpty ? null : headText, bodyKids)];
  }
  if (e.hasClass('post-edit-reason')) {
    return [const BbText('\n'), _wrap('offtop', null, kids)];
  }
  final style = (e.attrs['style'] ?? '').toLowerCase();
  final align = (e.attrs['align'] ?? '').toLowerCase();
  if (align == 'center' ||
      style.contains('text-align:center') ||
      style.contains('text-align: center')) {
    return [_wrap('center', null, kids)];
  }
  if (align == 'right' ||
      style.contains('text-align:right') ||
      style.contains('text-align: right')) {
    return [_wrap('right', null, kids)];
  }
  if (align == 'justify' ||
      style.contains('text-align:justify') ||
      style.contains('text-align: justify')) {
    return [_wrap('justify', null, kids)];
  }
  if (align == 'left') return [_wrap('left', null, kids)];
  return kids;
}

HtmlEl? _child(HtmlEl e, String cls) {
  for (final c in e.children) {
    if (c is HtmlEl && c.hasClass(cls)) return c;
  }
  return null;
}

List<BbNode> _postBlock(HtmlEl e) {
  final title = _child(e, 'block-title');
  final body = _child(e, 'block-body');
  final bodyKids = body == null ? <BbNode>[] : _convertList(body.children);
  final titleText = title == null ? '' : htmlPlainText(title.children).trim();

  if (e.hasClass('spoil')) {
    return [_wrap('spoiler', titleText.isEmpty ? null : titleText, bodyKids)];
  }
  if (e.hasClass('code')) {
    final raw = body == null ? '' : htmlPlainText(body.children);
    return [
      _wrap('code', null, [BbText(raw)]),
    ];
  }
  if (e.hasClass('quote')) {
    var name = titleText;
    var date = '';
    final at = titleText.indexOf(' @ ');
    if (at > 0) {
      name = titleText.substring(0, at).trim();
      date = titleText.substring(at + 3).trim();
    }
    String? pid;
    if (title != null) {
      void find(List<HtmlNode> l) {
        for (final c in l) {
          if (c is HtmlEl) {
            final h = c.attrs['href'] ?? '';
            final m = RegExp(r'(?:pid|[?&]p)=(\d+)').firstMatch(h);
            if (m != null && pid == null) pid = m.group(1);
            find(c.children);
          }
        }
      }

      find(title.children);
    }
    final parts = <String>[];
    if (name.isNotEmpty) parts.add('name="${name.replaceAll('"', "'")}"');
    if (date.isNotEmpty) parts.add('date="${date.replaceAll('"', "'")}"');
    if (pid != null) parts.add('post=$pid');
    return [_wrap('quote', parts.isEmpty ? null : parts.join(' '), bodyKids)];
  }
  if (e.hasClass('tbl')) {
    if (e.hasClass('mod') || titleText == 'M')
      return [_wrap('mod', null, bodyKids)];
    if (e.hasClass('cur') || titleText == 'K')
      return [_wrap('cur', null, bodyKids)];
    return [_wrap('ex', null, bodyKids)];
  }
  return _convertList(e.children);
}

/// Склеивает соседний текст, убирает пробелы вокруг переводов строки и
/// на краях (в HTML они не значимы).
List<BbNode> _normalize(List<BbNode> nodes, {bool top = false}) {
  final out = <BbNode>[];
  for (final n in nodes) {
    switch (n) {
      case BbText(:final text):
        if (out.isNotEmpty && out.last is BbText) {
          out[out.length - 1] = BbText((out.last as BbText).text + text);
        } else {
          out.add(BbText(text));
        }
      case BbTag(:final name, :final arg, :final children):
        final isRaw = name == 'code';
        out.add(isRaw ? n : BbTag(name, arg, _normalize(children)));
    }
  }
  for (var i = 0; i < out.length; i++) {
    final n = out[i];
    if (n is! BbText) continue;
    var t = n.text.replaceAll(RegExp(r' *\n *'), '\n');
    if (i == 0) t = t.replaceFirst(RegExp(r'^[ \n]+'), '');
    if (i == out.length - 1) t = t.replaceFirst(RegExp(r'[ \n]+$'), '');
    out[i] = BbText(t);
  }
  out.removeWhere((n) => n is BbText && n.text.isEmpty);
  return out;
}

// -------------------------------------------------------------- страница

class WebPost {
  const WebPost({
    required this.id,
    required this.number,
    required this.time,
    required this.authorId,
    required this.nick,
    required this.group,
    required this.reputation,
    required this.body,
    this.avatarUrl = '',
  });

  /// id поста, номер `#N` в теме, время как на сайте («24.03.18, 00:13»).
  final int id, number, authorId;
  final String time, nick, group, avatarUrl;
  final int? reputation;
  final List<BbNode> body;
}

class WebTopicPage {
  const WebTopicPage({
    required this.topicId,
    required this.title,
    required this.offset,
    required this.pageSize,
    required this.totalPages,
    required this.posts,
    required this.pinned,
    this.forumId = 0,
    this.authKey = '',
  });

  final int topicId, forumId, offset, pageSize, totalPages;
  final String title, authKey;
  final List<WebPost> posts;

  /// Шапка темы (пост №1), которую сайт дублирует над другими страницами.
  final WebPost? pinned;

  int get page => offset ~/ pageSize + 1;
  bool get hasNext => page < totalPages;
  bool get canReply => forumId > 0 && authKey.isNotEmpty;

  /// Разбор страницы темы. Поддерживает как мобильную/гостевую разметку
  /// (`<div data-post="ID">` + `post_body`), так и классическую десктопную
  /// IPB-разметку авторизованных аккаунтов (`<table ... data-post="ID">` +
  /// `postcolor`). Null, если это не страница темы.
  static WebTopicPage? parse(String html, {String? sourceUrl}) {
    var starts =
        RegExp(
          r'<(?:div|table)\b[^>]*\bdata-post="(\d+)"',
          caseSensitive: false,
        ).allMatches(html).toList();
    if (starts.isEmpty) {
      starts =
          RegExp(
            r'<a\s+name="entry(\d+)"[^>]*>',
            caseSensitive: false,
          ).allMatches(html).toList();
    }
    if (starts.isEmpty) return null;

    // Заголовок темы: сначала `topic_title_post`, иначе `<title>` (без `- 4PDA`).
    // `maintitle` не используем, так как у авторизованных на нём бывает «Вошли как: ...».
    final titleRaw = RegExp(
      r'class="topic_title_post"[^>]*>(.*?)<br',
      dotAll: true,
    ).firstMatch(html)?.group(1);
    var title =
        titleRaw == null
            ? ''
            : htmlPlainText(parseHtmlFragment(titleRaw)).trim();
    if (title.isEmpty || title.startsWith('Вошли как')) {
      title =
          htmlUnescape(
            RegExp(
                  r'<title>(.*?)</title>',
                  dotAll: true,
                ).firstMatch(html)?.group(1) ??
                '',
          ).replaceAll(RegExp(r'\s*-\s*4PDA\s*$'), '').trim();
    }

    const pageSize = 20;
    final pag = RegExp(
      r'<div class="pagination"[^>]*>(.*?)</div>',
      dotAll: true,
    ).firstMatch(html)?.group(1);

    // Ищем текущую страницу по `pagecurrent` (учитывая вложенные `<b>`/`[`).
    int? parsedCurrent = int.tryParse(
      RegExp(
            r'class="pagecurrent"[^>]*>(?:<[^>]+>|\s|\[)*(\d+)',
            caseSensitive: false,
          ).firstMatch(pag ?? html)?.group(1) ??
          '',
    );
    // Фолбэк по `st=` в конечном URL страницы.
    if (parsedCurrent == null) {
      final stFromUrl = int.tryParse(
        RegExp(r'[?&]st=(\d+)').firstMatch(sourceUrl ?? '')?.group(1) ?? '',
      );
      if (stFromUrl != null) parsedCurrent = stFromUrl ~/ pageSize + 1;
    }

    var current = parsedCurrent ?? 1;
    final pagScope = pag ?? html;
    final said = int.tryParse(
      RegExp(r'(\d+)\s+страниц').firstMatch(pagScope)?.group(1) ?? '',
    );
    var lastOffset = 0;
    for (final m in RegExp(r'showtopic=\d+[^"<>]*?st=(\d+)').allMatches(html)) {
      final v = int.parse(m.group(1)!);
      if (v > lastOffset) lastOffset = v;
    }
    if (lastOffset == 0 && pag != null) {
      for (final m in RegExp(r'st=(\d+)').allMatches(pag)) {
        final v = int.parse(m.group(1)!);
        if (v > lastOffset) lastOffset = v;
      }
    }
    var totalPages = said ?? (lastOffset ~/ pageSize + 1);

    final topicId =
        int.tryParse(
          RegExp(r'showtopic=(\d+)').firstMatch(sourceUrl ?? '')?.group(1) ??
              RegExp(r'showtopic=(\d+)').firstMatch(html)?.group(1) ??
              RegExp(r'name="t"\s+value="(\d+)"').firstMatch(html)?.group(1) ??
              RegExp(r'[?&;]t=(\d+)').firstMatch(html)?.group(1) ??
              '',
        ) ??
        0;
    final forumId =
        int.tryParse(
          RegExp(
                r'<input[^>]+name="f"[^>]+value="(\d+)"',
                caseSensitive: false,
              ).firstMatch(html)?.group(1) ??
              RegExp(
                r'<input[^>]+value="(\d+)"[^>]+name="f"',
                caseSensitive: false,
              ).firstMatch(html)?.group(1) ??
              RegExp(
                r'showforum=(\d+)',
              ).allMatches(html).lastOrNull?.group(1) ??
              '',
        ) ??
        0;
    final authKey =
        RegExp(
          r'''name=["']auth_key["'][^>]+value=["']([0-9a-fA-F]{16,64})["']''',
          caseSensitive: false,
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''value=["']([0-9a-fA-F]{16,64})["'][^>]+name=["']auth_key["']''',
          caseSensitive: false,
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''auth_key\s*=\s*["']([0-9a-fA-F]{16,64})["']''',
          caseSensitive: false,
        ).firstMatch(html)?.group(1) ??
        '';

    final posts = <WebPost>[];
    final seen = <int>{};
    WebPost? pinned;
    for (var i = 0; i < starts.length; i++) {
      final end = i + 1 < starts.length ? starts[i + 1].start : html.length;
      final block = html.substring(starts[i].start, end);
      final p = _parsePost(block, int.parse(starts[i].group(1)!));
      if (p == null || !seen.add(p.id)) continue;
      // на страницах после первой сайт дублирует шапку темы с кнопкой
      // «Скрыть опрос и шапку»; её номер на странице не настоящий
      if (pinned == null &&
          block.contains('data-spoil-poll-pinned-action="close"')) {
        pinned = WebPost(
          id: p.id,
          number: 1,
          time: p.time,
          authorId: p.authorId,
          nick: p.nick,
          group: p.group,
          reputation: p.reputation,
          body: p.body,
          avatarUrl: p.avatarUrl,
        );
        continue;
      }
      posts.add(p);
    }
    if (posts.isEmpty && pinned == null) return null;

    // Если страница так и осталась «1», но номера постов явно с дальней
    // страницы (например, #36593) — вычисляем точную страницу по номеру поста.
    if (parsedCurrent == null || current == 1) {
      final firstRegular = posts.where((p) => p.number > pageSize).firstOrNull;
      if (firstRegular != null) {
        current = (firstRegular.number - 1) ~/ pageSize + 1;
      }
    }
    if (current > totalPages) totalPages = current;
    final offset = (current - 1) * pageSize;

    // На первой странице шапка не должна пропадать, если у неё случайно совпал флаг.
    if (offset == 0 && pinned != null) {
      posts.insert(0, pinned);
      pinned = null;
    }

    return WebTopicPage(
      topicId: topicId,
      forumId: forumId,
      authKey: authKey,
      title: title,
      offset: offset,
      pageSize: pageSize,
      totalPages: totalPages,
      posts: posts,
      pinned: pinned,
    );
  }
}

WebPost? _parsePost(String block, int id) {
  final open =
      RegExp(
        r'<div\b[^>]*class="post_body[^"]*"[^>]*id="post-main-\d+"[^>]*>',
      ).firstMatch(block) ??
      RegExp(
        r'<div\b[^>]*id="post-main-\d+"[^>]*class="post_body[^"]*"[^>]*>',
      ).firstMatch(block) ??
      RegExp(r'<div\b[^>]*class="post_body[^"]*"[^>]*>').firstMatch(block) ??
      RegExp(
        r'<div\b[^>]*class="postcolor[^"]*"[^>]*>',
        caseSensitive: false,
      ).firstMatch(block);
  if (open == null) return null;
  // тело поста: до парного </div>
  var depth = 1;
  var end = block.length;
  for (final t in RegExp(r'<(/?)div\b[^>]*>').allMatches(block, open.end)) {
    depth += t.group(1) == '/' ? -1 : 1;
    if (depth == 0) {
      end = t.start;
      break;
    }
  }
  final bodyHtml = block.substring(open.end, end);
  final head = block.substring(0, open.start);

  final dm =
      RegExp(
        r'class="post_date"[^>]*>(.*?)(?:&nbsp;|\s)*\|\s*<a [^>]*>#(\d+)</a>',
        dotAll: true,
      ).firstMatch(head) ??
      RegExp(
        r'class="postdetails"[^>]*>.*?(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2}).*?#(\d+)</a>',
        dotAll: true,
      ).firstMatch(head);
  final numFallback = RegExp(r'>#(\d+)</a>').firstMatch(head)?.group(1);
  final timeFallback = RegExp(
    r'(\d{2}\.\d{2}\.\d{2,4},?\s*\d{2}:\d{2}|(?:Сегодня|Вчера),?\s*\d{2}:\d{2})',
  ).firstMatch(head)?.group(1);

  final nickBlock =
      RegExp(
        r'<span class="post_nick"[^>]*>(.*?)</span>',
        dotAll: true,
      ).firstMatch(head)?.group(1) ??
      RegExp(
        r'<span class="normalname"[^>]*>(.*?)</span>',
        dotAll: true,
      ).firstMatch(head)?.group(1);
  var nick = '';
  var authorId = 0;
  var avatarUrl = '';

  final avM =
      RegExp(r'data-av="([^"]+)"').firstMatch(head) ??
      RegExp(
        r'''<div[^>]*class="[^"]*avatar[^"]*"[^>]*>.*?<img[^>]+src=["']([^"']+)["']''',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(head);
  if (avM != null) {
    final resolved = siteImageUrl(htmlUnescape(avM.group(1)!)) ?? '';
    if (!isBlankAvatarUrl(resolved)) avatarUrl = resolved;
  }
  // В классическом десктопном скине IPB аватарки могут лежать в `uploads/`
  // или `/s/as6y...` без `data-av` и без `<div class="avatar">`.
  // ВАЖНО: в шапке поста рядом с ником стоит служебная иконка статуса
  // (маленькая пешка `/s/as6y...gif` без width/height), поэтому берём <img>
  // только если это явно аватар (`uploads/`, `alt="Аватар"` или размер >= 40x40).
  if (avatarUrl.isEmpty) {
    for (final im in RegExp(
      r'<img\b[^>]*>',
      caseSensitive: false,
    ).allMatches(head)) {
      final tag = im.group(0)!;
      final lowTag = tag.toLowerCase();
      if (lowTag.contains('linked-image') ||
          lowTag.contains('class="attach"')) {
        continue;
      }
      final srcM = RegExp(
        r'''(?:data-src|src)=["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(tag);
      if (srcM == null) continue;
      final resolved = siteImageUrl(htmlUnescape(srcM.group(1)!)) ?? '';
      if (resolved.isEmpty || isBlankAvatarUrl(resolved)) continue;
      if (resolved.toLowerCase().endsWith('.svg')) continue;
      final alt =
          RegExp(
            r'alt=["\x27]([^"\x27]*)["\x27]',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '';
      final titleAttr =
          RegExp(
            r'title=["\x27]([^"\x27]*)["\x27]',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '';
      if (alt == '*' || alt == 'Online' || alt == 'Offline') continue;
      final w = int.tryParse(
        RegExp(r'width=["\x27]?(\d+)').firstMatch(tag)?.group(1) ?? '',
      );
      final h = int.tryParse(
        RegExp(r'height=["\x27]?(\d+)').firstMatch(tag)?.group(1) ?? '',
      );
      if ((w != null && w < 40) || (h != null && h < 40)) continue;
      final isUploads = resolved.contains('/uploads/');
      final isAvatarAlt =
          alt.toLowerCase().contains('аватар') ||
          alt.toLowerCase().contains('avatar') ||
          titleAttr.toLowerCase().contains('аватар') ||
          titleAttr.toLowerCase().contains('avatar');
      final hasLargeDims = (w != null && w >= 40) && (h != null && h >= 40);
      final is4pdaImage =
          isUploads ||
          (resolved.contains('/s/') &&
              RegExp(
                r'\.(?:jpe?g|png|gif|webp)$',
                caseSensitive: false,
              ).hasMatch(resolved));
      if (!is4pdaImage) continue;
      if (!isUploads && !isAvatarAlt && !hasLargeDims) continue;
      avatarUrl = resolved;
      break;
    }
  }

  if (nickBlock != null) {
    final a = RegExp(
      r'showuser=(\d+)["\x27][^>]*>(.*?)(?:<i |</a>)',
      dotAll: true,
    ).firstMatch(nickBlock);
    if (a != null) {
      authorId = int.parse(a.group(1)!);
      nick = htmlPlainText(parseHtmlFragment(a.group(2)!)).trim();
    } else {
      nick =
          htmlPlainText(
            parseHtmlFragment(nickBlock),
          ).replaceAll('●', '').trim();
    }
  } else {
    final a = RegExp(
      r'showuser=(\d+)["\x27][^>]*>(.*?)</a>',
      dotAll: true,
    ).firstMatch(head);
    if (a != null) {
      authorId = int.parse(a.group(1)!);
      nick = htmlPlainText(parseHtmlFragment(a.group(2)!)).trim();
    }
  }
  final group =
      htmlPlainText(
        parseHtmlFragment(
          RegExp(
                r'<span class="post_user_info"[^>]*>(.*?)</span>',
                dotAll: true,
              ).firstMatch(head)?.group(1) ??
              '',
        ),
      ).trim();
  final rep = int.tryParse(
    RegExp(r'data-member-rep="\d+">(-?\d+)<').firstMatch(head)?.group(1) ?? '',
  );

  return WebPost(
    id: id,
    number: int.tryParse(dm?.group(2) ?? numFallback ?? '') ?? 0,
    time:
        htmlUnescape(
          (dm?.group(1) ?? timeFallback ?? '').replaceAll(
            RegExp(r'<[^>]*>'),
            '',
          ),
        ).trim(),
    authorId: authorId,
    nick: nick,
    group: group,
    reputation: rep,
    body: htmlToBb(parseHtmlFragment(bodyHtml)),
    avatarUrl: avatarUrl,
  );
}

/// Адрес страницы темы. [postId] ведёт на страницу с этим постом (сайт сам
/// перенаправит); без [topicId] используется `act=findpost`.
String topicUrl({int topicId = 0, int offset = 0, int? postId}) {
  if (postId != null) {
    return topicId > 0
        ? 'https://4pda.to/forum/index.php?showtopic=$topicId&view=findpost&p=$postId'
        : 'https://4pda.to/forum/index.php?act=findpost&pid=$postId';
  }
  return offset > 0
      ? 'https://4pda.to/forum/index.php?showtopic=$topicId&st=$offset'
      : 'https://4pda.to/forum/index.php?showtopic=$topicId';
}

/// Скачать и разобрать страницу темы (при переданном [session] доступны
/// закрытые для гостей разделы и куки для вложений).
///
/// Если пост по [postId] был удалён/перенесён, сайт отдаёт страницу с ссылкой
/// `zfp_proceed` (переход к ближайшему посту) — переходим по ней автоматически,
/// а при ошибке `findpost` и известном [topicId] открываем саму тему.
/// Если запрос с куками [session] не разобрался (например, кастомный скин или
/// сброшенная сессия), автоматически повторяем один раз в гостевом режиме.
Future<WebTopicPage> fetchTopicPage({
  int topicId = 0,
  int offset = 0,
  int? postId,
  WebSession? session,
}) async {
  Future<(WebPage, WebTopicPage?)> attempt(WebSession? s) async {
    var page = await fetchWebPage(
      s,
      topicUrl(topicId: topicId, offset: offset, postId: postId),
    );
    if (page.status != 200 && postId != null && topicId > 0) {
      page = await fetchWebPage(s, topicUrl(topicId: topicId, offset: offset));
    }
    if (page.status != 200) return (page, null);
    var p = WebTopicPage.parse(page.html, sourceUrl: page.finalUrl);
    if (p == null) {
      final redir = extractRedirectUrl(page.html);
      if (redir != null && redir != page.finalUrl) {
        final next = await fetchWebPage(s, redir);
        if (next.status == 200) {
          p = WebTopicPage.parse(next.html, sourceUrl: next.finalUrl);
          if (p != null) return (next, p);
        }
      }
    }
    if (p == null && postId != null && topicId > 0) {
      final fallback = await fetchWebPage(
        s,
        topicUrl(topicId: topicId, offset: offset),
      );
      if (fallback.status == 200) {
        p = WebTopicPage.parse(fallback.html, sourceUrl: fallback.finalUrl);
        if (p != null) return (fallback, p);
      }
    }
    return (page, p);
  }

  var (page, p) = await attempt(session);
  if (p == null && session != null) {
    try {
      final (guestPage, guestParsed) = await attempt(null);
      if (guestParsed != null) return guestParsed;
      if (page.status != 200 && guestPage.status == 200) page = guestPage;
    } catch (_) {}
  }
  if (p != null) return p;

  if (page.status != 200) {
    final err = extractSiteErrorMessage(page.html);
    throw WebSiteException(
      err ??
          'Сайт ответил HTTP ${page.status}${page.status == 403 ? ' (защита Cloudflare)' : ''}',
      statusCode: page.status,
      isCloudflare: page.status == 403 || isCloudflareChallenge(page.html),
    );
  }
  final err = extractSiteErrorMessage(page.html);
  throw WebSiteException(
    err ??
        'Страница пришла, но постов в ней не нашлось (тема закрыта, скрыта или нужен вход).',
    statusCode: page.status,
    isCloudflare: isCloudflareChallenge(page.html),
  );
}

/// Отправить ответ в тему через стандартную форму IPB (`act=Post&CODE=03`).
Future<void> sendTopicReply({
  required WebSession session,
  required int forumId,
  required int topicId,
  required String authKey,
  required String text,
  Duration timeout = const Duration(seconds: 20),
}) async {
  final bodyText = text.trim();
  if (bodyText.isEmpty) {
    throw const WebSiteException('Введите текст сообщения');
  }
  if (forumId <= 0 || topicId <= 0 || authKey.isEmpty) {
    throw const WebSiteException(
      'Отправка ответа недоступна (тема закрыта или нет веб-сессии сайта)',
    );
  }
  final uri = Uri.parse('https://4pda.to/forum/index.php');
  final payload =
      'act=Post&CODE=03&f=$forumId&t=$topicId'
      '&auth_key=${Uri.encodeQueryComponent(authKey)}'
      '&enableemo=yes&enablesig=yes'
      '&Post=${encodeFormCp1251(bodyText)}';
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.postUrl(uri).timeout(timeout);
    req.followRedirects = false;
    req.headers.set(
      HttpHeaders.contentTypeHeader,
      'application/x-www-form-urlencoded',
    );
    req.headers.set(HttpHeaders.acceptLanguageHeader, 'ru,en;q=0.5');
    req.headers.set(
      HttpHeaders.refererHeader,
      'https://4pda.to/forum/index.php?showtopic=$topicId',
    );
    req.headers.set(
      HttpHeaders.cookieHeader,
      'member_id=${session.memberId}; pass_hash=${session.passHash.trim()}',
    );
    req.write(payload);
    final res = await req.close().timeout(timeout);
    final raw = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      raw.addAll(chunk);
    }
    if (res.statusCode >= 300 && res.statusCode < 400) {
      return;
    }
    final html = decodeWebBody(
      raw,
      res.headers.value(HttpHeaders.contentTypeHeader),
    );
    final err = extractSiteErrorMessage(html);
    if (err != null) {
      throw WebSiteException(
        err,
        statusCode: res.statusCode,
        isCloudflare: isCloudflareChallenge(html),
      );
    }
    if (res.statusCode != 200) {
      throw WebSiteException(
        'Не удалось отправить сообщение (HTTP ${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
  } finally {
    client.close(force: true);
  }
}
