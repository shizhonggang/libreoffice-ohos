# 社区 musl 缺口补丁逐条判断（0015/0016/0017/0025/0026/0031/0032）

前提：我们是 **zig musl 静态 + bundled 依赖**（recipe `engine/native/configure.mjs:39-40,61`：
`--disable-gui --without-system-cairo --without-system-fontconfig --without-system-freetype
--without-system-harfbuzz --without-system-graphite --without-system-zlib`）。社区是
**NDK musl 动态链接 + brew clang 编译**，所以很多补丁是为「动态 + macOS 宿主」服务的。

| 补丁 | 改什么 | 我们（zig musl 静态 + bundled）需要吗 | 证据 |
|---|---|---|---|
| `0015` no-libintl-bindtextdomain | `unotools/source/i18n/resmgr.cxx:147` 的 `bindtextdomain()` 置于 `!__OHOS__` | **不需要** | zig musl **提供** `libintl.h` 与 `bindtextdomain` 空实现 stub：静态链接测试 rc=0，`nm` 见 `T bindtextdomain`（2026-11-27 实测）。社区是怕 glibc 兼容符号缺失，我们这边不缺 |
| `0016` no-NL_PAPER | `i18nutil/source/utility/paper.cxx:310` 关掉 `_NL_PAPER_WIDTH/HEIGHT` | **仍需要（必打）** | zig musl 实测 `error: use of undeclared identifier '_NL_PAPER_WIDTH'` → 编译期错误，与 bundled 无关。已适配成 26.8 补丁：`0016-musl-no-nl-paper.patch`（守卫用 `!defined(__OHOS__) && !defined(__GLIBC__)` 识别 musl，不依赖 `-D__OHOS__`） |
| `0017` cairo no-xlib | 非 headless 分支也强制 `-Dxlib=disabled -Dxcb=disabled` | **不需要** | 我们的 recipe 在 linux 上就传 `--disable-gui`（`configure.mjs:39`）⇒ `DISABLE_GUI=TRUE` ⇒ 上游那一行本来就取 `-Dxlib=disabled -Dxcb=disabled` 分支。补丁只是把「另一个分支」也关掉 |
| `0025` argon2 KERNEL_NAME | 交叉时给 argon2 Makefile 传 `KERNEL_NAME=Linux MACHINE_NAME=$(RTL_ARCH)`，避免它跑宿主 `uname` | **预计需要**（低风险） | 我们确实在交叉（x86_64 → aarch64），且 `external/argon2` 在树内、由 `RepositoryExternal.mk:1678` 接线，会被构建。未见实测证据（构建尚未跑到 argon2）——**标「预计」** |
| `0026` fontconfig `ac_cv_va_copy` | 交叉时强制 `ac_cv_va_copy=C99` | **不确定** | 26.8 的 `external/fontconfig/ExternalProject_fontconfig.mk:40-52` 只在 ANDROID/EMSCRIPTEN 传 `ac_cv_va_copy=no`。若 fontconfig 的 va_copy 检查是编译型测试，交叉能过；若是运行型，就会退化成 no 但仍能过。**建议先不打，configure 报错再说** |
| `0031` vcl 显式链 zlib | `vcl/Library_vcl.mk` / `vclplug_qt5` 的 use_externals 加 `zlib` | **不确定（预计链接期）** | 26.8 的 `vcl/Library_vcl.mk` 里 **没有** `zlib`（grep 0 命中）。我们是 bundled zlib（`--without-system-zlib`）+ 静态，libpng/freetype 的 zlib 符号需要有人显式 `-lzlib`。这是**链接期 undefined symbol**，出现再补最省事；qt5 那个 hunk 我们不需要（无 GUI） |
| `0032` freetype `--without-zlib` | `external/freetype/ExternalProject_freetype.mk:22` 把 `--with-zlib` 改 `--without-zlib` | **不确定（与 0031 成对）** | 26.8 原文件确实写 `--with-zlib`（`:22`）。zig musl sysroot 里没有 zlib 头，freetype 的 configure 大概率自动降级为 disabled（配 `--without-system-zlib` 时 LO 的 workdir 里有自编 zlib，但 mk 没给 include 路径）⇒ 可能「碰巧能用」。风险：它可能误捡宿主 zlib → ABI 混用。**建议随 0031 一起观察，链接期定** |

## 结论（本轮纳入）

- **纳入**：`0016`（已产出 26.8 适配补丁，`git apply --check` 通过）
- **不需要**：`0015`、`0017`（均有实测/配置证据）
- **待触发**：`0025`、`0026`、`0031`、`0032` —— 等真实构建报错（configure 或 link）再打，避免无谓改动
- 判据总结：**「musl 缺符号」不等于「我们要打补丁」**——zig 的 musl 带 gettext stub、带 iconv；
  真正会炸的是 **glibc 专属宏**（编译期）和 **compiler_rt 符号**（运行期 dlsym），这两类才是必打。
