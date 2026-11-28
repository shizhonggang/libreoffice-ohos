# LibreOffice-OHOS 快速上手（第一次使用先读这一篇）

> **发布状态：待源码与许可材料补齐，尚未公开发布。** 当前本地资产仅供验收；移除 lpsolve 不代表已履行全部第三方义务。完整源码获取入口、实际补丁集、第三方许可文本/版权声明与资源树清单仍须对账，文档和元数据补齐后统一重打资产及 SHA256SUMS；本轮不重打包。

这是一个跑在鸿蒙 PC 上的 **headless Office 引擎**：静态 aarch64 可执行文件，把 Office 文档本地转成 PDF（可输出格式的白名单是 docx/odt/txt/xlsx/ods/csv/pptx/odp，当前真机只验证了 DOCX → PDF），或把 PDF 光栅化成 RGBA tile。它**不是**办公套件 GUI——没有窗口、没有菜单，只接受命令行参数、只吐 JSON 状态。

本文面向**第一次拿到产物的使用者**，重点是"最短路径跑通"和"别踩已知的坑"。所有数字来自鸿蒙 PC（HAD-W24）真机实测，证据位置见第七节。

> **⚠️ 成熟度声明（先看这一条）**
> 本包为**交付版**（干净树重建、DIAG 探针全剥离、已签名）：`bin/dsoffice` sha256 `7f90cc33…`、215,557,496 B。本文写的是已实测跑通的能力，不构成稳定性/性能承诺；从发布 tar 解包→安装→运行→卸载的完整演练记录存于仓库 `packaging/` 目录（包内文档冻结于打包时刻）。发布状态与资产结构请以 `release/README.md`、`release/RELEASE.md` 为准。
>
> **本文与其他文档的分工**：环境细节（字体机制、签名三态、kit 限制）见 [ENVIRONMENT.md](./ENVIRONMENT.md)；打包/版本/资产结构见 [RELEASE.md](./RELEASE.md)；发布与包装视角见 [README.md](./README.md)；CLI 的源码级契约与逐条实测见 `cli-contract.md`、`ops-test/results-matrix.md`。本文只讲第一次怎么跑起来、以及已知的坑——重叠处只引用，不复制。

---

## 一、它能做什么

一句话：**一个文件，一次调用，把 Office 文档变成 PDF**。不需要装 LibreOffice/WPS，不联网，不依赖系统里的任何办公组件。

真机实测（6 份 DOCX → PDF，同一台机器、同一套参数）：

| 文档 | 页数 | 耗时（真机） | 产物大小 |
|---|---|---|---|
| basic.docx | 2 | 400 ms | 26,791 B |
| table.docx | 2 | 387 ms | 21,094 B |
| image.docx | 2 | 528 ms | 31,367 B |
| chinese.docx | 3 | 452 ms | 24,612 B |
| styles.docx | 3 | 466 ms | 29,910 B |
| long.docx | 24 | 552 ms | 76,254 B |

几个解读（都有实测支撑）：

> **样本边界**：6 份历史机制版逐份单次 387–552 ms；约 370 ms（335–440 ms）及约 950 ms（914–986 ms）的后续复测只用 basic.docx（最终候选 7f90cc33 / 交付版 1e0da8f5 热态各 20 次、warmup、共用已初始化 profile；冷启 4 组新 inode）。long/表格/图片未在该轮重测；不能用 basic 推全部、推初始化地板或推新倍率。依据 `perf-coldstart/FINAL-PERF.md` §2/§3/§5/§8。

1. **basic.docx 单输入复测：新 inode 首跑 ~950 ms（914–986 ms），预热后热态 ~370 ms（335–440 ms）**（同机 A/B 交替各 20 次，与交付版中位差 +0.4%、4 遍符号翻转 ⇒ 无可测差异）。第一次慢主要是内核按 inode 对 216 MB 二进制做整文件 Merkle 校验 + 页入（拆解见 `README.md` §3.3）。
2. **不能据页数推出统一成本**：历史 long 与 basic 单次相差约 150 ms；这不等于已分离初始化与每页成本。basic 的约 0.37 s 不应当作其它输入的地板。
3. **比同机 WASM 版快 11–16 倍**：同一批文档用 `libreoffice-kit-wasm`（6 份 × 3 次的中位数）是 5,982–6,897 ms/次。
4. **内存可控**：24 页文档的峰值 RSS 为 138.9 MB（`getrusage`）。
5. **部署形态简单**：静态链接 ELF64 AArch64，`DT_NEEDED=0`、无 `PT_INTERP`（不依赖任何系统 `.so`）；交付版 strip 后 **216,052,144 B**、自签后 **216,061,304 B**（sha256 `1e0da8f5…`）。
   - **解包后裸载荷 = 294,247,571 B**（`du -sb` 实测；≈294 MB apparent，磁盘占用约 300 MiB）。旧"≈308 MB"是混合单位近似。
   - **发布 tar（脚本 `--payload` 模式演练实测）= 296,691,712 B（lpsolve 产物）/ 297,195,520 B（上一交付版），≈296.7–297.2 MB**；xz 后 63,773,368 B（本发布包资产名的逐字节实测值与 sha256 见随包 `SHA256SUMS`）。旧口径"512,665,600 B / 解包约 511 MB"是把含 `bin/dsoffice.unsigned`（216 MB 永不执行副本）与测试 profile 的 staging tar 当成了发布体积，**已作废**。已实测：解包后 basic/long 均 rc=0（2/24 页）、签名 VALID、产物与验收 PDF 对象级规范化比对全匹配（两版二进制各验一次）。

---

## 二、⚠️ 三个必读的坑

按踩坑概率排序。这三个不解决，后面的命令一定失败或"看起来成功其实结果不对"。

### 坑 1：字体——不传字体，中文全是空白（头号坑）

1. **机制是设计如此，不是 bug**：引擎每次运行前会**无条件**把 `<profile-directory>/fonts.conf` 覆写成一个空 fontconfig，不扫目录、不读 XDG、不读系统 fontconfig。所以"系统里有字体"不等于"引擎能用字体"。
2. **唯一入口是 `--font-file <文件>`**，可重复传，一次一个文件。传目录会报 `Font is not a regular file`。
3. **不传字体的后果**：能出 PDF，但中文字形全部缺失，PDF 里只嵌入内置的 `OpenSymbol`，一个中文字都没有。
4. **⚠️ 最容易误判的一条（原生 worker 特有）**：`missingFonts` 字段**恒为空**，不能当作"字体没问题"的判据。真机实测 stdout 是 `{"ok":true,"missingFonts":[]}`，但产物里只有 OpenSymbol。本次验证同时留下了两组对照：
   - `chinese-dev.pdf`（未传字体）：`/BaseFont` 只有 `OpenSymbol`，24,612 B；
   - `chinese-font.pdf`（传了 `/system/fonts` 的两个 CJK 字体）：`/BaseFont` 是 `NotoSansCJKjp-Regular` 子集，95,890 B，页数不变。
   所以**判断字体是否真的用上，必须看 PDF 内嵌字体（BaseFont）**，见第四节的检查命令。
5. **补救通路（真机实测有效）**：直接传 `/system/fonts` 下的 CJK 字体即可：
   ```sh
   --font-file /system/fonts/NotoSansCJK-Regular.ttc \
   --font-file /system/fonts/NotoSerifCJK-Regular.ttc
   ```
6. **通过系统「设置 → 字体安装和管理」导入的字体，引擎看不见**（实测：设置界面里能看到 Arial/Times New Roman，`fc-list` 里名字含 arial 的 0 条）。给引擎用的字体：放 `~/.local/share/fonts/` 并由 kit 枚举，或直接用 `--font-file` 指向文件（三条路径见第四节）。

### 坑 2：签名——不签名根本执行不了

鸿蒙内核在 `execve` 时校验整个文件的 Merkle 根，二进制必须带 `.codesign` 段。三种失败形态要分清（都有实测样本）：

1. **失败码 126 + `Permission denied`** → 文件**没有** `.codesign` 段。先查：`readelf -S dsoffice | grep codesign`。
2. **失败码 126 + `Operation not permitted`** → 段在，但**签名后被改过哪怕 1 字节**（包括 `strip --debug` 这类"只动调试信息"的操作）。
3. **失败码 127 + `Error loading shared library`** → 不是主程序的问题，是它依赖的某个 `.so` 没签名（全静态版本不会出现这一条；本产物是全静态）。

**流水线铁律：`strip → 签名 → 打包`，签名之后不得再改任何字节。**

两个容易搞错的点：

1. **"要不要手签"取决于链接器，不取决于平台**。ohos-target clang（如 NDK 15.0.4）链接时会**自动写出有效 `.codesign`**，零额外步骤；**zig / GNU ld 的产物没有该段，必须手工签**——本项目产物属于后者。
2. 签名工具是仓库里的 `step3-prep/self-sign.py`（纯 stdlib，不依赖第三方包）。用法见第三节第 2 步，用它 `--verify` 期望得到 `RESULT: VALID`。历史机制版（非交付版）的实测值：`216,061,304 B`、`sha256 e87078b2…ffaab3ac`、`--verify` = VALID（HPC 与本机各验一次，字节零改动）。

### 坑 3：运行位置——`/tmp` 整目录 noexec，`hdc shell` 也执行不了

1. **`/tmp` 整个目录是 `noexec`**：无论签没签名，放在 `/tmp` 下执行一律 126，**签名也救不了**。请把二进制放在 `$HOME` 内的目录（例如 `~/lo-dist/`）。
2. **要在系统终端（`hishell`，DSH shell 同源）里跑**：`hdc shell` 的 SELinux 上下文是 `u:r:sh:s0`，内核执行校验只认 `*_exec` 类标签，该上下文下执行任何 ELF 都会被拒，**与签名无关**。判据：
   ```sh
   cat /proc/self/attr/current
   # 期望：u:r:hishell_hap:s0   ← 可执行
   # 若是：u:r:sh:s0            ← hdc shell，不能执行
   ```
   说明：这条来自 `release/README.md` 第 6 节的历史记录，**本轮真机验收未重测**；本轮所有测试都在 `$HOME` 下、DSH shell 内完成，与该结论一致。
3. 其它拉起方式（cron、自建服务、自动化框架）**未逐一验证**，不要假定可用。已知可用路径是"用户会话内的系统终端"。

---

## 三、快速开始

前提：鸿蒙 PC（aarch64）、能在系统终端里执行命令、`$HOME` 下有一个可写目录。

### 第 1 步：准备目录

把产物按下面的布局放好（这个布局与 `prebuilds.json` 的 `bin/` + `lo/` 语义一致）：

```text
$HOME/lo/
├── bin/
│   └── dsoffice          # 已签名的静态 ELF
└── lo/
    ├── program/          # 引擎资源（--program-directory 指这里）
    ├── share/
    ├── presets/
    ├── readmes/
    ├── LICENSE
    └── NOTICE
```

如果你拿到的是**发布 tar 包**，里面的二进制通常已经签好（发布流水线是 `strip → 签名 → 打包`），解包即可用；`release/install.sh` 负责安装/卸载与 tar 的 SHA-256 校验（`--require-signature` 会检查 `.codesign` 段是否存在）。如果你拿到的是 `.unsigned` 或自己构建的产物，先走第 2 步。

### 第 2 步：给未签名产物签名（已签好的跳过）

```sh
# 在产物所在目录执行；self-sign.py 在仓库 step3-prep/ 下
python3 step3-prep/self-sign.py dsoffice.unsigned dsoffice
python3 step3-prep/self-sign.py dsoffice --verify     # 期望：RESULT: VALID
readelf -S dsoffice | grep .codesign                  # 期望：出现 .codesign 段
```

签完就**不要再 strip / objcopy / patchelf / 改任何字节**，否则执行会变成 126 `Operation not permitted`。

### 第 3 步：跑第一条命令（可直接复制）

下面这段在系统终端里整段粘贴即可，只改 `IN_DOCX` 指向你手上的文档。三个路径都必须是**绝对路径**，输出文件必须**尚不存在**：

```sh
BASE=$HOME/lo
IN_DOCX=$HOME/work/你的文档.docx
PROFILE=$HOME/work/profile
OUT_PDF=$HOME/work/out/first.pdf

mkdir -p "$PROFILE" "$(dirname "$OUT_PDF")"
"$BASE/bin/dsoffice" --operation convert \
  --input-path "$IN_DOCX" \
  --output-path "$OUT_PDF" \
  --program-directory "$BASE/lo/program" \
  --profile-directory "$PROFILE" \
  --format pdf \
  --max-output-bytes 134217728 \
  --max-image-resolution 144
```

期望结果：

1. **exit code 为 0**；
2. stdout **只有一行 JSON**：`{"ok":true,"missingFonts":[]}`；
3. 输出文件存在，**前 5 个字节是 `%PDF-`**。

`--operation convert` 可以省略（缺省就是 convert），写出来只是更明确。

### 第 4 步：确认"真的成功"（别只看 exit code）

1. 检查页数是否符合预期（PDF 页对象计数与页面树 `/Count` 两种口径一致）。
2. **中文文档必须再查字体**（否则就是坑 1 的"能出 PDF 但中文全空"）：
   ```sh
   strings "$OUT_PDF" | grep -o '/BaseFont */[A-Za-z0-9+,-]*' | sort -u
   # 只有 OpenSymbol           → 字体没传进去（中文丢失）
   # 出现 NotoSansCJK*/NotoSerifCJK* → 字体生效
   ```
3. 中文文档请按第四节的写法补上 `--font-file` 再跑一次。

### 第 5 步：更多操作

- **表格重算**：不是 operation，是选项——`--recalculate true` + `--format xlsx`（或 `ods`）。
- **PDF 转图片**：`--operation render-images`，输入 PDF 时走 PDFium 旁路，不碰文档加载，更快；输出是 `--scratch-directory` 下的裸 RGBA tile，stdout 是 `ready` → 若干 `paint` → `done` 的行协议。

---

## 四、字体怎么给（三条路径 + 一条验证）

### 路径 1：`--font-file` 逐个文件（CLI 唯一入口）

```sh
--font-file /system/fonts/NotoSansCJK-Regular.ttc \
--font-file /system/fonts/NotoSerifCJK-Regular.ttc
```

- 可重复，一次一个**文件**；传目录报 `Font is not a regular file`。
- 中文文档实测效果：24,612 → 95,890 B，PDF 嵌入 `NotoSansCJKjp` 子集，页数不变，耗时 549 ms。
- 这是唯一对"直接调 CLI"生效的入口——因为引擎的 fontconfig 是空的（坑 1），**它不会去扫任何目录**。

### 路径 2：`~/.local/share/fonts/`（放字体文件，供取路径或供 kit 枚举）

把 `.ttf/.ttc/.otf` 放进 `~/.local/share/fonts/` 并可 `fc-cache -f`。注意它的作用不是"引擎自动发现"：

- 直接调 CLI 时，仍需把该目录下的**具体文件路径**传给 `--font-file`；
- 通过 kit 调用时，kit 的 `systemFontDirectories()` 默认就包含 `~/.fonts` 和 `~/.local/share/fonts`，它会枚举目录后逐个转成 `--font-file`。
- 通过系统「设置 → 字体安装和管理」导入的字体**不在这些路径里**，引擎看不见（坑 1 第 6 条）。

### 路径 3：通过 DSH kit 调用时，显式传 `fontDirectories: ['/system/fonts']`

kit 的默认字体目录是 XDG 路径，**不含 `/system/fonts`**。在鸿蒙上必须显式给：

```js
createConverterFactory({ fontDirectories: ['/system/fonts'] })
```

### 一条验证：看 PDF 内嵌字体，不看 `missingFonts`

```sh
strings out.pdf | grep -o '/BaseFont */[A-Za-z0-9+,-]*' | sort -u
```

- 只有 `OpenSymbol` ⇒ 实际没用到任何文字字体（中文会是空白/回退）。
- 出现 `NotoSansCJK*` / `NotoSerifCJK*` 子集 ⇒ 字体真的生效了。
- **不要用 `missingFonts: []` 判断字体没问题**（原生 worker 恒空；WASM/kit 那条路径会正常报缺项，两者口径不同，见 `ENVIRONMENT.md` 第一节第 5 条）。

---

## 五、CLI 参考

### 参数表（12 项，抄自 worker 源码的 `parse()`）

| 选项 | 必填 | 默认 | 说明 |
|---|---|---|---|
| `--operation` | 否 | `convert` | 只有 `convert` / `render-images` 两个值 |
| `--program-directory` | 是 | — | 绝对路径，指向包内 `lo/program` |
| `--input-path` | 是 | — | 绝对路径，输入文件 |
| `--output-path` | convert 时是 | — | 绝对路径；**目标必须不存在** |
| `--scratch-directory` | render-images 时是 | — | 绝对路径；tile 落盘处 |
| `--profile-directory` | 是 | — | 绝对路径；引擎 profile，会往里写 `fonts.conf` |
| `--format` | 否 | `pdf` | `pdf docx odt txt xlsx ods csv pptx odp` |
| `--sheet` | 否 | 空 | 仅 `--format csv` 允许 |
| `--recalculate` | 否 | `false` | 仅 `xlsx`/`ods` 允许 |
| `--font-file` | 否 | 空 | 可重复；逐个字体文件 |
| `--max-output-bytes` | 是 | — | 正整数；超限删输出并报 `output-too-large` |
| `--max-image-resolution` | 是 | — | 正整数；对 PDF 光栅（render-images）路径无效，见第六节 |

### 解析规则与硬约束

1. 严格 `--选项 值` 成对出现；布尔也要显式写 `true`/`false`（没有单值开关）。
2. 路径参数（`--program-directory` / `--input-path` / `--output-path` / `--scratch-directory` / `--profile-directory`）都按**绝对路径**使用，相对路径会报 `Worker requires absolute paths`。
3. `--max-output-bytes` 与 `--max-image-resolution` 是**必填**，缺了报 `Worker limits are required`。
4. `--output-path` 已存在直接失败——调用方必须给新文件名。
5. `--operation` 可省略（默认 convert）；**没有 `recalculate` 这个 operation**，重算用 `--recalculate true`。
6. **没有 `--help` / `--version`**：传了会报 `Missing worker argument value`（合法 JSON + exit 1，没有帮助文本）。这是已知问题，发布前应补。
7. stdout 只有一行 JSON：成功 `{"ok":true,"missingFonts":[]}`，失败 `{"ok":false,"code":"…","error":"…"}` 且 exit 1。
8. `.pdf` 扩展名**大小写敏感**：小写 `.pdf` 走 PDFium 旁路（不碰文档加载）；`.PDF` 会落到文档加载路径，走的是完全不同的代码路径，不要混用。

### 常见错误信息对照

1. `126 Permission denied` → 没有 `.codesign` 段 → 签名。
2. `126 Operation not permitted` → 签名后字节被改动 → 回滚改动、重新签。
3. `127 Error loading shared library` → 某个 `.so` 未签名（全静态版不会出现）→ 给该库签名。
4. `Font is not a regular file` → `--font-file` 传了目录 → 改成具体字体文件。
5. `Worker requires absolute paths` → 有路径是相对路径 → 全部改成绝对路径。
6. `Output path already exists` → 输出文件已存在（**幂等保护，不是引擎故障**）：`rc=1`、stdout 就是这条 JSON、stderr 为空、约 19 ms 返回 → 每次换新文件名或先 `rm`；批量脚本尤其注意。
7. `Missing worker argument value` → 参数落单（或传了 `--help`/`--version`）→ 检查成对出现。
8. `Unknown worker operation` → operation 值不合法 → 只用 `convert` / `render-images`；重算改用 `--recalculate`。
9. `Recalculation output must be XLSX or ODS` → 重算必须配 `--format xlsx` 或 `ods`。
10. `output-too-large` → 产物超过 `--max-output-bytes` → 调大上限或降低分辨率/页数。
11. `PDFium could not open the PDF` → 输入不是合法 PDF（PDF 旁路会干净地报这个错）。

---

## 六、已知限制（诚实列出）

1. **PDF 元数据时间戳有时区表示差异**：XMP 与 `/Info` 里的时间戳，一个环境写成 `2026-11-28T14:53:00+08:00`（本地时区，25 字符）、另一个写成 `2026-11-28T06:54:43Z`（UTC，20 字符），5 处 × 5 字节 = **同内容产物差 25 字节**。实测 6 份文档真机版比 qemu 版**恰好各少 25 字节**；逐对象比对只有 XMP `/Type/Metadata` 与 `/Info` 两个对象不同，内容流/字体/图像/页字典逐字节相同。**不影响内容、排版、页数。**
2. **`--max-image-resolution` 对 PDF 光栅路径无效**：输入是 PDF 时，tile 尺寸 100% 由调用方 `P` 行的 canvas(px) + twips 决定；72 与 144 产出的 tile sha256 相同。该参数只作用于 convert 导出的位图降采样（该路径本轮未验证）。
3. **`--sheet` 选表未验证**：参数与约束在源码层明确（仅 csv、名字精确匹配），但端到端未跑通，原因是测试样本问题。
4. **字体族名不会被"精确满足"**：`missingFonts` 是"文档声明的家族名 vs 字体 name 表"的字面差集，度量兼容替代只改渲染、不改登记口径。要让它消项，唯一路径是让字体在自己的 name 表里声明那个家族名（做法与分发风险见 `ENVIRONMENT.md` 第一节第 3、4 条）。**不要注入/分发 Arial、Times New Roman 等商业字体名。**
5. **系统设置里导入的字体引擎看不见**（观测事实；具体存储机制未定位，见 `ENVIRONMENT.md` 第四节第 2 条）。
6. **没有 `--help`/`--version`**；部分错误路径会把 C++/std 原文塞进 JSON 的 `error` 字段（可读但不像人话），发布前应清洗。
7. **一次调用一个操作**。basic 的热态端到端约 0.37 s（335–440 ms），不是已测得的通用初始化地板；不同文档、批处理吞吐、大图与复杂排版须另测。
8. **成熟度与发布形态**：本包为交付版（干净树重建、探针剥离、已签名，sha256 `7f90cc33…`、215,557,496 B）；解包→安装→运行→卸载的完整演练记录见仓库 `packaging/` 目录。本文不构成稳定性/性能承诺。
9. **输出路径不能复用（幂等保护，踩坑高频）**：对同一 `--output-path` 第二次写入会**立即**失败——`rc=1`、stdout 为 `{"ok":false,"code":"failed","error":"Output path already exists"}`、stderr 为空、耗时约 19 ms（看起来像"引擎秒挂"，实际是保护）。**批量或重跑脚本必须每次换新文件名或先 `rm` 旧产物**，否则第一次成功、后面全失败。

---

## 七、验证过什么（每条结论可追溯）

### 已验证

1. **6 份文档页数 6/6 正确**（期望 2/2/2/3/3/24，与 `testdata/expected-pages.json` 一致），且用两种口径交叉核对：`/Type /Page` 对象计数 + 页面树 `/Count`。本次复跑 `step3-prep/check-pages.py` 得到同样页数。
2. **真机性能**：逐份单次实测 387–552 ms；**basic 单输入复测 = 热态 ~370 ms（实测区间 335–440 ms）/ 冷启 ~950 ms（区间 914–986 ms）/ 与交付版无可测差异（中位差 +0.4%，4 遍符号翻转）**，依据 `perf-coldstart/FINAL-PERF.md`；峰值 RSS 138.9 MB（24 页文档）。
3. **与 qemu 产物逐对象比对**：6 份对象数完全相同（basic 38、table 35、image 39、chinese 35、styles 54、long 113），只有 2 个元数据对象不同（即第六节第 1 条的 25 字节）。
4. **字体对照**：`chinese.docx` 不传字体 24,612 B / 传 CJK 字体 95,890 B；`/BaseFont` 从 `OpenSymbol` 变为 `NotoSansCJKjp-Regular` 子集；页数均 3。
5. **签名（历史机制版，非交付版）**：`216,061,304 B`、`sha256 e87078b2…ffaab3ac`、`.codesign` 段存在、`--verify` = VALID（HPC 与本机各验一次，字节零改动）。
6. **ELF 形态**：`readelf -d` 输出 `There is no dynamic section in this file`，无 `PT_INTERP`（本机复核）。
7. **CLI 契约**：12 项参数名与参考契约 12/12 一致；20/20 负例返回合法 JSON + rc=1 + 可读消息。

### 证据位置（按结论对号）

1. 真机性能、页数、字体对照、25 字节差异：`acceptance/device-native-20261128/README.md`，以及同目录 6 份 `*-dev.pdf`、`chinese-font.pdf`、`*.stdout`/`*.stderr`、`SHA256SUMS.txt`。
2. WASM 对照基线（5,982–6,897 ms、页数与产物体积）：`step3-prep/baseline/BASELINE.md`、`wasm-baseline.json`（6 份 × 3 次全量）。
3. CLI 参数、解析规则与实测更正：`cli-contract.md` 第 2 节与第 7 节；功能/负例矩阵 `ops-test/results-matrix.md`。
4. 字体机制（空 fontconfig、`--font-file`、kit 默认目录不含 `/system/fonts`、导入字体不可见）：`ENVIRONMENT.md` 第一节。
5. 签名三态与流水线铁律：`ENVIRONMENT.md` 第二节、`codesign-verify/REPORT.md`。
6. 运行位置与终端约束（`/tmp` noexec、`hdc shell`）：`ENVIRONMENT.md` 第二节第 2 条、`release/README.md` 第 6 节。

### 明确未验证 / 边界

1. **发布形态演练**：解包→安装→运行→卸载的完整链路在打包完成后单独执行一次，记录见仓库 `packaging/dist-20261128/README.md`（包内文档冻结于打包时刻，本条按打包时状态书写）。
2. **`hdc shell` 执行限制本轮未重测**：该结论引自既有记录（`release/README.md` 第 6 节），本轮测试未覆盖。
3. **格式面只覆盖 DOCX → PDF**：pptx/odp/xlsx/ods/csv 等格式的端到端转换、表格重算、`--sheet` 选表均**未在真机验收**。
4. **`render-images` 的像素级验证在 qemu-aarch64 上完成**（`ops-test/results-matrix.md`），本轮真机验收未覆盖该路径。
5. **版本归属**：历史机制版含探针；干净交付版 `1e0da8f5…` 与最终候选 `7f90cc33…` 须分别按各自验收记录核对，不混用哈希或测试结论。正式发布仍待源码/许可补齐与资产统一重打。

---

有问题请提 issue，并附上：命令原文、exit code、stdout 的 JSON、以及（中文文档）`/BaseFont` 检查结果。这四项基本能定位绝大多数"跑不通/结果不对"的问题。
