/// Разбор BBCode форума 4PDA в дерево (чистый Dart, без Flutter).
///
/// Парсер терпимый: незакрытые теги закрываются в конце, лишние закрывающие
/// игнорируются как текст, неизвестные теги остаются обычным текстом.
/// Внутри `code`, `codebox`, `php`, `html`, `sql` разбор отключён.
/// В обычном тексте подставляются HTML-сущности (`&nbsp;`, `&#128514;` и т. п.).
library;

import 'topic_web.dart' show htmlUnescape;

/// Узел дерева: либо текст, либо тег с аргументом и детьми.
sealed class BbNode {
  const BbNode();
}

final class BbText extends BbNode {
  const BbText(this.text);
  final String text;
  @override
  String toString() => 'T($text)';
}

final class BbTag extends BbNode {
  BbTag(this.name, this.arg, this.children);

  /// Имя в нижнем регистре.
  final String name;

  /// Аргумент после `=` (`[color=red]` -> `red`), без внешних кавычек.
  final String? arg;
  final List<BbNode> children;

  /// Простой текст внутри (без тегов), для подписей и ссылок без аргумента.
  String get plainText {
    final sb = StringBuffer();
    void walk(List<BbNode> l) {
      for (final n in l) {
        switch (n) {
          case BbText(:final text):
            sb.write(text);
          case BbTag(:final children):
            walk(children);
        }
      }
    }

    walk(children);
    return sb.toString();
  }

  @override
  String toString() =>
      '[$name${arg == null ? '' : '=$arg'}](${children.join(',')})';
}

/// Теги, которые парсер понимает как теги. Остальное остаётся текстом.
const Set<String> knownBbTags = {
  'b',
  'strong',
  'i',
  'em',
  'u',
  'ins',
  's',
  'strike',
  'del',
  'sub',
  'sup',
  'tt',
  'mono',
  'kbd',
  'mark',
  'abbr',
  'acronym',
  'ac',
  'marquee',
  'float',
  'color',
  'size',
  'font',
  'background',
  'left',
  'center',
  'right',
  'justify',
  'url',
  'email',
  'img',
  'youtube',
  'video',
  'rutube',
  'vk',
  'vimeo',
  'coub',
  'media',
  'audio',
  'list',
  'numlist',
  'ul',
  'ol',
  'li',
  '*',
  'quote',
  'spoiler',
  'sp',
  'hide',
  'cut',
  'more',
  'offtop',
  'smiley',
  'code',
  'codebox',
  'php',
  'html',
  'sql',
  'attachment',
  'gallery',
  'table',
  'thead',
  'tbody',
  'tfoot',
  'tr',
  'td',
  'th',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'p',
  'hr',
  'br',
  'anchor',
  'mergetime',
  'snapback',
  'mod',
  'ex',
  'cur',
  'note',
  'warning',
  'info',
  'tip',
  'indent',
  'user',
  'member',
  'topic',
  'post',
  'forum',
  'news',
  'devdb',
};

/// Теги без закрывающей пары.
const Set<String> _selfClosing = {'hr', 'br', '*'};

/// Теги-списки, внутри которых `[*]` закрывает предыдущий пункт.
const Set<String> _listContainers = {'list', 'numlist', 'ul', 'ol'};

/// Внутри этих тегов разметка не разбирается.
const Set<String> _rawTags = {'code', 'codebox', 'php', 'html', 'sql'};

class _Open {
  _Open(this.name, this.arg, this.raw) : children = [];
  final String name;
  final String? arg;
  final String raw;
  final List<BbNode> children;
}

/// Находит закрывающую `]` для тега, начавшегося в [openBracket],
/// игнорируя `]` внутри двойных или одинарных кавычек (например,
/// `[spoiler="Android 14 [PixelOS]"]`).
int _findClosingBracket(String src, int openBracket) {
  String? quote;
  for (var j = openBracket + 1; j < src.length; j++) {
    final ch = src.codeUnitAt(j);
    if (quote != null) {
      if (ch == quote.codeUnitAt(0)) quote = null;
      continue;
    }
    if (ch == 0x22 || ch == 0x27) {
      quote = String.fromCharCode(ch);
    } else if (ch == 0x5D) {
      return j;
    } else if (ch == 0x0A) {
      return src.indexOf(']', openBracket + 1);
    }
  }
  return src.indexOf(']', openBracket + 1);
}

String? _stripQuotes(String? a) {
  if (a == null) return null;
  var s = a.trim();
  if (s.length >= 2 &&
      ((s.startsWith('"') && s.endsWith('"')) ||
          (s.startsWith("'") && s.endsWith("'")))) {
    s = s.substring(1, s.length - 1);
  }
  return s;
}

/// Разобрать [src] в список узлов верхнего уровня.
List<BbNode> parseBbcode(String src) {
  final root = _Open('', null, '');
  final stack = <_Open>[root];

  void addText(String t, {bool raw = false}) {
    if (t.isEmpty) return;
    final val = raw ? t : htmlUnescape(t);
    final kids = stack.last.children;
    if (kids.isNotEmpty && kids.last is BbText) {
      kids[kids.length - 1] = BbText((kids.last as BbText).text + val);
    } else {
      kids.add(BbText(val));
    }
  }

  void closeTop() {
    final o = stack.removeLast();
    stack.last.children.add(BbTag(o.name, o.arg, o.children));
  }

  final lowerSrc = src.toLowerCase();
  var i = 0;
  final n = src.length;
  while (i < n) {
    final lb = src.indexOf('[', i);
    final inRaw = _rawTags.contains(stack.last.name);
    if (lb < 0) {
      addText(src.substring(i), raw: inRaw);
      break;
    }
    if (lb > i) addText(src.substring(i, lb), raw: inRaw);
    final rb = inRaw ? src.indexOf(']', lb + 1) : _findClosingBracket(src, lb);
    if (rb < 0) {
      addText(src.substring(lb), raw: inRaw);
      break;
    }
    final inner = src.substring(lb + 1, rb);
    final raw = src.substring(lb, rb + 1);

    // Внутри «сырого» тега ищем только его закрытие.
    final top = stack.last;
    if (_rawTags.contains(top.name)) {
      if (inner.trim().toLowerCase() == '/${top.name}') {
        closeTop();
      } else {
        addText('[', raw: true);
        i = lb + 1;
        continue;
      }
      i = rb + 1;
      continue;
    }

    if (inner.startsWith('/')) {
      final name = inner.substring(1).trim().toLowerCase();
      var idx = -1;
      for (var k = stack.length - 1; k > 0; k--) {
        if (stack[k].name == name) {
          idx = k;
          break;
        }
      }
      if (idx < 0) {
        // Лишний [/attachment] или [/*] не печатаем как мусор.
        if (name != 'attachment' && name != '*') addText(raw);
      } else {
        while (stack.length > idx + 1) {
          closeTop();
        }
        closeTop();
      }
      i = rb + 1;
      continue;
    }

    // Открывающий тег: имя (буквы/цифры/*/_/-) до '=' или пробела.
    final m = RegExp(
      r'^([a-zA-Z0-9*_-]+)(?:[=\s](.*))?$',
      dotAll: true,
    ).firstMatch(inner);
    final name = m?.group(1)?.toLowerCase();
    if (m == null || name == null || !knownBbTags.contains(name)) {
      addText('[');
      i = lb + 1;
      continue;
    }
    var arg = m.group(2);
    if (arg != null) {
      if (inner.substring(name.length).startsWith('=')) {
        arg = htmlUnescape(_stripQuotes(arg)!);
      } else {
        arg = htmlUnescape(arg.trim());
      }
    }

    if (name == '*') {
      // новый пункт закрывает предыдущий, если тот ещё открыт в этом списке
      var k = stack.length - 1;
      while (k > 0 &&
          stack[k].name != '*' &&
          !_listContainers.contains(stack[k].name)) {
        k--;
      }
      if (k > 0 && stack[k].name == '*') {
        while (stack.length > k) {
          closeTop();
        }
      }
      stack.add(_Open(name, null, raw));
    } else if (_selfClosing.contains(name)) {
      stack.last.children.add(BbTag(name, arg, []));
    } else if (name == 'attachment' &&
        (arg != null || lowerSrc.indexOf('[/attachment]', rb + 1) < 0)) {
      // На 4PDA `[attachment="1:dummy"]` и `[attachment=123:file]` не имеют
      // закрывающего тега; без самозакрытия они съедают остаток текста!
      stack.last.children.add(BbTag(name, arg, []));
    } else {
      stack.add(_Open(name, arg, raw));
    }
    i = rb + 1;
  }

  while (stack.length > 1) {
    closeTop();
  }
  return root.children;
}

/// Разбор цвета BBCode: `#RRGGBB`, `#RGB`, `rgb(r,g,b)`, `rgba(...)`, CSS имя.
/// Возвращает ARGB или null.
int? parseBbColor(String? s) {
  if (s == null) return null;
  final v = s.trim().toLowerCase();
  if (v.isEmpty) return null;
  if (v.startsWith('#')) {
    var h = v.substring(1);
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    if (h.length != 6) return null;
    final x = int.tryParse(h, radix: 16);
    return x == null ? null : 0xFF000000 | x;
  }
  final rgb = RegExp(
    r'^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*[\d.]+)?\s*\)$',
  ).firstMatch(v);
  if (rgb != null) {
    final r = int.parse(rgb.group(1)!).clamp(0, 255);
    final g = int.parse(rgb.group(2)!).clamp(0, 255);
    final b = int.parse(rgb.group(3)!).clamp(0, 255);
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }
  final bare = int.tryParse(v, radix: 16);
  if (bare != null && v.length == 6) return 0xFF000000 | bare;
  return _cssColors[v];
}

const Map<String, int> _cssColors = {
  'black': 0xFF000000,
  'white': 0xFFFFFFFF,
  'red': 0xFFFF0000,
  'green': 0xFF008000,
  'blue': 0xFF0000FF,
  'yellow': 0xFFFFFF00,
  'orange': 0xFFFFA500,
  'purple': 0xFF800080,
  'gray': 0xFF808080,
  'grey': 0xFF808080,
  'silver': 0xFFC0C0C0,
  'maroon': 0xFF800000,
  'navy': 0xFF000080,
  'teal': 0xFF008080,
  'olive': 0xFF808000,
  'lime': 0xFF00FF00,
  'aqua': 0xFF00FFFF,
  'cyan': 0xFF00FFFF,
  'fuchsia': 0xFFFF00FF,
  'magenta': 0xFFFF00FF,
  'pink': 0xFFFFC0CB,
  'brown': 0xFFA52A2A,
  'gold': 0xFFFFD700,
  'indigo': 0xFF4B0082,
  'violet': 0xFFEE82EE,
  'crimson': 0xFFDC143C,
  'darkred': 0xFF8B0000,
  'darkgreen': 0xFF006400,
  'darkblue': 0xFF00008B,
  'skyblue': 0xFF87CEEB,
  'royalblue': 0xFF4169E1,
  'limegreen': 0xFF32CD32,
  'coral': 0xFFFF7F50,
  'tomato': 0xFFFF6347,
  'orangered': 0xFFFF4500,
  'darkviolet': 0xFF9400D3,
  'steelblue': 0xFF4682B4,
  'firebrick': 0xFFB22222,
  'darkcyan': 0xFF008B8B,
  'dodgerblue': 0xFF1E90FF,
  'mediumblue': 0xFF0000CD,
  'sienna': 0xFFA0522D,
  'chocolate': 0xFFD2691E,
  'seagreen': 0xFF2E8B57,
  'slategray': 0xFF708090,
  'darkorange': 0xFFFF8C00,
  'deeppink': 0xFFFF1493,
  'mediumseagreen': 0xFF3CB371,
  'forestgreen': 0xFF228B22,
  'deepskyblue': 0xFF00BFFF,
  'slateblue': 0xFF6A5ACD,
  'goldenrod': 0xFFDAA520,
  'plum': 0xFFDDA0DD,
  'orchid': 0xFFDA70D6,
  'turquoise': 0xFF40E0D0,
  'khaki': 0xFFF0E68C,
  'salmon': 0xFFFA8072,
  'peru': 0xFFCD853F,
  'tan': 0xFFD2B48C,
  'dimgray': 0xFF696969,
  'dimgrey': 0xFF696969,
  'darkgray': 0xFFA9A9A9,
  'darkgrey': 0xFFA9A9A9,
  'lightgray': 0xFFD3D3D3,
  'lightgrey': 0xFFD3D3D3,
  'lightslategray': 0xFF778899,
  'midnightblue': 0xFF191970,
  'blueviolet': 0xFF8A2BE2,
  'mediumvioletred': 0xFFC71585,
  'hotpink': 0xFFFF69B4,
  'springgreen': 0xFF00FF7F,
  'yellowgreen': 0xFF9ACD32,
  'cadetblue': 0xFF5F9EA0,
  'cornflowerblue': 0xFF6495ED,
  'darkmagenta': 0xFF8B008B,
  'darkgoldenrod': 0xFFB8860B,
  'darkolivegreen': 0xFF556B2F,
  'darkslategray': 0xFF2F4F4F,
  'rebeccapurple': 0xFF663399,
};

/// Размер BBCode `[size=N]`: понимает шкалу 4PDA `1..7`, а также `px`, `pt`
/// и проценты (`120%`).
double bbSizeScale(String? arg) {
  final raw = (arg ?? '').trim().toLowerCase();
  if (raw.isEmpty) return 1.0;
  final n = int.tryParse(raw);
  if (n != null) {
    const scale = {1: 0.7, 2: 0.85, 3: 1.0, 4: 1.2, 5: 1.5, 6: 1.9, 7: 2.4};
    return scale[n.clamp(1, 7)] ?? 1.0;
  }
  final m = RegExp(r'^([\d.]+)\s*(px|pt|%)$').firstMatch(raw);
  if (m != null) {
    final v = double.tryParse(m.group(1)!) ?? 14;
    final u = m.group(2)!;
    if (u == '%') return (v / 100.0).clamp(0.6, 2.4);
    if (u == 'pt') return (v / 11.0).clamp(0.6, 2.4);
    return (v / 14.0).clamp(0.6, 2.4);
  }
  return 1.0;
}

/// Заголовок цитаты: `[quote name="Ник" date="..." post=123]` на 4PDA
/// приходит как `[quote name="..." date="..." post=...]` либо `[quote=Ник]`.
class QuoteMeta {
  const QuoteMeta({this.author, this.date, this.postId});
  final String? author, date;
  final int? postId;
}

QuoteMeta parseQuoteMeta(BbTag t) {
  final a = t.arg;
  if (a == null) return const QuoteMeta();
  final rawTag = a;
  final mName =
      RegExp(r'''name="([^"]*)"''').firstMatch(rawTag) ??
      RegExp(r"""name='([^']*)'""").firstMatch(rawTag) ??
      RegExp(r'name=([^\s\]]+)').firstMatch(rawTag);
  final mDate =
      RegExp(r'''date="([^"]*)"''').firstMatch(rawTag) ??
      RegExp(r"""date='([^']*)'""").firstMatch(rawTag) ??
      RegExp(r'date=([^\s\]]+)').firstMatch(rawTag);
  final mPost = RegExp(r'''post=["']?(\d+)["']?''').firstMatch(rawTag);
  if (mName != null || mDate != null || mPost != null) {
    return QuoteMeta(
      author: mName?.group(1),
      date: mDate?.group(1),
      postId: mPost == null ? null : int.tryParse(mPost.group(1)!),
    );
  }
  return QuoteMeta(author: _stripQuotes(a));
}
