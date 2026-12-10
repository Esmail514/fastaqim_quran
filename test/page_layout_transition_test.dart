import 'package:fastaqim_quran/fastaqim_quran.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('full-width Warsh scroll keeps lower ayah hit targets aligned', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const first = QuranAyahReference(
      riwayah: QuranRiwayah.warsh,
      surahNumber: 1,
      verseNumber: 1,
    );
    const second = QuranAyahReference(
      riwayah: QuranRiwayah.warsh,
      surahNumber: 1,
      verseNumber: 2,
    );
    final mushaf = WarshMushaf.fromData(
      verses: [
        for (var verse = 1; verse <= 2; verse++)
          WarshVerse(
            surahNumber: 1,
            verseNumber: verse,
            text: 'fixture',
            juzNumber: 1,
            pageNumbers: [1],
          ),
      ],
      pages: [
        WarshPageData(
          pageNumber: 1,
          viewBox: const Rect.fromLTWH(0, 0, 100, 200),
          regions: [
            WarshAyahRegion(
              reference: first,
              polygon: '0,0 100,0 100,100 0,100',
            ),
            WarshAyahRegion(
              reference: second,
              polygon: '0,100 100,100 100,200 0,200',
            ),
          ],
        ),
      ],
    );
    final taps = <QuranAyahReference>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QcfPage(
            pageNumber: 1,
            riwayah: QuranRiwayah.warsh,
            warshMushaf: mushaf,
            fitPageWidth: true,
            onAyahTap: taps.add,
            theme: const QcfThemeData(horizontalPadding: 0, verticalPadding: 0),
            warshPagePictureBuilder:
                (_, _) => const ColoredBox(
                  key: ValueKey('artwork'),
                  color: Colors.white,
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('artwork'))),
      const Size(800, 1600),
    );
    await tester.tapAt(const Offset(400, 100));
    expect(taps, [first]);
    await tester.dragFrom(const Offset(400, 300), const Offset(0, -1500));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 200));
    expect(taps, [first, second]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'internal pager preserves the printed page across spread changes',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> mount(bool spread) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PageviewQuran(
                key: const PageStorageKey('quran'),
                initialPageNumber: 79,
                isSpreadMode: spread,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      PageController controller() =>
          tester.widget<PageView>(find.byType(PageView)).controller!;
      await mount(false);
      controller().jumpToPage(80);
      await tester.pumpAndSettle();
      await mount(true);
      expect(controller().page, 40);
      final spread = tester
          .widgetList<QcfPage>(find.byType(QcfPage))
          .map((page) => page.pageNumber);
      expect(spread, containsAll([81, 82]));
      controller().jumpToPage(43);
      await tester.pumpAndSettle();
      await mount(false);
      expect(controller().page, 86);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dropping an external controller while enabling spread preserves the page',
    (tester) async {
      final external = PageController(initialPage: 78);
      addTearDown(external.dispose);
      Future<void> mount(bool spread, PageController? controller) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PageviewQuran(controller: controller, isSpreadMode: spread),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mount(false, external);
      await mount(true, null);
      final internal =
          tester.widget<PageView>(find.byType(PageView)).controller!;
      expect(internal.page, 39);
      expect(external.hasClients, isFalse);
      // The host still owns the detached external controller.
      external.addListener(() {});
      expect(tester.takeException(), isNull);
    },
  );
}
