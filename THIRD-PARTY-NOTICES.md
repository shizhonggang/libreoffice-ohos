# THIRD-PARTY-NOTICES — 证据约束版（2026-11-28）

**二进制公开分发：BLOCKED。** 本文件替换旧骨架及根目录 v2 中超出证据的结论。已取得实际构建树的许可证全文/版权/NOTICE，但未重打现有资产，也未证明可变构建树与最终候选 hash 完全对应。它不是法务保证；不能据此称“全部 MPL”“GPL-free”或“只去掉 lpsolve 就合规”。

## 1. 资料与判据

经筛选材料与剩余动作见 [许可材料说明](license-materials/README.md)；选取范围见 [组件许可说明](license-materials/README.md)。[聚合许可全文](license-materials/libreoffice/LICENSE) 和逐组件原始文本一起保留；聚合文本中的 “may be included” 不能代替真实链接/资源清单。

版本/配置来自 [下载账本](source-recovery/core-v1/download.lst)、[配置快照](source-recovery/native-ohos-v6-zig/config_host.mk.redacted.txt)、[链接输入快照](source-recovery/native-ohos-v6-zig/instdir/program/soffice.bin.linkdeps.redacted.txt) 及旧 licenses-scan 记录。上述均是观察证据，不是对最终产物的认证；源码对应问题见 [源码恢复说明](source-recovery/README.md)。

## 2. 观察到的主链接组件（版本沿用构建账本，最终 hash 对应仍未闭环）

下列保留旧盘点中 55 个静态库来源，不以目录存在或 strings 缺失判定最终 ELF。许可栏记的是已取得文本显示的授权入口/候选分支；个别文件例外和修改须继续核查。完整版权和条件以原文为准，不以 SPDX 简称替代。每组件可用文件逐项列在材料索引，未恢复的文本不编造。

| 组件 | 观察版本 | 授权入口/分支及注意事项 |
|---|---|---|
| argon2 | 20190702 | Apache-2.0（上游另可选 CC0） |
| boost | 1.91.0 | BSL-1.0 |
| box2d | 3.1.1 | MIT |
| cairo | 1.18.4 | MPL-1.1（上游双许可，另可选 LGPL-2.1） |
| expat | 2.8.3 | MIT |
| fontconfig | 2.18.2 | fontconfig 许可（MIT 类） |
| freetype | 2.14.3 | FTL（上游双许可，另可选 GPL-2.0） |
| graphite2 | 1.3.15 | MIT（上游四选一：LGPL-2.1+/MPL-2.0/GPL-2+/MIT） |
| harfbuzz | 14.2.1 | MIT（Old MIT） |
| hunspell | 1.7.3 | MPL-1.1（三许可：GPL-2.0/LGPL-2.1/MPL-1.1） |
| hyphen | 2.8.9 | MPL-1.1（同上三许可） |
| icu | 78.3 | ICU License |
| lcms2 | 2.19.1 | MIT |
| libabw | 0.1.4 | MPL-2.0 |
| libcdr | 0.1.9 | MPL-2.0 |
| libebook (libe-book) | 0.1.4 | MPL-2.0 |
| libeot | 0.01 | MPL-2.0（NOTICE：LZCOMP 部分源自 Monotype MTX 后重许可） |
| libepubgen | 0.1.1 | MPL-2.0 |
| libetonyek | 0.1.13 | MPL-2.0 |
| libexttextcat | 3.4.8 | BSD-3-Clause（另随包 190 个 `.lm` 数据文件） |
| libfreehand | 0.1.3 | MPL-2.0 |
| libjpeg-turbo | 3.1.4.1 | IJG + BSD + zlib（依文件/子库，不是任选） |
| liblangtag | 0.6.8 | MPL-2.0（上游双许可，另可选 LGPL-3.0；另随包 14 个 subtag registry 文件） |
| libmspub | 0.1.5 | MPL-2.0 |
| libmwaw | 0.3.23 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libnumbertext | 1.0.11 | BSD-3-Clause（另随包 50 个 `.sor` 数据文件） |
| libodfgen | 0.1.8 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| liborcus | 0.21.0 | MPL-2.0 |
| libpagemaker | 0.0.4 | MPL-2.0 |
| libpng | 1.6.58 | libpng License |
| libqxp | 0.0.3 | MPL-2.0 |
| librevenge | 0.0.6 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libstaroffice | 0.0.8 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libtiff | 4.7.2 | libtiff License（BSD 类） |
| libvisio | 0.1.11 | MPL-2.0 |
| libwebp | 1.6.0 | BSD-3-Clause |
| libwpd | 0.10.3 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libwpg | 0.3.4 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libwps | 0.4.14 | MPL-2.0（双许可，另可选 LGPL-2.1+） |
| libxml2 | 2.15.3 | MIT |
| libxslt | 1.1.45 | MIT |
| libzmf | 0.0.2 | MPL-2.0 |
| md4c | 0.5.3 | MIT |
| mythes | 1.2.6 | 自定义 BSD-like；COPYING 第3项是修改标记义务 |
| openssl | 3.5.7 | Apache-2.0 |
| pdfium | 7681（Chromium） | 本体 BSD-3；嵌套授权另列，非单一许可 |
| pixman | 0.46.4 | MIT |
| raptor2 | 2.0.16 | Apache-2.0（三选一：GPL-2+/LGPL-2.1+/Apache-2.0） |
| rasqal | 0.9.33 | Apache-2.0（同上三选一） |
| redland | 1.0.17 | Apache-2.0（同上三选一） |
| xmlsec | 1.3.12 | MIT |
| zlib | 1.3.2 | zlib License |
| zstd | 1.5.7 | BSD-3-Clause（上游双许可，另可选 GPL-2.0） |
| zxcvbn-c | 2.6 | MIT |
| zxing-cpp | 3.1.1 | Apache-2.0 |


## 3. Header-only、运行时与构建工具

- 旧盘点记录 dragonbox 1.1.3、fast_float 8.2.10、frozen 1.2.0、glm 1.0.3、mdds 3.2.1 被模块引用；其全文已收集。头文件被包含不等于所有模板/函数最终保留；无需把未用源码一并宣称成产物。
- 进入 ELF 的 musl、libc++、libc++abi、libunwind 与 builtins 是分发代码，不是“仅构建工具”。实际 Zig 0.15.2 分发树的 musl COPYRIGHT、LLVM 三份完整 LICENSE.TXT、Zig MIT 及 compiler_rt 源头已收集。builtins 不能未经核对就统标 LLVM 20.1.2；精确 archive/object 与最终 ELF 的对应仍是门禁。
- zig/clang/linker、gperf、meson、ninja、构建主机 python 与 cppunit 测试工具，不能仅因构建目录有它们就列为分发代码。若打包这些可执行程序、测试库或脚本，须按实际内容重新审查；运行时 Python 脚本资源也不能因扩展名 `.py` 被统称构建工具。
- 当前配置 ENABLE_LPSOLVE 为空、BUILD_TYPE 无 LPSOLVE；这支持此配置关闭模块，不证明任一历史 worker 都移除了它，更不豁免其他许可义务。

## 4. PDFium、字体和资源的专项核对

- PDFium makefile 和 447-member 静态库清单见 makefile（原始证据未收录）、归档成员（原始证据未收录）。已明确 AGG 2.3 的 5 个对象与 OpenJPEG opj_malloc；OpenJPEG C 对象须结合实际 C archive/linkdeps 核对，不把仅列在 makefile 当最终 ELF section 证明。
- Linux 分支使用 LO 外部 FreeType，**并非旧清单说的 PDFium 第二份内置 FreeType**；内置分支属于 else。LCMS2/JPEG/zlib/ICU 也经 LO external 接入，不可机械计双份。
- 实际依赖头路径（原始证据未收录） 已捕获 abseil 等头文件，实际引用文件全文保留于 `license-materials/pdfium-referenced-headers/`。目录中的 fp16/highway/bigint/Noto 等额外许可只是保留材料，不等于组件已编入。完整嵌套授权/归档抽取与最终 worker 仍需对账。
- **字体确实分发**：两份 OpenSymbol TTF 均 207,992 B，102.12，SHA256 `f543e6e2d7275557a839a164941c0a86e5f2c3f2a0042bfc434c88c6dde9e140`；实际元数据（原始证据未收录） 保留原始版权。现树 SFD 为102.13，OpenSymbol2 是另一字体 OpenSymbolMath/OFL；均不得冒充该 TTF 的准确授权/来源证明。
- PDFium 的16个 Foxit 字体数组对象已在归档及 makefile 对上，源头为 PDFium BSD-style + Foxit 2014 归属，真实源文件保留于 `license-materials/pdfium-fontdata/`。这与用户运行时提供 `/system/fonts` 是两回事。
- libexttextcat `.lm`、libnumbertext `.sor`、liblangtag/IANA 注册表及 LO XML/SVG/PNG/Python 等资源按实际资源清单保留来源/版权；库许可不能无条件套用所有数据。旧数量只描述旧包，最终数量必须重新列清单。

## 5. 多许可与必须保留的归属

- Graphite LICENSE 对 SIL-authored、未另外指定的范围明示 LGPL/MPL/GPL/MIT 备选；在该覆盖范围采用 MIT。Raptor/Rasqal/Redland LICENSE.txt 明示可选 Apache-2.0，在其覆盖范围采用 Apache-2.0，三个 NOTICE 均已保存。不能把这两项扩展为所有文件例外都已核查。
- Cairo、Hunspell/Hyphen 采用所授 MPL-1.1 分支；liblangtag 及多许可过滤器采用所授 MPL-2.0 分支的范围，须履行对应源码义务。FreeType 采用其文件授予的 FTL 范围，zstd 采用其 BSD 范围；其余明确单独许可的文件不被这一声明重许可。
- **不声明选择就自动采用最严分支**不是一般许可规则。许可证是否适用、是否备选取决于权利人授权及实际文件，不由扫描器标签决定。libjpeg-turbo 是按文件/子库累积条件，不是三选一。MyThes 为自定义 BSD-like 修改标记条款，未强填标准 SPDX ID。
- This software is based in part on the work of the Independent JPEG Group. This product uses FreeType; preserve its FTL and actual copyright notices.
- Redland-family required NOTICE: This product includes Redland software (http://librdf.org/) developed at the Institute for Learning and Research Technology, University of Bristol, UK (http://www.bristol.ac.uk/).

## 6. 分发门禁与最小动作

1. 冻结候选二进制与资源 hash，绑定实际 link inputs、runtime archives、精确修改源码与生成输入；旧组件总数不作为结论。
2. 完成 MPL-2.0/MPL-1.1 等适用条款所需的真实公开 Source Code Form 获取路径；仅上游 commit + 不完整快照不够。
3. 取得 OpenSymbol 102.12 准确源字体及许可依据；不得误用另一字体的 OFL，亦不虚构“全随 LO MPL 已解决”。
4. 对实际 PDFium 头文件、CMap/嵌入字体、工具链 builtins、所有多许可例外及资源授权核实并补齐；已有全文显著缩小资料缺口，仍非最终证明。
5. 上述关闭后将所需完整 `license-materials/`、NOTICE/本文件与 lo/LICENSE 一起装入最终分发物，统一更新资产 hash 并验包。本轮未重打包，现存 tar 不因仓库新增资料而自动过门。

全文、证据路径与各门禁最小动作见 [材料说明](license-materials/README.md)。未知处明示阻断，不用 URL 占位、通用版权或无证据保证填空。

## 7. 源码侧参考补丁归属（非二进制组件，不影响 §2 的 ELF 清单）

本节记录**源码仓库内**的第三方材料归属；它们不是二进制产物组件，不改变“二进制分发 BLOCKED”的结论。

| 材料 | 来源 | 许可处理 |
|---|---|---|
| `patches/reference/airword/0036,0037,0038,0044-*.patch`（4 个，未应用） | 社区 HarmonyOS 移植仓库 <https://gitcode.com/Andy88/Harmony-LibreOffice>（应用 AirWord），commit `3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c` 的 `patches/core/`；**逐字节一致**（本地副本未改写） | **MPL-2.0**：它们修改的是 MPL-2.0 覆盖的 LibreOffice 源文件（MPL-2.0 §3.1）。上游仓库无独立 LICENSE 文件、其自有胶水层未声明许可——该胶水层不在本仓库分发范围内，不据此主张任何权利 |
| `patches/reference/airword/vtablesnippets.s`、`gen_vtablesnippets.py` | 本项目依 0044 的静态片段表设计生成（上游树内无同名文件） | MPL-2.0 |
| `patches/0038-flushcode-no-dlsym-null.patch`（主线补丁，适用） | **改写自**社区 0038 的内联 `dc`/`ic` 序列（MPL-2.0；内联块 210 个 token 逐个相同），本项目新增外层 `dlsym` 判空主路并重写注释 | 本仓库自有代码；技术上源自上述 MPL-2.0 材料，按 MPL-2.0 归属记载 |

逐文件 SHA-256、上游 git blob id 与可重放的核验命令见
[`patches/reference/airword/PROVENANCE.md`](patches/reference/airword/PROVENANCE.md)。
未主张 AirWord 名称/商标权利；不声称上游全仓库均为 MPL-2.0。
