# Contributing

Thanks for looking. This repository is a **build recipe + patch series**, not an
application source tree: there is no upstream LibreOffice source code here, only
the inputs needed to turn a pinned LibreOffice commit into a static `aarch64`
musl binary for HarmonyOS.

## Read the recipe first

| Where | What it is |
|---|---|
| `build-recipe/README.md` | how the static binary is actually produced (configure flags, zig wrappers, fontconfig trick) |
| `build-recipe/patches/` | the Core patch series, applied on top of LibreOffice `26.8.0.3` (`bce0998af`) |
| `patches/` | kit-side / recipe-side patches and reference material |
| `release/` | packaging, verification and installation scripts + release documents |
| `STATE.md`, `README.md` | current state, measurements, known limits |

**A pull request that changes build behaviour without touching the recipe, or
that contradicts it, will be closed.** If you fix something, say which patch /
which configure flag / which wrapper changed, and how you verified the result on
a real device or under `qemu-aarch64`.

## What we do and do not accept

- **Yes**: patch series fixes, reproducible-build fixes, documentation
  corrections (with evidence), smaller/faster linking, licence-compliance
  material, portability fixes to the recipe scripts.
- **No**: prebuilt binaries, tarballs, fonts, packaged `lo/` trees, PDFs or
  screenshots of runs, machine-local evidence dumps. Release artefacts belong on
  the **Releases** page. See `.gitignore` and `PRE-PUBLISH.md` for the exact
  boundary.
- **Never**: credentials, tokens, private keys, or absolute paths into someone
  else's home directory inside a *script*. Documentation may quote paths; scripts
  must take them from environment variables (e.g. `LIBREOFFICE_OHOS_ROOT`).

## Licence of contributions

- Changes to the patch series, build recipe and anything that ends up inside the
  engine: **MPL-2.0** (file-level copyleft, same as LibreOffice). See `LICENSE`.
- Changes to packaging scripts and documentation (`scripts/*`, `*.md`,
  `install.sh`): **MIT**. See `LICENSE-MIT`.

By submitting a pull request you agree to license your contribution under the
licence that already covers the file you touched. No CLA is required.

## Reporting bugs

State the exact artefact you ran (size + `sha256`), the command line, the host
(`hdc shell getprop` output or HarmonyOS version) and the observed JSON line.
For conversion differences include the source document and the page count — page
count mismatches are the fastest signal we have.
