import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Reading magnification changes word layout, never the Quran source strings.
class QuranReadingZoom extends InheritedWidget {
  const QuranReadingZoom({
    super.key,
    required this.animation,
    required this.pageNumber,
    required this.scrollController,
    required super.child,
    this.isSpreadMode = false,
    this.focusGlobal,
  });

  final Animation<double> animation;
  final int pageNumber;
  final bool isSpreadMode;
  final ScrollController scrollController;
  final Offset? focusGlobal;

  bool includes(int page) =>
      page == pageNumber || (isSpreadMode && page == pageNumber + 1);

  static QuranReadingZoom? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QuranReadingZoom>();

  @override
  bool updateShouldNotify(QuranReadingZoom oldWidget) =>
      animation != oldWidget.animation ||
      pageNumber != oldWidget.pageNumber ||
      isSpreadMode != oldWidget.isSpreadMode ||
      focusGlobal != oldWidget.focusGlobal ||
      scrollController != oldWidget.scrollController;
}

/// Interpolates word positions between the printed paragraph and larger lines.
/// Its unchanged normal child remains the renderer at the original size.
class QuranReflowText extends StatefulWidget {
  const QuranReflowText({
    super.key,
    required this.animation,
    required this.text,
    required this.paragraphKey,
    required this.normalChild,
    required this.isVerseOffset,
    required this.onWordTap,
    this.scrollController,
    this.focusGlobal,
    this.textScaler = TextScaler.noScaling,
  });

  final Animation<double> animation;
  final TextSpan text;
  final GlobalKey paragraphKey;
  final Widget normalChild;
  final bool Function(int offset) isVerseOffset;
  final ValueChanged<int> onWordTap;
  final ScrollController? scrollController;
  final Offset? focusGlobal;
  final TextScaler textScaler;

  @override
  State<QuranReflowText> createState() => _QuranReflowTextState();
}

class _QuranReflowTextState extends State<QuranReflowText> {
  _WordLayout? _layout;
  _WordTokens? _wordTokens;
  List<PlaceholderDimensions>? _placeholders;
  double? _width;
  Offset? _focusLocal;
  bool _initialFrameRequested = false;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_fontsChanged);
  }

  void _fontsChanged() {
    if (mounted) setState(() => _layout = null);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_fontsChanged);
    super.dispose();
  }

  @override
  void didUpdateWidget(QuranReflowText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text.compareTo(oldWidget.text) != RenderComparison.identical ||
        widget.textScaler != oldWidget.textScaler) {
      _layout = null;
      _wordTokens = null;
    }
    if (widget.focusGlobal != oldWidget.focusGlobal) {
      _captureFocus();
    }
  }

  RenderParagraph? get _paragraph {
    final render = widget.paragraphKey.currentContext?.findRenderObject();
    return render is RenderParagraph && render.hasSize ? render : null;
  }

  void _captureFocus() {
    final paragraph = _paragraph;
    final focus = widget.focusGlobal;
    if (paragraph != null && focus != null) {
      _focusLocal = paragraph.globalToLocal(focus);
    }
  }

  void _capturePlaceholders() {
    final paragraph = _paragraph;
    if (paragraph == null) return;
    final dimensions = <PlaceholderDimensions>[];
    paragraph.visitChildren((render) {
      if (render is! RenderBox || !render.hasSize) return;
      final parent = render.parentData;
      final span = parent is TextParentData ? parent.span : null;
      dimensions.add(
        PlaceholderDimensions(
          size: render.size,
          alignment: span?.alignment ?? PlaceholderAlignment.bottom,
          baseline: span?.baseline,
          baselineOffset:
              span?.alignment != PlaceholderAlignment.baseline
                  ? null
                  : render.getDryBaseline(render.constraints, span!.baseline!),
        ),
      );
    });
    _placeholders = dimensions;
    _captureFocus();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (_width != constraints.maxWidth) {
        _width = constraints.maxWidth;
        _layout = null;
      }
      return AnimatedBuilder(
        animation: widget.animation,
        builder: (context, _) {
          final scale = widget.animation.value;
          if (scale <= 1.00001) {
            _layout = null;
            _initialFrameRequested = false;
            return widget.normalChild;
          }
          _capturePlaceholders();
          final tokens =
              _wordTokens ??= _tokens(widget.text, widget.isVerseOffset);
          if (_placeholders == null &&
              tokens.words.any((t) => t.widget != null)) {
            if (!_initialFrameRequested) {
              _initialFrameRequested = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() {});
              });
            }
            return widget.normalChild;
          }
          final layout =
              _layout ??= _WordLayout.measure(
                tokens,
                widget.text,
                constraints.maxWidth,
                _placeholders ?? const [],
                widget.textScaler,
                widget.onWordTap,
              );
          final progress = ((scale - 1) / .6).clamp(0.0, 1.0);
          _anchorReading(layout, progress);
          return Flow(
            key: const ValueKey('quran_word_reflow'),
            delegate: _WordFlow(layout, progress),
            children: layout.children,
          );
        },
      );
    },
  );

  void _anchorReading(_WordLayout layout, double progress) {
    final controller = widget.scrollController;
    final focus = _focusLocal;
    if (controller == null ||
        focus == null ||
        widget.animation.status != AnimationStatus.forward) {
      return;
    }
    final index = layout.closestWord(focus);
    if (index == null) return;
    final delta = layout.end[index].dy - layout.start[index].dy;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !controller.hasClients ||
          controller.positions.length != 1) {
        return;
      }
      final position = controller.position;
      final offset = (delta * progress).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((position.pixels - offset).abs() > .1) controller.jumpTo(offset);
    });
  }
}

class _Word {
  _Word(
    this.text,
    this.style,
    this.recognizer,
    this.start,
    this.end,
    this.targetStart,
    this.targetEnd, {
    this.widget,
  });
  final String text;
  final TextStyle style;
  final GestureRecognizer? recognizer;
  final int start;
  final int end;
  final int targetStart;
  final int targetEnd;
  final Widget? widget;
  bool get visible => widget != null || text.trim().isNotEmpty;
}

class _WordTokens {
  _WordTokens(this.words, this.target);
  final List<_Word> words;
  final TextSpan target;
}

_WordTokens _tokens(TextSpan text, bool Function(int) isVerseOffset) {
  final words = <_Word>[];
  final target = <InlineSpan>[];
  var sourceOffset = 0;
  var targetOffset = 0;
  void visit(
    InlineSpan span,
    TextStyle inherited,
    GestureRecognizer? recognizer,
  ) {
    if (span is WidgetSpan) {
      words.add(
        _Word(
          '',
          inherited,
          null,
          sourceOffset,
          sourceOffset + 1,
          targetOffset,
          targetOffset + 1,
          widget: span.child,
        ),
      );
      sourceOffset++;
      targetOffset++;
      target.add(span);
    } else if (span is TextSpan) {
      final style = inherited.merge(span.style);
      final gesture = span.recognizer ?? recognizer;
      final value = span.text ?? '';
      // Each page-font character is an entire Quran word, never a letter.
      final pieces =
          style.fontFamily?.contains('QCF_P') == true
              ? value.split('')
              : RegExp(r'\S+|\s+').allMatches(value).map((m) => m.group(0)!);
      for (final piece in pieces) {
        final softNewline = piece.contains('\n') && isVerseOffset(sourceOffset);
        final displayed = softNewline ? '\u200b' : piece;
        final breakAfter =
            style.fontFamily?.contains('QCF_P') == true &&
            piece.trim().isNotEmpty;
        words.add(
          _Word(
            piece,
            style,
            gesture,
            sourceOffset,
            sourceOffset + piece.length,
            targetOffset,
            targetOffset + displayed.length,
          ),
        );
        target.add(TextSpan(text: displayed, style: style));
        sourceOffset += piece.length;
        targetOffset += displayed.length;
        if (breakAfter) {
          target.add(const TextSpan(text: '\u200b'));
          targetOffset++;
        }
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style, gesture);
      }
    }
  }

  visit(text, const TextStyle(), null);
  return _WordTokens(words, TextSpan(style: text.style, children: target));
}

class _WordLayout {
  _WordLayout(
    this.start,
    this.end,
    this.sizes,
    this.children,
    this.startHeight,
    this.endHeight,
    this.placeholders,
  );
  final List<Offset> start;
  final List<Offset> end;
  final List<Size> sizes;
  final List<Widget> children;
  final double startHeight;
  final double endHeight;
  final List<bool> placeholders;

  static _WordLayout measure(
    _WordTokens tokens,
    TextSpan text,
    double width,
    List<PlaceholderDimensions> dimensions,
    TextScaler scaler,
    ValueChanged<int> onWordTap,
  ) {
    TextPainter painter(TextSpan span, double factor) => TextPainter(
      text: span,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      textScaler: TextScaler.linear(
        scaler.scale(text.style?.fontSize ?? 20) /
            (text.style?.fontSize ?? 20) *
            factor,
      ),
      locale: const Locale('ar'),
    )..setPlaceholderDimensions(dimensions);
    final normal = painter(text, 1)..layout(maxWidth: width);
    final enlarged = painter(tokens.target, 1.6)..layout(maxWidth: width);
    final normalLines = normal.computeLineMetrics();
    final enlargedLines = enlarged.computeLineMetrics();
    final start = <Offset>[];
    final end = <Offset>[];
    final children = <Widget>[];
    final sizes = <Size>[];
    final placeholders = <bool>[];
    var placeholder = 0;
    double baseline(List<ui.LineMetrics> lines, ui.TextBox box) =>
        lines
            .reduce(
              (a, b) =>
                  (a.baseline - box.bottom).abs() <
                          (b.baseline - box.bottom).abs()
                      ? a
                      : b,
            )
            .baseline;
    for (final word in tokens.words) {
      if (!word.visible) continue;
      final a = normal.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      final b = enlarged.getBoxesForSelection(
        TextSelection(
          baseOffset: word.targetStart,
          extentOffset: word.targetEnd,
        ),
      );
      if (a.isEmpty || b.isEmpty) continue;
      if (word.widget != null) {
        final size = dimensions[placeholder++].size;
        start.add(Offset(a.first.left, a.first.top));
        end.add(Offset(b.first.left, b.first.top));
        sizes.add(size);
        placeholders.add(true);
        children.add(word.widget!);
      } else {
        final style = word.style.copyWith(height: 1);
        final metrics = TextPainter(
          text: TextSpan(text: word.text, style: style),
          textDirection: TextDirection.rtl,
          textScaler: scaler,
        )..layout();
        final wordBaseline = metrics.computeLineMetrics().first.baseline;
        start.add(
          Offset(a.first.left, baseline(normalLines, a.first) - wordBaseline),
        );
        end.add(
          Offset(
            b.first.left,
            baseline(enlargedLines, b.first) - wordBaseline * 1.6,
          ),
        );
        sizes.add(metrics.size);
        placeholders.add(false);
        children.add(
          GestureDetector(
            key: ValueKey('quran_reflow_word_${word.start}'),
            onTap: () => onWordTap(word.start),
            child: RichText(
              textDirection: TextDirection.rtl,
              textScaler: scaler,
              locale: const Locale('ar'),
              text: TextSpan(
                text: word.text,
                style: style,
                recognizer: word.recognizer,
                semanticsLabel: style.color == Colors.transparent ? '' : null,
              ),
            ),
          ),
        );
        metrics.dispose();
      }
    }
    final result = _WordLayout(
      start,
      end,
      sizes,
      children,
      normal.height,
      enlarged.height,
      placeholders,
    );
    normal.dispose();
    enlarged.dispose();
    return result;
  }

  int? closestWord(Offset focus) {
    int? best;
    var distance = double.infinity;
    for (var index = 0; index < start.length; index++) {
      if (placeholders[index]) continue;
      final candidate =
          (start[index] + sizes[index].center(Offset.zero) - focus)
              .distanceSquared;
      if (candidate < distance) {
        best = index;
        distance = candidate;
      }
    }
    return best;
  }
}

class _WordFlow extends FlowDelegate {
  _WordFlow(this.layout, this.progress);
  final _WordLayout layout;
  final double progress;

  @override
  Size getSize(BoxConstraints constraints) => Size(
    constraints.maxWidth,
    ui.lerpDouble(layout.startHeight, layout.endHeight, progress)!,
  );

  @override
  BoxConstraints getConstraintsForChild(
    int index,
    BoxConstraints constraints,
  ) => BoxConstraints.tight(layout.sizes[index]);

  @override
  void paintChildren(FlowPaintingContext context) {
    for (var index = 0; index < context.childCount; index++) {
      final point =
          Offset.lerp(layout.start[index], layout.end[index], progress)!;
      final scale = layout.placeholders[index] ? 1.0 : 1 + .6 * progress;
      context.paintChild(
        index,
        transform: Matrix4.translationValues(point.dx, point.dy, 0)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }
  }

  @override
  bool shouldRepaint(_WordFlow oldDelegate) =>
      layout != oldDelegate.layout || progress != oldDelegate.progress;

  @override
  bool shouldRelayout(_WordFlow oldDelegate) => shouldRepaint(oldDelegate);
}
