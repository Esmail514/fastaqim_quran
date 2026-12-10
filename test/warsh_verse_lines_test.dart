import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:fastaqim_quran/fastaqim_quran.dart';
import 'package:flutter_test/flutter_test.dart';

WarshVerse _verse({int? start, int? end, List<int> pages = const [1]}) =>
    WarshVerse(
      surahNumber: 1,
      verseNumber: 1,
      text: 'fixture',
      juzNumber: 1,
      pageNumbers: pages,
      lineStart: start,
      lineEnd: end,
    );

void main() {
  test('Warsh source retains every original printed line boundary', () {
    final source =
        jsonDecode(
              File(
                'assets/warsh/source/warshData_v2-1.json',
              ).readAsStringSync(),
            )
            as List<dynamic>;
    for (final row in source.cast<Map<String, dynamic>>()) {
      final verse = WarshVerse.fromSource(row);
      expect(verse.lineStart, row['line_start']);
      expect(verse.lineEnd, row['line_end']);
    }
    final continuation = source.cast<Map<String, dynamic>>().firstWhere(
      (row) => row['sura_no'] == 4 && row['aya_no'] == 44,
    );
    final verse = WarshVerse.fromSource(continuation);
    expect(verse.pageNumbers, [85, 86]);
    expect(verse.lineStart, 14);
    expect(verse.lineEnd, 1);
  });

  test('custom Warsh verses remain compatible without line metadata', () {
    final verse = _verse();
    final mushaf = WarshMushaf.fromData(
      verses: [verse],
      pages: [
        WarshPageData(
          pageNumber: 1,
          viewBox: const Rect.fromLTWH(0, 0, 100, 100),
          regions: [],
        ),
      ],
    );
    expect(mushaf.getVerse(1, 1).lineStart, isNull);
    expect(mushaf.getVerse(1, 1).lineEnd, isNull);
  });

  test('line metadata must be a valid pair and may wrap between pages', () {
    for (final bounds in [(null, 1), (1, null), (0, 1), (1, 16), (5, 4)]) {
      expect(
        () => _verse(start: bounds.$1, end: bounds.$2),
        throwsArgumentError,
      );
    }
    final continuation = _verse(start: 14, end: 1, pages: [1, 2]);
    expect(continuation.lineStart, 14);
    expect(continuation.lineEnd, 1);
  });
}
