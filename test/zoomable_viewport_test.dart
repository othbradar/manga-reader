import 'package:copymanga_reader/widgets/zoomable_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ScrollController> _desktopReader(
  WidgetTester tester,
  GlobalKey<ZoomableViewportState> key,
  TargetPlatform platform,
) async {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: platform),
      home: Scaffold(
        body: ZoomableViewport(
          key: key,
          onTap: () {},
          onVerticalScroll: (delta) {
            final before = scroll.offset;
            final position = scroll.position;
            final target = (before + delta).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            );
            scroll.jumpTo(target);
            return target - before;
          },
          builder: (_, _, locked) => ListView(
            controller: scroll,
            physics: locked
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            children: const [SizedBox(height: 6000)],
          ),
        ),
      ),
    ),
  );
  return scroll;
}

void main() {
  for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
    testWidgets('$platform 触控板双指滚动与捏合连续衔接且不重复位移', (tester) async {
      final key = GlobalKey<ZoomableViewportState>();
      final scroll = await _desktopReader(tester, key, platform);
      scroll.jumpTo(500);
      final trackpad = TestPointer(20, PointerDeviceKind.trackpad);
      await tester.sendEventToBinding(
        trackpad.panZoomStart(const Offset(400, 300)),
      );
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(0, -120),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(620, 0.1));
      expect(key.currentState!.scale, 1);
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(0, -80),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(580, 0.1));
      // The same content point remains under the moving pinch focal point.
      final sceneY = scroll.offset + 220 / key.currentState!.scale;
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(-30, -100),
          scale: 2,
        ),
      );
      await tester.pump();
      expect(key.currentState!.scale, 2);
      expect(
        scroll.offset + 200 / key.currentState!.scale,
        closeTo(sceneY, 0.1),
      );
      expect(key.currentState!.translation.dx, closeTo(-430, 0.1));
      final beforePan = scroll.offset;
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(-50, -220),
          scale: 2,
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(beforePan + 60, 0.1));
      expect(key.currentState!.translation.dx, closeTo(-450, 0.1));
      // Returning to 1x within this gesture must not hand the same delta to
      // the child Scrollable a second time or lose the following updates.
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(-50, -220),
          scale: 1,
        ),
      );
      await tester.pump();
      final beforeResetPan = scroll.offset;
      await tester.sendEventToBinding(
        trackpad.panZoomUpdate(
          const Offset(400, 300),
          pan: const Offset(-50, -260),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(beforeResetPan + 40, 0.1));
      await tester.sendEventToBinding(trackpad.panZoomEnd());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$platform 兼容触控板滚动和缩放信号并保持焦点位置', (tester) async {
      final key = GlobalKey<ZoomableViewportState>();
      final scroll = await _desktopReader(tester, key, platform);
      scroll.jumpTo(400);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.trackpad,
          position: Offset(400, 300),
          scrollDelta: Offset(0, 120),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(520, 0.1));
      await tester.sendEventToBinding(
        const PointerScaleEvent(
          kind: PointerDeviceKind.trackpad,
          position: Offset(400, 300),
          scale: 2,
        ),
      );
      await tester.pump();
      expect(key.currentState!.scale, 2);
      expect(scroll.offset, closeTo(670, 0.1));
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.trackpad,
          position: Offset(400, 300),
          scrollDelta: Offset(0, -100),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(620, 0.1));
      expect(key.currentState!.scale, 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$platform 键盘上下键含长按在原始和放大比例均可滚动', (tester) async {
      final key = GlobalKey<ZoomableViewportState>();
      final scroll = await _desktopReader(tester, key, platform);
      await tester.pump();
      scroll.jumpTo(400);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(scroll.offset, closeTo(480, 0.1));
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(scroll.offset, closeTo(560, 0.1));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(scroll.offset, closeTo(480, 0.1));
      key.currentState!.zoomIn();
      await tester.pump();
      final before = scroll.offset;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(
        scroll.offset,
        closeTo(before + 80 / key.currentState!.scale, 0.1),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(scroll.offset, closeTo(before, 0.1));
      expect(key.currentState!.scale, 1.5);
      scroll.jumpTo(0);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(scroll.offset, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$platform 原始大小可用鼠标左键上下拖动', (tester) async {
      final key = GlobalKey<ZoomableViewportState>();
      final scroll = await _desktopReader(tester, key, platform);
      final mouse = await tester.startGesture(
        const Offset(400, 400),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(0, -40));
      await tester.pump(const Duration(milliseconds: 100));
      await mouse.moveBy(const Offset(0, -160));
      await tester.pump(const Duration(milliseconds: 100));
      expect(scroll.offset, greaterThan(100));
      final before = scroll.offset;
      await mouse.moveBy(const Offset(0, 80));
      await tester.pump(const Duration(milliseconds: 100));
      expect(scroll.offset, closeTo(before - 80, 0.1));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(key.currentState!.scale, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('$platform 放大后滚轮继续滚动，左键可斜向拖动', (tester) async {
      final key = GlobalKey<ZoomableViewportState>();
      final scroll = await _desktopReader(tester, key, platform);
      key.currentState!.zoomIn();
      await tester.pump();
      final scale = key.currentState!.scale;
      final beforeWheel = scroll.offset;
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(400, 300),
          scrollDelta: Offset(0, 120),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(beforeWheel + 120 / scale, 0.1));
      expect(key.currentState!.scale, scale);
      final beforeDrag = scroll.offset;
      final beforeX = key.currentState!.translation.dx;
      final mouse = await tester.startGesture(
        const Offset(400, 400),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(-60, -120));
      await tester.pump();
      expect(scroll.offset, closeTo(beforeDrag + 120 / scale, 0.1));
      expect(key.currentState!.translation.dx, closeTo(beforeX - 60, 0.1));
      await mouse.up();
      key.currentState!.reset();
      await tester.pump();
      final beforeResetWheel = scroll.offset;
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(400, 300),
          scrollDelta: Offset(0, 80),
        ),
      );
      await tester.pump();
      expect(scroll.offset, closeTo(beforeResetWheel + 80, 0.1));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('滚动模式放大后单指斜向拖动可同时横移并连续跨页', (tester) async {
    final key = GlobalKey<ZoomableViewportState>();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    var scrollLocked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZoomableViewport(
            key: key,
            onTap: () {},
            onVerticalScroll: (delta) {
              final before = scrollController.offset;
              final position = scrollController.position;
              final target = (before + delta).clamp(
                position.minScrollExtent,
                position.maxScrollExtent,
              );
              scrollController.jumpTo(target);
              return target - before;
            },
            builder: (context, zoomed, locked) {
              scrollLocked = locked;
              return ListView(
                controller: scrollController,
                physics: locked
                    ? const NeverScrollableScrollPhysics()
                    : const ClampingScrollPhysics(),
                children: const [SizedBox(height: 1600)],
              );
            },
          ),
        ),
      ),
    );

    final first = await tester.startGesture(const Offset(150, 350), pointer: 1);
    await first.moveBy(const Offset(0, -25));
    final second = await tester.startGesture(
      const Offset(250, 350),
      pointer: 2,
    );
    await tester.pump();

    await first.moveTo(const Offset(100, 350));
    await second.moveTo(const Offset(300, 350));
    await tester.pump();

    expect(key.currentState!.scale, greaterThan(1.5));
    expect(scrollLocked, isTrue);

    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(scrollLocked, isTrue);

    final offsetBeforeZoomedScroll = scrollController.offset;
    final horizontalBeforePan = key.currentState!.translation.dx;
    await tester.drag(find.byType(ListView), const Offset(-100, -300));
    await tester.pumpAndSettle();

    expect(key.currentState!.scale, greaterThan(1.5));
    expect(
      key.currentState!.translation.dx,
      lessThan(horizontalBeforePan - 50),
    );
    expect(
      scrollController.offset,
      greaterThan(offsetBeforeZoomedScroll + 100),
    );
  });

  testWidgets('双击和工具栏缩放可以恢复到原始比例', (tester) async {
    final key = GlobalKey<ZoomableViewportState>();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZoomableViewport(
            key: key,
            onTap: () {},
            builder: (_, _, _) => const SizedBox.expand(
              child: ColoredBox(key: Key('zoom-child'), color: Colors.black),
            ),
          ),
        ),
      ),
    );

    key.currentState!.zoomIn();
    await tester.pump();
    expect(key.currentState!.scale, closeTo(1.5, 0.001));

    key.currentState!.zoomOut();
    await tester.pump();
    expect(key.currentState!.scale, closeTo(1, 0.001));

    await tester.tap(find.byKey(const Key('zoom-child')));
    await tester.pump(kDoubleTapMinTime);
    await tester.tap(find.byKey(const Key('zoom-child')));
    await tester.pumpAndSettle();
    expect(key.currentState!.scale, closeTo(2.5, 0.001));

    await tester.pump(kDoubleTapTimeout);
    await tester.tap(find.byKey(const Key('zoom-child')));
    await tester.pump(kDoubleTapMinTime);
    await tester.tap(find.byKey(const Key('zoom-child')));
    await tester.pumpAndSettle();
    expect(key.currentState!.scale, closeTo(1, 0.001));
    await tester.pump(const Duration(milliseconds: 500));
  });
}
