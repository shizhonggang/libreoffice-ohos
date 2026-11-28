# airword/ 参考补丁的来源与许可核验（2026-11-28）

**结论：来源已确认、许可按 MPL-2.0 处理 ⇒ 本目录保留，不隔离。** 这里的文件是
**参考材料，未应用**到本仓库主线构建（未适配本仓库 LO 版本行号，勿直接 `git apply`）。

## 1. 上游仓库与固定版本

| 项 | 值 |
|---|---|
| 仓库 | <https://gitcode.com/Andy88/Harmony-LibreOffice>（华为应用市场应用 **AirWord** 的 LibreOffice→HarmonyOS 移植构建胶水层仓库；应用 id `com.airword.app`） |
| 分支 | `main`（唯一分支；`git ls-remote` 实测） |
| 固定 commit（核验锚点） | `3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c` |
| commit 日期/标题 | 2026-10-31 15:40:58 +0800 `docs: 补上游基线 commit 与版本，写明 MPL 对应源码的收录形态` |
| 上游目录 | `patches/core/`（同名的 4 个 `.patch` 直接位于此处） |
| 上游 LibreOffice 基线（仓库自述） | commit `4f8889f928840ed79f608083640e178becc96292`（2026-09-24），版本 `27.2.0.0.alpha0+` |

核验方法（可重放，只读、无凭据）：

```bash
git ls-remote https://gitcode.com/Andy88/Harmony-LibreOffice.git
# -> 3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c  HEAD / refs/heads/main
git clone --filter=blob:none --no-checkout --depth 1 \
    https://gitcode.com/Andy88/Harmony-LibreOffice.git /tmp/hl
git -C /tmp/hl show HEAD:patches/core/0038-bridges-flushcode-ohos-inline-ic-dcache.patch | sha256sum
```

## 2. 逐文件核验（本地副本与上游 blob 字节一致）

4 个补丁**逐字节相同**（`cmp` 无差异），即本目录副本就是上游 `patches/core/` 原文，未作改写：

| 本地文件 | SHA-256（本地 = 上游 blob） | 上游路径 |
|---|---|---|
| `0036-bridges-vtablefactory-ohos-tmpdir.patch` | `80ef281bb8360daff0524367ea12815b804e2517b1e4a2182617cfe1de4f99d2` | `patches/core/0036-…` |
| `0037-bridges-vtablefactory-ohos-rw-fallback.patch` | `eecf5081f62428bcda193881969c8ee6b0a7453e0d7d5e50e3a5ff8dc8a10153` | `patches/core/0037-…` |
| `0038-bridges-flushcode-ohos-inline-ic-dcache.patch` | `32511150886b43fbd074d6431cd046f056dbfbf4058725f29cb81feffd780e29` | `patches/core/0038-…` |
| `0044-bridges-aarch64-static-vtable-snippets.patch` | `1c034555ea64bd3b8fba2f6beda8ccafe194fb618f75ec64b5bed20bf945e0f3` | `patches/core/0044-…` |

上游 git blob id（供独立复核）：0036 `578d18c858c077e6a5d9d62d3b0601830d5a867`、0037
`9991bd3a808be1430d0a218056e51661898a4edc`、0038 `19b54aa2d2c16e38ffe6457b6b6511700b48829e`、
0044 `7835e9ff2ae48f3d97a4619f800072452a42f474`。

## 3. 许可判定：MPL-2.0（附证据与边界）

判据链（**看原文，不猜**）：

1. 上游仓库 README「许可证」节原文：
   > LibreOffice：上游采用 MPL-2.0 许可证，见 <https://www.libreoffice.org>（源码本体按上游渠道获取）
   > 语言包素材：随上游 LibreOffice 语言包许可发布

   文末另有：`各组件著作权归其上游项目所有，本仓库遵循相应许可证条款发布。`
2. 这 4 个补丁全部是**对 LibreOffice 源文件的 diff**（`bridges/source/cpp_uno/…`、`desktop/source/app/…`、
   `bridges/Library_cpp_uno.mk` 等），LibreOffice 源码按 MPL-2.0 授权；MPL-2.0 §3.1 要求对其修改
   （Modification）以本许可证发布。**⇒ 补丁内容按 MPL-2.0 处理**，与本仓库 `LICENSE`（MPL-2.0）相容；
   分发时以源码形态（即这些 patch 本身）提供 Source Code Form，满足 §3.2。
3. **必须明说的边界（不夸大）**：上游仓库**没有**独立的 `LICENSE`/`COPYING` 文件（`git ls-tree -r HEAD`
   实测无许可文件名），GitCode 页面的仓库 license 字段为**空**（解析 `__NUXT_DATA__` 得
   `{"key":"","name":null,"file_path":null}`）。也就是说：上游**自有胶水层**（`build_core.sh`、`core/`、
   `thunks/`、`toolchain/` 等）**未单独声明许可**。本仓库**只分发上述 4 个补丁文件本身**，不复制其胶水层代码，
   因此不依赖上游对胶水层的授权；对补丁的许可依据是「LibreOffice MPL-2.0 + MPL §3.1」这一条，而非上游的
   仓库级声明。
4. **不主张**：不声称上游全仓库均 MPL-2.0，不声称对 AirWord 名称/商标有任何权利。

## 4. 本地自产文件（非上游文件）

| 文件 | SHA-256 | 说明 |
|---|---|---|
| `vtablesnippets.s` | `f9ad329c2d26ee0fce8afef77d96c1b022ab323bbb52f36ef8e7a5eda2868839` | 由本项目依据 0044 的片段表设计生成（`.rept`+`.set` 紧凑写法）；上游树内无同名独立文件，故**不是**上游原文 |
| `gen_vtablesnippets.py` | `7529d56f8587d4a76e572e98e8ccdaf333fb6e9abb976f195b05f28f55974d99` | 同上，本项目的显式展开生成器（上游 0044 patch 尾部只带被截断的生成器片段） |

二者表达形式源自 MPL-2.0 的 0044 设计，按 **MPL-2.0** 处理。

## 5. 主线的 `patches/0038-flushcode-no-dlsym-null.patch`（同源技术，改写自社区 0038）

主线 0038 **改写自**上面的社区原版 0038 的内联 `dc`/`ic` 序列（MPL-2.0）。经逐 token 比对（内联块归一化后）：210 个 token 与原版逐个相同（13 行 asm 全部相同，仅 `for(` 大括号换行不同），本项目真正新增的只有外层 `dlsym` 判空主路与注释重写。

- 相同点：都用「读 `CTR_EL0` 取行宽 → `dc cvau` + `ic ivau` + `dsb/isb`」内联序列替代 `__clear_cache`。
- 不同点：社区原版在 `#if defined(__OHOS__)` 下**整段替换**上游分支；主线版保留 `dlsym` 主路 + 判空，
  仅在 `clear_cache == nullptr` 时回退内联序列（针对静态 musl 无动态符号表的场景），回退块与社区版相同，注释重写。
- 判定：**改写自上述社区内联序列**（内联块逐 token 相同），外层 `dlsym` 判空主路为本项目新增，注释已重写；技术上源自该项目 ⇒ 归属按 MPL-2.0 记入
  `release/NOTICE` 与 `THIRD-PARTY-NOTICES.md`，不额外主张独立版权。
- 主线 0038 文件 SHA-256：`9abc48229837426a3d3469fe1f4cd70ecca3a3b517085252224ef51a32f60fa5`。

## 6. 与本仓库版本的差异（为什么仍是「参考、勿直接 apply」）

上游针对 LO **27.2.0.0.alpha0+** 行文；本仓库主线针对 **26.8** 系列（见 `release/NOTICE`）。行号/上下文
不一致，直接 apply 会冲突；本目录只作机制与实现参考。目录内文件保持上游原文，**未加注释、未改写**，
来源信息全部集中在本文件，避免污染上游字节。
