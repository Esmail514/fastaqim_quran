import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastaqim_quran/fastaqim_quran.dart';

class _PagePosition extends ValueNotifier<int> {
  _PagePosition(super.value);

  bool get hasActiveListeners => hasListeners;
}

void main() {
  testWidgets('turning pages does not rebuild retained Quran text', (
    tester,
  ) async {
    final controller = PageController(initialPage: 78);
    addTearDown(controller.dispose);
    final markerBuilds = <int, int>{};
    final revisions = <int, ValueNotifier<int>>{};
    addTearDown(() {
      for (final revision in revisions.values) {
        revision.dispose();
      }
    });
    final changes = <int>[];
    final theme = QcfThemeData(
      showHeader: false,
      showBasmala: false,
      verseNumberBuilder: (surah, verse, marker) {
        final page = getPageNumber(surah, verse);
        markerBuilds.update(page, (count) => count + 1, ifAbsent: () => 1);
        return TextSpan(text: marker);
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageviewQuran(
            controller: controller,
            theme: theme,
            pageListenable:
                (page) => revisions.putIfAbsent(page, () => ValueNotifier(0)),
            onPageChanged: changes.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final initialBuilds = markerBuilds[79]!;
    final retainedState = tester.state(
      find.byWidgetPredicate(
        (widget) => widget is QcfPage && widget.pageNumber == 79,
        skipOffstage: false,
      ),
    );
    for (final page in [80, 81, 82, 83, 82, 81, 80, 79]) {
      controller.jumpToPage(page - 1);
      await tester.pumpAndSettle();
    }
    final buildsAfterPaging = markerBuilds[79]!;
    debugPrint(
      'Retained page 79 marker builds: $initialBuilds -> $buildsAfterPaging',
    );
    expect(changes, [80, 81, 82, 83, 82, 81, 80, 79]);
    expect(
      tester.state(
        find.byWidgetPredicate(
          (widget) => widget is QcfPage && widget.pageNumber == 79,
          skipOffstage: false,
        ),
      ),
      same(retainedState),
    );
    expect(buildsAfterPaging, initialBuilds);
    final adjacentBuilds = markerBuilds[80];
    revisions[79]!.value++;
    await tester.pumpAndSettle();
    expect(markerBuilds[79], greaterThan(initialBuilds));
    expect(markerBuilds[80], adjacentBuilds);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'live page position releases pages outside the keep-alive window',
    (tester) async {
      final controller = PageController(initialPage: 78);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PageviewQuran(
              controller: controller,
              windowSize: 2,
              theme: const QcfThemeData(showHeader: false, showBasmala: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final firstState = tester.state(
        find.byWidgetPredicate(
          (widget) => widget is QcfPage && widget.pageNumber == 79,
          skipOffstage: false,
        ),
      );
      for (var page = 80; page <= 90; page++) {
        controller.jumpToPage(page - 1);
        await tester.pumpAndSettle();
        final retained = tester.widgetList<QcfPage>(
          find.byType(QcfPage, skipOffstage: false),
        );
        expect(retained.length, lessThanOrEqualTo(5));
        expect(
          retained.every((child) => (child.pageNumber - page).abs() <= 2),
          isTrue,
        );
      }
      expect(firstState.mounted, isFalse);
      controller.jumpToPage(78);
      await tester.pumpAndSettle();
      expect(
        tester.state(
          find.byWidgetPredicate(
            (widget) => widget is QcfPage && widget.pageNumber == 79,
            skipOffstage: false,
          ),
        ),
        isNot(same(firstState)),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('QcfPage swaps and removes caller-owned position listeners', (
    tester,
  ) async {
    final first = _PagePosition(79);
    final second = _PagePosition(80);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    var markerBuilds = 0;
    final theme = QcfThemeData(
      showHeader: false,
      showBasmala: false,
      verseNumberBuilder: (_, _, marker) {
        markerBuilds++;
        return TextSpan(text: marker);
      },
    );
    Future<void> mount(ValueNotifier<int>? position) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QcfPage(
              pageNumber: 79,
              currentPage: 79,
              currentPageListenable: position,
              theme: theme,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(first);
    expect(first.hasActiveListeners, isTrue);
    final beforePositionChange = markerBuilds;
    first.value = 80;
    await tester.pumpAndSettle();
    expect(markerBuilds, beforePositionChange);
    await mount(second);
    expect(first.hasActiveListeners, isFalse);
    expect(second.hasActiveListeners, isTrue);
    await mount(null);
    expect(second.hasActiveListeners, isFalse);
    final afterRemoval = markerBuilds;
    first.value = 90;
    second.value = 90;
    await tester.pumpAndSettle();
    expect(markerBuilds, afterRemoval);
    await mount(first);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(first.hasActiveListeners, isFalse);
    // Disposal of the widget must leave caller-owned notifiers usable.
    first.value = 79;
    expect(tester.takeException(), isNull);
  });
}
