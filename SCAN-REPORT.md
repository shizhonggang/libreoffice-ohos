# lo-public — 公开候选仓：文件清单、哈希与安全扫描报告

> **历史快照警告（2026-11-28 后续整合）**：以下 67 文件计数、待合入状态与旧扫描仅描述最初快照，不是当前候选。现有候选的源码恢复和许可材料范围见 `source-recovery/README.md`、`license-materials/README.md` 与 `RELEASE-CHECKLIST.md`；最终文件数及 SHA-256 以重新生成的 `MANIFEST.sha256` 为准。后续扫描覆盖文件内容的已知凭据/身份路径模式和 DOCX 容器成员，报告本身有示例路径假阳性；机扫不证明安全或许可合规。源码仓库须独立复审；二进制发布仍 BLOCKED。

> 生成：2026-11-28，由 `repo-prep` 会话执行。**本目录只是公开候选**：已 `git init`，
> **未 `git add`、未 `git commit`、未配 remote、未 push、未发布 Release**。
> 源目录：`~/Documents/libreoffice-ohos`（原目录与其 `.git`/index 未被本流程修改）。

## 1. 纳入口径（白名单）

只纳入四类内容，其余一律不拷：

1. **仓库门面**：`README.md`（已修正版）、`LICENSE`(MPL-2.0)、`LICENSE-MIT`、`THIRD-PARTY-NOTICES.md`、`CONTRIBUTING.md`、`.gitignore`、`.gitattributes`；
2. **构建配方与补丁**：`build-recipe/`（configure/wrappers/prereqs/patches/MANIFEST.sha256）、`patches/`（补丁与静态分析文档）；
3. **发布与安装脚本**：`release/`（`install.sh`、`scripts/{package-release,verify-release,security-tests}.sh` 及发布文档），不含任何打包产物；
4. **测试输入**：`testdata/`（6 份 DOCX + 期望页数），共 236 017 B。

另含 7 份工程设计/技术文档：`cli-contract.md`、`config-layers.md`、`lpsolve-drop.md`、
`rtti-prior-art.md`、`sfxapp-rootcause.md`、`wasm-bridge-hint.md`、`CHARTER.md`。

**准入过滤（逐文件机检）**：任一命中即不纳入 —— 个人账号名、`/dssg/home/acct-…` 个人子目录、
`/storage/Users/currentUser` 本机绝对路径、`~/.ssh/` 或 `IdentityFile`、以及任何日志/dump。
唯一的例外是 `THIRD-PARTY-NOTICES.md` 里 1 行「构建树在共享 home」的路径措辞，已改为不含具体目录的表述（其余文件未编辑）。

## 2. 文件清单

| 位置 | 文件数 | 说明 |
|---|---|---|
| 根目录 | 7 | README/LICENSE/LICENSE-MIT/THIRD-PARTY-NOTICES/CONTRIBUTING/.gitignore/.gitattributes |
| 根目录文档 | 7 | 上述 7 份工程文档 |
| `build-recipe/` | 17 | configure(2)、wrappers(3)、prereqs(1)、packages-skeleton(2)、patches(6)、README/ARTIFACTS/MANIFEST(3) |
| `patches/` | 13 | 补丁 4 个 + 分析文档 4 份 + `reference/airword/`（社区 GUI 移植参考补丁 4 + 脚本 2 + PROVENANCE.md，**未应用**；来源/许可已核：gitcode `Andy88/Harmony-LibreOffice` @ `3c4c0a9a…`，MPL-2.0） |
| `release/` | 16 | 安装/打包/校验/安全测试脚本 + 发布文档；**无 tar/二进制** |
| `testdata/` | 7 | 6 DOCX + `expected-pages.json` |

**合计 67 个文件**；全部按 SHA-256 记入 `MANIFEST.sha256`（校验：`sha256sum -c MANIFEST.sha256`）。

## 3. 安全扫描结果（对本候选目录实测）

| 项 | 结果 |
|---|---|
| GitHub token 前缀（`ghp_`/`github_pat_`/`gho_`/`ghs_`） | **0 文件** |
| 私钥块（`-----BEGIN … PRIVATE KEY-----`） | **0** |
| AWS / OpenAI 形态密钥 | **0** |
| URL 内嵌凭据（`scheme://user:pass@`） | **0** |
| 密钥类文件（`*.pem` `*.p12` `*.key` `id_rsa*` `.netrc` `.env`） | **0** |
| 个人账号 / 个人绝对路径 / SSH key 路径（逐文件机检） | **0 命中** |
| 二进制 | 仅 7 个测试输入 DOCX；**无 >1 MB 文件** |

> 边界：以上是**明文模式 + 文件名**扫描，不覆盖编码后的密钥与二进制内字符串。
> 「0 命中」= 按已知形态没有明文凭据，不等于「绝无秘密」。
>
> 自指说明：**本报告自身会列举被扫描的模式名称**（如「私钥块」「URL 内嵌凭据」「本机路径」的写法），
> 因此机检门禁把 `SCAN-REPORT.md` 排除；**其余 66 个内容文件均为 0 命中**，且本报告不含任何真实的
> 账号名、密钥或路径值。

## 4. 明确排除的内容（留在原目录，不公开）

| 排除类 | 举例 | 理由 |
|---|---|---|
| 原始运行日志 / 诊断 dump | `ops-test/runs/**`、`crash-diagnosis-team/`、`diagnose-new/`、`core-probe/`、`crash-faultlog/`、`acceptance/**`、`crash-instrument/run/**`、`rtti-*` 日志 | 私人/机器状态日志，含本机路径与运行细节 |
| 身份敏感的文档 | `STATE.md`、`step2-status.md`（含个人账号与 `/dssg` 个人子目录）、`patches/recompile-scope.md`（含账号名） | 需作者脱敏后再谈是否合入 |
| 含私钥/SSH 配置引用的文档 | `static-analysis.md`（1 行 `ssh -F ~/.ssh/config_…`） | 待作者脱敏；不宜由他人改写 |
| 内部流程文档 | `PRE-PUBLISH.md`、`licenses-scan/THIRD-PARTY-NOTICES.draft.md`（已被根目录 v2 取代，且含 `/dssg` 示例） | 非公开材料 |
| 二进制与产物 | `packaging/dist-*`、`rehearsal-*`、`acceptance/*/bin`、`*.tar/.tar.xz`、`*.signed/.unsigned`、`*.elf/.so`、字体 OTF、截图/PDF | 发布物归 Releases；字体不随本项目分发 |
| 备份与临时物 | `*.bak*`、`release.bak-*`、误建的 `acceptance<CR>un=` 目录 | 临时物 |

## 5. README 引用但本候选未包含的文件（**只列缺项，未改 README**）

- 证据目录（被排除）：`acceptance/device-delivery-20261128/{README.md,compare-result.txt}`、
  `acceptance/device-native-20261128/README.md`、`ops-test/results-matrix.md`、
  `reviews/platform-review.md`、`perf-coldstart/{COLDSTART,FINAL-PERF}.md`、`step3-prep/baseline/BASELINE.md`、
  `codesign-verify/REPORT.md`、`rtti-impl/{README.md,0050-disable-lpsolve-kit.patch}`、`rtti-followup/…gdb.log`、
  `packaging/rehearsal-release-20261128/`、`STATE.md`
- **说明**：其中 `ops-test/results-matrix.md` 等属「摘要证据」，若要保留 README 的引用完整性，建议**经批准后**补入（本候选未擅自加入）。
- 指向**上游 LibreOffice 源码树**的路径（`bridges/…`、`desktop/source/lib/init.cxx`、`external/…`、`i18nutil/…`、
  `engine/native/…` 等）**不是本仓文件**，无需补入；`bin/dsoffice`、`lo/program` 属发布包内容，也不进仓。
- 从原 README 风格看，这些引用是「证据指针」而非构建必需；若公开仓不打算带证据目录，建议后续把相关句子改写为文字说明（需与文档作者协调，本次未改）。

## 6. 待合入 / 待办（不在本次范围）

1. **`public-source/`（source-recovery 正在写）暂不复制**：实测该目录 2026-11-28 16:51 仍在更新，
   `core-observed-working-tree.patch` 为 0 字节并带 `.failed-empty-20261128` 标记 ⇒ **尚不完整**。
   source-recovery 完成后需按同一准入过滤复核，再合入本候选（它关系「完整源码 vs 仅配方」的对外表述）。
2. 待脱敏文档（§4）由各自作者处理后，可再评估是否补入。
3. 若批准补入摘要证据（§5），再跑一次本报告 §3 扫描并重生成 `MANIFEST.sha256`。
4. 本候选**未 commit / 未 push**；提交前仍需确认：commit 身份、仓库描述与 topics、Release 资产。

## 7. 复现本报告

```sh
cd ~/Documents/lo-public
sha256sum -c MANIFEST.sha256        # 应逐行 OK
```

- 凭据/身份扫描（§3 表格里的各项）用同一套模式实测，**模式本身不写入本仓**——避免报告自身
  触发下一轮扫描的假阳性（本报告曾在示例命令里复述过匹配串，已删）。
- 如需复跑，按 §1「准入过滤」的四项 + §3 的六项逐条执行即可；扫描只覆盖明文与文件名，
  不覆盖编码后的密钥或二进制内字符串。

---

### 附：本报告与 MANIFEST 的关系

`MANIFEST.sha256` 覆盖目录内**全部 67 个内容文件**（含本报告），不含它自己；
`.git/` 内部文件不参与（`git init` 生成的空仓元数据）。
