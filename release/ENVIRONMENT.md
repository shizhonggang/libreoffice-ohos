# 环境配置事实与已知限制

本文汇总本机（HarmonyOS PC / OpenHarmony 7.0.0.111，内核 HongMeng 1.13.0）实测出的一批**环境配置事实与已知限制**，面向要在本机跑本引擎/本产物的使用者。内容三块：一、字体配置；二、可执行文件签名；三、DSH kit 集成限制。

阅读前须知：

1. 本文结论**与 native 引擎能不能转换无关**——本文只写环境/配置层事实，不写转换能力结论。**【2026-11-28 订正】**旧口径"原生 worker 仍卡 RTTI、不声称 native 可用"已作废：RTTI 于 11-28 修复（补丁 0049，构建期 247 类型查表，gdb 实测 `TARGET_CAUGHT`）并真机验收 6/6（`acceptance/device-native-20261128/`、`acceptance/device-delivery-20261128/`）。转换能力的最新状态以 `STATE.md` §0 与 `release/README.md` §2.1 为准。
2. 每条结论后面的【证据：…】是实测或源码取证位置，便于复查；带 † 的行来源受限，另见 §四。
3. 视角说明：release/README.md 已从「发布/包装」角度写过签名（§7）、字体现状（§8）、kit 关系（§10）、平台限制（§12）；本文是「环境配置」视角的汇总，不替代它们。

## 一、字体配置（最容易踩坑的一节）

1. 引擎的字体供给机制（这是设计契约，不是 bug）
   1.1 `prepareEnvironment()` 在每次运行前**无条件**把 `<profile-directory>/fonts.conf` 覆写成一个空 fontconfig（`<fontconfig></fontconfig>`），并 `setenv("FONTCONFIG_FILE", …)` 指向它。它不扫目录、不读 XDG、不读任何系统 fontconfig。【证据：diagnose-new/worker-source-20261128.cxx:180-204】
   1.2 因此**唯一字体入口是 `--font-file <file>`**，逐个传「regular file」；传目录会抛 `Font is not a regular file`。【证据：同文件 160-162 行；运行时证据 ops-test/results-matrix.md #15】
   1.3 字体供给责任在**调用方**：kit 默认的 `systemFontDirectories()` 只拼 `XDG_DATA_DIRS` 下的 fonts、`~/.fonts`、`~/.local/share/fonts`，**不含 `/system/fonts`**，真机部署必须显式传 `fontDirectories`。【证据：kit `lib/index.js:1317-1335`、默认值 `1524`；cli-contract.md:142】
   1.4 运行时表现：引擎侧 `fc-list` 为 0 条（系统 fontconfig 侧当次基线是 225 条），预埋的目录型 conf 会被覆写。【证据：ops-test/results-matrix.md #13、#14；STATE.md:25】

2. ⚠️ 关键坑：通过系统「设置 → 字体安装和管理」导入的字体，引擎看不见
   2.1 实测：导入一整套 macOS 字体包后，系统 Settings 界面能看到 Arial / Times New Roman；但 2026-11-28 复核，`fc-list` 共 845 条中名字含 arial 的 **0 条**，`fc-match Arial` 命中的是 `LiberationSans-Regular.ttf "Liberation Sans"`（度量别名），`~/.local/share/fonts/` 里也没有 Arial 文件。即：这些导入件**不进入 fontconfig 的搜索路径**，引擎侧因此看不到。【证据：本次 shell 复核 `fc-list` / `fc-match`；fonts-ready/README.md】
   2.2 正确做法：**把字体文件直接放进 `~/.local/share/fonts/`**（可再 `fc-cache -f`），或在调用时用 `--font-file` 直接指向字体文件路径。

3. `missingFonts` 的正确理解：它是「登记口径」，不是渲染能力指标
   3.1 它算的是「文档声明的家族名」对「字体 name 表」的**字面差集**，不看实际渲染效果。
   3.2 度量兼容替代**只改渲染、不改登记口径**：本机 fontconfig 已启用 metric 别名（`/data/storage/el2/base/.harmonybrew/etc/fonts/conf.d/30-metric-aliases.conf`，Arial⇄Liberation Sans 一类），`fc-match Arial` 即命中 Liberation Sans；转换实测里补装 Liberation 后产物变化、排版度量随之改变，但 missingFonts 仍报 4 项。【证据：fonts-ready/README.md；fonts-dl/after-liberation.pdf 113,808 B 对比 fonts-dl/baseline-chinese.pdf 104,934 B】
   3.3 要让某个名字从 missingFonts 消失，**唯一路径是让字体在自己的 name 表里声明那个名字**（改 ID1；原家族名迁到 ID16/17 以保留可发现性）。【证据：fonts-ready/make-alias-fonts.py】
   3.4 实测轨迹（chinese.docx → PDF）：装前 `[黑体, Arial, 宋体, Times New Roman]` → 注入中文名后 `[Arial, Times New Roman]` → 换真 Arial/TNR 字体后 `[]`（最后一段见 §四†）。【证据：fonts-ready/README.md；产物在 fonts-dl/】

4. 开源（可分发）替代方案
   4.1 Arial / Times New Roman → **Liberation Sans / Liberation Serif**（SIL OFL，度量兼容）。装进 `~/.local/share/fonts` 即渲染生效；missingFonts 仍会登记 Arial/TNR，这是登记口径问题（见 3.2），不是配置失败。
   4.2 宋体 / 黑体 → **思源宋体 / 思源黑体 SC（Source Han Serif/Sans SC）**，需用 fonttools 注入 name 表（ID1=宋体/黑体，原家族名迁 ID16/17）才能在 missingFonts 里消项。
   4.3 ⚠️ 分发注意：Source Han 是 OFL 1.1 且含 **RFN（Reserved Font Names）** ⇒ **修改版字体二进制不得公开分发**；仓库只能提供「注入脚本 + README」，由用户本地生成。
   4.4 ⚠️ **不要注入 Arial / Times New Roman / SimSun / SimHei**——这些是 Monotype/Microsoft 的具体商标字体名，在分发物里声明有风险；中文「宋体/黑体」是通用排版术语，可注入。
   【证据：fonts-ready/README.md、make-alias-fonts.py】

5. 实测参考数据（chinese.docx → PDF，WASM 引擎；同一文档、同一参数）

   | 配置 | missingFonts | 页数 | 产物 |
   |---|---|---|---|
   | 仅 /system/fonts | 4 项 | 3 | 104,934 B |
   | + Liberation | 4 项 | 3 | 113,808 B |
   | + 注入中文名的思源 | 2 项 | 3 | 111,978 B |
   | + 真 Arial/TNR 字体包 † | 0 项 † | 3 | 150,296 B † |

   页数恒为 3 是因为该文档用显式分页符（expected-pages 规则 = breaks+1），页数锚在文档结构上、不受字体度量漂移影响。【证据：产物文件 fonts-dl/baseline-chinese.pdf、after-liberation.pdf、after-cjk-patch.pdf（内容同 final-verify.pdf）；A/B 对照脚本 fonts-dl/verify-e2e.mjs；† 见 §四】

6. 交付物位置：`~/Documents/libreoffice-ohos/fonts-ready/`——4 个 plus-OTF（2 宋体 + 2 黑体）、`make-alias-fonts.py`、`SHA256SUMS.txt`、`README.md`。
   ⚠️ 别拿错目录：`fonts-dl/fonts-ready/` 是空的占位目录（只有一个 0 字节 `SHA256SUMS.txt`），交付物在项目根 `fonts-ready/`。【证据：两个目录的实际文件列表】

## 二、可执行文件的签名要求

1. 内核在 execve / 文件背书可执行映射时校验**全文件 Merkle 根**，排障是三态：
   1.1 `.codesign` 段缺失 → **126 + `Permission denied`**（errno EACCES）。
   1.2 段在但签名后被改过哪怕 1 字节（含 `llvm-strip --strip-debug`）→ **126 + `Operation not permitted`**（errno EPERM）。
   1.3 **127 + `Error loading shared library`** → 某个依赖 `.so` 未签名（不是 exe 的问题）。
   【证据：codesign-verify/REPORT.md #1–#3、#8；异常样本 `A_signed_static` / `U_static` / `M_byte` / `D_stripdebug` / `main_dyn`+`libfoo.so` 都在该目录】
2. `/tmp` 整目录 noexec：签名与未签名一律 126，**不能作为运行目录**，签名也救不了。【证据：REPORT.md #5】
3. 分界线在**链接器**，不在「平台要求」：
   3.1 ohos-target clang（如 NDK 15.0.4）**链接时自动写出有效 `.codesign`**——静态、动态、共享库、`-nostdlib` 微型 ELF 全部自动签，用户零额外步骤、发布方也无需再签。【证据：REPORT.md #1/#7/#10/#11/#12】
   3.2 zig / GNU ld 产物**没有 `.codesign` 段，必须手工签**。本项目 2.43GB→215MB 的产物属这一类；旧的「所有静态 ELF 必须手工签」是把 zig 线的结论外推了。【证据：REPORT.md #13，引 step2-status.md:144/149】
4. 流水线铁律：`strip → self-sign.py → 打包`，**签名后不得再改任何字节**。普通 `llvm-strip` 会删掉非 alloc 的 `.codesign` 段（→ EACCES）；`--strip-debug` 保段但改字节（→ EPERM）。【证据：REPORT.md #3 与「对发布说明的影响」一节】
5. `.codesign` 只证明「自签后未被修改」，**不是身份认证**：`flags=0x10`（FLAG_SELF_SIGN），无证书、无密钥、不绑设备/UDID；要验证发布者身份只能靠 Release 的 TLS/仓库权限，以及（建议但未提供）对 `SHA256SUMS` 的外部签名。【证据：REPORT.md 核心结论 4；release/README.md §7】
6. 三态排障口诀：126 `Permission denied` → 先 `readelf -S | grep codesign`；126 `Operation not permitted` → 签名后被改过；127 `Error loading shared library` → 查依赖 `.so` 是否签名。

## 三、DSH kit 集成限制（kit 0.2.3）

1. `platformTarget()` 只认 darwin / win32 / linux+glibc：`process.platform === "openharmony"` 时直接返回 `undefined` ⇒ 解析器**只去找 WASM 包**（`@deepseek-ai/libreoffice-kit-wasm`，即 `dsoffice.wasm`）。`resolveEnginePackage` 钩子救不了：target 为 undefined 时不会拿原生 target 名去问，只会被问 `-wasm` 名。【证据：kit `lib/index.js:1585-1603`、`1638-1660`】
2. 要接原生引擎必须改 kit 上游三处：① `platformTarget()` 加 openharmony 分支；② `ENGINE_VERSIONS` 加对应条目；③ `nativeEnvironment()` 目前只在 `platform === "linux"` 时设 `LD_LIBRARY_PATH = programDirectory`，依赖动态库的场景要补 openharmony 分支。【证据：kit `lib/index.js:1559-1568`、`757-764`】
3. 兼容性好消息：kit 走 **legacy 分支**时发的是 `--input-path`，与本地 worker 契约逐项一致。
   3.1 `ENGINE_VERSIONS` 把 `linux-arm64-glibc`/`linux-x64-glibc` 钉在 `"0.1.1"`；`readEngine()` 对包版本 `0.1.1`/`0.1.5` 置 `legacyInputPath = true`，`prepareNativeInput()` 于是写临时文件并发 `--input-path`（新引擎版本走 `--input-bytes` + stdin，本地 worker 不认）。【证据：kit `lib/index.js:815-840`、`1559-1568`】
   3.2 `--operation` **只有 render-images 会发**（值 `render-images`）；convert / recalculate 不发，而本地 worker 的 `--operation` 缺省即 convert，正好对上。【证据：kit `lib/index.js:1083`；ops-test/results-matrix.md #19；cli-contract.md §7】
4. 注入失败**不会静默回退**：manifest 校验（包名 / 版本 / schemaVersion / status / kind / platform）不通过、资产缺失或不可执行 → 抛错，`createConverterFactory` 包成 `ConversionError("unavailable")` **硬报错**。静默回退 WASM 只有两种情形：目标包 `MODULE_NOT_FOUND`（且不是「已安装但不完整」——那种会报 `incomplete`），或 `glibcMinimum` 高于宿主 glibc。【证据：kit `lib/index.js:1668-1690`、`1862-1876`】
5. 运行时**完全不校验** `prebuilds.json` 的 files sha256：`readEngine()` 只校验元数据字段与资产存在性/可执行位，不读 hash 列表。【证据：kit `lib/index.js:1668-1690`；全文无 `manifest.files` / sha256 校验】⇒ 发布物完整性要在外部做（如 `SHA256SUMS`）。
6. 现状纪律：**不要写「装好就能被 DSH 零配置用上」**——平台选择这一层就过不去。能先做的是「按 release/README.md §9 的 CLI 契约直接 spawn」或写薄适配层；release/README.md §10 的结论仍成立。

## 四、本次未找到证据、因而未写成结论的项

1. 「补装真 Arial/TNR 字体包后 missingFonts 归零（0 项、150,296 B）」：本目录没有该次产物或日志留档（按文件名、字节大小检索均未命中），只来自任务交接记录；已在 §一.5 表中用 † 标出，未当作已验证数据展开。
2. 「Settings 字体库在沙箱读不到」的具体机制：只有观测证据（fc-list 无 Arial、fc-match 走别名、用户字体目录无 Arial），**没有**定位到系统字体管理器实际存储路径，故只写现象与替代做法。
3. ~~native 引擎「可用」相关的一切：无结论。当前仍卡 UNO 桥 RTTI（合成 RTTI 导致跨模块基类异常捕获失效）与重链~~ → **【2026-11-28 订正：已有真机结论】** RTTI 已按补丁 0049 修复；真机验收：机制版 6 文档全过（页数 2/2/2/3/3/24、逐份单次 387–552 ms、峰值 RSS 138.9 MB，`acceptance/device-native-20261128/`；统一性能口径 = 热态 ~370 ms（区间 335–440 ms）、冷启 ~950 ms（区间 914–986 ms）、两版无可测差异（中位差 +0.4%），见 `perf-coldstart/FINAL-PERF.md`）；交付版（干净树、签名件 sha `1e0da8f5…`、216,061,304 B）真机复测 7/7 产物与参照「时间戳规范化后逐对象一致」（`acceptance/device-delivery-20261128/`）。本节约其余"未验证"仅覆盖本节列出的具体环境项。
4. kit 端到端注入（把引擎包塞进 kit 并跑通 12 参数）未在本机跑通，故 §三只写源码级契约，不写「已集成」。
5. 既有记录但本轮未重测：`hdc shell`（`u:r:sh:s0`）域执行一律 126（与签名无关）。该条取自 release/README.md §6/§12，未在本轮复核。

## 五、相关文档索引（避免与已有文档重复）

- release/README.md §7（签名：完整性 ≠ 身份）、§8（字体现状）、§10（与 kit 的关系）、§12（已知平台限制）——发布/包装视角。
- 契约与实测明细：cli-contract.md、ops-test/results-matrix.md、codesign-verify/REPORT.md、fonts-ready/README.md。
