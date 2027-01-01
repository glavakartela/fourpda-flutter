import 'package:flutter/material.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';

import '../bbcode_view.dart';
import '../common.dart';
import '../downloads.dart';
import '../l10n.dart';
import '../local_store.dart';
import '../theme_engine.dart';
import '../translator.dart';
import 'profile.dart';
import 'web_views.dart';

const List<String> _popularSmileys = [
  ':)',
  ':-D',
  ';)',
  ':P',
  ':(',
  ':happy:',
  ':good:',
  ':thank_you:',
  ':friends:',
  ':4PDA:',
  ':rofl:',
  ':wallbash:',
  ':blush:',
  ':angry:',
  ':shok:',
  ':unsure:',
  ':wacko:',
  'o_O',
  'B)',
  ":'(",
  ':ph34r:',
  ':yes:',
  ':no:',
  ':ok:',
  ':congratulate:',
  ':drinks:',
  ':hemp:',
  ':heart:',
  ':yahoo:',
  ':sorry:',
  ':clapping:',
  ':victory:',
  ':rtfm:',
  ':search:',
  ':offtopic:',
  '=^.^=',
];

const List<(String, String, Color)> _bbColorChoices = [
  ('Красный', 'red', Colors.red),
  ('Синий', 'royalblue', Color(0xFF4169E1)),
  ('Зелёный', 'seagreen', Color(0xFF2E8B57)),
  ('Оранжевый', 'darkorange', Color(0xFFFF8C00)),
  ('Фиолетовый', 'purple', Colors.purple),
  ('Бирюзовый', 'teal', Colors.teal),
  ('Серый', 'gray', Colors.grey),
];

/// Чтение темы и отправка ответов: страницы по 20 постов, шапка темы,
/// предпросмотр ответа, расширенная панель BBCode, выбор официальных смайлов,
/// цитирование и обращение к автору (`[b]Ник,[/b]`).
class TopicPage extends StatefulWidget {
  const TopicPage({
    super.key,
    required this.client,
    required this.id,
    required this.title,
    this.postId,
  });
  final FourpdaClient client;
  final int id;
  final String title;

  /// Открыть страницу с этим постом (id темы может быть 0).
  final int? postId;

  @override
  State<TopicPage> createState() => _TopicPageState();
}

class _TopicPageState extends State<TopicPage> {
  final _scroll = ScrollController();
  final _replyCtrl = TextEditingController();
  final _replyFocus = FocusNode();
  int _offset = 0;
  int? _postId;
  int _topicId = 0;
  String _title = '';
  bool _sending = false;
  bool _showBbBar = false;
  bool _showSmileys = false;
  bool _showPreview = false;
  late Future<WebTopicPage> _f;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _postId = widget.postId;
    _topicId = widget.id;
    _title = widget.title;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _f = _load();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _replyCtrl.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  Future<WebTopicPage> _load() async {
    final p = await fetchTopicPage(
      topicId: _topicId,
      offset: _offset,
      postId: _postId,
      session: ClientScope.webOf(context),
    );
    // после перехода «к посту» дальше листаем по смещению
    _offset = p.offset;
    _postId = null;
    if (p.topicId > 0) _topicId = p.topicId;
    if (mounted && p.title.isNotEmpty && p.title != _title) {
      setState(() => _title = p.title);
    }
    return p;
  }

  void _goto(int page) {
    setState(() {
      _offset = (page < 1 ? 0 : page - 1) * 20;
      _postId = null;
      _f = _load();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _jump(WebTopicPage p) async {
    final c = TextEditingController(text: '${p.page}');
    final n = await showDialog<int>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text('Страница (1–${p.totalPages})'),
            content: TextField(
              controller: c,
              autofocus: true,
              keyboardType: TextInputType.number,
              onSubmitted: (v) => Navigator.of(ctx).pop(int.tryParse(v.trim())),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.of(ctx).pop(int.tryParse(c.text.trim())),
                child: const Text('Перейти'),
              ),
            ],
          ),
    );
    c.dispose();
    if (n != null && n >= 1 && n <= p.totalPages) _goto(n);
  }

  void _insertText(String snippet) {
    final cur = _replyCtrl.text;
    final sel = _replyCtrl.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : cur.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : cur.length;
    final next = cur.replaceRange(start, end, snippet);
    _replyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _replyFocus.requestFocus();
  }

  void _wrapTag(String open, String close) {
    final cur = _replyCtrl.text;
    final sel = _replyCtrl.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : cur.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : cur.length;
    final selected = start < end ? cur.substring(start, end) : '';
    final replacement = '$open$selected$close';
    final next = cur.replaceRange(start, end, replacement);
    final cursor =
        selected.isEmpty ? start + open.length : start + replacement.length;
    _replyCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _replyFocus.requestFocus();
  }

  Future<void> _insertUrlDialog() async {
    final urlCtrl = TextEditingController();
    final textCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Вставить ссылку'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: urlCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Адрес (URL)',
                    hintText: 'https://...',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: textCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Текст ссылки (необязательно)',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Вставить'),
              ),
            ],
          ),
    );
    final u = urlCtrl.text.trim();
    final label = textCtrl.text.trim();
    urlCtrl.dispose();
    textCtrl.dispose();
    if (ok == true && u.isNotEmpty) {
      if (label.isEmpty) {
        _insertText('[url]$u[/url]');
      } else {
        _insertText('[url=$u]$label[/url]');
      }
    }
  }

  Future<void> _insertSpoilerDialog() async {
    final titleCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Вставить спойлер'),
            content: TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Заголовок спойлера (необязательно)',
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(true),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Вставить'),
              ),
            ],
          ),
    );
    final title = titleCtrl.text.trim();
    titleCtrl.dispose();
    if (ok == true) {
      if (title.isEmpty) {
        _wrapTag('[spoiler]', '[/spoiler]');
      } else {
        _wrapTag('[spoiler="$title"]', '[/spoiler]');
      }
    }
  }

  void _mentionAuthor(WebPost post) {
    if (post.nick.isEmpty) return;
    _insertText('[b]${post.nick},[/b] ');
  }

  void _quotePost(WebPost post, {String? excerpt}) {
    final text =
        (excerpt != null && excerpt.trim().isNotEmpty)
            ? excerpt.trim()
            : () {
              final raw = _plainNodes(post.body).trim();
              return raw.length > 300 ? '${raw.substring(0, 300)}…' : raw;
            }();
    final safeNick = post.nick.replaceAll('"', "'");
    final safeDate = post.time.replaceAll('"', "'");
    _insertText(
      '[quote name="$safeNick" date="$safeDate" post=${post.id}]$text[/quote]\n',
    );
  }

  Future<void> _quotePartDialog(WebPost post) async {
    final fullText = _plainNodes(post.body).trim();
    final ctrl = TextEditingController(text: fullText);
    final chosen = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: Text(tr('quote_dialog_title')),
            content: SizedBox(
              width: 440,
              child: TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 4,
                maxLines: 10,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Оставьте или выделите нужную часть текста',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr('cancel')),
              ),
              FilledButton(
                onPressed: () {
                  final sel = ctrl.selection;
                  final picked =
                      (sel.isValid && sel.start >= 0 && sel.end > sel.start)
                          ? ctrl.text.substring(sel.start, sel.end).trim()
                          : ctrl.text.trim();
                  Navigator.of(ctx).pop(picked);
                },
                child: Text(tr('insert_quote')),
              ),
            ],
          ),
    );
    ctrl.dispose();
    if (chosen != null && chosen.isNotEmpty) {
      _quotePost(post, excerpt: chosen);
    }
  }

  static String _plainNodes(List<BbNode> nodes) {
    final sb = StringBuffer();
    void walk(List<BbNode> list) {
      for (final n in list) {
        switch (n) {
          case BbText(:final text):
            sb.write(text);
          case BbTag(:final name, :final children):
            if (name == 'quote') continue;
            walk(children);
        }
      }
    }

    walk(nodes);
    return sb.toString().replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<void> _sendReply(WebTopicPage p) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty) return;
    final web = ClientScope.webOf(context);
    if (web == null) {
      snack(context, 'Войдите в аккаунт, чтобы отправлять сообщения');
      return;
    }
    if (!p.canReply) {
      await copyText(
        context,
        text,
        'Текст скопирован: ответ в теме недоступен (тема закрыта или нужна веб-сессия)',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      await sendTopicReply(
        session: web,
        forumId: p.forumId,
        topicId: p.topicId > 0 ? p.topicId : _topicId,
        authKey: p.authKey,
        text: text,
      );
      if (!mounted) return;
      _replyCtrl.clear();
      _replyFocus.unfocus();
      setState(() {
        _showPreview = false;
        _showSmileys = false;
      });
      snack(context, 'Сообщение отправлено');
      _goto(p.totalPages);
    } catch (e) {
      if (mounted) {
        snack(context, formatUserError(e));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String get _webUrl =>
      topicUrl(topicId: _topicId, offset: _offset, postId: _postId);

  @override
  Widget build(BuildContext context) {
    final ext = FourpdaThemeExt.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ext.isGlass ? Colors.transparent : null,
        flexibleSpace: const GlassAppBarBackdrop(),
        title: AutoTranslatedText(
          _title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          const DownloadsActionButton(hideWhenEmpty: true),
          ListenableBuilder(
            listenable: LocalFavorites.instance,
            builder: (context, _) {
              final fav = LocalFavorites.instance.has(_topicId);
              return IconButton(
                tooltip: fav ? 'Убрать из избранного' : 'В избранное',
                icon: Icon(fav ? Icons.star : Icons.star_outline),
                onPressed:
                    _topicId <= 0
                        ? null
                        : () =>
                            LocalFavorites.instance.toggle(_topicId, _title),
              );
            },
          ),
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _f = _load()),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'web') openExternal(context, _webUrl);
              if (v == 'link') copyText(context, _webUrl, 'Ссылка скопирована');
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: 'web',
                    child: Text('Открыть в браузере'),
                  ),
                  PopupMenuItem(
                    value: 'link',
                    child: Text('Копировать ссылку'),
                  ),
                ],
          ),
        ],
      ),
      body: FutureBuilder<WebTopicPage>(
        future: _f,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorView(
              error: snap.error!,
              onRetry: () => setState(() => _f = _load()),
            );
          }
          return _content(context, snap.data!);
        },
      ),
    );
  }

  Widget _content(BuildContext context, WebTopicPage p) {
    final isLoggedIn = ClientScope.webOf(context) != null;
    return Column(
      children: [
        const ActiveDownloadsBar(),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
            itemCount: p.posts.length + (p.pinned == null ? 0 : 1),
            itemBuilder: (context, i) {
              if (p.pinned != null && i == 0) {
                return SelectionArea(
                  child: ThemedCard(
                    child: ExpansionTile(
                      title: Text(tr('pinned_header')),
                      subtitle: Text(p.pinned!.nick),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [TranslatableBbcodeView(nodes: p.pinned!.body)],
                    ),
                  ),
                );
              }
              final post = p.posts[i - (p.pinned == null ? 0 : 1)];
              return PostCard(
                post: post,
                topicId: _topicId,
                onMention: isLoggedIn ? () => _mentionAuthor(post) : null,
                onQuote: isLoggedIn ? () => _quotePost(post) : null,
                onQuoteExcerpt:
                    isLoggedIn
                        ? (text) => _quotePost(post, excerpt: text)
                        : null,
                onQuotePartDialog:
                    isLoggedIn ? () => _quotePartDialog(post) : null,
              );
            },
          ),
        ),
        if (isLoggedIn) _composer(p),
        if (p.totalPages > 1) _pager(p),
      ],
    );
  }

  Widget _composer(WebTopicPage p) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    Widget bbBtn(String label, VoidCallback onTap, {String? tooltip}) =>
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ActionChip(
            visualDensity: VisualDensity.compact,
            tooltip: tooltip,
            label: Text(label),
            onPressed: onTap,
          ),
        );

    // Поле ввода стоит НАД панелями BBCode и смайлов: при выделении текста
    // системное контекстное меню (Копировать/Вырезать/Вставить) всплывает
    // сверху над полем и никогда не перекрывает кнопки BBCode.
    final ext = FourpdaThemeExt.of(context);
    final composerBody = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showPreview)
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _replyCtrl,
            builder: (context, val, _) {
              final text = val.text.trim();
              return Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 220),
                margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.surface,
                  border: Border.all(color: cs.outlineVariant),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.visibility_outlined,
                          size: 16,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tr('preview_title'),
                          style: t.textTheme.labelMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: () => setState(() => _showPreview = false),
                          child: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                    const Divider(height: 10),
                    Flexible(
                      child: SingleChildScrollView(
                        child:
                            text.isEmpty
                                ? Text(
                                  'Введите текст сообщения, чтобы увидеть, как оно будет выглядеть на форуме.',
                                  style: t.textTheme.bodySmall?.copyWith(
                                    color: cs.outline,
                                  ),
                                )
                                : BbcodeView(text),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 6, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'BBCode-теги',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _showBbBar ? Icons.text_format : Icons.text_fields_outlined,
                  size: 20,
                  color: _showBbBar ? cs.primary : null,
                ),
                onPressed:
                    () => setState(() {
                      _showBbBar = !_showBbBar;
                      if (_showBbBar) _showSmileys = false;
                    }),
              ),
              IconButton(
                tooltip: 'Смайлы 4PDA',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _showSmileys
                      ? Icons.emoji_emotions
                      : Icons.emoji_emotions_outlined,
                  size: 20,
                  color: _showSmileys ? cs.primary : null,
                ),
                onPressed:
                    () => setState(() {
                      _showSmileys = !_showSmileys;
                      if (_showSmileys) _showBbBar = false;
                    }),
              ),
              IconButton(
                tooltip: tr('preview_title'),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _showPreview ? Icons.visibility : Icons.visibility_outlined,
                  size: 20,
                  color: _showPreview ? cs.primary : null,
                ),
                onPressed: () => setState(() => _showPreview = !_showPreview),
              ),
              Expanded(
                child: TextField(
                  controller: _replyCtrl,
                  focusNode: _replyFocus,
                  minLines: 1,
                  maxLines: 4,
                  enabled: !_sending,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: p.canReply ? tr('reply_hint') : tr('draft_hint'),
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                tooltip: tr('send'),
                onPressed: _sending ? null : () => _sendReply(p),
                icon:
                    _sending
                        ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.send, size: 18),
              ),
            ],
          ),
        ),
        if (_showBbBar)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: Row(
                children: [
                  bbBtn('B', () => _wrapTag('[b]', '[/b]'), tooltip: 'Жирный'),
                  bbBtn('I', () => _wrapTag('[i]', '[/i]'), tooltip: 'Курсив'),
                  bbBtn(
                    'U',
                    () => _wrapTag('[u]', '[/u]'),
                    tooltip: 'Подчёркнутый',
                  ),
                  bbBtn(
                    'S',
                    () => _wrapTag('[s]', '[/s]'),
                    tooltip: 'Зачёркнутый',
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PopupMenuButton<int>(
                      tooltip: 'Размер шрифта',
                      onSelected: (sz) => _wrapTag('[size=$sz]', '[/size]'),
                      itemBuilder:
                          (_) => [
                            for (var sz = 1; sz <= 7; sz++)
                              PopupMenuItem(
                                value: sz,
                                child: Text('Размер $sz'),
                              ),
                          ],
                      child: const Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('Размер ▾'),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PopupMenuButton<String>(
                      tooltip: 'Цвет текста',
                      onSelected: (c) => _wrapTag('[color=$c]', '[/color]'),
                      itemBuilder:
                          (_) => [
                            for (final (label, code, color) in _bbColorChoices)
                              PopupMenuItem(
                                value: code,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 14,
                                      height: 14,
                                      decoration: BoxDecoration(
                                        color: color,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(label),
                                  ],
                                ),
                              ),
                          ],
                      child: const Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text('Цвет ▾'),
                      ),
                    ),
                  ),
                  bbBtn('Спойлер', _insertSpoilerDialog),
                  bbBtn('Цитата', () => _wrapTag('[quote]', '[/quote]')),
                  bbBtn('Код', () => _wrapTag('[code]', '[/code]')),
                  bbBtn('Оффтоп', () => _wrapTag('[offtop]', '[/offtop]')),
                  bbBtn('Скрытый', () => _wrapTag('[hide]', '[/hide]')),
                  bbBtn('Ссылка', _insertUrlDialog),
                  bbBtn('Картинка', () => _wrapTag('[img]', '[/img]')),
                  bbBtn('YouTube', () => _wrapTag('[youtube]', '[/youtube]')),
                  bbBtn('Список', () => _wrapTag('[list]\n[*]', '\n[/list]')),
                  bbBtn(
                    '1.2.3',
                    () => _wrapTag('[list=1]\n[*]', '\n[/list]'),
                    tooltip: 'Нумерованный список',
                  ),
                  bbBtn('Центр', () => _wrapTag('[center]', '[/center]')),
                  bbBtn('Справа', () => _wrapTag('[right]', '[/right]')),
                  bbBtn('Моно', () => _wrapTag('[tt]', '[/tt]')),
                  bbBtn('sub', () => _wrapTag('[sub]', '[/sub]')),
                  bbBtn('sup', () => _wrapTag('[sup]', '[/sup]')),
                  bbBtn('Линия', () => _insertText('\n[hr]\n')),
                  bbBtn('Куратор', () => _wrapTag('[cur]', '[/cur]')),
                  bbBtn('Важно', () => _wrapTag('[ex]', '[/ex]')),
                ],
              ),
            ),
          ),
        if (_showSmileys)
          Container(
            height: 124,
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 44,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: _popularSmileys.length,
              itemBuilder: (context, i) {
                final code = _popularSmileys[i];
                final url = fourpdaSmileyUrl(code) ?? '';
                return InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _insertText(' $code '),
                  child: Tooltip(
                    message: code,
                    child: Center(
                      child: NetImage(
                        url,
                        height: 26,
                        width: 26,
                        fit: BoxFit.contain,
                        errorWidget: Text(
                          code,
                          style: t.textTheme.labelSmall,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );

    if (ext.hasCustomSurface) {
      return LiquidGlassSurface(
        margin: const EdgeInsets.fromLTRB(10, 4, 10, 4),
        borderRadius: BorderRadius.circular(
          ext.resolvedCardRadius.clamp(0, 28),
        ),
        tintColor:
            ext.dockTintColor.a > 0
                ? ext.dockTintColor
                : cs.surfaceContainerLow,
        opacity: (ext.surfaceOpacity + 0.14).clamp(0.28, 0.88),
        elevated: true,
        child: Material(type: MaterialType.transparency, child: composerBody),
      );
    }

    return Material(
      color: cs.surfaceContainerLow,
      elevation: 2,
      child: composerBody,
    );
  }

  Widget _pager(WebTopicPage p) {
    final ext = FourpdaThemeExt.of(context);
    final cs = Theme.of(context).colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'В начало',
            onPressed: p.page > 1 ? () => _goto(1) : null,
            icon: const Icon(Icons.first_page),
          ),
          IconButton(
            tooltip: 'Назад',
            onPressed: p.page > 1 ? () => _goto(p.page - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          TextButton(
            onPressed: () => _jump(p),
            child: Text('Стр. ${p.page} из ${p.totalPages}'),
          ),
          IconButton(
            tooltip: 'Вперёд',
            onPressed: p.hasNext ? () => _goto(p.page + 1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'В конец',
            onPressed: p.hasNext ? () => _goto(p.totalPages) : null,
            icon: const Icon(Icons.last_page),
          ),
        ],
      ),
    );
    if (ext.hasCustomSurface) {
      return SafeArea(
        top: false,
        child: LiquidGlassSurface(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          borderRadius: BorderRadius.circular(
            ext.geometry.dockRadius ??
                (ext.isGlass ? 999 : ext.resolvedCardRadius),
          ),
          tintColor:
              ext.dockTintColor.a > 0 ? ext.dockTintColor : cs.surfaceContainer,
          opacity: (ext.surfaceOpacity + 0.12).clamp(0.26, 0.88),
          elevated: true,
          child: Material(type: MaterialType.transparency, child: row),
        ),
      );
    }
    return SafeArea(top: false, child: Material(elevation: 2, child: row));
  }
}

/// Один пост: автор, группа, репутация (+/-), время, номер, тело с поддержкой
/// частичного цитирования выделением и быстрыми действиями.
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    required this.topicId,
    this.onMention,
    this.onQuote,
    this.onQuoteExcerpt,
    this.onQuotePartDialog,
  });
  final WebPost post;
  final int topicId;
  final VoidCallback? onMention;
  final VoidCallback? onQuote;
  final void Function(String excerpt)? onQuoteExcerpt;
  final VoidCallback? onQuotePartDialog;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  String _selectedText = '';

  @override
  Widget build(BuildContext context) {
    final post = widget.post;
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final web = ClientScope.webOf(context);
    final canVoteRep =
        web != null && post.authorId > 0 && web.memberId != post.authorId;
    final meta = [
      if (post.group.isNotEmpty) post.group,
      if (post.reputation != null) 'реп. ${post.reputation}',
      post.time,
    ].where((e) => e.isNotEmpty).join(' · ');

    void openProfile() {
      if (post.authorId <= 0) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileViewPage(memberId: post.authorId),
        ),
      );
    }

    Future<void> voteRep(bool positive) async {
      await showReputationVoteDialog(
        context,
        memberId: post.authorId,
        nick: post.nick,
        positive: positive,
        postId: post.id,
      );
    }

    final ext = FourpdaThemeExt.of(context);
    final vPad =
        ext.geometry.cardPaddingV ?? (8.0 * ext.postDensity).clamp(5.0, 14.0);
    final hPad = ext.geometry.cardPaddingH ?? 12.0;
    final cardInner = Padding(
      padding: EdgeInsets.fromLTRB(
        hPad,
        vPad,
        (hPad - 8).clamp(4.0, 16.0),
        vPad,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (post.authorId > 0) ...[
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: openProfile,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: ProfileAvatar(
                      memberId: post.authorId,
                      fallbackUrl: post.avatarUrl,
                      nick: post.nick,
                      radius: 16,
                      fetchProfile: post.avatarUrl.isEmpty,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: InkWell(
                  onTap: post.authorId > 0 ? openProfile : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.nick.isEmpty ? 'Гость' : post.nick,
                        style: t.textTheme.titleSmall,
                      ),
                      Text(
                        meta,
                        style: t.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text('#${post.number}', style: t.textTheme.labelMedium),
              PopupMenuButton<String>(
                tooltip: 'Действия',
                onSelected: (v) {
                  final url = topicUrl(
                    topicId: widget.topicId,
                    postId: post.id,
                  );
                  if (v == 'mention' && widget.onMention != null) {
                    widget.onMention!();
                  }
                  if (v == 'quote' && widget.onQuote != null) {
                    widget.onQuote!();
                  }
                  if (v == 'quote_part' && widget.onQuotePartDialog != null) {
                    widget.onQuotePartDialog!();
                  }
                  if (v == 'rep_up' && canVoteRep) voteRep(true);
                  if (v == 'rep_down' && canVoteRep) voteRep(false);
                  if (v == 'link') {
                    copyText(context, url, 'Ссылка на пост скопирована');
                  }
                  if (v == 'web') openExternal(context, url);
                  if (v == 'user' && post.authorId > 0) openProfile();
                  if (v == 'rep' && post.authorId > 0) {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder:
                            (_) => ReputationPage(
                              memberId: post.authorId,
                              nick: post.nick,
                            ),
                      ),
                    );
                  }
                },
                itemBuilder:
                    (_) => [
                      if (widget.onMention != null && post.nick.isNotEmpty)
                        const PopupMenuItem(
                          value: 'mention',
                          child: Text('Обратиться по нику'),
                        ),
                      if (widget.onQuote != null)
                        const PopupMenuItem(
                          value: 'quote',
                          child: Text('Цитировать пост'),
                        ),
                      if (widget.onQuotePartDialog != null)
                        PopupMenuItem(
                          value: 'quote_part',
                          child: Text(tr('quote_part')),
                        ),
                      if (canVoteRep) ...[
                        PopupMenuItem(
                          value: 'rep_up',
                          child: Text('+ ${tr('rep_up')}'),
                        ),
                        PopupMenuItem(
                          value: 'rep_down',
                          child: Text('- ${tr('rep_down')}'),
                        ),
                      ],
                      const PopupMenuItem(
                        value: 'link',
                        child: Text('Копировать ссылку на пост'),
                      ),
                      if (post.authorId > 0)
                        const PopupMenuItem(
                          value: 'user',
                          child: Text('Профиль автора'),
                        ),
                      if (post.authorId > 0)
                        const PopupMenuItem(
                          value: 'rep',
                          child: Text('История репутации'),
                        ),
                      const PopupMenuItem(
                        value: 'web',
                        child: Text('Открыть пост в браузере'),
                      ),
                    ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SelectionArea(
              onSelectionChanged: (sel) {
                _selectedText = sel?.plainText.trim() ?? '';
              },
              contextMenuBuilder: (ctx, selectableRegionState) {
                final items = [
                  ...selectableRegionState.contextMenuButtonItems,
                  if (widget.onQuoteExcerpt != null && _selectedText.isNotEmpty)
                    ContextMenuButtonItem(
                      label: tr('quote'),
                      onPressed: () {
                        final picked = _selectedText;
                        ContextMenuController.removeAny();
                        widget.onQuoteExcerpt!(picked);
                      },
                    ),
                ];
                return AdaptiveTextSelectionToolbar.buttonItems(
                  anchors: selectableRegionState.contextMenuAnchors,
                  buttonItems: items,
                );
              },
              child: TranslatableBbcodeView(nodes: post.body),
            ),
          ),
          if (widget.onMention != null ||
              widget.onQuote != null ||
              canVoteRep) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (canVoteRep) ...[
                  IconButton(
                    tooltip: tr('rep_up'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.thumb_up_outlined,
                      size: 16,
                      color: Colors.green,
                    ),
                    onPressed: () => voteRep(true),
                  ),
                  IconButton(
                    tooltip: tr('rep_down'),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.thumb_down_outlined,
                      size: 16,
                      color: cs.error,
                    ),
                    onPressed: () => voteRep(false),
                  ),
                ],
                const Spacer(),
                if (widget.onMention != null && post.nick.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: widget.onMention,
                    icon: const Icon(Icons.alternate_email, size: 16),
                    label: Text(tr('nick')),
                  ),
                if (widget.onQuote != null)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: widget.onQuote,
                    onLongPress: widget.onQuotePartDialog,
                    icon: const Icon(Icons.format_quote, size: 16),
                    label: Text(tr('quote')),
                  ),
                const SizedBox(width: 4),
              ],
            ),
          ],
        ],
      ),
    );

    final cardMargin = EdgeInsets.symmetric(
      horizontal: ext.geometry.cardMarginH ?? 0,
      vertical: ext.geometry.cardMarginV ?? (4.0 * ext.postDensity).clamp(3, 7),
    );
    if (ext.hasCustomSurface) {
      return LiquidGlassSurface(
        margin: cardMargin,
        enableBlur: false,
        child: Material(type: MaterialType.transparency, child: cardInner),
      );
    }

    return Card(margin: cardMargin, child: cardInner);
  }
}
