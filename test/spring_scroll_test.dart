// ignore_for_file: deprecated_member_use
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:obhodfot/main.dart';

/// Прокрутка анимируется тикерами, поэтому для «доезда» нужно несколько
/// кадров: первый тик любого [Ticker] всегда имеет нулевой elapsed.
Future<void> pumpFrames(
  WidgetTester tester, [
  int frames = 80,
  Duration step = const Duration(milliseconds: 16),
]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(step);
  }
}

void main() {
  Widget buildApp() {
    return MaterialApp(
      scrollBehavior: const SpringScrollBehavior(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 300,
            child: SpringScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < 40; i++)
                    SizedBox(height: 40, child: Text('item $i')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('wheel scrolling is animated and settles on the target', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final scrollView = find.byType(SpringScrollView);
    final controller =
        tester
                .widget<SingleChildScrollView>(
                  find.descendant(
                    of: scrollView,
                    matching: find.byType(SingleChildScrollView),
                  ),
                )
                .controller
            as SpringScrollController;
    expect(controller, isA<SpringScrollController>());

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(scrollView)),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));

    // Первый кадр анимации: контент уже поехал, но не прыгнул сразу на 120.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.offset, greaterThan(0));
    expect(controller.offset, lessThan(120));

    await pumpFrames(tester);
    expect(controller.offset, closeTo(120, 0.5));

    // Несколько быстрых тиков складываются в одну плавную прокрутку.
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await tester.pump(const Duration(milliseconds: 48));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 80)));
    await pumpFrames(tester);
    expect(controller.offset, closeTo(280, 0.5));

    // Большой тик доезжает до конца списка.
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 5000)));
    await pumpFrames(tester);
    final maxExtent = controller.position.maxScrollExtent;
    expect(controller.offset, closeTo(maxExtent, 0.5));

    // На краю списка колесо больше не двигает контент.
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await pumpFrames(tester);
    expect(controller.offset, closeTo(maxExtent, 0.5));

    // И обратно вверх — так же плавно, без рывка на всю высоту.
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -9000)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(controller.offset, greaterThan(0));
    await pumpFrames(tester);
    expect(controller.offset, closeTo(0, 0.5));
  });

  testWidgets('inertia cancel stops the wheel animation', (tester) async {
    await tester.pumpWidget(buildApp());
    final scrollView = find.byType(SpringScrollView);
    final controller =
        tester
                .widget<SingleChildScrollView>(
                  find.descendant(
                    of: scrollView,
                    matching: find.byType(SingleChildScrollView),
                  ),
                )
                .controller
            as SpringScrollController;

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(scrollView)),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 600)));
    await pumpFrames(tester, 4);
    final mid = controller.offset;
    expect(mid, greaterThan(0));

    controller.position.pointerScroll(0);
    await pumpFrames(tester);

    // После отмены инерции остаёмся около текущей позиции, а не уезжаем дальше.
    expect((controller.offset - mid).abs(), lessThan(1));
  });
}
