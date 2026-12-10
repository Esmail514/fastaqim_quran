import 'package:flutter/material.dart';

import 'qcf_theme_data.dart';
import 'qcf_page.dart';
import 'data/fastaqim_quran.dart';
import 'riwayah.dart';
import 'warsh/warsh_mushaf.dart';
import 'warsh/warsh_page.dart';

/// A horizontally swipeable Quran mushaf using internal QCF fonts.
///
/// - Uses `pageData` to determine surah/verse ranges for each page.
/// - Renders each page with `QcfPage` using the selected narration's assets.
/// - Supports RTL page order through `Directionality.rtl`.
/// - Memory-efficient: only the `±windowSize` pages around the current page
///   are kept alive in the widget tree; all others are freed automatically.
class PageviewQuran extends StatefulWidget {
  /// 1-based initial page number (1..604)
  final int initialPageNumber;
  final QuranRiwayah riwayah;
  final WarshMushaf? warshMushaf;
  final WarshPagePictureBuilder? warshPagePictureBuilder;

  /// Optional placeholder for each Warsh page until its artwork is ready.
  final WidgetBuilder? warshLoadingBuilder;
  final ValueChanged<QuranAyahReference>? onAyahTap;

  /// Optional external controller. If not provided, an internal one is created.
  final PageController? controller;

  //sp (adding 1.sp to get the ratio of screen size for responsive font design)
  final double sp;

  //h (adding 1.h to get the ratio of screen size for responsive font design)
  final double h;

  /// Opt in to bounded vertical spacing for Hafs portrait pages.
  final bool fitPageHeight;

  /// Keep fixed artwork at full width in short viewports, scrolling vertically.
  final bool fitPageWidth;

  /// Top + bottom margin to leave clear when [fitPageHeight] expands spacing.
  final double fitVerticalMargin;

  /// Upper bound on line-height expansion ratio used by [fitPageHeight].
  final double fitMaxExtraLineFraction;

  /// Upper bound on added logical pixels per line used by [fitPageHeight].
  final double fitMaxExtraLinePixels;

  /// Optional callback when page changes. Provides 1-based page number.
  final ValueChanged<int>? onPageChanged;

  /// Optional override font size passed to each `QcfVerse`.
  final double? fontSize;

  /// Optional theme configuration for customizing all visual aspects.
  /// If null, uses default theme values.
  final QcfThemeData? theme;

  /// Verse text color.
  /// DEPRECATED: Use theme.verseTextColor instead.
  final Color textColor;

  /// Background color for the whole page container.
  /// DEPRECATED: Use theme.pageBackgroundColor instead.
  final Color pageBackgroundColor;

  /// Optional callback to get background color for individual verses.
  /// DEPRECATED: Use theme.verseBackgroundColor instead.
  /// Returns a Color for the verse, or null for no background color.
  /// Useful for highlighting selected verses.
  final Color? Function(int surahNumber, int verseNumber)? verseBackgroundColor;

  /// Hide an ayah's text without changing its layout or tap targets.
  /// Hafs keeps its end marker; Warsh outlines the original ayah region.
  final bool Function(int surahNumber, int verseNumber)? isVerseHidden;

  /// Page-scoped visibility, including separate fragments of continued ayahs.
  /// When present, takes precedence over [isVerseHidden].
  final bool Function(int page, int surah, int verse)? isPageVerseHidden;

  /// Listen to changes in one page without rebuilding the PageView or its
  /// other retained pages. The caller owns these listenables.
  final Listenable? Function(int page)? pageListenable;

  /// Page-aware short taps. When present, takes precedence over [onTap].
  final void Function(int page, int surah, int verse)? onPageAyahTap;

  /// Long-press callbacks that include the pressed verse info.
  final void Function(int surahNumber, int verseNumber)? onLongPress;
  final void Function(int surahNumber, int verseNumber)? onLongPressUp;
  final void Function(int surahNumber, int verseNumber)? onLongPressCancel;
  final void Function(
    int surahNumber,
    int verseNumber,
    LongPressStartDetails details,
  )?
  onLongPressDown;

  /// Callback when a verse is tapped.
  final void Function(int surahNumber, int verseNumber)? onTap;

  /// Custom scroll physics for the PageView (e.g., BouncingScrollPhysics, ClampingScrollPhysics).
  final ScrollPhysics? physics;

  /// Number of pages to keep alive on each side of the current page.
  /// Total cached window = 2 * windowSize + 1.
  /// Default is 5 (keeps 11 pages in memory at most).
  final int windowSize;

  /// Render two pages side-by-side like an authentic open book (مصحف مفتوح).
  /// Right page is odd (1, 3, 5...), left page is even (2, 4, 6...).
  final bool isSpreadMode;

  const PageviewQuran({
    super.key,
    this.initialPageNumber = 1,
    this.riwayah = QuranRiwayah.hafs,
    this.warshMushaf,
    this.warshPagePictureBuilder,
    this.warshLoadingBuilder,
    this.onAyahTap,
    this.controller,
    this.onPageChanged,
    this.fontSize,
    this.sp = 1,
    this.h = 1,
    this.fitPageHeight = false,
    this.fitPageWidth = false,
    this.fitVerticalMargin = 0.0,
    this.fitMaxExtraLineFraction = 0.12,
    this.fitMaxExtraLinePixels = 6.0,
    this.theme,
    this.textColor = const Color(0xFF000000),
    this.pageBackgroundColor = const Color(0xFFFFFFFF),
    this.verseBackgroundColor,
    this.isVerseHidden,
    this.isPageVerseHidden,
    this.pageListenable,
    this.onPageAyahTap,
    this.onLongPress,
    this.onLongPressUp,
    this.onLongPressCancel,
    this.onLongPressDown,
    this.onTap,
    this.physics,
    this.windowSize = 5,
    this.isSpreadMode = false,
  }) : assert(initialPageNumber >= 1 && initialPageNumber <= totalPagesCount);

  @override
  State<PageviewQuran> createState() => _PageviewQuranState();
}

class _PageviewQuranState extends State<PageviewQuran> {
  PageController? _internalController;
  late final ValueNotifier<int> _currentPage;

  PageController get _controller => widget.controller ?? _internalController!;

  bool get _ownsController => widget.controller == null;

  @override
  void initState() {
    super.initState();
    _currentPage = ValueNotifier(
      widget.controller == null
          ? widget.initialPageNumber
          : (widget.isSpreadMode
              ? widget.controller!.initialPage * 2 + 1
              : widget.controller!.initialPage + 1),
    );
    if (_ownsController) {
      _internalController = PageController(
        initialPage:
            widget.isSpreadMode
                ? (widget.initialPageNumber - 1) ~/ 2
                : widget.initialPageNumber - 1,
      );
    }
  }

  @override
  void didUpdateWidget(PageviewQuran oldWidget) {
    super.didUpdateWidget(oldWidget);
    final layoutChanged = oldWidget.isSpreadMode != widget.isSpreadMode;
    if (_ownsController &&
        (oldWidget.controller != widget.controller || layoutChanged)) {
      _internalController?.dispose();
      _internalController = PageController(
        initialPage:
            widget.isSpreadMode
                ? (_currentPage.value - 1) ~/ 2
                : _currentPage.value - 1,
        // Saved offsets refer to page indices in the previous layout.
        keepPage: !layoutChanged,
      );
    } else if (oldWidget.controller != widget.controller) {
      _internalController?.dispose();
      _internalController = null;
    }
  }

  @override
  void dispose() {
    _internalController?.dispose();
    _currentPage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveTheme = widget.theme ?? const QcfThemeData();
    final totalPages =
        widget.riwayah == QuranRiwayah.warsh
            ? widget.warshMushaf?.pageCount ?? totalPagesCount
            : totalPagesCount;
    final isSpread = widget.isSpreadMode;
    final spreadCount = (totalPages / 2).ceil();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: widget.theme?.pageBackgroundColor ?? widget.pageBackgroundColor,
        child: PageView.builder(
          // A new layout must not absorb the old ScrollPosition's page index.
          key: ValueKey(widget.isSpreadMode),
          physics: widget.physics,
          controller: _controller,
          reverse: false, // right-to-left paging order
          // Disable implicit preloading — we manage the cache window ourselves.
          allowImplicitScrolling: false,
          itemCount: isSpread ? spreadCount : totalPages,
          onPageChanged: (index) {
            final newPage = isSpread ? (index * 2 + 1) : (index + 1); // 1-based
            // Only keep-alive eligibility changes. Retained Quran paragraphs
            // do not need rebuilding when a different page becomes current.
            _currentPage.value = newPage;
            widget.onPageChanged?.call(newPage);
          },
          itemBuilder: (context, index) {
            final pageVisibility = widget.isPageVerseHidden;
            final pageTap = widget.onPageAyahTap;

            Widget buildSinglePage(int pageNumber) {
              if (pageNumber < 1 || pageNumber > totalPages) {
                return const SizedBox.shrink();
              }
              Widget buildPage(BuildContext context) => QcfPage(
                pageNumber: pageNumber,
                riwayah: widget.riwayah,
                warshMushaf: widget.warshMushaf,
                warshPagePictureBuilder: widget.warshPagePictureBuilder,
                warshLoadingBuilder: widget.warshLoadingBuilder,
                onAyahTap: widget.onAyahTap,
                currentPage: _currentPage.value,
                currentPageListenable: _currentPage,
                windowSize: widget.windowSize,
                fontSize: widget.fontSize,
                verseBackgroundColor: widget.verseBackgroundColor,
                isVerseHidden:
                    pageVisibility == null
                        ? widget.isVerseHidden
                        : (surah, verse) =>
                            pageVisibility(pageNumber, surah, verse),
                onLongPress: widget.onLongPress,
                onLongPressUp: widget.onLongPressUp,
                onLongPressCancel: widget.onLongPressCancel,
                onLongPressDown: widget.onLongPressDown,
                onTap:
                    pageTap == null
                        ? widget.onTap
                        : (surah, verse) => pageTap(pageNumber, surah, verse),
                sp: widget.sp,
                h: widget.h,
                fitPageHeight: widget.fitPageHeight,
                fitPageWidth: widget.fitPageWidth,
                fitVerticalMargin: widget.fitVerticalMargin,
                fitMaxExtraLineFraction: widget.fitMaxExtraLineFraction,
                fitMaxExtraLinePixels: widget.fitMaxExtraLinePixels,
                theme: effectiveTheme,
              );
              final changes = widget.pageListenable?.call(pageNumber);
              return RepaintBoundary(
                child:
                    changes == null
                        ? buildPage(context)
                        : ListenableBuilder(
                          listenable: changes,
                          builder: (context, _) => buildPage(context),
                        ),
              );
            }

            final spineColor = (widget.theme?.verseTextColor ?? Colors.black);
            final Widget pageWidget;

            if (!isSpread) {
              pageWidget = buildSinglePage(index + 1);
            } else {
              // In authentic printed Mushaf (RTL):
              // Right page is odd (2*index + 1): 1, 3, 5, 7...
              // Left page is even (2*index + 2): 2, 4, 6, 8...
              final rightPageNum = index * 2 + 1;
              final leftPageNum = index * 2 + 2;

              pageWidget = Row(
                textDirection: TextDirection.rtl,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder:
                          (context, constraints) => MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              size: Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              ),
                            ),
                            child: buildSinglePage(rightPageNum),
                          ),
                    ),
                  ),
                  // Authentic center spine crease / divider with book fold shadow
                  Container(
                    width: 6.0,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          spineColor.withValues(alpha: 0.02),
                          spineColor.withValues(alpha: 0.12),
                          spineColor.withValues(alpha: 0.02),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 1.0,
                        color: spineColor.withValues(alpha: 0.22),
                      ),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder:
                          (context, constraints) => MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              size: Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              ),
                            ),
                            child: buildSinglePage(leftPageNum),
                          ),
                    ),
                  ),
                ],
              );
            }

            return pageWidget;
          },
        ),
      ),
    );
  }
}
