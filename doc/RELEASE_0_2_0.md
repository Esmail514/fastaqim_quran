# Release review — fastaqim_quran 0.2.0

Comparison base: GitHub `main` at
[`dc85036f6d9f145bc1f0d1697c5754cf21dfefd7`](https://github.com/Esmail514/fastaqim_quran/commit/dc85036f6d9f145bc1f0d1697c5754cf21dfefd7).
The latest hosted version before this release was `0.1.0`, published
2026-10-18. The release keeps the existing package name and repository.

## Changes since 0.1.0

| Area | New behavior |
| --- | --- |
| Paging | Optional facing-page spreads and correct page preservation when changing layouts/controllers |
| Performance | Live keep-alive position updates and page-scoped visibility changes without rebuilding retained Quran paragraphs |
| Reading zoom | Caller-owned `QuranReadingZoom` animates Hafs words into enlarged lines without replacing source strings |
| Word tracking | 1-based word decorations/visibility and full painted-word bounds, including attached QCF signs |
| Warsh | Optional original line boundaries, active-ayah bounds, lazy hidden-marker loading and cache cleanup |
| Short viewports | Opt-in `fitPageWidth` scrolls full-width fixed artwork and keeps loading placeholders bounded |
| Height fitting | Configurable margins/spacing caps; default verse line height changes from 2.2 to 1.85 |
| Artwork | Three decorative frame/page-number PNGs are refreshed |

Original Hafs/Warsh source corpora, page geometry and all font files retain
their GitHub bytes. The new QCF sign table is derived metadata, not a replacement
Quran text. Existing licenses, notices, use policy and publication history stay
in place. Pre-existing October review/roadmap documents remain dated history.

## Issue found during this review

Switching between single-page/spread layouts reused the previous ScrollPosition
index, which identifies a different printed page in the new layout. Simultaneous
external-to-internal controller changes also allocated an unnecessary controller.
Two regression cases failed before the fix. The corrected pager separates layout
positions, creates one owned controller, preserves the printed page and leaves
caller-owned controllers usable. A third regression verifies full-width Warsh
scrolling and lower-ayah tap coordinates.

## Compatibility and validation

New features are optional. Imports and existing constructors remain available.
For the old default spacing, pass `QcfThemeData(verseHeight: 2.2)`.
External spread controllers use zero-based spread indices; hosts own conversion
and disposal. See [migration](MIGRATION.md) and [API](API.md).

Verification uses Flutter 3.47.7 / Dart 3.13.5 on Windows. It covers 117 package
tests, including glyph preservation across all 604 Hafs pages, and the example
widget test. Package/example analyzers report no issues. Final publication and
hosted archive verification are recorded in [validation](VALIDATION.md) and
[publication history](PUBLISHED_RELEASE.md); minimum-SDK and physical-device
coverage are not claimed by these results.
