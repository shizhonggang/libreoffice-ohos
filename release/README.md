# libreoffice-ohos

> **发布状态：待源码与许可材料补齐，尚未公开发布。** 当前本地资产仅供验收；移除 lpsolve 不代表已履行全部第三方义务。完整源码获取入口、实际补丁集、第三方许可文本/版权声明与资源树清单仍须对账，文档和元数据补齐后统一重打资产及 SHA256SUMS；本轮不重打包。

**LibreOffice headless for HarmonyOS** —— 鸿蒙 DOCX/PDF 转换引擎，aarch64 静态单文件 CLI（`dsoffice`），以「一个已签名的静态 ELF worker（`bin/dsoffice`）+ `lo/` 资源目录」的 tar 包分发，通过 `spawn(executable, argv)` 提供文档转换与页面位图渲染。

在找 **LibreOffice on HarmonyOS**、**鸿蒙上的 DOCX→PDF 转换命令**、或 **aarch64/musl 静态单文件 headless office CLI** 的，就是这个项目：它把 LibreOffice 的转换/渲染能力编成鸿蒙原生进程，不依赖容器、不依赖系统 LibreOffice、不需要 root。

> **2026-11-28 修订**：包布局与文件名已按真机验收产物更新（`bin/dsoffice` + `lo/{program,share,presets,readmes,LICENSE,NOTICE}`）。旧口径 `bin/libreoffice-kit` + `program/program` 已在 §5.1 标注为历史，保留供追溯。

**商标与非官方声明**：本项目是**非官方构建（unofficial build）**，与 The Document Foundation 无隶属或背书关系。LibreOffice 是 The Document Foundation 的注册商标。本仓库及其发布物料中不得出现「LibreOffice 官方鸿蒙版」这类措辞；`libreoffice-ohos` 仅为描述性项目名。

> **English abstract.** A natively built, headless LibreOffice engine for HarmonyOS PC (aarch64, musl, HongMeng kernel 1.13.0), shipped as a signed worker ELF plus its `lo/` resources in a tarball. Unofficial build, not affiliated with or endorsed by The Document Foundation; LibreOffice is a registered trademark of TDF. Search terms: LibreOffice HarmonyOS, headless office CLI, DOCX to PDF on arm64. It is a general-purpose engine for any AI agent or program — not tied to a single framework. Invocation is a process-level contract: 12 named options, file paths in and out, one JSON result on stdout. No GUI, no macros, no Java, no UNO API for callers. The contract and binary facts below were cross-checked against source and binary strings. Runtime status (2026-11-28): a signed static worker runs on HarmonyOS PC and **6/6 test DOCX → PDF conversions succeed** — basic.docx-only A/B hot **~370 ms** per conversion (measured range 335–440 ms; per-document single runs 387–552 ms) — on final candidate `7f90cc33` and delivery build `1e0da8f5`; no measurable difference for that single input between these two builds (A/B median delta +0.4%, sign flips across 4 passes). Packaging checklist and from-tarball drill: see `RELEASE.md`.

---

## 1. 它解决什么问题

LibreOffice 官方不提供 HarmonyOS 的原生构建，鸿蒙上也没有可用的 headless LibreOffice CLI：系统里的办公套件是图形应用（WPS），而现有的 AI/脚本工具链在 musl/ohos 上只能落到 **WASM 版引擎**——每次转换重新实例化一个 WASM worker。2026-11-27 的一份自测（6 份 docx→pdf × 3 次）观测到 5.9–7.4 秒/次，拟合约 6.2 秒 + 28.8 毫秒/页——**这只代表该测试集**，不是普遍规律。对批处理勉强可用，对交互式调用不可接受。

本项目把 LibreOffice 的转换/渲染能力编成**原生 aarch64 musl 进程**，自签名后在鸿蒙 PC 上直接运行，从而：

- 去掉 WASM 编译/实例化开销，给所有调用方一个**原生进程级**的转换引擎；
- 契约**沿用 DeepSeek `libreoffice-kit` 的 worker 协议**（不是上游 `soffice --headless --convert-to` 那套参数），任何语言/任何 AI 只要能 spawn 子进程就能用；
- 以 GitHub Release 的 tar 包分发，不要求安装 HAP、不要求 root、不要求系统里存在 LibreOffice。

**它不做的事**：不是 LibreOffice 桌面版的替代品。不提供 GUI、宏（Basic/Python 脚本）、Java 扩展、OLE 编辑、邮件合并，也**不向调用方暴露 UNO API**（引擎内部仍用 UNO/LOK，但那是实现细节）。契约只承诺「conversion」与「render-images」两类操作。

## 2. 项目状态（逐条给证据，不做乐观表述）

### 2.1 当前状态（2026-11-28 真机验收后）

1. **真机可执行**：交付二进制为静态 aarch64 ELF（`DT_NEEDED=0`、无 `PT_INTERP`），strip 后 **216 MB**、签名后 **216,061,304 B**；`.codesign` 段存在、`step3-prep/self-sign.py --verify` = VALID；在 `$HOME` 内、DSH shell 下直接执行，无 126/127。
2. **DOCX → PDF 真机通过 6/6**：页数与期望完全一致（2/2/2/3/3/24，两种口径交叉核对），耗时逐份单次实测 387–552 ms；basic 单输入热态复测 ~370 ms（实测区间 335–440 ms；同机 A/B 交替各 20 次、与交付版中位差 +0.4%）、首次 exec 冷启 ~950 ms（区间 914–986 ms），24 页文档峰值 RSS 138.9 MB。证据：`../acceptance/device-native-20261128/`（六份 `*-dev.pdf` + stdout/stderr + `SHA256SUMS.txt`）。
3. **字体是独立层、不是阻塞项**：不传字体也能出 PDF，但只嵌内置 `OpenSymbol`（中文丢失）；传 `/system/fonts` 的 CJK 字体后 chinese.docx 24,612 → 95,890 B、嵌入 `NotoSansCJKjp` 子集、页数不变。详见 §8。
4. **包布局与体积（三个口径别混）**：`bin/dsoffice` + `lo/{program,share,presets,readmes,LICENSE,NOTICE}`（与 `prebuilds.json` 的 `bin/` + `program` 语义一致）。
   - **解包后裸载荷 = 294,247,571 B**（`du -sb` 实测：bin 216,061,304 + `lo/` 78,186,267；≈294 MB apparent，**磁盘占用约 300 MiB**）。旧"≈308 MB"是 216 MB(bin) + 92 MiB(lo) 的混合单位近似。
   - **发布 tar（`package-release.sh --payload` 模式实测）= 296,691,712 B（lpsolve 产物）/ 297,195,520 B（上一交付版），≈296.7–297.2 MB**；xz 后 63,773,368 B。包内数据 ≈294.43 MB（`bin/dsoffice` + `lo/` 78,186,267 + 发布文档约 173 KB）+ 约 2.7 MB tar 头/填充；体积随二进制与包内文档微变。**已从解包目录实测跑通**（`../packaging/rehearsal-release-20261128/`、`../packaging/rehearsal-lpsolve-20261128/`）。制作时**必须**用脚本的 `--payload` 模式（只白名单拷贝，自动排除 `*unsigned*`/`*mech-*`/`profile*`/`out/`/`*.bak*`）；旧 staging tar 512,665,600 B 含未签名副本与测试 profile，不是发布体积。
   - 旧口径"解包后目录约 511 MB"是把 staging tar 内容（含 unsigned 与 profile）当成了安装占用，**已作废**。
5. **交付版（干净树重建）已完成真机复测（2026-11-28 15:30）**：签名件 216,061,304 B、sha256 `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21`（未 strip 2,434,910,832 B / `f91b9ca6549f534a…` → strip 216,052,144 B → 自签 216,061,304 B）；7 份产物与参照 PDF「时间戳规范化后逐对象一致」，耗时逐份单次实测 381–529 ms（列表内首份含冷启；冷启合并口径 ~950 ms、区间 914–986 ms）。证据：`../acceptance/device-delivery-20261128/`（`run-device.log`、`compare-result.txt`、`SHA256SUMS-delivery.txt`）。
   - 机制验证版（`5a21f851…`，含 `[DIAG9]` 探针）的 sha256 仍**不得**当发布件填用；§11 耗时表即来自机制版。
   - **lpsolve 合规轮产物（2026-11-28 15:55）**：`bin/dsoffice` 已替换为 `7f90cc33…`（215,557,496 B、签名 VALID），本机 basic（2 页）/long（24 页）冒烟通过；待 basic+long+recalc 真机冒烟全绿后定版。
   - **正式发布仍待**：最终产物定版 + 打包、真实产物安装/校验/卸载演练、`BUILD-INFO.txt` 按最终版回填。在此之前不得对外宣称"已发布"。
6. **未验证**：DOCX→PDF 以外的格式端到端、表格重算、`--sheet` 选表、`render-images` 真机路径（其像素级验证在 qemu 上完成）、从发布 tar 安装后从零跑通。见 §14。

### 2.2 历史快照（2026-11-27，**已被 2.1 的 11-28 真机实测取代**，保留供追溯）

| 项目 | 状态（2026-11-27） |
|---|---|
| 构建产物（**两份候选，发布用哪份未定**） | ① 动态版：215,482,408 B（strip），mtime `19:11:25 +0800`，sha256 `6278fd442165d1987399570fb5c9cce97ce7e86cc04cd5bef75fb3bd5f697b45`；② 静态版：sha256 `dd43955cb78edf67befa32319409ca0e2b00491ed009f0489277ce575ab552ed`（构建侧 2026-11-27 报出；体积/时间见其记录） |
| ELF 形态 | 动态版：`ELF64 ARM aarch64, **dynamically linked**, interpreter /lib/ld-musl-aarch64.so.1, stripped`；`NEEDED`: `libfontconfig-lo.so.1.16.1`、`libc.so`；**无 RPATH/RUNPATH**。静态版：`readelf` **无 NEEDED、无 INTERP**（全静态） |
| 链接形态为何有两版 | 早期判断：gbuild 未接受 `-static`，且 `external/fontconfig` 的 LINUX 分支 `--disable-static` 强制产出 `.so`，fontconfig 是唯一动态输入。构建侧随后又报出无 NEEDED/INTERP 的静态产物——说明该限制已被某种方式绕过，**具体做法尚未固化进配方**。两版的体积、启动、字体行为差异未对比 |
| 签名 | 两份**都还没有 `.codesign` 段** ⇒ 在设备上都**不能执行**（`EACCES`/126）。签名是 step3 的事 |
| 真机运行（2026-11-27） | 真实 worker **无参数可启动**；但 **basic DOCX → PDF 转换 SIGSEGV（段错误）** ⇒ **当时不支持任何文档转换**。当时的纪律是发布演示保持「未验证/失败」（已被 §2.1 取代） |
| 发布脚本安全测试 | `scripts/security-tests.sh` 的 **36 项**隔离负例**全部通过**（临时 HOME + 哨兵：版本遍历/路径注入/恶意归档/hardlink/设备文件/缺或重复校验和/符号链接替换/缺 readelf/wrong-arch/unsigned 默认/外来软链/回滚 等）；注意测试用的是**合成 ELF**，不是真实引擎 |
| 构建配方 | **未完全固化**：configure/工具链/打包步骤仍在收尾，尚不能保证他人按文档重建出同一 sha256 |
| CLI 契约 | 已核验：`engine/native/worker.cxx` 源码 + 二进制 strings 交叉验证（12 个参数名 / 两条 operation / 错误串） |
| 运行时行为 | **未做端到端验证**：没有真机跑过这份 aarch64 产物（x86_64 登录节点无 aarch64 模拟器；本机未部署） |
| 分发材料（本目录） | 草稿：文档/脚本/合规材料已写，资产未打包、未发布 |

**（2026-11-27 的结论，已被 §2.1 取代）** 当时仓库提供的是「契约 + 合规材料 + 打包脚手架」，转换在真机 SIGSEGV。**2026-11-28 起 DOCX→PDF 已在真机跑通（6/6）**；但发布件尚未定版，上表所有条目仍按「发布验收未完成」对待。

## 3. 能力边界

> **先看这一条**：以下「支持」是**契约设计目标**。2026-11-28 真机已跑通 **DOCX → PDF（6/6）**；其它格式/操作仍是契约承诺、**未在真机验证**。发布材料只允许写「DOCX→PDF 已真机通过」，不得外推成「全部格式可用」。

**支持（契约承诺；仅 DOCX→PDF 在真机验证过）**

- 文档转换：用 `--format` 指定输出格式，输入由 `--input-path` 给文件（Writer / Calc / Impress 的导入路径）
- 导出 PDF（`--format pdf`，也是默认值）
- 表格重算：`--recalculate true`（仅 `xlsx`/`ods` 输出；要求引擎支持同步重算 API，否则报 `Installed engine does not support synchronous workbook calculation`）
- CSV 导出并可指定工作表（`--format csv --sheet <精确名>`）
- 页面位图渲染（`--operation render-images`）：把文档页/区域渲染成原始 RGBA 瓦片挂到 `--scratch-directory`（PNG 编码由调用方做）
- 全程 headless：无 X11/Wayland、无打印机发现、无 GUI 依赖

**不支持（明确划界）**

- GUI / 窗口 / 交互编辑；不提供 `soffice` 桌面进程语义
- 宏（Basic / Python 脚本）、Java 扩展、`.oxt` 扩展加载（引擎侧字符串显示 `EnableMacrosExecution=false`）
- 给调用方的 UNO 远程/进程内 API（没有语言绑定，也没有网络端口）
- `--headless --convert-to` 那套上游 soffice 参数——**本 worker 根本不接受**（这是两套不同的 CLI，别混）
- 其它平台：只针对 **aarch64 + HarmonyOS/OpenHarmony + musl 静态 worker**；x86_64/Windows/macOS/glibc 请用 `libreoffice-kit` 的官方原生包

> 最常见的误解：以为装了它就能当 LibreOffice 用。**不能。** 它是给程序调用的转换/渲染 worker，输出保真度受源文档、可用字体、引擎版本影响；它不会「打开文档给人看」。

## 4. 格式支持

**权威来源**：worker 的 `--format` 白名单（`worker.cxx` 解析段）——只有这 9 个值：

```
pdf  docx  odt  txt  xlsx  ods  csv  pptx  odp
```

按族归类（这是**输出**侧承诺）：

| 输出族 | 允许的输出格式 | 备注 |
|---|---|---|
| PDF / 文字处理 | `pdf` `docx` `odt` `txt` | `pdf` 是默认值；导出后 worker 校验输出首 5 字节 `%PDF-` |
| 电子表格 | `pdf` `xlsx` `ods` `csv` | `csv` 需要 `--sheet`（多工作表时必填，名字精确匹配） |
| 演示文稿 | `pdf` `pptx` `odp` | — |
| 重算 | `xlsx` `ods`（配合 `--recalculate true`） | 仅电子表格输入；`--recalculate` 与 `--sheet` 互斥 |

**输入**侧：worker 不维护显式的输入白名单——它把 `--input-path` 交给 LibreOffice 导入器，由引擎按文件内容/扩展名决定能否打开。因此「某个输入格式能不能进」取决于 LO 导入器，**具体白名单待验证**（发布前用一批样例实测补表）。已知继承自 kit 的限制：二进制 `.doc`/`.xls`/`.ppt` 必须是真正的 OLE 复合文档（Office 97–2003）；改名的 RTF/HTML 与 `.wps` 不接受；`missingFonts` 对二进制输入为空（字体表由 LO 解释，不走 OOXML 检查器）。

参考对照：`libreoffice-kit@0.2.3` 在 Node 侧的矩阵是「Writer doc/docx/odt → pdf/docx/odt/txt；Calc xls/xlsx/ods → pdf/xlsx/ods/csv；Impress ppt/pptx/odp → pdf/pptx/odp」，与 worker 白名单一致——但**输入扩展名**的校验在 kit 侧，worker 侧未验证。

## 5. 安装

### 5.1 当前本地资产结构（不等于正式发布已完成）

```text
libreoffice-ohos-<ver>/
├── bin/dsoffice               # 静态 worker ELF（必须已签名才能执行；216,061,304 B）
├── lo/
│   ├── program/               # 引擎资源；--program-directory 指这里
│   ├── share/
│   ├── presets/
│   ├── readmes/
│   ├── LICENSE
│   └── NOTICE
├── install.sh  README.md  LICENSE  LICENSE-MIT  NOTICE
├── MODIFICATIONS.md  THIRD-PARTY-NOTICES.md
```

> **布局变更（2026-11-28）**：早期口径是 `bin/libreoffice-kit` + `program/program/`（沿用 kit 引擎包命名）；11-28 真机验收的交付产物改为 `bin/dsoffice` + `lo/{program,share,…}`，与 `prebuilds.json` 的 `bin/` + `program` 语义一致。**发布以新布局为准**，旧布局仅作历史保留（见 `README.md.bak-20261128`）。
> 静态 worker 的 `DT_NEEDED=0`、无 `PT_INTERP` 只说明其无动态链接库依赖，不代替资源树检查。当前所核对归档精确 `.so`/版本化 `.so` 成员为 0；9 个 `lib*.so-gdb.py` 是调试脚本，不是共享库。当前实包缺 `VERSION` 与 `BUILD-INFO.txt`；它们是待补元数据，不应画成已存在。资源和字体仍必需。

### 5.2 从 Release 安装

以下是**未来正式发布后**的下载模板（owner/ver 需替换，目前不表示已有公开下载）。在用户目录内操作，保留资产原名：

```bash
set -e
VER='<ver>'
ASSET="libreoffice-ohos-cli-${VER}-aarch64-ohos.tar.xz"
URL="https://github.com/<owner>/libreoffice-ohos/releases/download/v${VER}"
curl -fL -o "$ASSET" "$URL/$ASSET"
curl -fL -o SHA256SUMS "$URL/SHA256SUMS"
# 在解包/执行任何包内脚本前，先独立核验下载资产。
awk -v n="$ASSET" '$2 == n || $2 == "*" n {print}' SHA256SUMS | sha256sum -c -
# 仅取安装入口；完整成员检查由下面 --from 归档安装执行。
tar -xJf "$ASSET" "libreoffice-ohos-${VER}/install.sh"
bash "libreoffice-ohos-${VER}/install.sh" --from "$PWD/$ASSET" --version "$VER" --require-signature
```

`install.sh` 不编译、不需要 root、不改系统文件。**`--from` 指向归档时**，读取归档同目录的 `SHA256SUMS`，按归档原名严格核验后检查成员、解包、安装并生成 wrapper。`.codesign` 选项仅检查段存在，不证明签名有效或发布者身份。下载来源须可信；也可先在执行任何包内脚本前独立核验归档 SHA-256。**直接运行解包目录的 `./install.sh` 是合法目录安装，但不校验原始 tar 的 SHA256SUMS**，不能将其称为归档已严格验证。

安全边界（脚本已按此实现并有负例测试）：版本号/prefix/bin-dir 只接受 `[A-Za-z0-9._/-]` 白名单；安装/卸载只操作 resolved prefix 的**直接子目录**且**拒绝符号链接**；`--force` 替换在「新版 launcher 写成功并校验通过」之前**不删旧版**（失败自动回滚）；`<prefix>/current` 必须是符号链接（真目录直接拒绝，避免静默坏安装）；外来 `dsoffice` 冲突在**任何写入之前**拒绝；`--no-verify` 是显式自担风险开关。回归测试：`scripts/security-tests.sh`（hardlink/设备文件/`--version ';'`/重复 sums/wrong-arch/unsigned 默认/外来软链 等）。

### 5.3 手动安装

```sh
mkdir -p ~/.local/opt/libreoffice-ohos/<ver>
cp -a bin lo LICENSE NOTICE MODIFICATIONS.md ~/.local/opt/libreoffice-ohos/<ver>/
```

**注意两件事**：①`bin/` 与 `lo/` 必须保持包内相对位置（资源路径由调用方通过 `--program-directory` 显式给 `lo/program`，见 §9；worker 不从 exe 相对位置推导）；②11-28 交付产物是**静态链接**，无需 `LD_LIBRARY_PATH`；动态版说明见 5.4（历史）。

### 5.4 运行时的动态库问题（**历史说明**：仅当发布动态版时需要；11-28 真机验收用的是静态版）

动态版 worker 只有 `NEEDED libc.so` 与 `NEEDED libfontconfig-lo.so.1.16.1`，且**二进制里没有 RPATH/RUNPATH**（`readelf -d` 只有 `FLAGS ORIGIN`）。所以：

- `libc.so` 由系统 musl 加载器 `/lib/ld-musl-aarch64.so.1` 提供（该文件在鸿蒙 PC 上存在，系统内 musl 动态程序可运行）；
- `libfontconfig-lo.so.1.16.1` 必须靠 `LD_LIBRARY_PATH=<包>/program/program` 才能找到——kit 正是这么做的（`native.ts:68`）。

静态版 `readelf` 无 NEEDED/INTERP，**11-28 真机实测直接执行通过**：不依赖系统加载器、不需要 `LD_LIBRARY_PATH`；资源由 `--program-directory` 显式给出（`lo/program`）。`install.sh` 对两种形态都兼容：它只在检测到 NEEDED 时才检查 `program/program` 里的 `.so`，并在 wrapper 里无条件设 `LD_LIBRARY_PATH`（对静态版是无害的空操作）。

`install.sh` 生成的 `~/.local/bin/dsoffice` 是一个 MIT 脚本包装器，做两件事（且 **wrapper 的 ROOT 固定指向 `<prefix>/<ver>`**，不依赖 `current`；升级顺序 = 先写/验证新 wrapper，再切 `current`，失败回滚）：

1. 设置 `LD_LIBRARY_PATH` 指向探测到的资源目录（当前布局为 `lo/program`）；
2. 若参数里没有 `--program-directory`，自动补 `--program-directory <包>/lo/program`（当前布局；旧布局按脚本探测结果）（`--profile-directory` 等其余必填项仍需调用方提供）。

包装器只是便利，不是协议层：真正的契约仍是直接 spawn `bin/dsoffice`（静态版不需要 `LD_LIBRARY_PATH`；只有动态版才需要）。

### 5.5 卸载

```sh
./install.sh --uninstall            # 删除 <prefix>/<ver>、current 软链与 wrapper
./install.sh --uninstall --purge    # 额外清理 profile/缓存目录
```

### 5.6 自检（2026-11-28 已在真机执行通过）

```sh
cat /proc/self/attr/current                     # 期望 u:r:hishell_hap:s0
readelf -S bin/dsoffice | grep -i codesign      # 必须命中（否则不能执行）
readelf -d bin/dsoffice | grep NEEDED           # 期望：无输出（静态，DT_NEEDED=0）
readelf -l bin/dsoffice | grep -i interp        # 期望：无输出（无 PT_INTERP）
bin/dsoffice --operation convert ...            # 见 §9.4（输出首 5 字节必须是 %PDF-）
```

**没有 `--version` / `--help`**：worker 源码无这两个分支（实测二进制里也无帮助文本）。自检请用一次真实转换，不要指望版本探测。

## 6. 运行位置与终端（最容易踩的坑）

这两条不满足时，产物**必然**以「权限/无法执行」的形态失败，失败信息还会误导你以为是文件损坏或签名没做：

1. **必须放在 `$HOME` 或 `~/Download` 下运行。** 其它挂载点（外接盘、系统目录等）会被 MAC 策略拒绝执行。安装脚本默认装到 `~/.local/opt/...`（在 `$HOME` 内），这是有意为之。
2. **必须从系统终端 `hishell` 运行，不能用 `hdc shell`。** `hdc shell` 的 SELinux 上下文是 `u:r:sh:s0`，内核执行校验只认 `*_exec` 类标签；该上下文下执行任何 ELF 都会被拒，**与签名无关**。判据：

   ```sh
   cat /proc/self/attr/current
   # 期望：u:r:hishell_hap:s0      ← 系统终端派生的 shell（DSH shell 同源），可执行
   # 若是：u:r:sh:s0               ← hdc shell，不能执行
   ```

   `install.sh` 会做同样检查，在 `u:r:sh:s0` 下直接报错退出。
3. 附带后果：**由 `hdc shell` 派生的进程不能执行**本产物（其上下文无法获得 `*_exec` 标签）。其它拉起方式（cron、自建服务、自动化框架）**未逐一验证**，不能假定可用；已知可用路径是「用户会话内的系统终端」。

## 7. 签名：完整性 ≠ 发布者身份

鸿蒙的 ELF 执行校验要求二进制带 `.codesign` 段，否则 `execve` 返回 `EACCES`（shell 里表现为退出码 126）。发布流程在编译后、打包前完成自签名：

- 段内布局：`ElfSignInfo(8B) + FS-verity descriptor(256B) + SHA256(descriptor)(32B)`
- `flags = 0x10`（`FLAG_SELF_SIGN`）：**自签名**，无证书、无证书链、不绑设备/UDID
- 内核校验 Merkle 根：签好后改动任意 1 字节都会导致执行时 `EPERM`
- 确定性：同一输入两次签名逐字节相同，因此可在构建机上离线完成，无需设备参与
- **它只提供「完整性」，不提供「发布者身份认证」**：内核只能证明「自签后未被改」，不能证明「谁构建了它」。任何拿到合法自签二进制的人都能在本机跑。要验证发布者身份，只能依赖 GitHub Release 的 TLS/仓库权限，以及（建议但尚未提供）对 `SHA256SUMS` 的 minisign/GPG 签名。反过来说，`.codesign` 是**执行前提**，不是信任锚。

维护者/调用方三条纪律：

1. **不要 `strip` 发布物**、不要在签名后 `objcopy`/`patchelf`/重写任何字节。
2. 传输用二进制安全通道（`scp`/`curl`/`tar`），不要经会改行尾或转码的工具。
3. 三态诊断：**无 `.codesign` → `EACCES`(126)；有段但被改 → `EPERM`；有效 → 可运行**。看到 126 先查「是不是从 hdc shell 跑的 / 有没有签名」，看到 EPERM 先查「字节是不是被动过」。

> **当前状态（2026-11-28 15:40 订正）**：交付版（干净树重建）静态产物**已签名**（`.codesign` 段存在、`step3-prep/self-sign.py --verify` = VALID、216,061,304 B、sha256 `1e0da8f5…`），交付版真机复测 7/7 产物逐对象一致（`../acceptance/device-delivery-20261128/`）。**发布候选已定版；正式发布仍待打包（去掉 `bin/dsoffice.unsigned`）+ 真实产物安装演练**。早期 19:11 那份 215 MB 动态产物无 `.codesign` 段、不可执行（`step2-status.md` 记录），仅作历史。

## 8. 字体

HarmonyOS PC **没有 `/etc/fonts`**（无系统级 fontconfig 配置），但 `/system/fonts` 下有 263 个字体文件，实测包含 `NotoSansCJK-Regular.ttc`、`NotoSerifCJK-Regular.ttc`、`HarmonyOS_Sans_SC/TC`、一批 `FZ*`（方正黑/宋/楷/仿宋等 SC/TC）。

但这**不等于文档声明的字体都在**，也不等于引擎会用它们。两个引擎的字体口径不同，别混：

1. **WASM 引擎（kit 路径，2026-11-27 实测）**：`missingFonts` 报 **宋体、黑体、Arial、Times New Roman** 缺失，全部回退到 Noto 渲染、无豆腐块——「能看，但排版度量与原字体不同」。
2. **原生 worker（2026-11-28 真机实测）**：`prepareEnvironment()` 每次运行前把 `<profile>/fonts.conf` **无条件覆写成空 fontconfig**，不扫目录、不读 XDG；唯一字体入口是逐个 `--font-file`（传目录报 `Font is not a regular file`）。**不传字体时 PDF 只嵌内置 `OpenSymbol`，中文等于丢失**；传 `/system/fonts` 的 CJK 字体后（chinese.docx 24,612 → 95,890 B）嵌入 `NotoSansCJKjp` 子集、页数不变。
3. **⚠️ 原生 worker 的 `missingFonts` 恒为空**，不能当作「字体没问题」的判据；必须看 PDF 内嵌字体：
   ```sh
   strings out.pdf | grep -o '/BaseFont */[A-Za-z0-9+,-]*' | sort -u
   # 只有 OpenSymbol ⇒ 字体没进去；出现 NotoSansCJK*/NotoSerifCJK* ⇒ 生效
   ```
4. 通过系统「设置 → 字体安装和管理」导入的字体，引擎看不见（实测：设置界面可见 Arial，`fc-list` 里含 arial 的 0 条）。给引擎用的字体放 `~/.local/share/fonts/` 并传给 `--font-file`，或由 kit 枚举。

调用方必须做的：

1. **显式给字体来源**：系统没有 `/etc/fonts`，默认搜索路径找不到 `/system/fonts`。用 `--font-file <path>`（可重复、逐个文件）把字体交给引擎（worker 侧走 `office->setOption(office,"addfont",…)`，并在 `--profile-directory` 写 `fonts.conf` / `FONTCONFIG_FILE`）。**该能力 2026-11-28 已在真机验证**：`--font-file /system/fonts/NotoSansCJK-Regular.ttc` + `--font-file /system/fonts/NotoSerifCJK-Regular.ttc` 生效。kit 侧做法是 `fontDirectories: ['/system/fonts']`（kit 默认 XDG 路径不含它）。
2. **缺字体族要靠调用方补**：实测缺失 `宋体(SimSun)`/`黑体(SimHei)`/`Arial`/`Times New Roman`。要精确复现排版，请把合法副本装到用户目录并指向它们；**不要承诺「中文排版正确」**——替代字体必然改变换行/分页/字宽。
3. **字体授权**：当前资源树含两份 `opens___.ttf`（OpenSymbol），不能宣称不分发任何字体；其许可文本与版权声明须随实际分发清单核对。额外中文/商业字体不随包提供。若你打包思源黑体/宋体（SIL OFL-1.1）或其它 OFL 字体，必须随分发物附 OFL 文本与版权声明；商业字体（微软雅黑/宋体等）**不允许**随二进制再分发。

## 9. CLI 契约（核验版）

### 9.0 核验依据与边界

本节内容来自**只读核验**（2026-11-27 19:17 CST，HPC 侧）：
- 源码：`dsh-libreoffice-kit/engine/native/worker.cxx`（`main` → `execute()`；参数解析 `parse()`；convert/render 两条路径）；入口 `worker.cxx:431-463 / 487-490`
- 二进制：`packages/linux-arm64-ohos/bin/libreoffice-kit`（215,482,408 B，sha256 `6278fd44…`，11-27 动态版），用 strings 交叉验证错误串/`render-images`/`missingFonts` 等；11-28 交付产物改名 `bin/dsoffice`（静态版），**参数契约不变**
- **运行时（2026-11-28 补）**：已在鸿蒙 PC 真机完成 DOCX→PDF 6/6（见 §2.1）；参数解析行为在 qemu-aarch64 上做过 20/20 负例实测（`../ops-test/results-matrix.md`）。
- 10/12 个参数名字面量在二进制 `.rodata` 里未直接命中（疑编译器把 `option == "literal"` 折叠成立即数比较；因此参数以**源码**为准，不以 strings 反推）

### 9.1 解析规则

- 从 `argv[1]` 起**严格 `--opt value` 成对**（`i += 2`）。落单的值 → `Missing worker argument value`；未知选项 → `Unknown worker argument: <x>`；未知 operation → `Unknown worker operation`。
- **没有单值开关**；布尔也必须显式给 `true`/`false`。
- 三个路径必须绝对，否则 `Worker requires absolute paths`。
- 两个限额缺失 → `Worker limits are required`。

### 9.2 完整参数表（12 项）

| 选项 | 必填性 | 默认 | 值域 / 约束 |
|---|---|---|---|
| `--operation` | 否 | `convert` | `convert` \| `render-images`（只有这两个） |
| `--program-directory` | **是** | — | 绝对路径；LibreOffice 资源目录（新布局指 `lo/program`；资源树可含 `.so`；是否有动态链接依赖以 worker 的 `DT_NEEDED` 为准）；worker 把它传给 `lok_init_2(program, profileUrl)`，**没有编译期硬编码路径**，也不从 exe 相对位置推导 |
| `--input-path` | **是** | — | 绝对路径（文件）。**输入走文件，不走 stdin**（convert 模式下 stdin 被 `ignore`） |
| `--output-path` | convert 时**是** | — | 绝对路径；**目标不得已存在**，否则 `Output path already exists`（调用方必须先保证文件名不存在） |
| `--scratch-directory` | render-images 时**是** | — | 绝对路径；瓦片落盘目录（`tile-<index>.rgba`） |
| `--profile-directory` | **是** | — | 绝对路径；LO profile（会 `create_directories`，并写 `fonts.conf`） |
| `--format` | 否 | `pdf` | 白名单：`pdf docx odt txt xlsx ods csv pptx odp` |
| `--sheet` | 否 | 空 | 仅 `--format csv` 允许；必须非空、**精确**工作表名；多工作表时必填 |
| `--recalculate` | 否 | `false` | `true`/`false`；仅 `xlsx`/`ods` 输出允许；要求引擎支持同步重算，否则报 `Installed engine does not support synchronous workbook calculation` |
| `--font-file` | 否 | 空 | 可重复；Linux 路径走 `setOption(office, "addfont", …)` |
| `--max-output-bytes` | **是** | — | 正整数；超限删输出并报 `output-too-large` |
| `--max-image-resolution` | **是** | — | 正整数；PDF 导出用于 `ReduceImageResolution/MaxImageResolution`；Calc tile 也用它算 client zoom |

互斥/联动：`--output-path` ↔ `--scratch-directory` 由 `--operation` 二选一；`--sheet` 仅 csv；`--recalculate` 仅 xlsx/ods。

### 9.3 输出协议

**convert**

- 结果写 `--output-path` 文件；**stdout 只有一行 JSON**：
  - 成功：`{"ok":true,"missingFonts":[]}`
  - 失败：`{"ok":false,"code":"…","error":"…"}`，退出码 `1`
- worker 内部先 `dup(stdout)` 再 `dup2(stderr, stdout)`：**协议 JSON 走复制出来的 fd，LibreOffice 自己的诊断走 stderr**。所以调用方不要把 stderr 混进 JSON 解析。
- PDF 导出会校验输出首 5 字节 `%PDF-`。
- **不返回 `pageCount`**：页数由调用方（如 kit 的 JS 层）解析 PDF 页树得到。

**render-images**

- 瓦片以**裸 RGBA** 写到 `<scratch>/tile-<index>.rgba`；stdout 是**行协议**：`ready` → 若干 `paint` → `done`（`worker.cxx:341-426`）。
- stdin 接两类命令：`P index part canvasW canvasH x y w h` 与 `DONE`。
- 具体 JSON 字段名/坐标单位以 kit 0.2.3 的参考实现为准（`ready` 带 `documentType`/`pages`/`writerRectangles`/`sheets`/`tileMode`，`paint` 带 `index/width/height/path`）；worker 侧字段级细节**待验证**（见 §14）。

### 9.4 调用示例

> 所有路径参数**必须绝对路径**（worker 对相对路径直接报 `Worker requires absolute paths`）。下面示例用 `$PWD`/`$ROOT` 展开成绝对路径。

```sh
ROOT=$HOME/.local/opt/libreoffice-ohos/current
PROF=$(mktemp -d); OUT=$PWD/report.pdf

# 1) docx -> pdf（输入是路径，不是 stdin；output 必须不存在；静态版无需 LD_LIBRARY_PATH）
"$ROOT/bin/dsoffice" \
  --operation convert \
  --program-directory "$ROOT/lo/program" \
  --input-path "$PWD/report.docx" \
  --output-path "$OUT" \
  --profile-directory "$PROF" \
  --format pdf \
  --max-output-bytes 134217728 \
  --max-image-resolution 144
# stdout: {"ok":true,"missingFonts":[]}
# 注：原生 worker 的 missingFonts 恒为空，不能据此判断字体是否生效——要看 PDF 内嵌字体（§8）
```

```sh
# 2) 表格重算（xlsx -> xlsx）：--recalculate 是选项，不是 operation
"$ROOT/bin/dsoffice" --operation convert \
  --input-path "$PWD/budget.xlsx" --output-path "$PWD/budget-out.xlsx" \
  --format xlsx --recalculate true \
  --program-directory "$ROOT/lo/program" --profile-directory "$PROF" \
  --max-output-bytes 134217728 --max-image-resolution 144

# 3) 位图渲染：先 ready，再逐块 P，最后 DONE
"$ROOT/bin/dsoffice" --operation render-images \
  --input-path "$PWD/slides.pptx" --scratch-directory "$(mktemp -d)" \
  --program-directory "$ROOT/lo/program" --profile-directory "$PROF" \
  --max-output-bytes 134217728 --max-image-resolution 144
```

### 9.5 没有 `--help` / `--version`

worker 是「面向 kit 的私有协议 worker」，不是给人用的完整 CLI：源码无帮助/版本分支，二进制里也没有 `Usage:` 帮助文本。未知参数一律 JSON 错误 + exit 1。**这是分发时要向用户说明的**：自检只能用一次真实转换，不能 `dsoffice --version`。

### 9.6 与 kit 参考契约的差异（12 项名称一致，语义不同）

| # | 差异 | 影响 |
|---|---|---|
| 1 | **传输方式**：本 worker 用 `--input-path`/`--output-path` 文件；kit 0.2.3 的 native 路径用 `--input-bytes`（stdin 传字节），只在 0.1.1/0.1.5 老引擎才用 `--input-path` | **最关键**：若让 kit 直接 spawn 本 worker，kit 会发 `--input-bytes`，本 worker 不认识 ⇒ 失败。见 §10 |
| 2 | `--operation` 非必填，默认 `convert`，只有 `convert`/`render-images` 两个值 | 与参考一致（参考也是缺省 convert）；但**没有** `render`/`recalculate` 两个独立 operation 名 |
| 3 | `--max-output-bytes` / `--max-image-resolution` **必填** | kit 会传；手工直调必须记得给 |
| 4 | `--format` 默认 `pdf`、`--recalculate` 默认 `false` | 可省略，但建议显式 |
| 5 | 无 `--help`/`--version` | 自检/运维脚本不能用版本探测 |
| 6 | 输出 JSON 只有 `ok`/`missingFonts`（无 `pageCount`） | 需要页数时调用方自己解析 PDF |

## 10. 与 `@deepseek-ai/libreoffice-kit` 的关系（不要期待零配置接入）

**定位先说清**：本项目的目标是**独立的通用 CLI**（给所有 AI/程序直接 spawn），**DSH 集成不是当前目标**。下面只是把「能不能直接塞给 kit」这个常见误解讲清楚，不作为路线图。

**结论：本 worker 是 kit 那个原生 helper 的 ohos 移植版，参数名 12/12 一致；但它的 I/O 是文件路径，而 kit 0.2.3 只对**引擎包版本为 0.1.1/0.1.5** 的旧引擎走 `--input-path`，新引擎一律走 `--input-bytes`/`--input-format` + stdin ⇒ 直接对接会失败。**

证据链：

1. worker 源码 `engine/native/worker.cxx` 的 `parse()` 只认 `--input-path`（无 `--input-bytes`/`--input-format`）。
2. kit 0.2.3 的 `prepareNativeInput()`：`engine.legacyInputPath` 为真时用 `--input-path` 写临时文件；否则用 `--input-bytes N --input-format <ext>` 走 stdin。`legacyInputPath` 仅在引擎包 version 为 `0.1.1`/`0.1.5` 时置位。
3. kit 的平台选择 `platformTarget()` 只产出 `darwin-*`/`win32-*`/`linux-*-glibc`；`process.platform` 在鸿蒙上是 `"openharmony"`，`glibcVersionRuntime` 为 undefined ⇒ `target === undefined` ⇒ **直接落到 WASM**，且 `resolveEnginePackage` 钩子在这种情况下**不会被调用**。
   即使把引擎包版本伪装成 0.1.1（恰好等于本产物的包版本，会触发 kit 的 legacy `--input-path` 分支），kit 仍会做**硬校验**：包名必须是 `@deepseek-ai/libreoffice-kit-<target>`、版本必须等于 `ENGINE_VERSIONS[target]`、`prebuilds.json` 的 `platform` 必须等于 target。没有 ohos target ⇒ 这些检查无法通过。**所以既不能直接集成，也不能单靠 resolver 注入解决。**
4. 所以「把我们的包塞进 kit 的引擎目录就能自动用上」**不成立**（这是本节要纠正的最常见误解）。

可行的接入路径（按成本排序）：

| 路径 | 做法 | 代价 / 状态 |
|---|---|---|
| A. 直接 spawn（推荐） | 调用方按 §9 自己 spawn，必要时自己设 `LD_LIBRARY_PATH` | 每个调用方写一遍；无跨平台统一 API |
| B. 薄适配层 | 写一个 kit 兼容的 converter 包装，内部 spawn 本 worker（把 kit 的 bytes 落成临时文件、把 `--input-bytes` 翻译成 `--input-path`） | ~100 行；接口随 kit 演进要跟 |
| C. 让 kit 走 legacy 分支 | 把引擎包 version 伪装成 `0.1.1`/`0.1.5` 使 kit 用 `--input-path` | 依赖 kit 内部实现细节，脆弱；且仍需让 `platformTarget` 认识 ohos，否则连引擎包都不会被选 |
| D. 上游 PR | 让 `resolveEnginePackage` 在 target undefined 时也生效，或把 ohos 加入 target 表 | 本项目明确不做（把发布节奏绑到别人发版上，见 CHARTER §2） |

DSH 侧「office 三件套走原生引擎」的集成**推迟到 step4 之后**由用户拍板。**现在不能说「装好就能被 DSH 零配置用上」**——平台选择这一层就过不去。

## 11. 性能（2026-11-28 真机实测）

> **样本边界**：6 份历史机制版逐份单次 387–552 ms；约 370 ms（335–440 ms）及约 950 ms（914–986 ms）的后续复测只用 basic.docx（最终候选 7f90cc33 / 交付版 1e0da8f5 热态各 20 次、warmup、共用已初始化 profile；冷启 4 组新 inode）。long/表格/图片未在该轮重测；不能用 basic 推全部、推初始化地板或推新倍率。依据 `perf-coldstart/FINAL-PERF.md` §2/§3/§5/§8。

同机同批文档的直观对比（数据来源：`../acceptance/device-delivery-20261128/`、`../step3-prep/baseline/BASELINE.md`）：

| 场景 | WASM 版（kit 降级路径） | 本原生版（静态 aarch64） |
|---|---|---|
| basic.docx（2 页，独立复测） | 历史中位 6.444 s | A/B 热态中位 372.1/370.6 ms（不据此更新倍率） |
| 24 页长文档 DOCX→PDF | ~6.9 s | 历史机制版单次 **552 ms**（本轮 A/B 未重测） |

（WASM 为 6 份 × 3 次中位数区间 5.98–6.90 s；原生 basic 单输入热态复测 ~370 ms（区间 335–440 ms），交付版与机制版逐份单次实测分别为 381–529 ms 与 387–552 ms，basic A/B 最终候选相对交付版无可测差异（中位差 +0.4%）。**只代表这批 DOCX→PDF，不外推到别的工作负载。**）

真机（HarmonyOS PC HAD-W24）6 份 DOCX → PDF，同一批 `testdata/` 文档、同一套参数：

| 文档 | 页数 | 耗时（真机） | 产物 |
|---|---|---|---|
| basic.docx | 2 | 400 ms | 26,791 B |
| table.docx | 2 | 387 ms | 21,094 B |
| image.docx | 2 | 528 ms | 31,367 B |
| chinese.docx | 3 | 452 ms | 24,612 B |
| styles.docx | 3 | 466 ms | 29,910 B |
| long.docx | 24 | 552 ms | 76,254 B |

1. **首次 exec 冷启 ~950 ms**（实测区间 914–986 ms）；basic 单输入热态复测 **~370 ms（实测区间 335–440 ms）**——同机 A/B 交替各 20 次，与交付版中位差 +0.4%、4 遍差值符号翻转，判定无可测差异（`../perf-coldstart/FINAL-PERF.md`）。
2. **初始化成本尚未单独分离**（basic 端到端热态约 0.37 s，不能当作全输入地板）：24 页与 2 页只差约 150 ms，本测试集里看不到可分辨的每页线性成本。**不要写、也不要推「每页成本」**——WASM 基线拟合出的 28.8 ms/页 斜率 95% CI 含 0，`../step3-prep/baseline/BASELINE.md` 已明确「230ms/页 在本测试集不成立」。
3. **对比同机 WASM 基线**（6 份 × 3 次中位数 5,982–6,897 ms/次）：原生快 **11–16 倍**。
4. **峰值 RSS**：24 页文档 138.9 MB（`getrusage`）。
5. **页数** 6/6 与期望一致（2/2/2/3/3/24）；与 qemu 产物逐对象比对，只有 2 个元数据对象不同（文件差 25 B，时区表示差异，见 §12）。

**边界**：以上只覆盖这批 DOCX→PDF；xlsx/pptx/大图文档、批处理吞吐仍**未测**（格式面仅在 qemu 上验过 txt/docx/odt/csv/pptx，`../rtti-impl/README.md`）。本表数字来自**机制验证版**（含 `[DIAG9]` 探针）；**交付版已按同法真机复测**：逐份单次 381–529 ms、7/7 产物逐对象一致（冷启按合并口径 ~950 ms、区间 914–986 ms）（`../acceptance/device-delivery-20261128/run-device.log`），发布前如再重建需复测。**不要预先承诺「快 N 倍」到别的工作负载上。**

## 12. 已知平台限制

| 限制 | 现象 / 影响 | 规避 |
|---|---|---|
| **动态链接 + 无 RPATH**（仅动态版） | worker NEEDED `libfontconfig-lo.so.1.16.1`、`libc.so`；找不到就加载失败 | 运行时设 `LD_LIBRARY_PATH=<pkg>/program/program`（kit 就这么做）；静态版无此问题 |
| 文件背书 `PROT_EXEC` 与 `memfd+PROT_EXEC` 被拒（`EACCES`） | 「双映射 vtable」路径必失败 | 已用补丁 0046 关掉 `USE_DOUBLE_MMAP`，走匿名 RW→mprotect(RWX) 的 arena 路径（实测可用） |
| 匿名 `mmap` RWX 可用 | LO 的 JIT/跳板路径可跑，不需要静态 vtable 表补丁 | 无（这是好消息） |
| `clone3` 被内核以 `SIGSYS` 杀死整个进程（不是 `ENOSYS`） | 任何调用 `clone3` 的库/预构建件都会让进程秒死 | 静态/动态 musl 自身走 `clone`；不要塞 glibc 二进制或依赖 clone3 的 prebuilt |
| `getpwuid(uid)` 返回 `NULL` | 用户目录/用户名解析可能退化 | 引擎侧兜底；profile 目录由调用方显式给 |
| 无 `/etc/fonts` | 字体发现必须显式给 | 见 §8 |
| 内核是 HongMeng 1.13.0，**不是 Linux** | 假设 Linux ABI/`/proc` 细节的代码可能翻车 | 只依赖 musl + 稳定 syscall |
| 只有系统终端 hishell 能执行 | `hdc shell` 派生的进程不能跑；其它自动化/服务拉起方式**未逐一验证**，不能假定可用 | 见 §6 |
| 无 `--help`/`--version` | 运维/自检不能用版本探测 | 用真实转换自检 |
| **PDF 元数据时间戳时区表示差异** | XMP 与 `/Info` 用本地时区（`+08:00`）还是 UTC（`Z`），导致同内容产物差 25 字节（实测 6 份全部只差这 25 B） | 不影响内容/排版/页数；做字节比对前先规范化时间戳 |
| **`.pdf` 扩展名大小写敏感** | `.PDF` 会落到文档加载路径，不走 PDFium 旁路 | 统一用小写 `.pdf` |

引擎内部事实（对调用方透明，但 debug 时有用）：

- 静态链接下 `dlsym(RTLD_DEFAULT, …)` 对所有符号返回 `NULL`（连 `printf` 都是）；上游 `flushCode()` 不判空 ⇒ 首个 UNO vtable flush 就 `pc=0`。这是补丁 0038 存在的原因。**症状极像 W^X 失败**，别误判。（11-28 交付产物正是这类全静态 ELF，补丁 0038 已包含；动态版才会恢复 dlsym 行为，补丁保留双路兼容。）
- ~~异常类型信息的 `dynamic_cast` 在静态链接下退化为字符串比较（合成 RTTI 兜底）~~ → **【2026-11-28 订正：已修复】** 根因是静态链接下 UNO 桥在堆上**合成 RTTI**、其 name 指针与 catch 侧静态 RTTI 不等，导致跨模块基类异常捕获全失效。治根方案 = 补丁 **0049**：构建期生成「247 个 UNO 异常类型的裸 mangled 名 → `&typeid(T)`」查表，运行时查表使合成路径成死代码；gdb 实测 `TARGET_CAUGHT`，真机 DOCX→PDF 6/6。证据：`../rtti-impl/README.md`、`../build-recipe/patches/0049-rtti-lookup-table.patch`。动态链接产物未做对照验证。

## 13. 许可证与源码获取

本项目是 **MPL-2.0 的派生作品**，许可证分两块，不要混：

| 对象 | 许可证 | 说明 |
|---|---|---|
| worker 二进制、`program/` 资源、以及对 LibreOffice 源码的**所有修改**（补丁） | **MPL-2.0** | 上游 LibreOffice/core 26.8.0.3 本身是 MPL-2.0；文件级 copyleft，改过的文件必须以 MPL-2.0 公开 |
| 我们自己的安装/发布脚本、文档（`install.sh`、`scripts/*`、`README.md`、`RELEASE.md`…） | **MIT**（`LICENSE-MIT`） | 与 MPL 部分分开声明 |

- `LICENSE`（MPL-2.0 全文）· `NOTICE`（版权/来源/商标） · `MODIFICATIONS.md`（**逐文件**修改说明 + 源码获取 + 重建步骤） · `THIRD-PARTY-NOTICES.md`（第三方组件清单，当前是骨架）

源码与许可材料**尚待按最终二进制补齐并核验**：`MODIFICATIONS.md`、完整补丁/配方、源码获取入口、第三方许可文本与版权声明必须互相对账；不能宣称全部第三方义务已履行，也不能把移除 lpsolve 等同于所有资源/组件均为 MPL-2.0。

## 14. 待验证清单（发布前逐条销项）

### A′. 2026-11-28 进展（覆盖下面 A 组的旧状态；旧条目保留供追溯）

1. **可执行已成立**：交付二进制签名后 `216,061,304 B`、`.codesign` 段存在、`--verify` VALID，在 `$HOME` + DSH shell 下直接执行（无 126/127）。
2. **DOCX → PDF 已真机通过 6/6**（另有 basic 单输入 A/B 热态约 370 ms、335–440 ms；六份历史逐份单次 387–552 ms；页数 6/6；机制版，证据 `../acceptance/device-native-20261128/`）。**交付版（干净树）已复测通过**：7/7 产物与参照逐对象一致、逐份单次 381–529 ms、另一次 basic A/B 最终候选相对交付版中位差 +0.4%、sha256 `1e0da8f5…`（`../acceptance/device-delivery-20261128/`）。
3. **变体定版（已定）**：发布形态 = **静态版**（`DT_NEEDED=0`、无 `PT_INTERP`、无需 `LD_LIBRARY_PATH`）；交付版即静态版，签名件 sha256 `1e0da8f5…`。动态版（`6278fd44…`）仅作历史候选，已非 canonical。
4. **仍待验证**：DOCX→PDF 以外的格式端到端（xlsx/ods/csv/pptx/odp/odt/txt）、`--recalculate` 重算、`--sheet` 选表、`render-images` 真机路径（像素级验证在 qemu，见 `../ops-test/`）、从发布 tar 安装后从零跑通、`hdc shell` 限制重测。
5. **字体**：`--font-file` 的语义与效果已在真机确认（见 §8）；`missingFonts` 在原生 worker 恒为空、不可作判据。

### A. 运行时（2026-11-27 旧状态，保留供追溯）

1. **产物能否在设备上执行**：发布对象**无 `.codesign` 段**（动态版 215 MB 与静态版都未签）⇒ 签名前必然 126；签名脚本尚未对发布候选执行。
2. **转换是否可用（当前 = 失败）**：真机 basic DOCX→PDF **SIGSEGV**。这是最高优先级阻塞：先定位崩溃（栈/补丁 0038 是否生效/字体与 profile 初始化），修复后重测；未通过前不得宣称任何转换能力，也不得演示。
3. **发布变体定版**：静态版（sha256 `dd43955c…`，无 NEEDED/INTERP）与动态版（sha256 `6278fd44…`）选哪个；两者的体积、启动耗时、字体/渲染行为差异；若选动态版，`program/program/*.so` 在 `LD_LIBRARY_PATH` 下能否加载、`libc.so` 是否由系统 `/lib/ld-musl-aarch64.so.1` 正常提供（系统内 musl 动态程序可跑已有旁证，本产物未验）。
4. **convert 端到端**：真 docx → pdf 成功、PDF 页数与 WASM 基线一致、中文文档无乱码；`{"ok":true,"missingFonts":[]}` 的形状与内容。
5. **render-images 端到端**：`ready`/`P`/`done` 行协议、tile 尺寸与路径、`tileMode` 通道序、`documentType` 四种取值是否都实现。
6. **重算**：`--recalculate true` 是否真的刷新公式且保留公式（引擎是否带同步重算 API）。
7. **CSV**：多工作表必须 `--sheet`、精确名匹配、编码/分隔符（kit 文档：UTF-8 + 逗号）。
8. **字体**：`--font-file` 的实际语义（注册 vs 替换）、多文件是否全生效、`fonts.conf`/`FONTCONFIG_FILE` 在 `--profile-directory` 的落盘行为、`missingFonts` 是否与 WASM 基线一致。
9. **输出独占语义**：`--output-path` 已存在时确实报错（`Output path already exists`），不覆盖。

**B. 构建可复现性（不得提前宣称「可复现」）**

10. **配方状态**：`~/Documents/libreoffice-ohos/build-recipe/` 已有草案（完整补丁集 + wrapper），且已在一个独立干净 worktree 上 `git apply` 通过；但**未做 clean configure + 全量重编**、**工具链下载的 sha256 未固化** ⇒ 目前**不能宣称可复现构建**，也不能宣称配方完整。发布前必须：clean tree 从零跑通一次全量构建并记录耗时/产物 sha256；把工具链（zig/依赖 tarball）的下载地址 + sha256 固定进配方。
11. **同一输入可复现**：按配方重编出的 worker `sha256` 与发布物一致（或至少给出差异解释）。

**C. 分发与合规**

12. **性能表**（§11）：已填 11-28 真机 6 份数据（机制版）；干净重建后须复测再定稿。
13. **保真度**：页数/排版/图表/图片位置、字体替换结果。
14. **二进制体积与峰值内存**：静态版 strip 后 216 MB、签名后 216,061,304 B，峰值 RSS 138.9 MB（均已实测）；是否再裁待定。
15. **`THIRD-PARTY-NOTICES.md`**：从真实构建树生成完整清单（bundled cairo/fontconfig/freetype/harfbuzz/graphite/zlib/libpng/expat/icu… 及精确版本）。
16. **社区补丁许可证核对（已闭环，2026-11-28）**：`patches/reference/airword/` 的 4 个补丁与上游 gitcode `Andy88/Harmony-LibreOffice` commit `3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c`（`patches/core/`）**逐字节一致**，按 **MPL-2.0** 处理（它们修改的是 MPL-2.0 覆盖的 LibreOffice 源文件，上游 README 亦声明 LibreOffice 为 MPL-2.0）。边界：上游仓库**未附独立 LICENSE 文件**、其自有胶水层代码未单独声明许可，本仓库只分发这 4 个补丁本身、不分发其胶水层。0038 的「内联 `dc`/`ic` 缓存维护」做法源自该社区补丁：本仓库补丁**改写自**该社区 `0038` 的内联 `dc`/`ic` 序列（MPL-2.0），内联块经逐 token 比对与原版逐个相同（210 个 token；仅 `for(` 大括号换行不同），本项目新增外层 `dlsym` 判空主路并重写注释。证据链见 `patches/reference/airword/PROVENANCE.md`。
17. **发布脚本安全回归**：`scripts/security-tests.sh` **36 项**全绿（已过，2026-11-27；覆盖 hardlink/设备文件/`--version ';'`/重复 sums/wrong-arch/unsigned 默认/外来软链/回滚），但测试用**合成 ELF**；发布前需用**真实产物**再跑一次安装/校验/卸载演练（只读演练，不发布）。
18. **GPL/LGPL 污染检查**：LibreOffice 部分模块与部分 bundled 依赖是 LGPL/其它许可证；静态/动态链接组合的分发义务需法务确认（尤其若未来改为全静态；poppler 若被链接则是 GPL，见 `THIRD-PARTY-NOTICES.md`）。

**D. 集成**

19. **与 kit 的对接方式落定**（**非当前目标**，仅供参考；若做，§10 路径 A/B/C/D 选一并写清调用方需要什么）。
20. （非当前目标）**DSH 三件套**是否接原生引擎由用户另定；在此之前**不得宣称「零配置可用」**。

---

**相关文档**：[RELEASE.md](RELEASE.md)（打包/校验/版本策略）· [MODIFICATIONS.md](MODIFICATIONS.md)（MPL 修改说明与重建步骤）· [NOTICE](NOTICE) · [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
