# Security, resource failure and packaging audit — 2026-10-20

Scope: Python import/generation/documentation tools, publication excludes,
example platform configuration and Dart UI/network resource boundaries. Code
was reviewed without changing product files. The security skill was read;
its reference catalog has no Python CLI or Dart/Flutter guidance, so findings
use source inspection, primary documentation and isolated reproductions.

No critical remote compromise, secret exposure, ZIP path traversal, command
injection or applicable published dependency advisory was demonstrated.
Four concrete defects merit triage. P2 here means normal backlog bug priority,
not a CVSS assertion or a claim of anonymous remote exploitability.

## SEC-01 / P2 — SVG page failures poison retry and produce an unhandled error

- Product: `lib/src/warsh/warsh_page.dart:98–102`, catch at `109–112`, retry
  button at `211`.
- Resolved dependency: flutter_svg 2.3.0 `lib/src/cache.dart:81–96` stores a
  pending future and attaches a success-only `then`; an error leaves the failed
  future in `_pending` and creates an unhandled derived-future error. `clear`
  and `evict` only affect `_cache`, so clearing the public SVG cache alone does
  not fix the failed-pending entry.
- Deterministic probe: default bundled corpus, Warsh page 6; MockClient first
  returns HTTP 503 `Upstream unavailable`. UI shows retry. Change mock to return
  a valid SVG and press retry. HTTP request count remains **1**, page remains
  failed, and a `StateError` escapes to `runZonedGuarded` despite `_load` catch.
- Existing marker loaders already extract before entering flutter_svg's cache
  to permit retries, but the main artwork path lacks that workaround.
- Acceptance: after any transport/parser failure, retry actually re-fetches
  and can render the recovered resource; zero unhandled zone errors; only
  successful content enters the cache. Test network errors and non-SVG HTML.
- This is availability/recovery failure; no malicious server is required.

## SEC-02 / P2 — Default online page accepts wrong bytes and HTTP error SVG

- Product: `lib/src/warsh/warsh_page.dart:97–102`; page model omits the known
  `svgSha256`/`svgBytes` manifest fields (`warsh_mushaf.dart:109–139,351–358`).
- Probe: default Warsh page 4 with its pinned GitHub URI; return HTTP **404**
  whose body is a tiny valid SVG containing only a red square and viewBox
  `0 0 100 100`. The widget renders it as ready artwork with working Quran
  hit geometry, no spinner, no retry, no exception. No custom corpus or
  `pictureBuilder` was used.
- The stored expected SHA-256 and original viewBox do not constrain the
  displayed network document. An unexpected SVG response or corrupted source
  can therefore be presented as Quran with unrelated ayah hit targets.
- Acceptance: validate successful status and bounded bytes; retain/enforce
  known edition digest before decode/cache; reject artwork/geometry mismatch;
  test wrong digest, HTTP error SVG, wrong dimensions and successful bytes.
- Threat condition: unexpected upstream/network response or upstream breach.
  TLS/pinned commit reduce risk; neither attacker-controlled default URLs nor
  anonymous injection were shown. Related roadmap #6 is a resource download
  manager; this is a bug in the currently shipped online renderer.

## SEC-03 / P2 — No timeout or recovery for a non-completing SVG request

- Product: `lib/src/warsh/warsh_page.dart:98–102` delegates to raw
  `SvgNetworkLoader`; no package timeout, injected policy or cancel is applied.
- Probe: default Warsh page 5, MockClient returns a response future that does
  not complete. Advance widget fake time by **2 minutes**: the spinner remains
  and no retry is offered. Completing the response afterward allows cleanup.
- The dependency reads an entire `http.Response` into memory without a byte
  budget. That is source-level hardening context; no actual OOM claim is made.
- Acceptance: configurable finite deadline for page and marker requests,
  visible retry after timeout, cleanup of owned clients/subscriptions, bounded
  response handling and cancellation/discard of obsolete work. Test never
  completing and oversized streams plus page disposal while pending.
- Related roadmap #9 is general cache/prefetch/cancellation planning; this is a
  reproducible existing spinner/recovery bug.

Runtime evidence: `security_runtime_svg_test.dart` and
`security_runtime_svg_test.log`, **3/3 passing probes** asserting the defective
behavior. They are isolated under ignored build output and use only mocks.

## SEC-04 / P2 — Python optimized mode removes Quran integrity gates

- `tool/import_hafs_assets.py:49–72` uses `assert` for archive hash, row count,
  IDs and Quran source checks before writing production assets.
- Same pattern: `tool/import_warsh_assets.py:76–88,116–127,140,159` and
  `tool/generate_hafs_source_data.py:40–49,74`.
- Python `-O`, `-OO` or `PYTHONOPTIMIZE` remove these checks. A mocked archive
  with JSON `[]`, a 19-byte fake font and a fake notice is rejected normally,
  but optimized import writes them and a manifest claiming **6236 ayahs** and
  the pinned original archive SHA. The tool prints a success claim.
- Acceptance: explicit validation that raises under all optimization modes;
  invalid checksum/content must fail before any output mutation; test both
  normal and optimized interpreters. Keep source verification outside asserts.
- This is a build/source-integrity defect conditional on maintainer/CI Python
  flags, not a standalone remotely exploitable library vulnerability.
- Primary Python reference:
  https://docs.python.org/3/reference/simple_stmts.html#the-assert-statement

Clean-checkout reproduction: save the following as `probe_import_integrity.py`
in the repo root, then run `python probe_import_integrity.py` and
`python -O probe_import_integrity.py`. It performs no network access and writes
only within an automatically removed temporary directory.

```python
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import zipfile

spec = importlib.util.spec_from_file_location(
    'importer', Path.cwd() / 'tool/import_hafs_assets.py')
importer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(importer)
buffer = io.BytesIO()
with zipfile.ZipFile(buffer, 'w') as z:
    z.writestr(importer.TEXT_MEMBER, '[]')
    z.writestr(importer.FONT_MEMBER, b'not-a-verified-font')
    z.writestr(importer.README_MEMBER, b'not-a-verified-notice')
importer.urllib.request.urlopen = lambda *a, **k: io.BytesIO(buffer.getvalue())
with tempfile.TemporaryDirectory() as target:
    importer.ASSETS = Path(target)
    importer.tempfile.gettempdir = lambda: target
    try:
        importer.main()
    except AssertionError:
        print('REJECTED')
    else:
        rows = json.loads((Path(target) / 'source/hafsData_v2-0.json').read_bytes())
        manifest = json.loads((Path(target) / 'manifest.json').read_bytes())
        print('ACCEPTED', len(rows), manifest['ayahCount'])
```

Expected current output: normal `REJECTED`; optimized `ACCEPTED 0 6236`.

## Checks without findings and rejected hypotheses

- OSV public querybatch: **38 unique hosted (package,version) pairs** from both
  root/example lockfiles, **38 response entries**, no continuation tokens and
  no matching advisories. Raw compact result: `security_dependencies.json`;
  repeatable query: `security_dependencies.py`. This excludes unknown
  vulnerabilities, unhosted SDK packages and future consumer resolutions.
- SDK advisory GHSA-q739-79rh-vmvp is patched at Dart 3.11.0 / Flutter 3.41.0;
  current tested Dart 3.11.5 / Flutter 3.41.9 are newer. This is not a package
  vulnerability. Official advisory:
  https://github.com/dart-lang/sdk/security/advisories/GHSA-q739-79rh-vmvp
- No credential-looking private material was found by tracked-source filename
  and pattern scans. Only documentation mentions of tokens/secrets matched.
  This is targeted detection, not proof that arbitrary secrets never exist.
- ZIP importers use `ZipFile.read` on constant explicit member names and never
  extract ZIP paths; no ZIP slip/write traversal was identified. Script write
  relatives are internal constants, not downloaded paths or user arguments.
- Source URLs are fixed HTTPS and Warsh GitHub paths pin a commit; caller
  supplied clients/base URLs/art builders are documented trusted extension
  points. No standalone SSRF finding is supported.
- `build_docs.py` invokes subprocess with an argument list and no shell; local
  document links check resolved source membership inside ROOT before rewrite.
  No command injection or outside-root guide copying was demonstrated.
- XML input in normal Warsh importing is hash-checked before parse. No external
  entity/SSRF finding was demonstrated. Byte budgets remain useful hardening.
- Android INTERNET exists in main; macOS network.client exists in DebugProfile
  and Release entitlements. No missing production network permission found.
  Example debug signing and debug-only JIT/server entitlements are expected
  template behavior and were not escalated as product vulnerabilities.
- `.pubignore` excludes build/coverage/generated docs, lockfiles, local
  configs, .env files, signing keys, service credentials and logs; no concrete
  publication leak was found by this review.

Upstream source supporting network/cache behavior:
https://github.com/flutter/packages/blob/main/third_party/packages/flutter_svg/lib/src/cache.dart
https://github.com/flutter/packages/blob/main/third_party/packages/flutter_svg/lib/src/loaders.dart

