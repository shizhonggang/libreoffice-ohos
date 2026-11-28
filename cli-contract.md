# libreoffice-kit CLI 契约核验（只读核验）

- 核验时间：2026-11-27 19:17 CST（HPC 侧 `date`）
- 核验对象（固定路径/哈希/时间，见下）
- 方法：只读。HPC 上未改源码树、未提交作业、未重编、未运行该 aarch64 二进制。

## 0. 被核验的产物（钉住版本）

> **【2026-11-28 15:40 订正：canonical 已换】** 下表钉住的 215,482,408 B 动态版 `6278fd44…` **不再是 canonical 包**，仅作 2026-11-27 历史记录（原文保留供追溯）。**当前 canonical = 2026-11-28 交付版静态产物**：
>
> | 项 | 值 |
> |---|---|
> | 形态 | 静态 aarch64 ELF（`DT_NEEDED=0`、无 `PT_INTERP`），strip 后 216,052,144 B → **自签后 216,061,304 B**（`.codesign` 段存在、`self-sign.py --verify` = VALID） |
> | 发布布局 | `<pkg>/bin/dsoffice` + `<pkg>/lo/{program,share,presets,readmes,LICENSE,NOTICE}`（`--program-directory` 指 `lo/program`；旧 `bin/libreoffice-kit` + `program/program` 为历史布局） |
> | sha256（签名件） | `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21` |
> | 真机 | 2026-11-28 复测 7/7 产物与参照 PDF「时间戳规范化后逐对象一致」；证据 `acceptance/device-delivery-20261128/` |
> | 来源构建 | 干净树交付版未 strip sha `f91b9ca6549f534a…`（2,434,910,832 B）；RTTI 修复见 `rtti-impl/README.md` |
>
> 注：本文件 §1–§7 的**参数契约结论对两版通用**（同编自 `worker.cxx`）；下面这张历史表保留作为"当时核验对象"的溯源。

**历史（2026-11-27 核验对象，已非 canonical）**：

| 项 | 值 |
|---|---|
| 路径 | `~/libreoffice-ohos/dsh-libreoffice-kit/packages/linux-arm64-ohos/bin/libreoffice-kit` |
| size | 215,482,408 B |
| mtime | 2026-11-27 19:11:25 +0800 |
| sha256 | `6278fd442165d1987399570fb5c9cce97ce7e86cc04cd5bef75fb3bd5f697b45` |
| prebuilds.json 记录 | 同路径 hash = `6278fd44…f697b45`（一致 ⇒ 这是当前 canonical 包） |
| ELF | `ELF 64-bit LSB executable, ARM aarch64, dynamically linked, interpreter /lib/ld-musl-aarch64.so.1, stripped` |
| NEEDED | `libfontconfig-lo.so.1.16.1`、`libc.so`（无 RPATH/RUNPATH） |

并发说明：19:02–19:11 期间另有任务在构建树内 restage。**18:47 产出的是 2,431,686,800 B、`with debug_info, not stripped` 版**，19:03 起被替换为上面这个 strip 版。我对 2.43GB 版与 215MB 版都做过 ELF/strings 抽查，关键结论（ELF 类型、musl interpreter、两条 NEEDED、worker 报错串存在）两版一致；下表 strings 证据与 hash 均取自 19:11 strip 版。

## 1. 它是什么（源码层，最可靠）

**DeepSeek 的 worker（把 LibreOffice 当 LOK 库编进同一进程），不是上游 soffice 的 headless 入口。**

- 入口：`dsh-libreoffice-kit/engine/native/worker.cxx:487-490`
  ```cpp
  int main(int argc, char** argv) { return execute({argv, argv + argc}); }
  ```
- `execute()`：`worker.cxx:431-463`。开头 `dup(stdout)` 后用 `dup2(stderr, stdout)`，即**协议输出走 dup 出来的 fd，LO 自己的诊断走 stderr**（源码注释 worker.cxx:1-2 明说）。
- 参数解析：`worker.cxx:80-125`。
- 无 `--headless` / `--convert-to` 代码路径；无 `--help` / `--version` 分支。
- 产物确实编自这份源码（构建层证据）：
  - `.build/core-v1/desktop/source/app/dsh_native_worker.cxx` 是构建树内的副本，与 `engine/native/worker.cxx` 的 diff 只有 4 行（唯一实质差异是 include 写法：`"dsh-document-operations.hxx"` vs `"../document-operations.hxx"`）。
  - `.build/native-ohos-v6-zig/workdir/LinkTarget/Executable/soffice.bin.objectlist` 仅 1 行：`…/CxxObject/desktop/source/app/dsh_native_worker.o` ⇒ 该可执行文件的唯一直接对象就是 worker，`main` 来自 worker.cxx。

## 2. 参数表（完整，抄自 `parse()`）

解析规则：从 `argv[1]` 起**严格 `--opt value` 成对**（`i += 2`）；落单值 → `Missing worker argument value`；未知选项 → `Unknown worker argument: <x>`；未知 operation → `Unknown worker operation`。**没有单值开关**，布尔也必须显式给 `true/false`。

| 选项 | 必填 | 默认 | 值域 / 约束 | 源码行 |
|---|---|---|---|---|
| `--operation` | 否 | `convert` | `convert` \| `render-images` | 87, 110 |
| `--program-directory` | **是** | — | 绝对路径 | 88, 111-112, 212 |
| `--input-path` | **是** | — | 绝对路径（文件） | 89 |
| `--output-path` | convert 时**是** | — | 绝对路径；**目标不得已存在**（错误 "Output path already exists"） | 90, 117, 122 |
| `--scratch-directory` | render-images 时**是** | — | 绝对路径；tile 落盘处 | 91, 114-115 |
| `--profile-directory` | **是** | — | 绝对路径；LO profile，会 `create_directories` 并往里写 fonts.conf | 92, 187, 193-199 |
| `--format` | 否 | `pdf` | 白名单：`pdf docx odt txt xlsx ods csv pptx odp` | 93, 118 |
| `--sheet` | 否 | 空 | 仅 `--format csv` 允许；空串报错 | 94-97, 120 |
| `--recalculate` | 否 | `false` | `true`/`false`；仅 `xlsx`/`ods` 允许 | 98-101, 121 |
| `--font-file` | 否 | 空 | 可重复；Linux 路径走 `office->setOption(office,"addfont",…)` | 102, 176 |
| `--max-output-bytes` | **是** | — | 正整数；超限删输出并报 `output-too-large` | 103, 113, 243-246 |
| `--max-image-resolution` | **是** | — | 正整数；PDF 导出 `ReduceImageResolution/MaxImageResolution`，Calc tile 也用它算 client zoom | 104-107, 113, 237-238, 413 |

> 注（2026-11-28 实测）：本表 `--operation` / `--recalculate` / `--max-image-resolution` 三行的实测确认与更正见 §7-1 ～ §7-3。

其它硬约束（不在参数名里但等同契约）：
- 三个路径必须绝对，否则 `Worker requires absolute paths`（111-112）。
- 两个限额缺失 → `Worker limits are required`（113）。
- `--output-path` 已存在 → 直接失败（122）——调用方必须给新文件名。
- `csv` 多 sheet 必须显式 `--sheet`，且名字要精确匹配（`engine/document-operations.hxx:33-50`）。
- `--recalculate` 要求引擎有同步重算 API `calculateAll`，否则报 `Installed engine does not support synchronous workbook calculation`（`document-operations.hxx:21-31`）。
- 互斥/联动：`--output-path` ↔ `--scratch-directory` 由 `--operation` 二选一；`--sheet` 仅 csv；`--recalculate` 仅 xlsx/ods。

### 与参考的 12 项契约比对（`--operation --input-path --output-path --program-directory --profile-directory --scratch-directory --sheet --max-image-resolution --max-output-bytes --format --recalculate --font-file`）

**名称：12/12 完全一致，无改名、无增减。语义：部分差异。**

1. **传输方式不同（最重要的差异）**：参考描述为"stdin 传输入字节、stdout 出结果"；本 worker 是 **`--input-path` / `--output-path` 文件路径**，stdout 只吐 JSON 状态（convert 模式下 stdin 直接 `ignore`，见 `packages/entry/src/native.ts:113-117`）。
2. `--operation` **非必填**（默认 `convert`），且取值只有 `convert` / `render-images`。
3. `--max-output-bytes` / `--max-image-resolution` 是**必填**，参考描述里未体现。
4. `LD_LIBRARY_PATH=programDirectory` 由 kit 侧设置（`native.ts:68`），worker 自己不设、二进制也无 RPATH。
5. 默认值：`--format` 默认 `pdf`、`--recalculate` 默认 `false`、`--operation` 默认 `convert`。

## 3. 二进制层交叉验证

### 能证明的（全部命中，偏移均在 `.rodata` 内；`.rodata` 本身 0x323a738 字节存在）

| 串 | 命中 | 位置 |
|---|---|---|
| `Unknown worker argument` | 1 | file offset 8197542 |
| `Missing worker argument value` | 1 | — |
| `Worker requires absolute paths` | 1 | — |
| `Unknown worker operation` | 1 | — |
| `render-images` | 1 | — |
| `Invalid native raster command` | 1 | — |
| `missingFonts`（`{"ok":true,"missingFonts":[]}`） | 1 | — |
| `Output path already exists` | 1 | — |
| `SAL_LOK_OPTIONS` / `LOK_HOST_ALLOWLIST` / `Batch=true,EnableMacrosExecution=false` / `addfont` / `FONTCONFIG_FILE` / `UTF8,LF` / `ReduceImageResolution` / `ExportBookmarks` | 各 1–2 | — |

⇒ 足以证明该 ELF 内含 worker.cxx 的 parse/convert/render 代码路径（这些串只出现在 worker.cxx 与 document-operations.hxx）。

### 不能证明的（如实记录）

- 12 个参数名**逐名做字面量命中的只有 2 条**：`--sheet`（offset 7379529）、`--max-image-resolution`（offset 7614916）。
- 其余 10 条（`--operation --input-path --output-path --program-directory --profile-directory --scratch-directory --format --recalculate --max-output-bytes --font-file`）整文件与 `.rodata` 内**均未命中**；裸词 `-directory` 也 0 命中。
- 排除"文件截断/被 strip 掉"这类解释：`.rodata` 完好、其它 worker rodata 串全命中、2.43GB 未 strip 版表现相同（非 strip 造成）。
- **原因未证实**（疑与编译器把 `option == "literal"` 长链折叠成立即数比较有关，未用反汇编逐条确认）。**因此参数表结论以源码为准，不据 strings 反推。**
- 无 `--help` / `--version` 的 CLI 帮助：源码无此分支；二进制里 `--version` 0 命中、`Usage:` 0 命中，`--help` 的 1 处命中来自其它库符号，不构成 worker 的帮助文本。未知参数一律 JSON 错误 + exit 1。

## 4. 附加问题

1. **`--operation` 支持哪些值**：只有 `convert`（默认）与 `render-images`。重算不是 operation，是 `--recalculate true`（仅 xlsx/ods，且要求引擎支持 `calculateAll`）。
2. **输出怎么返回**：都不是 stdout 直出字节。
   - `convert`：写 `--output-path` 文件；stdout 只有一行 JSON：成功 `{"ok":true,"missingFonts":[]}`，失败 `{"ok":false,"code":"…","error":"…"}`，失败 exit=1。PDF 还会校验首 5 字节 `%PDF-`（worker.cxx:247-250）。
   - `render-images`：tile 以裸 RGBA 写到 `--scratch-directory/tile-<index>.rgba`，stdout 走**行协议**（`ready` → 若干 `paint` → `done`，worker.cxx:341-426）；stdin 接 `P index part canvasW canvasH x y w h` 与 `DONE`。
3. **是否需要 `program/`**：需要，且**纯参数驱动**——没有编译期硬编码路径，也不从 exe 相对位置推导（worker 只把 `--program-directory` 传给 `lok_init_2(program, profileUrl)`，worker.cxx:211-213）。包形态由 `prebuilds.json` 定义：`engine.executable = "bin/libreoffice-kit"`、`engine.programDirectory = "program/program"`。因为二进制**无 RPATH/RUNPATH**（`readelf -d` 只有 `FLAGS ORIGIN`），调用方必须把 `LD_LIBRARY_PATH` 指向 `program/program` 才能解析 NEEDED 的 `libfontconfig-lo.so.1.16.1`（kit 正是这么做的，`native.ts:68`）。现包 `program/program` 内有 12 个 `.so`，含该 fontconfig。
4. **有没有 `--help`/`--version`**：没有。它不是"面向人的完整 CLI"，是"面向 kit 的私有协议 worker"。
5. **是不是上游 soffice 入口**：**不是**。所以"直接用 `--headless --convert-to pdf` 简化架构"这个选项**对本产物不成立**——它根本不接受这些参数。反过来若要改成 soffice 入口，会丢掉 kit 的 `render-images`（LOK tile 渲染）能力并要改写 `native.ts` 调用，不建议。

## 5. 要不要写 wrapper（判断）

- **对 DSH office 三件套：不需要。** kit 本来就按这 12 项契约调用它：`packages/entry/src/native.ts:113-117` 逐项拼参数、`native.ts:68` 设 `LD_LIBRARY_PATH`、`prebuilds.json` 做 hash/结构校验（`engine.ts` 的 `engineAsset` 校验 executable 可执行位、programDirectory 是目录）。
- **若要脱离 kit 手工/脚本直调：建议一层薄 shell wrapper（不是协议适配器）**，只补默认值与前置条件：绝对路径、创建 profile/scratch、`LD_LIBRARY_PATH=<pkg>/program/program`、提供两个必填限额默认值、保证输出文件不存在、把 stdout JSON 与 exit code 归一化。协议本身不需要任何转换。

## 6. 未证实 / 风险（本次不越界）

- **没有在运行时实测**（2026-11-27 写本文时的状态）：x86_64 登录节点既无 `qemu-aarch64` 也无 `/lib/ld-musl-aarch64.so.1`，本机（HarmonyOS）侧本次也未部署运行。所有行为结论来自源码 + strings。**【2026-11-28 订正】已补运行时证据**：静态版先经 HPC qemu 功能实测（§7），随后 11-28 真机验收 6/6 通过（机制版）与交付版复测 7/7（`acceptance/device-*-20261128/`）。
  - 2026-11-28 补：本条针对 §0 动态版（2026-11-27 核验）；静态版（sha `e4bd0d06…f662599`）已在 HPC qemu-aarch64 完成功能实测（见 §7 与 `ops-test/results-matrix.md`），真机 `.codesign`/内核执行仍未验证（矩阵 #29）。
- 设备侧可执行性（本条 2026-11-27 针对动态版）：动态 musl（interpreter `/lib/ld-musl-aarch64.so.1` + NEEDED `libc.so`）；`step2-status.md:149` 记录产物**无 `.codesign` 段**（zig 产物），而项目已证的内核行为是文件背书 `PROT_EXEC` 需 `.codesign` 自签——动态版此前未验证。【2026-11-28 订正】**静态交付版已签名并在真机 `$HOME` + hishell 上下文直接执行通过**（无 126/127；`--verify` VALID，216,061,304 B），见 `acceptance/device-delivery-20261128/`。
- 产物当前为 strip 版（本条指 11-27 动态版 215MB，原 2.43GB 带 debug_info）；若后续排障需要符号，需保留/再产未 strip 版。【2026-11-28 补】交付版静态产物同法：未 strip 2,434,910,832 B（sha `f91b9ca6…`）→ strip 后 216,052,144 B → 自签 216,061,304 B（sha `1e0da8f5…`）。

## 7. 实测更正与确认（2026-11-28 · ops-test，qemu-aarch64）

来源：`ops-test/results-matrix.md`（82 用例、11 个 HPC 作业、qemu-aarch64 7.2.0）。**被测产物不是 §0 的历史动态版**（`6278fd44…f697b45`），而是静态构建 sha `e4bd0d06…f662599`（DT_NEEDED=0，含 `[DIAG9]` 探针，非生产干净基线）。两版编自同一 `worker.cxx`，参数契约结论通用；运行时成败结论以静态版为准。§6 曾声明「没有在运行时实测」，本节即其后的运行时证据补充；更后的 2026-11-28 真机验收（机制版 6/6、交付版 7/7）见 `acceptance/device-native-20261128/` 与 `acceptance/device-delivery-20261128/`。

1. **`--operation` 无 `recalculate` 值（实测确认；§2 表与 §4-1 原文已正确）**：operation 只接受 `convert` / `render-images`，未知值参数层即拒（`Unknown worker operation`）。重算是布尔参数 `--recalculate true`，且必须配 `--format xlsx|ods`，否则报 `Recalculation output must be XLSX or ODS`（合法 JSON + rc=1）。正确用法实测同样卡在加载（见 STATE.md §1 功能实测小结），未到计算阶段。
   - 证据：`ops-test/results-matrix.md` #20、#21（`runs/c4`）、#3/#4（`runs/r1-xlsx-recalc-true`、`runs/r2-ods-recalc-true`）及「对 cli-contract.md 的更正」第 1 条。

2. **`--operation` 可省略（实测确认）**：缺省即 convert，实测走到与显式 `--operation convert` 相同的加载路径；DSH kit 从不发该参数，已实测兼容。
   - 证据：`ops-test/results-matrix.md` #19（`runs/o2-op-omitted`）、「对 cli-contract.md 的更正」第 2 条。

3. **`--max-image-resolution` 对 PDF 光栅路径无效（实测更正；§2 表该行原文保留）**：render-images 输入为 PDF 时，`72` 与 `144` 产出的 tile sha256 相同（`901ec9f8…`），输出尺寸 100% 由调用方 P 行的 canvas(px) + twips 决定。该参数只作用于 convert 导出的 `ReduceImageResolution/MaxImageResolution` 降采样——该路径因加载失败未触发，未验证；「Calc tile 也用它算 client zoom」为源码描述，Calc 路径同样未实测。
   - 证据：`ops-test/results-matrix.md` #24（`runs/pdf-res72`、`runs/pdf-res144`）、#25、#8（尺寸由 P 行 canvas/twips 决定的正面验证）。

4. **`.pdf` 扩展名大小写敏感（新增实测事实；已知 UX bug 待修）**：render-images 的输入按扩展名字面分派——小写 `.pdf` 走 PDFium 旁路（像素级：3 页 ready/paint/done、尺寸 pt×20 逐页匹配、颜色/几何逐像素正确，不碰 LO 加载）；`.PDF` 落 LO 加载路径，当前撞 RTTI 失败。旁路对伪造内容报干净错误 `{"code":"invalid-document","error":"PDFium could not open the PDF"}`。
   - 证据：`ops-test/results-matrix.md` #8（`runs/pdf-multipage`）、#9（`runs/pdf-crop-sq`）、#11（`runs/pdf-upper-extension`）、#12（`runs/pdf-fake-content`）。

5. **无 `--help` / `--version`（实测确认 §1 / §3 / §4-4 原文；已知问题，发布前应补）**：实测传二者均报 `Missing worker argument value`（合法 JSON + rc=1，无帮助文本）；另有个别错误路径把 C++/std 原文塞进 JSON 的 error 字段（如 `filesystem error: in posix_stat…`、`ios_base::clear: unspecified iostream_category error`），可读但非人话，发布前应清洗。
   - 证据：`ops-test/results-matrix.md` #18（`runs/n02`、`runs/n03`）、#22（`runs/n09a`、`runs/n09b`）、#17/#28（20/20 负例与错误 JSON 均合法）。

6. **输出路径有幂等保护（新增实测事实，2026-11-28）**：对同一 `--output-path` 第二次写入**立即**失败——`rc=1`、stdout 为一行合法 JSON `{"ok":false,"code":"failed","error":"Output path already exists"}`、**stderr 为空**、耗时约 **19 ms**（远低于一次真实转换，最容易被误判成"引擎秒挂"）。语义是"不覆盖已有产物"，不是错误处理缺陷。**批量/重跑脚本必须每次换新输出文件名或先 `rm` 旧产物**，否则第一次成功、后续全部 rc=1。
   - 证据：`perf-coldstart/FINAL-PERF.md` §6-1（A/B 测量脚本复现：一整遍样本全部 rc=1，整遍作废）。

另注（非契约参数项，详见 STATE.md §1 功能实测小结）：worker 会无条件把 profile 的 `fonts.conf` 覆写为空 fontconfig（`fc-list`=0），唯一字体入口是 `--font-file` 逐文件；kit 的 `systemFontDirectories()` 默认 XDG 路径不含 `/system/fonts`，真机部署必须显式传 `fontDirectories`。证据：`ops-test/results-matrix.md` #14–#16、「对 cli-contract.md 的更正」第 7 条。
