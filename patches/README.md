# libreoffice-ohos / UNO 桥补丁集（26.8.0.3 @ bce0998a 适配版）

生成时间 2026-11-27。目标：zig 0.15.2 clang 20.1.2 + libc++20 + musl，`-target aarch64-linux-musl`，静态链接。
所有结论的验证环境：HPC sylogin 上的 `~/libreoffice-ohos/dsh-libreoffice-kit/.build/core-v1`
（git HEAD `bce0998af`，即 26.8.0.3）。

## 0. 一句话结论

**必打 3 个**：`0038`（flushCode 的 dlsym=NULL 秒崩）、`0016`（musl 无 `_NL_PAPER_*`，编译期就炸）、
`0046`（禁用 `USE_DOUBLE_MMAP`，否则 `createBlock` 走文件背书 PROT_EXEC=EACCES 必失败）。
三个都已对**真实源码树**做过 `git apply --check`，通过（rc=0）。
社区 `0044` 静态跳板表降级为**暂缓**（见 §4）——我们的执行上下文允许 anon RWX / mprotect(EXEC)。

## 1. 必打补丁

| 文件 | 作用 | 改哪些文件 | 验证状态 |
|---|---|---|---|
| `0038-flushcode-no-dlsym-null.patch` | `flushCode()` 不再裸调 dlsym 结果：判空，NULL 时退内联 `dc cvau/ic ivau` | `bridges/source/cpp_uno/gcc3_linux_aarch64/cpp2uno.cxx`（+33/−1，hunk 起 584） | 真树 `git apply --check` rc=0；补丁形状用 zig `-static -O2` 独立 TU 编译通过（rc=0） |
| `0016-musl-no-nl-paper.patch` | 关掉 glibc 专属 `_NL_PAPER_WIDTH/HEIGHT` 分支（musl 的 langinfo.h 没有这个宏） | `i18nutil/source/utility/paper.cxx`（+2/−1，hunk 起 310） | 真树 `git apply --check` rc=0；zig 实测 `_NL_PAPER_WIDTH` = **use of undeclared identifier**（编译期错误，不是运行期） |
| `0046-disable-use-double-mmap.patch` | 关掉 `USE_DOUBLE_MMAP`，让 `createBlock` 走 arena 单映射（匿名 RW→mprotect RWX，实测可用），不再依赖文件背书 PROT_EXEC | `bridges/inc/vtablefactory.hxx`（+23/−0，hunk 起 32） | 真树 `git apply --check` rc=0；**编译验证未做**（需编 gcc3_uno ~10 TU）。调用链与全部引用点见 `no-double-mmap-analysis.md` |

应用（在 `core-v1` 根，顺序无所谓，互不重叠）：

```bash
cd ~/libreoffice-ohos/dsh-libreoffice-kit/.build/core-v1
git apply --check /path/patches/0038-flushcode-no-dlsym-null.patch
git apply /path/patches/0038-flushcode-no-dlsym-null.patch
git apply /path/patches/0016-musl-no-nl-paper.patch
git apply --check /path/patches/0046-disable-use-double-mmap.patch
git apply /path/patches/0046-disable-use-double-mmap.patch
```

> 0046 是**头文件改动**，会改变 `VtableFactory::Block` 的布局 ⇒ 它必须整树一致。
> 因此**不要**用"只给某个库加 `-DLO_DISABLE_DOUBLE_MMAP`"的方式实现（ODR 风险）；
> 本补丁把默认值直接写进头文件，零 flag、零 reconfigure。要恢复上游行为：
> 整树加 `-DLO_ENABLE_DOUBLE_MMAP`（见 `no-double-mmap-analysis.md` §4）。

> 注意：不要用 `patch -p1 --forward`（幂等但会把已打过的块跳过而**不报错**），
> 用 `git apply --check` 做门禁。应用后源文件 mtime 变了，`make` 会重编这两个 TU。

## 2. 0038 为什么是必死项（根因链）

`cpp2uno.cxx:584-590`（26.8 原文）：

```c
#if !defined ANDROID && !defined MACOSX
    static void (*clear_cache)(...) = (clear_cache_t)dlsym(RTLD_DEFAULT, "__clear_cache");
    (*clear_cache)(begin, end);        // ← 无判空
```

静态 musl 链接**没有动态符号表**，`dlsym(RTLD_DEFAULT, ...)` 对任何名字都返回 NULL（实测：连
`dlsym("printf")` 都 NULL；`-Wl,--export-dynamic` 无救；`dlopen(NULL)` 也是 NULL）。
首次 UNO proxy vtable flush（`createBlock → flushCode`）即 `blr x?` 到 0 → SIGSEGV。
症状是「首帧正常几秒后崩、栈里有 flushCode」，**极易误判成 W^X/exec 内存问题**。

补丁保留 dlsym（glibc/动态环境语义不变），只加判空 + 内联缓存维护：

```c
if (clear_cache != nullptr) { (*clear_cache)(begin, end); return; }
// CTR_EL0 取行宽 → dsb ish → dc cvau(PoU) → dsb ish → ic ivau → dsb ish; isb
```

零外部符号依赖；`__builtin___clear_cache` 也可以（zig 的 compiler_rt 提供 `__clear_cache`，
静态产物里 `nm` 见 `t __clear_cache`），但内置函数在 clang 里**禁止取地址/判空**
（`error: builtin functions must be directly called`），做不了双路兼容，故未采用。

## 3. 0025/0026/0031/0032/0015/0017（社区 musl 缺口批）判断

见 `musl-gap-triage.md`。要点：`0015` 与 `0017` **不需要**（有实测证据）；
`0016` 必打；`0025` 预计需要；`0031/0032/0026` 不确定，等链接/configure 首个报错再打。

## 4. 0044（静态 vtable 跳板表）= 暂缓，仅 HAP 上下文需要

`reference/airword/0044-*.patch` + `reference/airword/vtablesnippets.s` + `gen_vtablesnippets.py` 保留。

**来源与许可已核（2026-11-28）**：4 个补丁与上游 gitcode `Andy88/Harmony-LibreOffice` commit
`3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c` 的 `patches/core/` 同名文件**逐字节一致**，按 **MPL-2.0**
处理（补丁修改的是 MPL-2.0 覆盖的 LibreOffice 源文件，上游 README 亦声明 LibreOffice 为 MPL-2.0）；
`vtablesnippets.s`/`gen_vtablesnippets.py` 由本项目依 0044 设计生成（非上游文件）。逐文件哈希与证据链见
[`reference/airword/PROVENANCE.md`](reference/airword/PROVENANCE.md)。

- 社区结论「鸿蒙全禁进程内 exec」成立于**appspawn app 沙箱**；我们的上下文
  （uid=20020100 / SELinux `u:r:hishell_hap:s0`）实测：匿名 RWX mmap **PASS**、
  RW+mprotect(EXEC) **PASS**，只有文件背书 PROT_EXEC 与 memfd+PROT_EXEC 报 EACCES。
  ⇒ LO 的 JIT 主路（`allocExec` = anon RW + mprotect RWX → `rtl_arena` → 运行期生成跳板）可用，
  静态表非必需。
- 因此**也不打** 0036/0037（arena 直接成功，`mkstemp`/文件双映射兜底与 `/tmp` 问题不触达）。
- `vtablesnippets.s` 的生成方式已验证：`.rept` + `.set` 紧凑写法被 zig 内置汇编器接受，
  汇编出的 `__vtableSnippetBase` 符号大小 **0x60000 = 393216 B = 512×64×12**（精确匹配）。
  显式展开版见 `gen_vtablesnippets.py`（两者可 objdump 交叉验证）。

## 5. 关键纠正（写进任何后续文档前先看）

1. **`USE_DOUBLE_MMAP` 在 Linux 上是定义的**（`bridges/inc/vtablefactory.hxx:22-26`
   对 `LINUX/OPENBSD/FREEBSD/NETBSD/DRAGONFLY/ANDROID/HAIKU` 定义）。所以 26.8 的
   `createBlock()` 编译的是「arena 优先、失败退 mkstemp 文件双映射」那版，
   `bridges/source/cpp_uno/shared/vtablefactory.cxx:246-395`。它**不是**被 `#ifdef` 编掉的分支。
   只有 mkstemp 兜底（`:276-350`）才依赖 `/tmp` 与文件背书 PROT_EXEC —— 那条是死路，但当前不触达。
2. **我们的构建不定义 `__OHOS__`**，社区补丁里的 `#ifdef __OHOS__` 全部失效。本目录两个补丁
   因此不用 `__OHOS__`：0038 无条件生效（文件本身只在 aarch64 Linux 编译），
   0016 用 `!defined(__OHOS__) && !defined(__GLIBC__)` 识别 musl。将来若加 `-D__OHOS__` 也仍然正确。
3. `bridges/source/cpp_uno/gcc3_linux_aarch64/abi.cxx:78` 的 `dlopen(nullptr, RTLD_LAZY)` 在静态
   链接下返回 NULL，`dlsym(app_, "_ZTIN...")` 也 NULL → 走**合成 RTTI** 兜底
   （`abi.cxx:104-136`，`new __cxxabiv1::__class_type_info(name)`）。不崩，但异常类型的
   `dynamic_cast` 会退化为字符串比较。记录为已知语义差异，不是阻塞项。

## 6. 已知平台限制

- `clone3` 在本机内核是 **SIGSYS(31) 杀整个进程**，不是 ENOSYS。任何用 clone3 的库
  （glibc 2.34+ 的 pthread_create、部分 sandbox）必须避免或提供 clone 回退。
  静态 musl 自身走 clone，不走 clone3，故主线程/线程池无此问题；但**不要**往构建里塞
  任何 glibc 二进制或依赖 clone3 的第三方 prebuilt。
- 产物必须 `.codesign` 自签（未签名 exec = 126）。

## 7. 文件清单

```
patches/
├── README.md                      ← 本文件
├── 0038-flushcode-no-dlsym-null.patch    必打
├── 0016-musl-no-nl-paper.patch           必打
├── 0046-disable-use-double-mmap.patch    必打
├── no-double-mmap-analysis.md            0046 的调用链与内存保护位证据
├── audit-static-dlsym.md                 静态链接 dlsym/符号缺口全树审计
├── musl-gap-triage.md                    社区 7 条 musl 补丁逐条判断
├── recompile-scope.md                    增量重编范围与耗时
└── reference/airword/                    暂缓/参考（未适配 26.8 行号，勿直接 apply 到主线）
    ├── 0044-bridges-aarch64-static-vtable-snippets.patch  （原始 27.2 版，含被截断的生成器）
    ├── 0038-bridges-flushcode-ohos-inline-ic-dcache.patch （社区原版，被本目录 0038 取代）
    ├── 0037/0036-*.patch                                 （arena/mkstemp 兜底，随 0044 一起暂缓）
    ├── vtablesnippets.s                                  （已验证的紧凑版静态表）
    ├── gen_vtablesnippets.py                             （显式展开生成器）
    └── PROVENANCE.md                                     （上游 commit / 许可 / 逐文件哈希证据）
```

## 2026-11-27 追加（step2-ohos）
- `0046-disable-use-double-mmap.patch` 追加了一段 hunk：**host toolset（build platform）也在补丁影响范围内**。
  `bridges/source/cpp_uno/gcc3_linux_x86-64/cpp2uno.cxx` 的 `addLocalFunctions` 定义把
  `sal_PtrDiff writetoexecdiff` 写成无条件参数；宏关掉后与头文件声明不匹配，`make cross-toolset` 会报
  "no declaration matches"。修法 = 套上同款 `#ifdef USE_DOUBLE_MMAP` 守卫（与 aarch64 版本一致）。
  **这是必须项，不是 workaround**：从干净树重编必须带这段，否则 host 工具链编译失败。

## 2026-11-27 task-7 追加：可重放配方包
完整的「从干净树重放」材料已归档在：
- 本机 `~/Documents/libreoffice-ohos/build-recipe/`
- HPC `sylogin:~/libreoffice-ohos/build-recipe/`
内容包括 `patches/0001`（core 本地改动）+ `patches/0002`（kit recipe 改动）+ 已交付 0016/0038/0046 +
`wrappers/`（zig-cc/zig-cxx/strip）+ `configure/`（configure/make 原文）+ `prereqs/` + `packages-skeleton/` + MANIFEST。
**注意**：补丁只做过 `git apply --check`/`patch --dry-run` 验证（干净 worktree + 63 个 recipe patch 之上），
**尚未执行干净树全量重编**；已知缺口见该目录 README「Known gaps」。
