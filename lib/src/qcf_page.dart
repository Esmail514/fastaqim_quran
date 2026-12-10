import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'qcf_theme_data.dart';
import 'qcf_word_bounds.dart';
import 'data/fastaqim_quran.dart';
import 'header_widget.dart';
import 'riwayah.dart';
import 'warsh/warsh_mushaf.dart';
import 'warsh/warsh_page.dart';
import 'quran_reading_zoom.dart';

/// A widget that renders a single page of the Quran.
///
/// Use this if you want to build your own [PageView] or layout
/// and need granular control over each page's state and rendering.
class QcfPage extends StatefulWidget {
  /// The 1-based page number (1..604).
  final int pageNumber;

  /// Hafs is the existing default; Warsh retains its own page numbering.
  final QuranRiwayah riwayah;
  final WarshMushaf? warshMushaf;
  final WarshPagePictureBuilder? warshPagePictureBuilder;
  final WidgetBuilder? warshLoadingBuilder;
  final ValueChanged<QuranAyahReference>? onAyahTap;

  /// Theme configuration for styling the page.
  final QcfThemeData theme;

  /// Optional font size override.
  final double? fontSize;

  /// Scaling factor for screen width/pixel density (default 1.0).
  /// Used for responsive sizing of fonts and layout.
  final double sp;

  /// Scaling factor for screen height (default 1.0).
  /// Used for responsive vertical spacing.
  final double h;

  /// Gently use spare portrait height without scaling Hafs glyphs or changing
  /// their line breaks. Short pages and overflowing content retain their layout.
  final bool fitPageHeight;

  /// Keep fixed artwork at full width in short viewports, scrolling vertically.
  /// Hafs already scrolls its printed text when the available height is short.
  final bool fitPageWidth;

  /// Top + bottom margin to leave clear when [fitPageHeight] expands line
  /// spacing (e.g., floating chrome header/footer zones).
  final double fitVerticalMargin;

  /// Upper bound on line-height expansion ratio used by [fitPageHeight].
  final double fitMaxExtraLineFraction;

  /// Upper bound on added logical pixels per line used by [fitPageHeight].
  final double fitMaxExtraLinePixels;

  /// Callback when a verse is long-pressed.
  final void Function(int surahNumber, int verseNumber)? onLongPress;

  /// Callback when long-press ends.
  final void Function(int surahNumber, int verseNumber)? onLongPressUp;

  /// Callback when long-press is cancelled.
  final void Function(int surahNumber, int verseNumber)? onLongPressCancel;

  /// Callback when long-press starts (includes details).
  final void Function(
    int surahNumber,
    int verseNumber,
    LongPressStartDetails details,
  )?
  onLongPressDown;

  /// Callback when a verse is tapped.
  /// Can be used together with the long-press callbacks in either riwayah.
  final void Function(int surahNumber, int verseNumber)? onTap;

  /// Optional callback to customize verse background color dynamically.
  /// This takes precedence over [QcfThemeData.verseBackgroundColor] if provided.
  final Color? Function(int surahNumber, int verseNumber)? verseBackgroundColor;

  /// Hide only the ayah text, retaining its layout, marker and gestures.
  final bool Function(int surahNumber, int verseNumber)? isVerseHidden;

  /// Decorations on the original Hafs word glyphs (1-based word position).
  /// These callbacks preserve the printed text and its line breaks.
  final Color? Function(int surah, int verse, int word)? wordBackgroundColor;
  final Color? Function(int surah, int verse, int word)? wordTextColor;
  final bool Function(int surah, int verse, int word)? isWordHidden;
  final (int surah, int verse, int word)? activeWord;

  /// Global logical bounds of the complete active word, for overlays that never reflow
  /// the original printed text. Warsh reports the active ayah region instead.
  final ValueChanged<Rect?>? onActiveWordBoundsChanged;

  /// The current page the user is viewing (1-based). Used for windowed caching.
  /// Pages outside `currentPage ± windowSize` are released from memory.
  final int currentPage;

  /// Optional live page position for windowed caching. Changes update only
  /// keep-alive eligibility, preserving the rendered Quran paragraph.
  /// Takes precedence over [currentPage]; the caller owns this listenable.
  final ValueListenable<int>? currentPageListenable;

  /// Number of pages to keep alive on each side of the current page.
  /// Default matches [PageviewQuran.windowSize] default of 5.
  final int windowSize;

  const QcfPage({
    super.key,
    required this.pageNumber,
    this.riwayah = QuranRiwayah.hafs,
    this.warshMushaf,
    this.warshPagePictureBuilder,
    this.warshLoadingBuilder,
    this.onAyahTap,
    this.currentPage = 1,
    this.currentPageListenable,
    this.windowSize = 5,
    this.theme = const QcfThemeData(),
    this.fontSize,
    this.sp = 1.0,
    this.h = 1.0,
    this.fitPageHeight = false,
    this.fitPageWidth = false,
    this.fitVerticalMargin = 0.0,
    this.fitMaxExtraLineFraction = 0.12,
    this.fitMaxExtraLinePixels = 6.0,
    this.onLongPress,
    this.onLongPressUp,
    this.onLongPressCancel,
    this.onLongPressDown,
    this.onTap,
    this.verseBackgroundColor,
    this.isVerseHidden,
    this.wordBackgroundColor,
    this.wordTextColor,
    this.isWordHidden,
    this.activeWord,
    this.onActiveWordBoundsChanged,
  });

  @override
  State<QcfPage> createState() => _QcfPageState();
}

class _QcfPageState extends State<QcfPage> with AutomaticKeepAliveClientMixin {
  final _recognizers = <(int, int), GestureRecognizer>{};
  final _textKey = GlobalKey();
  final _scrollController = ScrollController();
  (int, int)? _activeWordOffsets;
  (int, int, int)? _lastScrolledWord;
  Rect? _lastReportedBounds;

  Object? _wordGeometry;
  InlineSpan? _boundsText;
  Rect? _wordLocalBounds;
  int _boundsRequest = 0;

  Future<void> _reportActiveWordBounds() async {
    if (!mounted) return;
    final paragraph = _textKey.currentContext?.findRenderObject();
    final offsets = _activeWordOffsets;
    if (paragraph is! RenderParagraph || offsets == null) {
      _wordGeometry = null;
      _wordLocalBounds = null;
      _boundsRequest++;
    } else {
      final geometry = (
        widget.pageNumber,
        widget.activeWord,
        paragraph.size,
        paragraph.textScaler,
        paragraph.textHeightBehavior,
      );
      if (_wordGeometry != geometry ||
          _boundsText == null ||
          paragraph.text.compareTo(_boundsText!) == RenderComparison.layout) {
        _wordGeometry = geometry;
        _boundsText = paragraph.text;
        _wordLocalBounds = null;
        final request = ++_boundsRequest;
        final rect = await measureQcfWordBounds(
          paragraph,
          TextRange(start: offsets.$1, end: offsets.$2),
        );
        if (!mounted || request != _boundsRequest) return;
        _wordLocalBounds = rect;
        _showActiveWord();
      } else if (_wordLocalBounds == null) {
        // Keep the previous anchor while a newer word is being measured.
        // Clearing it here would remount the overlay and cancel its motion.
        return;
      }
    }
    final local = _wordLocalBounds;
    final bounds =
        paragraph is RenderParagraph && local != null
            ? Rect.fromPoints(
              paragraph.localToGlobal(local.topLeft),
              paragraph.localToGlobal(local.bottomRight),
            )
            : null;
    if (bounds == _lastReportedBounds) return;
    _lastReportedBounds = bounds;
    widget.onActiveWordBoundsChanged?.call(bounds);
  }

  void _showActiveWord() {
    if (!mounted ||
        !_scrollController.hasClients ||
        widget.activeWord == _lastScrolledWord) {
      return;
    }
    final paragraph = _textKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return;
    final rect = _wordLocalBounds;
    if (rect == null) return;
    _lastScrolledWord = widget.activeWord;
    final viewport = RenderAbstractViewport.of(paragraph);
    final inViewport = MatrixUtils.transformRect(
      paragraph.getTransformTo(viewport),
      rect,
    );
    if (inViewport.top >= 100 &&
        inViewport.bottom <= viewport.paintBounds.height - 150) {
      return;
    }
    final target = (_scrollController.offset +
            inViewport.center.dy -
            viewport.paintBounds.height * 0.45)
        .clamp(0.0, _scrollController.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  final _tapRanges = <(int, int, int, int)>[];
  Object? _heightFitInputs;
  double? _baselineTextHeight;
  double? _fittedLineHeight;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_reportActiveWordBounds);
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
    widget.currentPageListenable?.addListener(_currentPageChanged);
  }

  void _currentPageChanged() => updateKeepAlive();

  void _fontsChanged() {
    if (!mounted) return;
    _wordGeometry = null;
    _boundsRequest++;
    setState(() => _heightFitInputs = null);
  }

  void _measureHeightFit(
    Object inputs,
    double availableHeight,
    double baseLineHeight,
    double scaledFontSize,
    int textLength,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _heightFitInputs != inputs) return;
      final paragraph = _textKey.currentContext?.findRenderObject();
      if (paragraph is! RenderParagraph || !paragraph.hasSize) return;
      final textHeight = paragraph.textSize.height;
      _baselineTextHeight ??= textHeight;
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: textLength),
        boxHeightStyle: ui.BoxHeightStyle.max,
      );
      final lineTops = <double>[];
      for (final box in boxes) {
        if (box.bottom <= box.top) continue;
        if (!lineTops.any((top) => (top - box.top).abs() < 0.5)) {
          lineTops.add(box.top);
        }
      }
      if (lineTops.isEmpty || scaledFontSize <= 0) return;
      final reserved = widget.fitVerticalMargin.clamp(
        0.0,
        availableHeight * 0.35,
      );
      final targetHeight = math.max(0.0, availableHeight - reserved);
      final spareHeight = math.max(0.0, targetHeight - _baselineTextHeight!);
      final extraPerLine = math.min(
        spareHeight / lineTops.length,
        math.min(
          scaledFontSize * baseLineHeight * widget.fitMaxExtraLineFraction,
          widget.fitMaxExtraLinePixels,
        ),
      );
      var fittedHeight =
          _fittedLineHeight ?? baseLineHeight + extraPerLine / scaledFontSize;
      final currentHeight = _fittedLineHeight ?? baseLineHeight;
      final fitLimit =
          reserved > 0
              ? math.max(
                math.min(availableHeight, _baselineTextHeight!),
                targetHeight,
              )
              : availableHeight;
      if (textHeight > fitLimit && currentHeight > baseLineHeight) {
        // Real inline widgets can dominate a line. Back off using the actual
        // paragraph height instead of assuming that every line is plain text.
        fittedHeight = math.max(
          baseLineHeight,
          currentHeight -
              (textHeight - fitLimit) / (lineTops.length * scaledFontSize),
        );
      }
      if ((fittedHeight - currentHeight).abs() > 0.0001) {
        setState(() => _fittedLineHeight = fittedHeight);
      }
    });
  }

  void _tapAt(Offset position) {
    final paragraph = _textKey.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph) return;
    for (final (start, end, surah, verse) in _tapRanges) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: end),
      );
      if (boxes.any((box) => box.toRect().contains(position))) {
        widget.onTap?.call(surah, verse);
        widget.onAyahTap?.call(
          QuranAyahReference(
            riwayah: QuranRiwayah.hafs,
            surahNumber: surah,
            verseNumber: verse,
          ),
        );
        return;
      }
    }
  }

  void _tapWord(int offset) {
    for (final (start, end, surah, verse) in _tapRanges) {
      if (offset < start || offset >= end) continue;
      widget.onTap?.call(surah, verse);
      widget.onAyahTap?.call(
        QuranAyahReference(
          riwayah: QuranRiwayah.hafs,
          surahNumber: surah,
          verseNumber: verse,
        ),
      );
      return;
    }
  }

  bool _hasLongPress(QcfPage page) =>
      page.onLongPress != null ||
      page.onLongPressDown != null ||
      page.onLongPressUp != null ||
      page.onLongPressCancel != null;

  void _disposeRecognizers() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  GestureRecognizer? _recognizerFor(int surah, int verse) {
    if (_hasLongPress(widget)) {
      final recognizer =
          _recognizers.putIfAbsent((
                surah,
                verse,
              ), () => LongPressGestureRecognizer())
              as LongPressGestureRecognizer;
      recognizer.onLongPress = () => widget.onLongPress?.call(surah, verse);
      recognizer.onLongPressStart =
          (d) => widget.onLongPressDown?.call(surah, verse, d);
      recognizer.onLongPressUp = () => widget.onLongPressUp?.call(surah, verse);
      recognizer.onLongPressCancel =
          () => widget.onLongPressCancel?.call(surah, verse);
      return recognizer;
    }
    if (widget.onTap != null || widget.onAyahTap != null) {
      final recognizer =
          _recognizers.putIfAbsent((surah, verse), () => TapGestureRecognizer())
              as TapGestureRecognizer;
      recognizer.onTap = () {
        widget.onTap?.call(surah, verse);
        widget.onAyahTap?.call(
          QuranAyahReference(
            riwayah: widget.riwayah,
            surahNumber: surah,
            verseNumber: verse,
          ),
        );
      };
      return recognizer;
    }
    return null;
  }

  @override
  void dispose() {
    _scrollController.removeListener(_reportActiveWordBounds);
    _scrollController.dispose();
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    widget.currentPageListenable?.removeListener(_currentPageChanged);
    _disposeRecognizers();
    super.dispose();
  }

  @override
  bool get wantKeepAlive =>
      (widget.pageNumber -
              (widget.currentPageListenable?.value ?? widget.currentPage))
          .abs() <=
      widget.windowSize;

  @override
  void didUpdateWidget(QcfPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPageListenable != widget.currentPageListenable) {
      oldWidget.currentPageListenable?.removeListener(_currentPageChanged);
      widget.currentPageListenable?.addListener(_currentPageChanged);
    }
    if (oldWidget.pageNumber != widget.pageNumber ||
        oldWidget.riwayah != widget.riwayah ||
        _hasLongPress(oldWidget) != _hasLongPress(widget) ||
        (oldWidget.onTap != null || oldWidget.onAyahTap != null) !=
            (widget.onTap != null || widget.onAyahTap != null)) {
      _disposeRecognizers();
    }
    // Notify the keep-alive system whenever currentPage changes so pages
    // that drift outside the window are freed without a full rebuild.
    if (oldWidget.currentPage != widget.currentPage ||
        oldWidget.currentPageListenable != widget.currentPageListenable ||
        oldWidget.windowSize != widget.windowSize) {
      updateKeepAlive();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required by AutomaticKeepAliveClientMixin

    // Validate page number
    if (widget.pageNumber < 1 || widget.pageNumber > 604) {
      return Center(child: Text('Invalid page number: ${widget.pageNumber}'));
    }

    if (widget.riwayah == QuranRiwayah.warsh) {
      Widget buildPage([double? viewportHeight]) => WarshPage(
        pageNumber: widget.pageNumber,
        mushaf: widget.warshMushaf,
        pictureBuilder: widget.warshPagePictureBuilder,
        loadingBuilder:
            viewportHeight == null
                ? widget.warshLoadingBuilder
                : (context) => SizedBox(
                  height: viewportHeight,
                  child:
                      widget.warshLoadingBuilder?.call(context) ??
                      const Center(child: CircularProgressIndicator()),
                ),
        activeAyah:
            widget.activeWord == null
                ? null
                : QuranAyahReference(
                  riwayah: QuranRiwayah.warsh,
                  surahNumber: widget.activeWord!.$1,
                  verseNumber: widget.activeWord!.$2,
                ),
        onActiveAyahBoundsChanged: widget.onActiveWordBoundsChanged,
        theme: widget.theme,
        verseBackgroundColor: widget.verseBackgroundColor,
        isVerseHidden: widget.isVerseHidden,
        onAyahTap:
            widget.onTap == null && widget.onAyahTap == null
                ? null
                : (ref) {
                  widget.onTap?.call(ref.surahNumber, ref.verseNumber);
                  widget.onAyahTap?.call(ref);
                },
        onAyahLongPress:
            widget.onLongPress == null
                ? null
                : (ref) =>
                    widget.onLongPress!(ref.surahNumber, ref.verseNumber),
        onAyahLongPressUp:
            widget.onLongPressUp == null
                ? null
                : (ref) =>
                    widget.onLongPressUp!(ref.surahNumber, ref.verseNumber),
        onAyahLongPressCancel:
            widget.onLongPressCancel == null
                ? null
                : (ref) =>
                    widget.onLongPressCancel!(ref.surahNumber, ref.verseNumber),
        onAyahLongPressStart:
            widget.onLongPressDown == null
                ? null
                : (ref, details) => widget.onLongPressDown!(
                  ref.surahNumber,
                  ref.verseNumber,
                  details,
                ),
      );
      if (!widget.fitPageWidth) return buildPage();
      return LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedHeight ||
              constraints.maxHeight >= constraints.maxWidth) {
            return buildPage();
          }
          // An unbounded height lets Warsh's original viewBox determine its
          // natural height at the available width, keeping ayah hit targets.
          return SingleChildScrollView(
            primary: false,
            physics: const ClampingScrollPhysics(),
            child: buildPage(constraints.maxHeight),
          );
        },
      );
    }

    final ranges = getPageData(widget.pageNumber);
    final pageFont = "QCF_P${widget.pageNumber.toString().padLeft(3, '0')}";
    // Note: User preferred multiplication logic for scaling
    final baseFontSize = getFontSize(widget.pageNumber, context) * widget.sp;
    final screenSize = MediaQuery.of(context).size;
    final isPortrait =
        MediaQuery.of(context).orientation == Orientation.portrait;

    final verseSpans = <InlineSpan>[];
    final spanReferences = <InlineSpan, (int, int)>{};
    if (widget.pageNumber == 2 || widget.pageNumber == 1) {
      verseSpans.add(
        WidgetSpan(child: SizedBox(height: screenSize.height * .175)),
      );
    }
    for (final r in ranges) {
      final surah = int.parse(r['surah'].toString());
      final start = int.parse(r['start'].toString());
      final end = int.parse(r['end'].toString());

      for (int v = start; v <= end; v++) {
        if (v == start && v == 1) {
          if (widget.theme.showHeader) {
            verseSpans.add(
              WidgetSpan(
                child: HeaderWidget(suraNumber: surah, theme: widget.theme),
              ),
            );
          }
          if (widget.theme.showBasmala &&
              widget.pageNumber != 1 &&
              widget.pageNumber != 187) {
            // Check for custom Basmala builder
            if (widget.theme.basmalaBuilder != null) {
              verseSpans.add(
                WidgetSpan(
                  child: widget.theme.basmalaBuilder!(surah),
                  alignment: PlaceholderAlignment.middle,
                ),
              );
              // Add a newline after custom builder to maintain layout flow if needed
              // or let the builder handle it. Usually basmala is a block.
              // We'll add a newline ensuring separation.
              verseSpans.add(const TextSpan(text: "\n"));
            } else {
              verseSpans.add(
                TextSpan(
                  text: " ﱁ  ﱂﱃﱄ\n",
                  style: TextStyle(
                    fontFamily: "QCF_P001",
                    package: 'fastaqim_quran',
                    fontSize:
                        getScreenType(context) == ScreenType.large
                            ? widget.theme.basmalaFontSizeLarge * widget.sp
                            : widget.theme.basmalaFontSizeSmall * widget.sp,
                    color: widget.theme.basmalaColor,
                  ),
                ),
              );
            }
          }
        }

        // Gesture Handling
        // The span keeps long-press recognition. A wrapping detector uses
        // glyph selection boxes for short taps when both gestures are enabled.
        final recognizer = _recognizerFor(surah, v);

        final verseBgColor = (widget.verseBackgroundColor ??
                widget.theme.verseBackgroundColor)
            ?.call(surah, v);
        final hidden = widget.isVerseHidden?.call(surah, v) ?? false;

        // Verse Number Logic
        InlineSpan verseNumberSpan;
        if (widget.theme.verseNumberBuilder != null) {
          final customMarker = widget.theme.verseNumberBuilder!(
            surah,
            v,
            getVerseNumberQCF(surah, v),
          );
          verseNumberSpan =
              hidden
                  ? TextSpan(
                    style: TextStyle(color: widget.theme.verseNumberColor),
                    children: [customMarker],
                  )
                  : customMarker;
        } else {
          verseNumberSpan = TextSpan(
            text: getVerseNumberQCF(surah, v),
            recognizer: recognizer,
            style: TextStyle(
              fontFamily: pageFont,
              package: 'fastaqim_quran',
              color: widget.theme.verseNumberColor,
              height: widget.theme.verseNumberHeight * widget.h,
              backgroundColor:
                  widget.theme.verseNumberBackgroundColor ?? verseBgColor,
            ),
          );
        }

        final verseText = getVerseQCF(surah, v, verseEndSymbol: false);
        final renderedText =
            surah == ranges[0]['surah'] && v == ranges[0]['start']
                ? "${verseText.substring(0, 1)}\u200A${verseText.substring(1)}"
                : verseText;
        final decorateWords =
            widget.wordBackgroundColor != null ||
            widget.wordTextColor != null ||
            widget.isWordHidden != null;
        var wordPosition = 0;
        final wordSpans = <InlineSpan>[];
        if (decorateWords) {
          for (final rune in renderedText.runes) {
            final glyph = String.fromCharCode(rune);
            final isGlyph = rune >= 0xfb50 && rune <= 0xfeff;
            if (isQcfWordGlyph(widget.pageNumber, rune)) wordPosition++;
            final hideWord =
                isGlyph &&
                (widget.isWordHidden?.call(surah, v, wordPosition) ?? false);
            wordSpans.add(
              TextSpan(
                text: glyph,
                recognizer: recognizer,
                semanticsLabel: hideWord ? '' : null,
                style: TextStyle(
                  color:
                      hideWord
                          ? Colors.transparent
                          : isGlyph
                          ? widget.wordTextColor?.call(surah, v, wordPosition)
                          : null,
                  backgroundColor:
                      isGlyph
                          ? widget.wordBackgroundColor?.call(
                            surah,
                            v,
                            wordPosition,
                          )
                          : null,
                ),
              ),
            );
          }
        }
        final span = TextSpan(
          text: decorateWords ? null : renderedText,
          recognizer: recognizer,
          semanticsLabel: hidden ? '' : null,
          style:
              hidden || verseBgColor != null
                  ? TextStyle(
                    color: hidden ? Colors.transparent : null,
                    backgroundColor: verseBgColor,
                  )
                  : null,
          children: [...wordSpans, verseNumberSpan],
        );
        verseSpans.add(span);
        spanReferences[span] = (surah, v);
      }
    }

    _tapRanges.clear();
    _activeWordOffsets = null;
    var offset = 0;
    for (final span in verseSpans) {
      final end =
          offset + span.toPlainText(includeSemanticsLabels: false).length;
      final reference = spanReferences[span];
      if (reference != null) {
        _tapRanges.add((offset, end, reference.$1, reference.$2));
        final active = widget.activeWord;
        if (active != null && (active.$1, active.$2) == reference) {
          var position = 0;
          final text = span.toPlainText(includeSemanticsLabels: false);
          for (var i = 0; i < text.length; i++) {
            final code = text.codeUnitAt(i);
            if (!isQcfWordGlyph(widget.pageNumber, code)) continue;
            if (++position == active.$3) {
              // One spoken word can contain multiple printed QCF glyphs.
              // Include its continuations, not just the first glyph's advance.
              var end = i + 1;
              for (var next = end; next < text.length; next++) {
                final code = text.codeUnitAt(next);
                if (isQcfWordGlyph(widget.pageNumber, code)) break;
                if (code >= 0xfb50 && code <= 0xfeff) {
                  end = next + 1;
                } else if (code != 0x200a) {
                  break;
                }
              }
              _activeWordOffsets = (offset + i, offset + end);
              break;
            }
          }
        }
      }
      offset = end;
    }

    if (widget.activeWord != null || widget.onActiveWordBoundsChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _reportActiveWordBounds();
      });
    }
    final fontSize =
        widget.fontSize ??
        widget.theme.fontSize ??
        (isPortrait
            ? baseFontSize
            : (widget.pageNumber == 1 || widget.pageNumber == 2)
            ? 20 * widget.sp
            : baseFontSize - (17 * widget.sp));
    final baseLineHeight =
        isPortrait
            ? (widget.pageNumber == 1 || widget.pageNumber == 2)
                ? 2.2 * widget.h
                : widget.theme.verseHeight * widget.h
            : (widget.pageNumber == 1 || widget.pageNumber == 2)
            ? 4 *
                widget
                    .h // simplified based on user's manual edit evaluation
            : 4 * widget.h; // simplified based on user's manual edit evaluation
    final reading = QuranReadingZoom.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitHeight =
            widget.fitPageHeight &&
            isPortrait &&
            widget.pageNumber > 2 &&
            constraints.hasBoundedHeight;
        if (fitHeight) {
          final scaledFontSize = MediaQuery.textScalerOf(
            context,
          ).scale(fontSize);
          final inputs = (
            constraints.maxWidth,
            constraints.maxHeight,
            widget.pageNumber,
            fontSize,
            scaledFontSize,
            baseLineHeight,
            widget.fitVerticalMargin,
            widget.fitMaxExtraLineFraction,
            widget.fitMaxExtraLinePixels,
            widget.theme.verseNumberHeight,
            widget.theme.showHeader,
            widget.theme.showBasmala,
            widget.theme.customHeaderBuilder,
            widget.theme.basmalaBuilder,
            widget.theme.verseNumberBuilder,
            widget.theme.headerFontSizeLarge,
            widget.theme.headerFontSizeSmall,
            widget.theme.basmalaFontSizeLarge,
            widget.theme.basmalaFontSizeSmall,
          );
          if (_heightFitInputs != inputs) {
            _heightFitInputs = inputs;
            _baselineTextHeight = null;
            _fittedLineHeight = null;
          }
          _measureHeightFit(
            inputs,
            constraints.maxHeight,
            baseLineHeight,
            scaledFontSize,
            offset,
          );
        } else {
          _heightFitInputs = null;
        }
        final style = TextStyle(
          fontFamily: pageFont,
          package: 'fastaqim_quran',
          fontSize: fontSize,
          color: widget.theme.verseTextColor,
          height:
              fitHeight ? _fittedLineHeight ?? baseLineHeight : baseLineHeight,
          letterSpacing: widget.theme.letterSpacing,
          wordSpacing: widget.theme.wordSpacing,
        );
        final text = TextSpan(style: style, children: verseSpans);
        Widget paragraph = Text.rich(
          TextSpan(children: verseSpans),
          key: _textKey,
          style: style,
          locale: const Locale('ar'),
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
        );
        if (reading != null) {
          paragraph = QuranReflowText(
            animation:
                reading.includes(widget.pageNumber)
                    ? reading.animation
                    : const AlwaysStoppedAnimation(1.0),
            text: text,
            paragraphKey: _textKey,
            normalChild: paragraph,
            isVerseOffset:
                (offset) => _tapRanges.any(
                  (range) => offset >= range.$1 && offset < range.$2,
                ),
            onWordTap: _tapWord,
            textScaler: MediaQuery.textScalerOf(context),
            focusGlobal: reading.focusGlobal,
            scrollController:
                widget.pageNumber == reading.pageNumber
                    ? reading.scrollController
                    : null,
          );
        }
        return SingleChildScrollView(
          controller:
              reading != null && widget.pageNumber == reading.pageNumber
                  ? reading.scrollController
                  : widget.activeWord == null
                  ? null
                  : _scrollController,
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: fitHeight ? constraints.maxHeight : 0,
            ),
            child: Align(
              alignment: Alignment.center,
              heightFactor: 1,
              child: SizedBox(
                width: screenSize.width,
                child: GestureDetector(
                  onTapUp:
                      _hasLongPress(widget) &&
                              (widget.onTap != null || widget.onAyahTap != null)
                          ? (details) => _tapAt(details.localPosition)
                          : null,
                  child: paragraph,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
