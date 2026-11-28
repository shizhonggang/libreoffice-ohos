# libreoffice-ohos

中文 | [English](<README.en.md>)

**基于 LibreOffice 的非官方 HarmonyOS 原生 headless 文档引擎。**
面向 AI agent、脚本和本地批处理，以命令行进程提供转换、页面渲染和表格重算能力。
它不是 GUI 办公套件，不是 HAP，也不是 The Document Foundation 的官方构建。

> **当前状态：公开候选，尚未公开发布。**
> 本目录提供构建配方、补丁、说明和测试输入，不包含可下载的引擎二进制。
> 完整对应源码、第三方许可文本与实际资源清单仍在补齐；**尚未完成 clean rebuild**。
> 历史文档中的“干净树交付版”称呼不代表已经完成可复现的干净重建。
> 本页不提供尚不存在的仓库下载地址或 Release 链接。

## 适合谁

- 需要在鸿蒙 PC 本地把 DOCX 转为 PDF 的工具开发者。
- 需要用进程调用连接文档能力的 AI agent、自动化脚本和批处理程序。
- 希望研究 LibreOffice 在 aarch64、musl 与鸿蒙执行环境中适配的开发者。

如果你需要交互编辑、窗口、菜单、宏、插件市场或办公套件 GUI，请使用相应桌面应用。
本项目内部使用 UNO/LibreOfficeKit，但不向调用方提供通用 UNO API 或网络服务。
它也不接受桌面 `soffice --headless --convert-to` 参数。

## 已验证的范围

以下是已有测试记录的摘要，不是对任意文档或所有设备的兼容性承诺。

| 环境 | 已验证内容 | 边界 |
|---|---|---|
| HarmonyOS PC 真机 | 6 份 DOCX → PDF；页数为 2/2/2/3/3/24 | 仅此组输入，不代表完整格式兼容测试 |
| HarmonyOS PC 真机 | 显式 CJK 字体注入、签名后执行、静态 ELF 形态 | 字体替代仍可能改变排版 |
| qemu-aarch64 | DOCX → txt/docx/odt、XLSX → csv、PPTX → PDF | 不能写成这些格式已真机通过 |
| qemu-aarch64 | XLSX/ODS 输出重算；样例缓存值 999 → 7 | 不代表全部公式、外部链接或宏兼容 |
| qemu-aarch64 | DOCX 页面渲染与 PDF → RGBA 瓦片 | PDF 路径另有尺寸、颜色、裁剪验证 |
| qemu-aarch64 | 20 个 CLI 负例返回合法 JSON、退出码 1 | 不等于任意错误都不会崩溃 |

历史回归记录还包括 7/7 产物在时间戳规范化后的对象级一致性。
这说明被测样本间的一致性，不证明与 Microsoft Office 或全部 LibreOffice 桌面输出完全相同。
原始验收、性能和调试记录未纳入本公开候选目录；这里只保留其结论与条件，不制造失效链接。
测试输入见 [testdata](<testdata/expected-pages.json>)。

## 为什么采用这条路线

1. **本地原生执行**：文档处理本身不需要联网，也不要求安装系统 LibreOffice 或 WPS。
2. **worker 全静态**：已检查的 ELF 无 `DT_NEEDED`、无 `PT_INTERP`，减少动态库装载与逐库签名负担。
3. **易于集成**：调用方用 `spawn(executable, argv)`，转换结果写文件，状态以 JSON 返回。
4. **进程隔离**：一次操作一个进程，退出后由操作系统回收该进程资源；并发量由调用方控制。
5. **改动可审阅**：以固定上游基线、补丁和构建配方表达适配，而不是把整个引擎说成从头重写。

**全静态只描述 worker，不描述整个发行物。**
运行仍需要 `lo/` 资源树、可读输入、可写 profile/输出目录，以及明确提供的字体文件。
资源树是否包含历史 `.so` 文件须按实际打包清单核对，不能由 worker 无动态依赖反推。
因此本项目不是“整个发行单文件”，也不是“零依赖”。

## 快速开始

本节供已经取得相匹配的已签名产物与资源树的人使用，不是下载或安装承诺。
请在鸿蒙 PC 的系统终端中运行；其它应用沙箱、服务启动方式和设备需要分别验证。
不要把可执行文件放在 `/tmp`；现有记录中该位置不能执行。

### 1. 准备布局

```text
$HOME/lo-engine/
├── bin/dsoffice        # 已签名的 aarch64 静态 worker
└── lo/
    ├── program/       # --program-directory 指向这里
    ├── share/
    ├── presets/
    └── ...            # 保留配套资源，不只复制 program
```

仓库本身不含上述运行载荷。构建与包装背景分别见
[构建配方](<build-recipe/README.md>)和[发布说明](<release/RELEASE.md>)。
签名后不要再 strip、修改或修补二进制；先完成字节处理，再签名，再打包。
`.codesign` 校验与发布者身份认证不是同一件事。

### 2. DOCX 转 PDF（显式提供字体）

修改输入路径，确认示例字体在目标设备上实际存在。
`$HOME` 应展开为绝对路径；所有传入的文件/目录路径都使用绝对路径。

```sh
BASE="$HOME/lo-engine"
INPUT="$HOME/work/input.docx"
OUTPUT="$HOME/work/output-first.pdf"
PROFILE="$HOME/work/lo-profile"
mkdir -p "$PROFILE" "$(dirname "$OUTPUT")"
# 输出必须不存在；重跑请换新文件名，不要盲目覆盖已有结果。
test ! -e "$OUTPUT" || { printf '%s\n' 'Choose a new output path'; exit 1; }
"$BASE/bin/dsoffice" --operation convert \
  --program-directory "$BASE/lo/program" \
  --input-path "$INPUT" --output-path "$OUTPUT" \
  --profile-directory "$PROFILE" --format pdf \
  --font-file /system/fonts/NotoSansCJK-Regular.ttc \
  --font-file /system/fonts/NotoSerifCJK-Regular.ttc \
  --max-output-bytes 134217728 --max-image-resolution 144
```

成功时退出码为 0，stdout 是一行 `{"ok":true,"missingFonts":[]}`；诊断走 stderr。
还应检查文件存在、PDF 文件头、页数、中文字形和实际嵌入字体，不能只看退出码。
`missingFonts` 在当前原生 worker 中恒为空，**不代表字体齐全或排版正确**。

### 3. 字体是显式输入

worker 每次准备环境时都会把 profile 的 `fonts.conf` 覆写为空配置。
预先修改该文件、把字体装进系统设置、或只传字体目录，都不能替代逐文件注入。

- `--font-file` 可重复，但每次必须指向一个普通字体文件；目录会被拒绝。
- 放在用户字体目录中的文件也必须逐个传入；CLI 不自动扫描该目录。
- 系统 CJK 字体可以解决缺字，但替代字体的字宽、换行和分页未必与源文档一致。
- 检查 PDF 的嵌入字体并查看关键页面；仅见 OpenSymbol 不能证明正文文字已正确渲染。
- 额外中文字体和商业字体不随本候选提供；取得与再分发字体须遵守其实际许可。

### 4. 参数速查

解析采用严格的 `--选项 值` 成对形式，布尔值也必须写出。

| 选项 | 必填 / 默认 | 含义 |
|---|---|---|
| `--operation` | 默认 `convert` | 仅 `convert` 或 `render-images` |
| `--program-directory` | 必填 | 配套 `lo/program` 的绝对路径 |
| `--input-path` | 必填 | 输入文件绝对路径，不是 stdin 字节 |
| `--output-path` | 转换必填 | 尚不存在的输出文件绝对路径 |
| `--scratch-directory` | 渲染必填 | RGBA 瓦片目录绝对路径 |
| `--profile-directory` | 必填 | 可写 profile 目录绝对路径 |
| `--format` | 默认 `pdf` | `pdf docx odt txt xlsx ods csv pptx odp` |
| `--sheet` | 可选，仅 csv | 精确工作表名；多表 CSV 需指定 |
| `--recalculate` | 默认 `false` | `true`/`false`，重算只允许 xlsx/ods 输出 |
| `--font-file` | 可重复 | 逐个字体文件 |
| `--max-output-bytes` | 必填正整数 | 输出字节上限；超限删除输出并报错 |
| `--max-image-resolution` | 必填正整数 | 导出位图分辨率限制，不是通用渲染 DPI |

两个 limits 都必须提供。已有输出会直接报 `Output path already exists`，不是性能异常。
完整契约见 [CLI 参考](<cli-contract.md>)；该文档包含历史版本记录，需区分参数定义与旧运行状态。

### 5. 重算与页面渲染

重算仍是转换操作：在上面命令中换用表格输入、新输出路径，并设置
`--format xlsx --recalculate true`（或 `--format ods`）。
**没有 `--operation recalculate`**。这是 qemu 已验证路径，尚不能宣称真机同样通过。

`render-images` 不是“导出 PNG”命令：它写裸 RGBA 瓦片，并使用双向行协议。
必须消费 stdout 的 `ready`，按页面尺寸向 stdin 发送
`P index part canvasW canvasH x y w h`，读取 `paint`，最后发送 `DONE` 并消费 `done`。
瓦片位于 `--scratch-directory`，调用方负责拼接与编码；不要把它当成转换模式的一行 JSON。
PDF 输入的画布与裁剪由 `P` 行决定，`--max-image-resolution` 不改变该 PDF 光栅路径的尺寸。
详细协议见 [CLI 参考](<cli-contract.md>)；`.pdf` 扩展名分派大小写敏感。

## 性能：有条件的收益，不是统一承诺

测量环境为同一台 HarmonyOS PC HAD-W24，操作为 DOCX → PDF。

| 测量 | 结果 | 必须保留的条件 |
|---|---|---|
| 6 文档历史机制版逐份单次 | 387–552 ms | 各文档单次，不是重复采样中位数 |
| 同批 WASM 基线 | 各文档中位 5,982–6,897 ms | 每份 3 次；历史总结约 11–16×，仅该批对照 |
| 后续 basic.docx A/B 热态 | 372.1 / 370.6 ms | 两产物各 20 次，warmup 后，共用已初始化 profile |
| basic 热态合并范围 | 335–440 ms | 不是所有输入的耗时范围 |
| basic 新 inode 首跑 | 中位 951.1 ms，914–986 ms | 4 组，包含首次校验与页入；不是完整全冷定义 |
| 历史 24 页样例峰值 RSS | 138.9 MB | 单个样例，不是进程内存上限 |

约 370 ms **只属于 basic 热态中位数**，不代表六文档整体、统一初始化地板或每页成本。
后续 A/B 没有重测 long、表格和图片输入，不能据此重算或推广新的加速倍率。
新 inode 首次执行还受整文件签名校验与页入影响；保持稳定二进制路径有利于重复调用。
这不是批处理吞吐、并发容量或所有设备的基准，复杂文档应由调用方另测。

## 从上游继承什么，本项目改变什么

上游基线为 LibreOffice/core 26.8.0.3，commit
`bce0998afefdbc355585ca324285661a2170ba77`。
worker、文档操作协议、PDFium 路径及一批 headless/静态构建改动继承自 DeepSeek libreoffice-kit 配方。
文档格式解析、排版、计算与主要渲染能力来自上游，不是本项目重新实现。

本项目重点是 aarch64 鸿蒙环境下的工具链接线、全静态链接、执行适配和运行时修复。
工具链采用 zig 0.15.2 携带的 clang 20.1.2、libc++ 与 musl，目标为 `aarch64-linux-musl`。
配置系统的 host 名称与最终目标 ABI 是不同层次；静态 musl 也不能消除 syscall 与运行时兼容风险。

- **静态化与 musl**：调整 fontconfig 静态构建，避开 glibc 专有纸张尺寸接口。
- **缓存刷新与映射**：静态场景中检查 `dlsym` 空值，采用适合已测执行上下文的缓存维护与单映射路径。
- **0047 / LOK 初始化**：unipoll 路径在就绪前创建 `SfxApplication`，修复文档加载中对未创建对象的访问。
- **0049 / 真 RTTI 查表**：构建期枚举 247 个 UNO 异常类型，生成裸 mangled 名到 `&typeid(T)` 的表。
  aarch64 UNO 桥优先返回真实 RTTI，避免静态链接中合成 typeinfo 与 catch 侧指针不同而导致基类异常捕获失配。
  方案借鉴上游 WASM 的类型枚举机制，不是全局修改 libc++abi 比较语义。
- **0050 / 移除 lpsolve**：使用上游 `--disable-lpsolve` 开关，减少 LGPL-2.1-only 静态组件的分发义务。
  代价是失去 lpsolve 的 Simplex LP 后端，不应宣称全部 Solver 功能完整；已测转换/渲染/重算样例不依赖它。

补丁编号存在项目系列与继承配方系列两套命名空间，应按完整文件名辨认。
说明与现有补丁见 [构建配方](<build-recipe/README.md>)、[修改说明](<release/MODIFICATIONS.md>)、
[0047 根因](<sfxapp-rootcause.md>)、[0049 补丁](<build-recipe/patches/0049-rtti-lookup-table.patch>)和
[lpsolve 取舍](<lpsolve-drop.md>)。这些材料仍需与最终源码包逐项对账，不构成“重建已完成”的声明。

## 集成与已知限制

- **推荐直接 spawn**，不经 shell 拼接不可信参数；调用方负责超时、并发上限、临时目录与失败清理。
- 不能假定替换 kit 的可执行文件就能接入：版本间有文件路径与 stdin 字节协议差异，也有平台分派限制。
  详见 [环境与集成说明](<release/ENVIRONMENT.md>)；字体目录配置不能替代引擎协议适配。
- 没有稳定 daemon、常驻 broker 或批操作 API；一进程一次操作不是已验证的安全沙箱。
- `--sheet` 的端到端选择行为尚未验证；格式白名单不是所有输入输出组合均可用的矩阵。
- 没有 `--help` / `--version`；部分失败文本仍直接来自 C++/标准库。
- 当前成功 JSON 不返回页数，调用方需检查实际输出；PDF 元数据时间戳差异会影响逐字节比较。
- 已执行二进制有按 inode 的写保护观察；升级应换用新文件，不要原地截断修改已执行文件。
- `.codesign` 是执行前提，不是发布者身份凭据；下载校验、可信来源与签名验证需分别处理。
- 测试仅针对已述设备与系统上下文，不保证其它 HarmonyOS/OpenHarmony 版本、HAP 沙箱或后台服务可用。
- worker 约 216 MB，另有资源树；部署体积是现实成本，不应把静态链接当成轻量发行保证。

## 许可、源码与发布状态

本项目是非官方派生构建，与 The Document Foundation 无隶属、认可或背书关系。
LibreOffice 是 The Document Foundation 的注册商标；源码许可不授予商标权。

- LibreOffice 主体与相应修改遵循 [MPL-2.0](<LICENSE>)；第三方组件和资源须保留各自许可与声明。
- 项目自有脚本与文档按 [MIT](<LICENSE-MIT>) 声明，不能把整套二进制和资源都称为 MIT。
- [根目录第三方清单](<THIRD-PARTY-NOTICES.md>)是当前组件与义务核对入口，不是已经完成合规的结论。
- 移除 lpsolve 不等于“无 LGPL/GPL 风险”或“所有许可义务已履行”；多许可分支、PDFium 内部依赖、工具链运行时仍需核实。
- 运行资源中已有 OpenSymbol 字体，不能宣称整个载荷不含字体；其文本与版权声明须核对。
- [源码恢复快照](<source-recovery/README.md>)包含构建后获取的源码材料和脱敏构建配置；尚未验证其与目标二进制完整对应，补丁未完成应用验证。
  完整对应源码、实际修改、第三方文本、资源清单与最终资产哈希仍需核对；**尚未完成 clean rebuild，也不承诺相同 SHA-256。**

[快速上手](<release/QUICKSTART.md>)、[发布说明](<release/RELEASE.md>)及[源码修改说明](<release/MODIFICATIONS.md>)
包含历史产物信息；若出现“已发布”“干净重建”或旧哈希，应按本页的当前候选状态理解，不能据此推定存在公开资产。
[候选目录扫描报告](<SCAN-REPORT.md>)记录了纳入与排除范围；它是当时快照，本页修改后原清单哈希需重新生成。
候选目录可能继续合入经过脱敏的源码材料；这不等于公开原始私有日志，也不改变尚未公开发布的状态。

## 反馈与参与

请提供：脱敏命令、引擎产物版本或哈希、退出码、stdout/stderr、输入格式与可分享的最小样例。
排版问题请另附字体文件来源、实际嵌入字体与预期页面；不要提交私密文档或无再分发权限的字体。
参与方式见 [贡献说明](<CONTRIBUTING.md>)。
