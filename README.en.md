# libreoffice-ohos

[中文](<README.md>) | English

**An unofficial native, headless LibreOffice-based document engine for HarmonyOS.**
A command-line process for AI agents, scripts and local batch processing: document conversion, page rendering and spreadsheet recalculation.
This is not a desktop office suite, a HAP application or an official build from The Document Foundation.

> **Status: public candidate; not publicly released.**
> This directory contains build recipes, patches, documentation and test inputs—not downloadable engine binaries.
> Complete corresponding source, third-party license texts and the actual resource inventory are still being assembled.
> **A clean rebuild has not been completed.** Historical references to a “clean-tree delivery build” do not establish reproducible clean rebuilding.
> No repository download address or Release link is offered for assets that are not publicly available.

## Who this is for

- Tool developers who need local DOCX-to-PDF conversion on a HarmonyOS PC.
- AI agents, automation scripts and batch processors that integrate document capabilities through a process boundary.
- Developers studying LibreOffice adaptation to aarch64, musl and the HarmonyOS execution environment.

For interactive editing, windows, menus, macros or a desktop office interface, use an appropriate desktop application.
UNO and LibreOfficeKit are internal implementation details here; there is no general-purpose caller-facing UNO API or network service.
The worker does not accept desktop `soffice --headless --convert-to` arguments.

## What has been verified

These are summaries of existing test records, not compatibility guarantees for arbitrary documents or devices.

| Environment | Verified work | Scope |
|---|---|---|
| HarmonyOS PC hardware | Six DOCX files converted to PDF; page counts 2/2/2/3/3/24 | This input set, not a complete format-compatibility suite |
| HarmonyOS PC hardware | Explicit CJK font registration, signed execution and static ELF properties | Substitute fonts can still change layout |
| qemu-aarch64 | DOCX → txt/docx/odt, XLSX → csv, PPTX → PDF | Not evidence of hardware acceptance for those formats |
| qemu-aarch64 | Recalculation with XLSX/ODS output; sample cached value 999 → 7 | Not coverage of all formulas, external links or macros |
| qemu-aarch64 | DOCX page rendering and PDF → RGBA tiles | PDF checks also covered dimensions, colors and cropping |
| qemu-aarch64 | Twenty negative CLI cases returned valid JSON and exit code 1 | Not proof that every possible error is crash-free |

Historical regression records also report object-level agreement for 7/7 outputs after timestamp normalization.
That establishes agreement between the tested outputs, not universal fidelity to Microsoft Office or desktop LibreOffice.
Raw acceptance, performance and debugging records are not included in this public candidate.
Their findings and conditions are summarized here instead of linking to missing evidence.
Test expectations are in [testdata](<testdata/expected-pages.json>).

## Why this approach

1. **Native local processing:** document operations do not require a network connection or a system installation of LibreOffice or WPS.
2. **Fully static worker:** inspected ELF files have no `DT_NEEDED` or `PT_INTERP`, reducing dynamic-loader and per-library signing requirements.
3. **Straightforward integration:** use `spawn(executable, argv)`; conversion writes files and reports JSON status.
4. **Process isolation:** each operation runs in its own process, whose resources the OS reclaims on exit; callers control concurrency.
5. **Reviewable adaptation:** a pinned upstream baseline, patches and recipes describe the changes, rather than presenting the engine as a rewrite.

**“Fully static” describes the worker, not the whole distribution.**
Execution still requires the matching `lo/` resource tree, readable inputs, writable profile/output directories and explicit font files.
Whether historical shared-library files remain in a resource tree must be checked against the actual package inventory.
The absence of worker dynamic dependencies does not answer that inventory question.
This is neither a single-file distribution nor a zero-dependency product.

## Quick start

This section is for users who already have a matching signed binary and resource tree; it is not a download or installation promise.
Run from the system terminal on a HarmonyOS PC.
Other application sandboxes, service launch methods and devices require separate verification.
Do not place the executable under `/tmp`; existing records found execution unavailable there.

### 1. Prepare the layout

```text
$HOME/lo-engine/
├── bin/dsoffice        # signed aarch64 static worker
└── lo/
    ├── program/       # target of --program-directory
    ├── share/
    ├── presets/
    └── ...            # retain matching resources, not just program
```

The repository does not contain this runtime payload.
See the [build recipe](<build-recipe/README.md>) and [release documentation](<release/RELEASE.md>) for background.
Do not strip, patch or otherwise change the binary after signing: finish byte modifications, sign, then package.
Execution validation through `.codesign` is distinct from authenticating the publisher.

### 2. Convert DOCX to PDF with explicit fonts

Change the input path and confirm that the example font files exist on the target device.
`$HOME` must expand to an absolute path; use absolute paths for all file and directory arguments.

```sh
BASE="$HOME/lo-engine"
INPUT="$HOME/work/input.docx"
OUTPUT="$HOME/work/output-first.pdf"
PROFILE="$HOME/work/lo-profile"
mkdir -p "$PROFILE" "$(dirname "$OUTPUT")"
# The output must not exist. Use a new name when repeating a run.
test ! -e "$OUTPUT" || { printf '%s\n' 'Choose a new output path'; exit 1; }
"$BASE/bin/dsoffice" --operation convert \
  --program-directory "$BASE/lo/program" \
  --input-path "$INPUT" --output-path "$OUTPUT" \
  --profile-directory "$PROFILE" --format pdf \
  --font-file /system/fonts/NotoSansCJK-Regular.ttc \
  --font-file /system/fonts/NotoSerifCJK-Regular.ttc \
  --max-output-bytes 134217728 --max-image-resolution 144
```

A successful conversion exits with code 0 and writes one stdout line: `{"ok":true,"missingFonts":[]}`.
Diagnostics go to stderr.
Also inspect the output file, PDF header, page count, visible glyphs and embedded fonts—not just the exit code.
In the current native worker, `missingFonts` is always empty; **it does not establish font coverage or layout correctness**.

### 3. Fonts are explicit inputs

During environment preparation the worker overwrites the profile's `fonts.conf` with an empty configuration.
Editing that file beforehand, installing fonts through system settings or passing a font directory is not a substitute for registering individual files.

- Repeat `--font-file` for each regular font file; directory arguments are rejected.
- Fonts in a user font directory still need explicit file arguments; the CLI does not scan that directory automatically.
- System CJK fonts can restore missing glyphs, but substitute metrics can change line breaks and pagination.
- Inspect embedded PDF fonts and important pages; seeing only OpenSymbol is not proof of correct body-text rendering.
- Additional CJK and commercial fonts are not provided by this candidate; acquisition and redistribution depend on their actual licenses.

### 4. Argument reference

Arguments are strict `--option value` pairs. Boolean values must also be supplied explicitly.

| Option | Required / default | Meaning |
|---|---|---|
| `--operation` | Default `convert` | Only `convert` or `render-images` |
| `--program-directory` | Required | Absolute path to matching `lo/program` |
| `--input-path` | Required | Absolute input-file path, not stdin bytes |
| `--output-path` | Required for conversion | Absolute output-file path that does not exist |
| `--scratch-directory` | Required for rendering | Absolute RGBA tile-directory path |
| `--profile-directory` | Required | Absolute writable profile-directory path |
| `--format` | Default `pdf` | `pdf docx odt txt xlsx ods csv pptx odp` |
| `--sheet` | Optional; csv only | Exact worksheet name; required for multi-sheet CSV selection |
| `--recalculate` | Default `false` | `true`/`false`; recalculation requires xlsx/ods output |
| `--font-file` | Repeatable | One font file per occurrence |
| `--max-output-bytes` | Required positive integer | Output-size limit; oversized output is deleted and reported as an error |
| `--max-image-resolution` | Required positive integer | Exported-bitmap resolution limit, not general rendering DPI |

Both limits are mandatory.
An existing output is rejected with `Output path already exists`; this is not a performance failure.
See the [CLI contract](<cli-contract.md>) for details; distinguish argument definitions from historical runtime/version notes in that document.

### 5. Recalculation and page rendering

Recalculation is still a conversion: replace the input with a workbook, select a new output path, and use
`--format xlsx --recalculate true` or `--format ods`.
**There is no `--operation recalculate`.**
This path was verified under qemu; it must not be described as hardware-verified.

`render-images` does not export PNG files directly.
It writes raw RGBA tiles and uses a bidirectional line protocol.
Read `ready` on stdout, send requests on stdin using the reported page dimensions:
`P index part canvasW canvasH x y w h`.
Consume `paint` responses, then send `DONE` and consume `done`.
Tiles are written under `--scratch-directory`; assembly and image encoding are the caller's responsibility.
Do not treat rendering stdout as the conversion mode's single JSON status line.
For PDF input, the `P` line controls canvas dimensions and cropping; `--max-image-resolution` does not change that PDF raster path's dimensions.
See the [CLI contract](<cli-contract.md>); `.pdf` extension dispatch is case-sensitive.

## Performance: conditional benefits, not a universal promise

Measurements used one HarmonyOS PC HAD-W24 and DOCX-to-PDF conversion.

| Measurement | Result | Conditions that must accompany it |
|---|---|---|
| Historical mechanism build, six documents | 387–552 ms | One run per document, not repeated-sample medians |
| Same-set WASM baseline | Per-document medians 5,982–6,897 ms | Three runs each; historical summary about 11–16×, for this comparison only |
| Later basic.docx warm A/B | 372.1 / 370.6 ms | Twenty runs per binary, after warmup, shared initialized profile |
| Combined basic warm range | 335–440 ms | Not a range for all inputs |
| basic first execution on a new inode | Median 951.1 ms; 914–986 ms | Four groups; includes initial verification and page-in, not a fully cold-system definition |
| Historical 24-page sample peak RSS | 138.9 MB | One sample, not a memory limit |

Approximately 370 ms refers **only to the basic input's warm median**.
It is not the six-document result, a universal initialization floor or a per-page cost.
The later A/B did not remeasure long, table or image inputs; it cannot establish a new speedup ratio.
First execution on a new inode also incurs whole-file signature verification and page-in costs.
Keeping a stable executable path helps repeated invocation, but this is not a batch-throughput or concurrency benchmark.
Complex documents and other devices need their own measurements.

## Inherited work and project-specific changes

The baseline is LibreOffice/core 26.8.0.3 at commit
`bce0998afefdbc355585ca324285661a2170ba77`.
The worker, document-operation protocol, PDFium path and a set of headless/static-build changes are inherited from the DeepSeek libreoffice-kit recipe.
Document parsing, layout, calculation and most rendering capabilities come from upstream—not a new implementation by this project.

Project-specific work focuses on toolchain integration, static linking, execution adaptation and runtime fixes for aarch64 HarmonyOS.
The toolchain uses zig 0.15.2 with clang 20.1.2, libc++ and musl, targeting `aarch64-linux-musl`.
A configure host name and the compiler's actual target ABI are different layers.
Static musl does not eliminate syscall or runtime-compatibility risks.

- **Static linking and musl:** enable static fontconfig and avoid glibc-specific paper-size interfaces.
- **Cache flushing and mappings:** handle null `dlsym` results and use cache maintenance/single mappings appropriate to the tested execution context.
- **0047 / LOK initialization:** create `SfxApplication` before marking the unipoll path ready, fixing access to an uncreated application during document loading.
- **0049 / real RTTI lookup:** enumerate 247 UNO exception types at build time and generate a bare-mangled-name → `&typeid(T)` table.
  The aarch64 UNO bridge returns real RTTI first, avoiding synthesized typeinfo whose pointer identity differs from the catch side in a static build.
  This adapts upstream WASM type enumeration rather than globally changing libc++abi comparison semantics.
- **0050 / remove lpsolve:** use upstream `--disable-lpsolve` to reduce obligations associated with an LGPL-2.1-only static component.
  This removes the lpsolve Simplex LP backend; it is not full Solver functionality.
  The tested conversion, rendering and recalculation samples do not depend on it.

Project patches and inherited recipe patches use separate numbering namespaces; identify patches by full filenames.
See the [build recipe](<build-recipe/README.md>), [modification notes](<release/MODIFICATIONS.md>),
[0047 analysis](<sfxapp-rootcause.md>), [0049 patch](<build-recipe/patches/0049-rtti-lookup-table.patch>) and
[lpsolve trade-off](<lpsolve-drop.md>).
These materials still need reconciliation with the final source package; their presence does not establish completed rebuilding.

## Integration and known limitations

- Prefer direct `spawn`, not shell interpolation of untrusted arguments; callers manage timeouts, concurrency, temporary directories and failure cleanup.
- Replacing a kit executable is not automatically sufficient: versions differ in file-path versus stdin-byte protocols and platform dispatch.
  See [environment and integration notes](<release/ENVIRONMENT.md>); font-directory configuration does not replace protocol adaptation.
- There is no stable daemon, persistent broker or batch API; a separate process is not a verified security sandbox.
- End-to-end `--sheet` selection remains unverified; the format allowlist is not a matrix of verified input/output combinations.
- There is no `--help` or `--version`; some failure messages still expose C++/standard-library wording.
- Conversion success JSON does not include page counts; inspect actual outputs. PDF metadata timestamps can prevent byte-for-byte equality.
- Executed binaries have shown inode-based write protection; upgrade through a new file rather than truncating a previously executed binary.
- `.codesign` is an execution prerequisite, not publisher authentication; trusted origin, download hashes and signature verification are separate concerns.
- Tests cover the stated device and context, not all HarmonyOS/OpenHarmony versions, HAP sandboxes or background services.
- The worker is about 216 MB plus resources; static linking is not a promise of a small distribution.

## Licensing, source and release status

This is an unofficial derivative build with no affiliation, endorsement or approval from The Document Foundation.
LibreOffice is a registered trademark of The Document Foundation; source licensing does not grant trademark rights.

- LibreOffice and corresponding modifications are covered by [MPL-2.0](<LICENSE>); third-party components and resources retain their own licenses and notices.
- Project-owned scripts and documentation are declared under [MIT](<LICENSE-MIT>), not the entire engine binary/resource collection.
- The [root third-party inventory](<THIRD-PARTY-NOTICES.md>) is the current entry point for component and obligation review, not a completed compliance determination.
- Removing lpsolve does not establish “no LGPL/GPL risk” or fulfillment of every obligation; multi-license choices, PDFium dependencies and toolchain runtimes still require verification.
- Runtime resources already include OpenSymbol fonts; do not claim the payload contains no fonts. Their texts and copyright notices need reconciliation.
- The [source-recovery snapshot](<source-recovery/README.md>) contains source materials and redacted configuration captured after the build; complete correspondence to the target binary and patch application remain unverified.
  Complete corresponding source, actual modifications, third-party texts, resource inventories and final asset hashes still need reconciliation. **No clean rebuild or identical SHA-256 reproduction is promised.**

The [quick start](<release/QUICKSTART.md>), [release notes](<release/RELEASE.md>) and [source modification notes](<release/MODIFICATIONS.md>)
contain historical artifact information.
Read references to publication, clean builds or old hashes in light of this page's current candidate status; they do not imply public assets exist.
The [candidate scan report](<SCAN-REPORT.md>) records the inclusion/exclusion snapshot.
Its old manifest hashes need regeneration after these homepage changes.
The candidate may incorporate sanitized source materials; this does not publish raw private logs or change its unreleased status.

## Feedback and contributions

Include a sanitized command, binary version/hash, exit code, stdout/stderr, input format and a shareable minimal example.
For layout issues, also describe font sources, actual embedded fonts and expected pages.
Do not submit private documents or fonts you lack permission to redistribute.
See [contributing](<CONTRIBUTING.md>).
