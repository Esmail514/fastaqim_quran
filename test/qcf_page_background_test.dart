import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastaqim_quran/fastaqim_quran.dart';

void main() {
  for (final color in <Color?>[Colors.red, null]) {
    testWidgets('page callback overrides theme even when it returns $color', (
      tester,
    ) async {
      var themeCalls = 0;
      final pageCalls = <(int, int)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QcfPage(
              pageNumber: 1,
              theme: QcfThemeData(
                showHeader: false,
                showBasmala: false,
                verseBackgroundColor: (_, _) {
                  themeCalls++;
                  return Colors.blue;
                },
              ),
              verseBackgroundColor: (surah, verse) {
                pageCalls.add((surah, verse));
                return color;
              },
            ),
          ),
        ),
      );
      final rich = tester.widget<RichText>(
        find
            .descendant(
              of: find.byType(QcfPage),
              matching: find.byType(RichText),
            )
            .first,
      );
      final ayahs = <TextSpan>[];
      void collect(InlineSpan span) {
        if (span is! TextSpan) return;
        if (span.text != null && span.children != null) ayahs.add(span);
        for (final child in span.children ?? <InlineSpan>[]) {
          collect(child);
        }
      }

      collect(rich.text);
      expect(ayahs, hasLength(7));
      expect(
        ayahs.map((span) => span.style?.backgroundColor),
        everyElement(color),
      );
      expect(pageCalls, [for (var verse = 1; verse <= 7; verse++) (1, verse)]);
      expect(themeCalls, 0);
    });
  }

  testWidgets('theme callback is used when no page callback is supplied', (
    tester,
  ) async {
    final calls = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QcfPage(
            pageNumber: 1,
            theme: QcfThemeData(
              verseBackgroundColor: (surah, verse) {
                calls.add((surah, verse));
                return Colors.blue;
              },
            ),
          ),
        ),
      ),
    );
    expect(calls, [for (var verse = 1; verse <= 7; verse++) (1, verse)]);
  });
}
