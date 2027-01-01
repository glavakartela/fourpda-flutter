// Smoke and widget tests.
//
// Run with an empty config so tests never touch a real saved login:
//   XDG_CONFIG_HOME=$(mktemp -d) flutter test

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fourpda_protocol/fourpda_protocol.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'package:fourpda_app/bbcode_view.dart';
import 'package:fourpda_app/downloads.dart';
import 'package:fourpda_app/l10n.dart';
import 'package:fourpda_app/liquid_thumb.dart';
import 'package:fourpda_app/main.dart';
import 'package:fourpda_app/pages/customization.dart';
import 'package:fourpda_app/pages/news.dart';
import 'package:fourpda_app/pages/profile.dart';
import 'package:fourpda_app/pages/themes.dart';
import 'package:fourpda_app/theme_engine.dart';

class _FakeTransport implements Transport {
  final _in = StreamController<Uint8List>();
  final void Function(List<Object> msg, void Function(List<Object>) reply)
  onRequest;

  _FakeTransport(this.onRequest);

  @override
  Stream<Uint8List> get input => _in.stream;

  @override
  void send(List<int> bytes) {
    final frames = InboundParser(persistentInflate: false).feed(bytes);
    for (final f in frames) {
      if (f.opcode == opText) {
        final msg = decodeU(f.payload);
        onRequest(msg, (reply) {
          if (!_in.isClosed) {
            _in.add(buildFrame(encodeU(reply), compress: false));
          }
        });
      }
    }
  }

  @override
  Future<void> close() async {
    await _in.close();
  }
}

void main() {
  testWidgets(
    'без сохранённого входа открывается экран входа и гостевой вход',
    (tester) async {
      await tester.pumpWidget(const FourpdaApp());

      // initial auto-login spinner
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // config file read runs outside fake-async; wait in real time
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();

      expect(find.byType(ConnectScreen), findsOneWidget);
      expect(find.text(tr('continue_guest')), findsOneWidget);
      expect(find.byType(HomeShell), findsNothing);
    },
  );

  testWidgets('экран новости отображает ветвистое дерево комментариев', (
    tester,
  ) async {
    final transport = _FakeTransport((msg, reply) {
      final id = (msg[0] as int) & 0x0FFFFFFF;
      final cmd = msg[1] as String;
      if (cmd == 'sa') {
        reply([
          id,
          0,
          464887,
          1798228800,
          0,
          <Object>[],
          80,
          1,
          'Автор статьи',
          2,
          '',
          'Тестовая новость',
          'Основной [b]текст[/b] новости.',
          <Object>[],
          [
            [1, 'Android'],
          ],
          [
            [
              10,
              1798229000,
              0,
              100,
              'Alice',
              0,
              'Отличная новость &#128514;',
              5,
              '',
            ],
            [11, 1798229100, 32, 101, 'Bob', 10, 'Полностью согласен!', 0, ''],
            [12, 1798229200, 2, 102, 'Ghost', 10, 'удалено', 0, ''],
          ],
          <Object>[],
        ]);
      }
    });
    final client = FourpdaClient(transport);
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(home: NewsArticlePage(client: client, id: 464887)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Тестовая новость'), findsOneWidget);
    expect(find.text('Комментарии (2)'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('(ред.)'), findsOneWidget);
    expect(find.text('+5'), findsOneWidget);
    expect(find.text('Ghost'), findsNothing);
  });

  testWidgets('QMS отображает прикреплённые файлы как интерактивные кнопки', (
    tester,
  ) async {
    final transport = _FakeTransport((msg, reply) {
      final id = (msg[0] as int) & 0x0FFFFFFF;
      final cmd = msg[1] as String;
      if (cmd == 'qt') {
        reply([
          id,
          0,
          501,
          100,
          900,
          'Диалог с файлами',
          11,
          'anna',
          3,
          '',
          1000,
          1,
          0,
          9001,
          0,
          [
            [
              9001,
              11,
              850,
              'Держи архив',
              [
                [36193219, 0, 'rom.zip', 204800, '', 0, 0],
              ],
            ],
          ],
        ]);
      }
    });
    final client = FourpdaClient(transport);
    addTearDown(client.close);

    await tester.pumpWidget(
      MaterialApp(
        home: QmsThreadPage(client: client, dialogId: 501, title: 'Диалог'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('rom.zip (200.0 КБ)'), findsOneWidget);
    expect(find.byType(ActionChip), findsOneWidget);
    // QMS peer profile button is present (contactId == 11)
    expect(find.byIcon(Icons.person_outline), findsOneWidget);
  });

  testWidgets('переключение языка интерфейса обновляет переводы', (
    tester,
  ) async {
    AppL10n.instance.applyFromLayout(const AppLayout(localeCode: 'en'));
    expect(tr('tab_home'), 'News');
    expect(tr('edit_profile'), 'Edit profile');
    AppL10n.instance.applyFromLayout(const AppLayout(localeCode: 'uk'));
    expect(tr('tab_home'), 'Новини');
    AppL10n.instance.applyFromLayout(const AppLayout(localeCode: 'ru'));
    expect(tr('tab_home'), 'Новости');
    AppL10n.instance.applyFromLayout(const AppLayout(localeCode: 'system'));
  });

  testWidgets('экран и полоска загрузок отображают историю скачиваний', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await DownloadManager.instance.clearHistory();
      DownloadManager.instance.recordSavedFile(
        filename: 'update_v2.apk',
        url: 'https://4pda.to/forum/dl/post/12345/update_v2.apk',
        savePath: '/tmp/update_v2.apk',
        sizeBytes: 2 * 1024 * 1024,
        contentType: 'application/vnd.android.package-archive',
      );
    });

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [ActiveDownloadsBar(), Expanded(child: DownloadsPage())],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('update_v2.apk'), findsNWidgets(2));
    expect(find.text('Загрузки'), findsAtLeastNWidgets(2));
    await tester.runAsync(() => DownloadManager.instance.clearHistory());
  });

  testWidgets(
    'движок тем импортирует кастомную Flutter (.dart) Liquid Glass тему и строит ThemeData',
    (tester) async {
      expect(builtInThemePacks.length, 1);
      expect(builtInThemePacks.single.id, 'default_indigo');
      final customPack = await tester.runAsync(
        () => ThemeManager.instance.importFromDartString('''
          final theme = FourpdaTheme(
            id: 'user_glass',
            name: 'User Flutter Glass',
            effect: ThemeEffect.liquidGlass,
            blurSigma: 22.0,
            specularIntensity: 0.8,
            ambientMotion: true,
            floatingDock: true,
            dark: ThemePalette(
              seedColor: Color(0xFF6EA8FF),
              gradientColors: [Color(0xFF0A0F1F), Color(0xFF1A2540)],
            ),
            lens: ThemeLens(
              width: 24.0,
              strength: 18.0,
              chromatic: 0.12,
              profile: [0.0, 0.1, 0.35, 0.75, 1.0],
              highlightAngle: 160.0,
              highlightWidth: 0.45,
            ),
          );
        '''),
      );
      expect(customPack?.id, 'user_glass');
      expect(customPack?.name, 'User Flutter Glass');
      addTearDown(
        () => tester.runAsync(
          () => ThemeManager.instance.deleteCustomTheme('user_glass'),
        ),
      );
      final td = ThemeManager.instance.buildTheme(
        Brightness.dark,
        const AppLayout(),
      );
      final ext = td.extension<FourpdaThemeExt>()!;
      expect(ext.isGlass, isTrue);
      expect(ext.floatingDock, isTrue);
      expect(ext.blurSigma, greaterThan(10));
      expect(ext.specularIntensity, greaterThan(0.5));
      expect(ext.ambientMotion, isTrue);
      expect(ext.lens.width, 24.0);
      expect(ext.lens.strength, 18.0);
      expect(ext.lens.chromatic, 0.12);
      expect(ext.lens.profile, [0.0, 0.1, 0.35, 0.75, 1.0]);
      expect(ext.lens.highlightAngle, 160.0);
      expect(ext.lens.highlightWidth, 0.45);
    },
  );

  testWidgets(
    'LiquidGlassNavBar и ThemesStudioPage работают в обычном и reduced-motion режимах',
    (tester) async {
      await tester.runAsync(
        () => ThemeManager.instance.importFromJsonString(
          '{"id":"imported_glass","name":"Imported Glass","effect":"liquidGlass","blurSigma":20,"specularIntensity":0.75,"floatingDock":true}',
        ),
      );
      addTearDown(
        () => tester.runAsync(
          () => ThemeManager.instance.deleteCustomTheme('imported_glass'),
        ),
      );
      final td = ThemeManager.instance.buildTheme(
        Brightness.dark,
        const AppLayout(),
      );
      var active = 0;

      // Test under reduced motion to avoid infinite animations
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: td,
            home: ThemeBackdropCanvas(
              child: StatefulBuilder(
                builder:
                    (ctx, setState) => Scaffold(
                      appBar: AppBar(
                        backgroundColor: Colors.transparent,
                        flexibleSpace: const GlassAppBarBackdrop(),
                        title: const Text('Glass Test'),
                      ),
                      body: Column(
                        children: [
                          const LiquidGlassSurface(
                            padding: EdgeInsets.all(12),
                            elevated: true,
                            child: Text('Стеклянная карточка'),
                          ),
                          Expanded(
                            child: ThemesStudioPage(
                              layout: ValueNotifier(const AppLayout()),
                            ),
                          ),
                        ],
                      ),
                      bottomNavigationBar: LiquidGlassNavBar(
                        selectedIndex: active,
                        onSelected: (i) => setState(() => active = i),
                        destinations: const [
                          GlassNavDestination(
                            icon: Icons.article_outlined,
                            selectedIcon: Icons.article,
                            label: 'Новости',
                          ),
                          GlassNavDestination(
                            icon: Icons.forum_outlined,
                            selectedIcon: Icons.forum,
                            label: 'Форум',
                            badgeCount: 3,
                          ),
                          GlassNavDestination(
                            icon: Icons.mail_outline,
                            selectedIcon: Icons.mail,
                            label: 'QMS',
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Стеклянная карточка'), findsOneWidget);
      expect(find.text('3'), findsAtLeastNWidgets(1));
      expect(find.text('Material You (по умолчанию)'), findsOneWidget);
      expect(find.text('Imported Glass'), findsOneWidget);

      await tester.tap(find.text('QMS').first);
      await tester.pumpAndSettle();
      expect(active, 2);
    },
  );

  testWidgets(
    'пиксельные токены (Brutalist, узор сетки, квадратный аватар, BBCode цитата/код/спойлер) рендерятся без ошибок',
    (tester) async {
      await tester.runAsync(
        () => ThemeManager.instance.importFromDartString('''
          final theme = FourpdaTheme(
            id: 'pixel_brutal',
            name: 'Pixel Brutal',
            effect: ThemeEffect.brutalist,
            borderWidth: 2.5,
            dark: ThemePalette(
              seedColor: Color(0xFF00E676),
              borderColor: Color(0xFF00E676),
              quoteBackground: Color(0xFF102018),
              quoteBorderColor: Color(0xFF00E676),
              codeBackground: Color(0xFF060A08),
              codeTextColor: Color(0xFF7CFFB2),
              spoilerBorderColor: Color(0xFF00E676),
            ),
            geometry: ThemeGeometry(
              cardRadius: 4,
              buttonRadius: 2,
              avatarRadius: 0,
              avatarBorderWidth: 2,
              quoteBorderWidth: 6,
            ),
            typography: ThemeTypography(
              titleWeight: FontWeight.w800,
              uppercaseLabels: true,
            ),
            chrome: ThemeChrome(
              pattern: ThemePatternType.grid,
              dockIndicator: ThemeDockIndicator.line,
              pageTransition: ThemePageTransition.fade,
            ),
          );
        '''),
      );
      addTearDown(
        () => tester.runAsync(
          () => ThemeManager.instance.deleteCustomTheme('pixel_brutal'),
        ),
      );

      final td = ThemeManager.instance.buildTheme(
        Brightness.dark,
        const AppLayout(),
      );
      final ext = td.extension<FourpdaThemeExt>()!;
      expect(ext.isBrutalist, isTrue);
      expect(ext.resolvedAvatarRadius, 0.0);
      expect(ext.resolvedQuoteBorderWidth, 6.0);
      expect(ext.chrome.pattern, ThemePatternType.grid);
      expect(ext.chrome.dockIndicator, ThemeDockIndicator.line);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: td,
            home: ThemeBackdropCanvas(
              child: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(12),
                  children: const [
                    LiquidGlassSurface(
                      padding: EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ProfileAvatar(memberId: 1, nick: 'Neo', radius: 20),
                          SizedBox(height: 8),
                          BbcodeView(
                            '[quote="Author"]Пиксельная цитата[/quote][code]print(42);[/code][spoiler="Детали"]Скрыто[/spoiler]',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                bottomNavigationBar: LiquidGlassNavBar(
                  selectedIndex: 0,
                  onSelected: (_) {},
                  destinations: const [
                    GlassNavDestination(
                      icon: Icons.article_outlined,
                      selectedIcon: Icons.article,
                      label: 'Новости',
                    ),
                    GlassNavDestination(
                      icon: Icons.forum_outlined,
                      selectedIcon: Icons.forum,
                      label: 'Форум',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('НОВОСТИ'), findsOneWidget);
      expect(find.text('Пиксельная цитата'), findsOneWidget);
      expect(find.text('print(42);'), findsOneWidget);
      expect(find.text('Детали'), findsOneWidget);
    },
  );

  test(
    'LiquidThumbEngine (IconRecolorLiquid): растяжение в полёте, резиновые границы и снэп',
    () {
      final thumb = LiquidThumbEngine(count: 4, selected: 0);
      expect(thumb.left, 0.0);
      expect(thumb.right, 1.0);
      expect(thumb.isSettled, isTrue);

      thumb.select(3);
      expect(thumb.isSettled, isFalse);
      var maxWidth = 1.0;
      for (var i = 0; i < 60; i++) {
        thumb.step(1.0 / 120.0);
        final w = thumb.right - thumb.left;
        if (w > maxWidth) maxWidth = w;
      }
      expect(maxWidth, greaterThan(1.12));

      // Step until fully settled
      for (var i = 0; i < 400 && !thumb.isSettled; i++) {
        thumb.step(1.0 / 120.0);
      }
      expect(thumb.isSettled, isTrue);
      expect(thumb.left, closeTo(3.0, 0.01));
      expect(thumb.right, closeTo(4.0, 0.01));

      // Drag with rubber-band resistance past boundary
      thumb.drag(-1.5);
      for (var i = 0; i < 40; i++) {
        thumb.step(1.0 / 120.0);
      }
      expect(thumb.left, greaterThan(-0.4));
      final picked = thumb.release();
      expect(picked, 0);
      thumb.dispose();
    },
  );

  testWidgets(
    'экран «Движок кастомизации»: инспектор элементов, живой код Flutter и реакции кнопок',
    (tester) async {
      await tester.runAsync(
        () => ThemeManager.instance.selectTheme('default_indigo'),
      );
      addTearDown(
        () => tester.runAsync(() async {
          ThemeManager.instance.resetOverrides();
          await ThemeManager.instance.selectTheme('default_indigo');
        }),
      );
      final layout = ValueNotifier(const AppLayout());
      addTearDown(layout.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: ThemeManager.instance.buildTheme(
              Brightness.dark,
              layout.value,
            ),
            home: CustomizationEnginePage(layout: layout),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Движок кастомизации'), findsOneWidget);
      expect(find.text('Инспектор'), findsOneWidget);
      expect(find.text('Код Live'), findsOneWidget);
      expect(find.text('Интеракции'), findsOneWidget);

      // Switch to Live Code tab and apply Liquid Glass preset
      await tester.tap(find.text('Код Live'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Шаблон Liquid Glass'));
      await tester.pumpAndSettle();
      expect(
        ThemeManager.instance.effectivePack.effect,
        ThemeEffect.liquidGlass,
      );

      // Switch to Interactions tab and verify feedback toggle
      await tester.tap(find.text('Интеракции'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Притягивать'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Притягивать'));
      await tester.pumpAndSettle();
      expect(
        ThemeManager.instance.effectivePack.interaction.neighborReaction,
        ThemeNeighborReaction.magnetic,
      );
    },
  );

  testWidgets(
    'при активной стеклянной теме SettingsPage и Themed* рендерят виджеты liquid_glass_widgets',
    (tester) async {
      await tester.runAsync(
        () => ThemeManager.instance.importFromJsonString(
          '{"id":"all_glass","name":"All Glass","effect":"liquidGlass","blurSigma":18,"specularIntensity":0.8,"floatingDock":true}',
        ),
      );
      addTearDown(
        () => tester.runAsync(
          () => ThemeManager.instance.deleteCustomTheme('all_glass'),
        ),
      );
      final layout = ValueNotifier(const AppLayout());
      addTearDown(layout.dispose);
      final td = ThemeManager.instance.buildTheme(
        Brightness.dark,
        layout.value,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            disableAnimations: true,
          ),
          child: LiquidGlassWidgets.wrap(
            child: MaterialApp(
              theme: td,
              home: ThemeBackdropCanvas(
                child: Scaffold(
                  body: SettingsPage(layout: layout),
                  bottomNavigationBar: LiquidGlassNavBar(
                    selectedIndex: 0,
                    onSelected: (_) {},
                    destinations: const [
                      GlassNavDestination(
                        icon: Icons.home_outlined,
                        selectedIcon: Icons.home,
                        label: 'Новости',
                      ),
                      GlassNavDestination(
                        icon: Icons.forum_outlined,
                        selectedIcon: Icons.forum,
                        label: 'Форум',
                      ),
                      GlassNavDestination(
                        icon: Icons.star_outline,
                        selectedIcon: Icons.star,
                        label: 'Избранное',
                      ),
                      GlassNavDestination(
                        icon: Icons.mail_outline,
                        selectedIcon: Icons.mail,
                        label: 'QMS',
                      ),
                      GlassNavDestination(
                        icon: Icons.person_outline,
                        selectedIcon: Icons.person,
                        label: 'Профиль',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default Liquid Glass palette should be Obsidian Black + Orange (R > B).
      expect(td.colorScheme.primary.r, greaterThan(td.colorScheme.primary.b));
      expect(td.colorScheme.surface.r, lessThan(0.1));

      // Verify Liquid Glass controls render without overflow on 360dp width.
      expect(find.byType(GlassSwitch), findsAtLeastNWidgets(1));
      expect(find.byType(GlassContainer), findsAtLeastNWidgets(1));
      expect(find.byType(GlassTabBar), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(GlassSegmentedControl),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(GlassSegmentedControl), findsAtLeastNWidgets(1));

      // Scroll to scale slider and dock button toggles
      await tester.scrollUntilVisible(
        find.byType(GlassSlider),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(GlassSlider), findsOneWidget);
    },
  );
}
