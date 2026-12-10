import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// QCF's RTL selection advances can differ from its painted word positions.
/// Paint an offscreen background mask using the original shaping and layout.
/// This never replaces or modifies the visible Quran paragraph.
Future<Rect?> measureQcfWordBounds(
  RenderParagraph paragraph,
  TextRange range,
) async {
  var offset = 0;
  final placeholders = <WidgetSpan>[];
  InlineSpan mask(InlineSpan span) {
    if (span is WidgetSpan) {
      offset++;
      placeholders.add(span);
      return span;
    }
    final text = span as TextSpan;
    final value = text.text ?? '';
    final start = offset;
    offset += value.length;
    final from = (range.start - start).clamp(0, value.length);
    final to = (range.end - start).clamp(from, value.length);
    final style = (text.style ?? const TextStyle()).copyWith(
      foreground: Paint()..color = Colors.transparent,
      background: Paint()..color = Colors.transparent,
      decorationColor: Colors.transparent,
    );
    return TextSpan(
      style: style,
      children: [
        if (from > 0) TextSpan(text: value.substring(0, from)),
        if (to > from)
          TextSpan(
            text: value.substring(from, to),
            style: TextStyle(background: Paint()..color = Colors.white),
          ),
        if (to < value.length) TextSpan(text: value.substring(to)),
        for (final child in text.children ?? <InlineSpan>[]) mask(child),
      ],
    );
  }

  final painter = TextPainter(
    text: mask(paragraph.text),
    textDirection: paragraph.textDirection,
    textAlign: paragraph.textAlign,
    textScaler: paragraph.textScaler,
    locale: paragraph.locale,
    textHeightBehavior: paragraph.textHeightBehavior,
    strutStyle: paragraph.strutStyle,
  );
  final children = <RenderBox>[];
  paragraph.visitChildren((child) {
    if (child is RenderBox) children.add(child);
  });
  painter.setPlaceholderDimensions([
    for (var i = 0; i < placeholders.length; i++)
      PlaceholderDimensions(
        size: children[i].size,
        alignment: placeholders[i].alignment,
        baseline: placeholders[i].baseline,
        baselineOffset: 0,
      ),
  ]);
  painter.layout(
    minWidth: paragraph.size.width,
    maxWidth: paragraph.size.width,
  );
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Offset.zero);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    paragraph.size.width.ceil(),
    paragraph.size.height.ceil(),
  );
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    var left = image.width, top = image.height, right = 0, bottom = 0;
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        if (data.getUint8((y * image.width + x) * 4 + 3) < 128) continue;
        if (x < left) left = x;
        if (y < top) top = y;
        if (x + 1 > right) right = x + 1;
        if (y + 1 > bottom) bottom = y + 1;
      }
    }
    return right > left && bottom > top
        ? Rect.fromLTRB(
          left.toDouble(),
          top.toDouble(),
          right.toDouble(),
          bottom.toDouble(),
        )
        : null;
  } finally {
    image.dispose();
    picture.dispose();
    painter.dispose();
  }
}
