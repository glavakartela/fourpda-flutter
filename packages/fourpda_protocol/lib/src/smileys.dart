import 'bbcode.dart';

/// Официальный базовый путь смайлов 4PDA (из `jsEmoticons` форума).
const String fourpdaSmileyBaseUrl = 'https://4pda.to/s/as6yuPiz0p3HexBT/';

/// Полная таблица официальных смайлов 4PDA (`код -> имя GIF-файла`).
const Map<String, String> fourpdaSmileys = {
  ':happy:': 'happy.gif',
  ';)': 'wink.gif',
  ':P': 'tongue.gif',
  ':-D': 'biggrin.gif',
  ':lol:': 'laugh.gif',
  ':rolleyes:': 'rolleyes.gif',
  ':)': 'smile_good.gif',
  ':beee:': 'beee.gif',
  ':rofl:': 'rofl.gif',
  ':sveta:': 'sveta.gif',
  ':thank_you:': 'thank_you.gif',
  '}-)': 'devil.gif',
  ':girl_cray:': 'girl_cray.gif',
  ':D': 'biggrin.gif',
  'o.O': 'blink.gif',
  ':blush:': 'blush.gif',
  ':yes2:': 'yes.gif',
  ':mellow:': 'mellow.gif',
  ':huh:': 'huh.gif',
  ':o': 'ohmy.gif',
  'B)': 'cool.gif',
  '-_-': 'sleep.gif',
  '<_<': 'dry.gif',
  ':wub:': 'wub.gif',
  ':angry:': 'angry.gif',
  ':(': 'sad.gif',
  ':unsure:': 'unsure.gif',
  ':wacko:': 'wacko.gif',
  ':blink:': 'blink.gif',
  ':ph34r:': 'ph34r.gif',
  ':banned:': 'banned.gif',
  ':antifeminism:': 'antifeminism.gif',
  ':beta:': 'beta.gif',
  ':boy_girl:': 'boy_girl.gif',
  ':butcher:': 'butcher.gif',
  ':bubble:': 'bubble.gif',
  ':censored:': 'censored.gif',
  ':clap:': 'clap.gif',
  ':close_tema:': 'close_tema.gif',
  ':clapping:': 'clapping.gif',
  ':coldly:': 'coldly.gif',
  ':comando:': 'comando.gif',
  ':congratulate:': 'congratulate.gif',
  ':dance:': 'dance.gif',
  ':daisy:': 'daisy.gif',
  ':dancer:': 'dancer.gif',
  ':derisive:': 'derisive.gif',
  ':dinamo:': 'dinamo.gif',
  ':dirol:': 'dirol.gif',
  ':diver:': 'diver.gif',
  ':drag:': 'drag.gif',
  ':download:': 'download.gif',
  ':drinks:': 'drinks.gif',
  ':first_move:': 'first_move.gif',
  ':feminist:': 'feminist.gif',
  ':flood:': 'flood.gif',
  ':fool:': 'fool.gif',
  ':friends:': 'friends.gif',
  ':foto:': 'foto.gif',
  ':girl_blum:': 'girl_blum.gif',
  ':girl_crazy:': 'girl_crazy.gif',
  ':girl_curtsey:': 'girl_curtsey.gif',
  ':girl_dance:': 'girl_dance.gif',
  ':girl_flirt:': 'girl_flirt.gif',
  ':girl_hospital:': 'girl_hospital.gif',
  ':girl_hysterics:': 'girl_hysterics.gif',
  ':girl_in_love:': 'girl_in_love.gif',
  ':girl_kiss:': 'girl_kiss.gif',
  ':girl_pinkglassesf:': 'girl_pinkglassesf.gif',
  ':girl_parting:': 'girl_parting.gif',
  ':girl_prepare_fish:': 'girl_prepare_fish.gif',
  ':good:': 'good.gif',
  ':girl_spruce_up:': 'girl_spruce_up.gif',
  ':girl_tear:': 'girl_tear.gif',
  ':girl_tender:': 'girl_tender.gif',
  ':girl_teddy:': 'girl_teddy.gif',
  ':girl_to_babruysk:': 'girl_to_babruysk.gif',
  ':girl_to_take_umbrage:': 'girl_to_take_umbrage.gif',
  ':girl_triniti:': 'girl_triniti.gif',
  ':girl_tongue:': 'girl_tongue.gif',
  ':girl_wacko:': 'girl_wacko.gif',
  ':girl_werewolf:': 'girl_werewolf.gif',
  ':girl_witch:': 'girl_witch.gif',
  ':grabli:': 'grabli.gif',
  ':good_luck:': 'good_luck.gif',
  ':guess:': 'guess.gif',
  ':hang:': 'hang.gif',
  ':heart:': 'heart.gif',
  ':help:': 'help.gif',
  ':helpsmilie:': 'helpsmilie.gif',
  ':hemp:': 'hemp.gif',
  ':heppy_dancing:': 'heppy_dancing.gif',
  ':hysterics:': 'hysterics.gif',
  ':indeec:': 'indeec.gif',
  ':i-m_so_happy:': 'i-m_so_happy.gif',
  ':kindness:': 'kindness.gif',
  ':king:': 'king.gif',
  ':laugh_wild:': 'laugh_wild.gif',
  ':4PDA:': 'love_4PDA.gif',
  ':nea:': 'nea.gif',
  ':moil:': 'moil.gif',
  ':no:': 'no.gif',
  ':nono:': 'nono.gif',
  ':offtopic:': 'offtopic.gif',
  ':ok:': 'ok.gif',
  ':papuas:': 'papuas.gif',
  ':party:': 'party.gif',
  ':pioneer_smoke:': 'pioneer_smoke.gif',
  ':pipiska:': 'pipiska.gif',
  ':protest:': 'protest.gif',
  ':popcorm:': 'popcorm.gif',
  ':rabbi:': 'rabbi.gif',
  ':resent:': 'resent.gif',
  ':roll:': 'roll.gif',
  ':rtfm:': 'rtfm.gif',
  ':russian_garmoshka:': 'russian_garmoshka.gif',
  ':russian:': 'russian.gif',
  ':russian_ru:': 'russian_ru.gif',
  ':scratch_one-s_head:': 'scratch_one-s_head.gif',
  ':scare:': 'scare.gif',
  ':search:': 'search.gif',
  ':secret:': 'secret.gif',
  ':skull:': 'skull.gif',
  ':shok:': 'shok.gif',
  ':sorry:': 'sorry.gif',
  ':smoke:': 'smoke.gif',
  ':spiteful:': 'spiteful.gif',
  ':stop_flood:': 'stop_flood.gif',
  ':suicide:': 'suicide.gif',
  ':stop_holywar:': 'stop_holywar.gif',
  ':superman:': 'superman.gif',
  ':superstition:': 'superstition.gif',
  ':tablet_za:': 'tablet_protiv.gif',
  ':tablet_protiv:': 'tablet_za.gif',
  ':this:': 'this.gif',
  ':tomato:': 'tomato.gif',
  ':to_clue:': 'to_clue.gif',
  ':tommy:': 'tommy.gif',
  ':tongue3:': 'tongue3.gif',
  ':umnik:': 'umnik.gif',
  ':victory:': 'victory.gif',
  ':vinsent:': 'vinsent.gif',
  ':wallbash:': 'wallbash.gif',
  ':whistle:': 'whistle.gif',
  ':wink_kind:': 'wink_kind.gif',
  ':yahoo:': 'yahoo.gif',
  ':yes:': 'yes.gif',
  ':[': 'confusion.gif',
  ']-:{': 'girl_devil.gif',
  ':*': 'kiss.gif',
  "@}-'-,-": 'give_rose.gif',
  ":'(": 'cry.gif',
  ':-{': 'mad.gif',
  '=^.^=': 'kitten.gif',
  '(-=': 'girl_hide.gif',
  '(-;': 'girl_wink.gif',
  ')-:{': 'girl_angry.gif',
  '*-:': 'girl_chmok.gif',
  ')-:': 'girl_sad.gif',
  ':girl_mad:': 'girl_mad.gif',
  '(-:': 'girl_smile.gif',
  ':acute:': 'acute.gif',
  ':aggressive:': 'aggressive.gif',
  ':air_kiss:': 'air_kiss.gif',
  'o_O': 'blink.gif',
  ':-[': 'confusion.gif',
  ":'-(": 'cry.gif',
  ':lol_girl:': 'girl_haha.gif',
  ")-':": 'girl_cray.gif',
  '(;': 'girl_wink.gif',
  ':-*': 'kiss.gif',
  ':laugh:': 'laugh.gif',
  ':ohmy:': 'ohmy.gif',
  ':-(': 'sad.gif',
  '8-)': 'rolleyes.gif',
  ':-)': 'smile.gif',
  ':smile:': 'smile.gif',
  ':-P': 'tongue.gif',
  ';-)': 'wink.gif',
};

/// URL официального GIF-смайла 4PDA по его текстовому коду (или null).
String? fourpdaSmileyUrl(String code) {
  final file = fourpdaSmileys[code];
  return file == null ? null : '$fourpdaSmileyBaseUrl$file';
}

final RegExp _smileyRegex = _buildSmileyRegex();

RegExp _buildSmileyRegex() {
  final keys =
      fourpdaSmileys.keys.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
  final parts = <String>[];
  for (final k in keys) {
    final esc = RegExp.escape(k);
    if (k.startsWith(':') && k.endsWith(':') && k.length > 2) {
      parts.add(esc);
    } else {
      // Пунктуационные смайлы (`:)`, `:-D`, `B)`, `o_O`) срабатывают только на
      // границах пробелов/переводов строк/знаков препинания в конце фразы, чтобы
      // не ломать URL, время `12:30` и пути `C:\`.
      parts.add('(?<=^|[\\s(\\[])($esc)(?=\$|\\s|[.,!?;:\\)\\]])');
    }
  }
  return RegExp(parts.join('|'));
}

/// Разбивает обычный текст на узлы [BbText] и встроенные смайлы
/// `BbTag('smiley', code, [BbText(gifUrl)])`.
List<BbNode> splitSmileys(String text) {
  if (text.isEmpty) return const [];
  // Быстрый выход, если в строке нет ни одного символа, с которого начинаются смайлы.
  if (!text.contains(':') &&
      !text.contains(';') &&
      !text.contains('(') &&
      !text.contains(')') &&
      !text.contains('B') &&
      !text.contains('o') &&
      !text.contains('-') &&
      !text.contains('<') &&
      !text.contains('}') &&
      !text.contains(']') &&
      !text.contains('@') &&
      !text.contains('=') &&
      !text.contains('*') &&
      !text.contains('8')) {
    return [BbText(text)];
  }
  final out = <BbNode>[];
  var cursor = 0;
  for (final m in _smileyRegex.allMatches(text)) {
    final code = m.group(0)!;
    final url = fourpdaSmileyUrl(code);
    if (url == null) continue;
    if (m.start > cursor) {
      out.add(BbText(text.substring(cursor, m.start)));
    }
    out.add(BbTag('smiley', code, [BbText(url)]));
    cursor = m.end;
  }
  if (out.isEmpty) return [BbText(text)];
  if (cursor < text.length) {
    out.add(BbText(text.substring(cursor)));
  }
  return out;
}
