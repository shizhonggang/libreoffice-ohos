# Release readiness checklist

Status: preparation only. No commit, push, public repository creation, binary asset upload or release has been performed in this integration.

## Source-only repository — independent decision

- [ ] Freeze the candidate and obtain independent review of **all** source, patches, textual notices, embedded DOCX test samples and image rights; check the scope and terms of inherited code and any community-derived patches. No automated scan establishes public safety or permission.
- [ ] Resolve or exclude every unreviewed personal identifier, private path, log, credential, archive and binary. Review generated configuration placeholders and DOCX metadata, embedded content and image provenance.
- [ ] Independently check README facts, link targets and candidate SHA-256 manifest after all writers stop. Review actual Git staging contents using only this isolated repository. Confirm the intended Git identity before any later commit.
- [ ] Preserve the incomplete and post-build nature of source evidence. The 141 Core diffs and historical patch series overlap; verify application against the pinned upstream before describing a usable patch series.

## Binary release — blocked separately

- [ ] Freeze the final executable and resource tree hashes; establish the actual corresponding source, generated inputs, dependencies, link selections and build sequence. A mutable post-build snapshot is not proof of correspondence.
- [ ] Reconcile all actual license branches, copyright, file-level exceptions, PDFium nested components, toolchain builtins and embedded font rights; ensure required source access and any applicable relinking obligations. Resolve OpenSymbol provenance and terms without treating a different font/version as proof.
- [ ] Repackage only after review; verify that the delivered package actually contains the required notices, license texts and accessible source instructions. No package or rebuild was produced in this pass.
- [ ] Independently test the proposed distribution and confirm owner approval before any network changes.

`MANIFEST.sha256` is a snapshot of this candidate, not a signature or proof of rights, source completeness, safety or reproducibility.
