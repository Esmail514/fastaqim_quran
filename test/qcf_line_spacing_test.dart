import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastaqim_quran/fastaqim_quran.dart';

class _PackageAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final path = key.replaceFirst('packages/fastaqim_quran/', '');
    final file = File(path);
    if (await file.exists()) {
      return ByteData.sublistView(await file.readAsBytes());
    }
    return rootBundle.load(key);
  }
}

Future<void> _loadFont(String family, String path) async {
  final loader = FontLoader('packages/fastaqim_quran/$family');
  loader.addFont(File(path).readAsBytes().then(_fontData));
  await loader.load();
}

ByteData _fontData(Uint8List bytes) {
  final source = ByteData.sublistView(bytes);
  if (source.getUint32(0) != 0x774f4646) return source;
  final count = source.getUint16(12);
  final output = ByteData(source.getUint32(16));
  output.setUint32(0, source.getUint32(4));
  output.setUint16(4, count);
  var power = 1;
  var selector = 0;
  while (power * 2 <= count) {
    power *= 2;
    selector++;
  }
  output.setUint16(6, power * 16);
  output.setUint16(8, selector);
  output.setUint16(10, count * 16 - power * 16);
  var offset = 12 + count * 16;
  for (var index = 0; index < count; index++) {
    final entry = 44 + index * 20;
    final start = source.getUint32(entry + 4);
    final compressedLength = source.getUint32(entry + 8);
    final length = source.getUint32(entry + 12);
    final compressed = bytes.sublist(start, start + compressedLength);
    final table =
        compressedLength < length
            ? ZLibDecoder().convert(compressed)
            : compressed;
    final destination = 12 + index * 16;
    output.setUint32(destination, source.getUint32(entry));
    output.setUint32(destination + 4, source.getUint32(entry + 16));
    output.setUint32(destination + 8, offset);
    output.setUint32(destination + 12, length);
    output.buffer.asUint8List().setRange(offset, offset + length, table);
    offset = (offset + length + 3) & ~3;
  }
  return output;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final page in [1, 2, 3, 50, 77, 79, 80, 100, 604]) {
      final number = page.toString().padLeft(3, '0');
      await _loadFont(
        'QCF_P$number',
        'assets/fonts/qcf4/QCF4${number}_X-Regular.woff',
      );
    }
    await _loadFont('surahname', 'assets/fonts/surah-name-v2.woff');
  });

  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });

  const phoneSizes = [
    ('390x844', Size(390, 844)),
    ('412x915', Size(412, 915)),
    ('360x800', Size(360, 800)),
  ];

  const testPages = [3, 50, 79, 100, 604];

  test('QcfThemeData default verseHeight is 1.85', () {
    const theme = QcfThemeData();
    expect(theme.verseHeight, 1.85);
  });

  testWidgets(
    'verseHeight 1.85 produces more compact line spacing than 2.2 at 105% font scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(414, 896);

      // Measure with old 2.2 verseHeight
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _PackageAssets(),
          child: const MaterialApp(
            home: Scaffold(
              body: QcfPage(
                pageNumber: 79,
                currentPage: 79,
                sp: 1.05,
                h: 1.05,
                theme: QcfThemeData(verseHeight: 2.2),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final paragraphOld = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byType(QcfPage),
              matching: find.byType(RichText),
            )
            .first,
      );
      final heightOld = paragraphOld.textSize.height;

      // Measure with new 1.85 verseHeight
      await tester.pumpWidget(
        DefaultAssetBundle(
          bundle: _PackageAssets(),
          child: const MaterialApp(
            home: Scaffold(
              body: QcfPage(
                pageNumber: 79,
                currentPage: 79,
                sp: 1.05,
                h: 1.05,
                theme: QcfThemeData(verseHeight: 1.85),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final paragraphNew = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.byType(QcfPage),
              matching: find.byType(RichText),
            )
            .first,
      );
      final heightNew = paragraphNew.textSize.height;

      expect(heightNew, lessThan(heightOld));
      expect(heightOld - heightNew, greaterThan(50.0));
    },
  );

  testWidgets(
    'QcfPage at 105% font scale fits without scroll in canonical 414 viewport across phone sizes',
    (tester) async {
      const canonicalWidth = 414.0;
      for (final (dimName, size) in phoneSizes) {
        for (final page in testPages) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;

          final scale = size.width / canonicalWidth;
          final safeHeight = size.height - 56; // 32 top + 24 bottom padding

          await tester.pumpWidget(
            DefaultAssetBundle(
              bundle: _PackageAssets(),
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    textScaler: TextScaler.noScaling,
                    padding: const EdgeInsets.only(top: 32, bottom: 24),
                  ),
                  child: Scaffold(
                    body: SafeArea(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.contain,
                          alignment: Alignment.center,
                          child: SizedBox(
                            width: canonicalWidth,
                            height: safeHeight / scale,
                            child: Builder(
                              builder: (context) => MediaQuery(
                                data: MediaQuery.of(context).copyWith(
                                  size: Size(canonicalWidth, safeHeight / scale),
                                ),
                                child: QcfPage(
                                  pageNumber: page,
                                  currentPage: page,
                                  fitPageHeight: true,
                                  sp: 1.05,
                                  h: 1.05,
                                  theme: const QcfThemeData(verseHeight: 1.85),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final scrollable = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(QcfPage),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          final maxScroll = scrollable.position.maxScrollExtent;

          expect(
            maxScroll,
            0.0,
            reason:
                'Page $page on $dimName at 105% font scale should fit with 0 scroll extent',
          );

          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    },
  );
}
