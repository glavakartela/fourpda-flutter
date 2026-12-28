import 'package:flutter_test/flutter_test.dart';
import 'package:fourpda_lite/main.dart';

void main() {
  testWidgets('4PDA Lite открывает экран входа с HTTPS-переключателем', (
    tester,
  ) async {
    await tester.pumpWidget(const FourpdaLiteApp());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pumpAndSettle();

    expect(find.text('4PDA Lite'), findsOneWidget);
    expect(find.text('HTTPS-режим (4pda.to)'), findsOneWidget);
    expect(find.text('Гость (без входа)'), findsOneWidget);
  });
}
