import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastaqim_quran/fastaqim_quran.dart';

void main() {
  testWidgets('PageviewQuran scrolls pages smoothly without heavy transforms', (tester) async {
    final controller = PageController(initialPage: 0);
    addTearDown(controller.dispose);

    int? tappedSurah;
    int? tappedVerse;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PageviewQuran(
            controller: controller,
            initialPageNumber: 1,
            onAyahTap: (ref) {
              tappedSurah = ref.surahNumber;
              tappedVerse = ref.verseNumber;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify initial page
    expect(controller.page, 0.0);

    // Simulate page turn animation from page 0 to 1
    controller.animateToPage(
      1,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
    );

    // Pump intermediate frames
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.page, greaterThan(0.0));
    expect(controller.page, lessThan(1.0));

    await tester.pump(const Duration(milliseconds: 150));
    expect(controller.page, greaterThan(0.0));
    expect(controller.page, lessThan(1.0));

    // Settle to completion
    await tester.pumpAndSettle();
    expect(controller.page, 1.0);
    expect(tappedSurah, isNull);
    expect(tappedVerse, isNull);
  });
}
