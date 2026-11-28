# Recovered source evidence — incomplete and unverified

This directory is a selected forensic snapshot collected on 2026-11-28 from an existing, mutable build-host working tree. It is **not** a complete corresponding-source package, a verified snapshot of any particular binary's build inputs, or a tested clean-build recipe. No clean replay or rebuild was performed during recovery or integration. No binary, dependency archive, private log, failed empty patch, or private account path is included here.

## Provenance and scope

- LibreOffice core observed HEAD: `bce0998afefdbc355585ca324285661a2170ba77`, from <https://github.com/LibreOffice/core.git>. `core-v1/download.lst` is the observed archive/version/checksum ledger; `tarballs-observed-sha256.txt` records the observed cache, including potentially unused archives. Neither file proves a component was linked or provides the archives.
- Kit origin: <https://github.com/deepseek-ai/dsh-libreoffice-kit>, observed HEAD `b19bb73c74ed893b8a5d1716d32df32a113ed31b`. Included snapshots contain the native worker, selected kit scripts, the kit's 63-file native patch directory, and its original license. The worker matched Git blob `c2e61ec6000c8d6323f48b40894a3ecf8809d0ca` on the build host. This is not a complete kit checkout.
- `kit-observed-working-tree.patch` captures the five tracked kit modifications observed at recovery. The selected kit scripts are already working-tree snapshots; do not blindly apply the aggregate diff to them.
- `source-recovery-evidence-20261128/parts/` contains 141 per-path tracked Core diff fragments relative to the observed HEAD. The accompanying records map paths, hashes, sizes and command status. Locally, all 141 recorded sizes and hashes matched at integration; the recovery reported successful `git apply --stat` parsing, **not** successful patch application or build. `core-untracked-candidates/` contains six candidates with the recovered checksum list; their actual role is unresolved.
- `patches-delivered/` contains three separately captured project patches. Some overlap the kit aggregate diff or other patches; these collections are evidence, not a single ordered series. Applying them indiscriminately may duplicate changes.
- `native-ohos-v6-zig/` contains redacted snapshots of autogen input, generated configuration and linker inputs. [REDACTION.md](<REDACTION.md>) records the original and redacted hashes and exactly what changed. These files are not byte-identical to their originals and are not ready-to-run build instructions. Original private files remain outside this candidate.

## Unresolved release gates

1. Reconcile the current source snapshots, generated/ignored inputs, patch sequence and exact toolchain against the target binary and resource hashes; test patch application and clean replay. Historical build scripts used incremental `--resume`, so a successful historical build is not a clean-rebuild demonstration.
2. Identify the actual dependency archives, sources, versions, hashes and durable public distribution; the cache inventory is not a dependency bill of materials and no archives are supplied here.
3. Identify each distributed component and resource, preserve its applicable notices and license texts, and resolve any source, attribution, modification or relinking obligations. The separate third-party inventory is a working document, not a compliance finding.
4. Review source and metadata for private data and rights beyond automated pattern checks before publication. Security scanning cannot prove absence of all sensitive information.

Source recovery originally included failed empty whole-tree patch exports, backup files, historic job scripts and private host configuration paths. They are excluded; the three configuration snapshots are included only in explicitly redacted form. The private source files were not edited. No warranty of completeness, correctness, license compliance or reproducibility is implied.
