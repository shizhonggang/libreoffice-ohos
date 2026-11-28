# MODIFICATIONS — MPL-2.0 修改说明与源码获取

本文件是 MPL-2.0 合规材料的一部分，回答三个问题：

1. 我们**改了 LibreOffice 的哪些文件**、各自改了什么、为什么改（§1）；
2. 哪些社区补丁我们**评估过但没打**（§2，让审阅者知道「没改」也是决定）；
3. 任何人**如何拿到源码并重建**出同一份二进制（§3，MPL §3.2 要求的 Source Code Form 获取方式）。

修订纪律：**每次发布前必须重跑一次核对**。构建已完成 step2/step3（真机 6/6 通过）；如果最终构建又追加了补丁，本文件必须同步更新后才能发布——否则二进制与修改说明不一致，属于合规缺陷。**v2（2026-11-28）已回填 0047/0049/0050。**

---

## 0. 事实基线

| 项 | 值 |
|---|---|
| 上游 | LibreOffice/core，版本 26.8.0.3 |
| 上游 commit | `bce0998afefdbc355585ca324285661a2170ba77`（简写 `bce0998af`） |
| 上游许可证 | MPL-2.0 |
| 构建宿主 | SJTU HPC sylogin（x86_64 交叉编译） |
| 构建目标 | `aarch64-linux-musl`（实际运行平台：HarmonyOS PC / HongMeng 1.13.0）。链接形态**已定**：**静态**（无 NEEDED/INTERP）为交付形态；动态版（sha256 `6278fd44…`）仅作历史候选，不再分发 |
| 产物入口 | **`engine/native/worker.cxx`**（DeepSeek 的 LOK worker），不是上游 `soffice` 的 headless 入口；构建树 `soffice.bin.objectlist` 的唯一直接对象是 `dsh_native_worker.o` |
| 工具链 | zig 0.15.2 内建 clang 20.1.2 + libc++20 + musl |
| 源码树（HPC 侧） | `~/libreoffice-ohos/dsh-libreoffice-kit/.build/core-v1`（git HEAD = 上述 commit） |
| 构建目录（HPC 侧） | `.build/native-ohos-v6-zig`（`config_host.mk`：`DISABLE_DYNLOADING=TRUE`、`OS=LINUX`、`HOST_PLATFORM=aarch64-unknown-linux-musl`、`MERGELIBS=`） |
| 补丁目录（本仓库） | `~/Documents/libreoffice-ohos/patches/` |
| 构建配方（草案） | `~/Documents/libreoffice-ohos/build-recipe/`（完整补丁集 + wrapper；已在独立干净 worktree 上 `git apply` 通过；**未做 clean configure/全量重编，工具下载 sha256 未固化** ⇒ 尚不可宣称可复现） |
| 补丁数量 | 本项目补丁 **6 个**（0016、0038、0046、0047、0049、0050）；另有 kit 配方补丁 0001–0068 共 **63 文件 / 229 hunk**（两套编号有部分重叠，合计 **71 项**） |
| 当前真机状态 | worker 可启动；**DOCX→PDF 6/6 真机通过**（2026-11-28 14:54，机制版），交付版 7/7 复测通过（`acceptance/device-delivery-20261128/`）；lpsolve 合规轮产物（`6678b389…`）真机冒烟中 |

**除下表 3 个源文件外，我们未修改 LibreOffice 上游源码。** 构建行为差异来自 configure 参数与工具链选择，不构成源码修改（§2.3）。

---

## 1. 已应用的修改（Covered Software 的修改部分）

### 1.1 补丁 0038 — `flushCode()` 不再裸调 dlsym 结果

| 项 | 内容 |
|---|---|
| 补丁文件 | `patches/0038-flushcode-no-dlsym-null.patch` |
| 上游文件 | `bridges/source/cpp_uno/gcc3_linux_aarch64/cpp2uno.cxx` |
| 位置 | 函数 `bridges::cpp_uno::shared::VtableFactory::flushCode(unsigned char const * begin, unsigned char const * end)`，hunk 起 `@@ -584`（26.8 原文 584–590 行附近） |
| 规模 | +33 / −1 |
| 性质 | **必打**（不打则 100% 崩） |

**改了什么**

原代码：

```c
static void (*clear_cache)(...) = (clear_cache_t)dlsym(RTLD_DEFAULT, "__clear_cache");
(*clear_cache)(begin, end);            // 无判空
```

改为：保留 `dlsym` 查询（glibc/动态链接环境下语义不变），加**判空 + 提前返回**；当 `clear_cache == nullptr` 时退化为内联 AArch64 缓存维护序列：

```text
读 CTR_EL0 取 D/I cache line 宽度
  → dsb ish
  → 对 [begin,end) 每条 D line：dc cvau（clean to PoU）
  → dsb ish
  → 对 [begin,end) 每条 I line：ic ivau（invalidate to PoU）
  → dsb ish; isb
```

零外部符号依赖（不调用 `__clear_cache`、也不依赖 compiler_rt 的成员被链接进来）。

**为什么**

静态 musl 链接**没有动态符号表**：`dlsym(RTLD_DEFAULT, <任意名字>)` 实测全部返回 `NULL`（连 `dlsym("printf")` 都是 NULL；`-Wl,--export-dynamic` 无救；`dlopen(NULL)` 也是 NULL）。上游对该返回值**不判空**，于是首次 UNO proxy vtable flush（调用链 `createBlock() → arena code → flushCode`）就 `blr x?` 到 0 → SIGSEGV。

**危险点**：症状是「首帧正常渲染几秒后崩，栈里指向 flushCode」，**极像 W^X / exec 内存失败**。没有这个补丁时，实测/复盘很容易把问题误判成内核限制，浪费一天。这也是为什么本补丁必须存在于产物中，并写进 README 的「已知限制」。

**为什么不改用 `__builtin___clear_cache`**：clang 下内置函数禁止取地址/判空（`error: builtin functions must be directly called`），做不了「有 dlsym 走 dlsym、没有走内联」的双路兼容；而且它在部分工具链下同样只生成对 `__clear_cache` 的外部调用。

**验证状态**

- 对真实源码树 `git apply --check` 通过（rc=0）；
- 补丁形状用 zig `-static -O2` 作为独立 TU 编译通过（rc=0）；
- **运行时端到端验证未做**（产物尚未构建完成，step3 才能验）。

**影响范围**：该文件只参与 `gcc3_linux_aarch64` 桥的编译；在 glibc/动态链接环境下 `dlsym` 非空，走原路径，行为不变。

---

### 1.2 补丁 0016 — musl 没有 `_NL_PAPER_WIDTH/HEIGHT`

| 项 | 内容 |
|---|---|
| 补丁文件 | `patches/0016-musl-no-nl-paper.patch` |
| 上游文件 | `i18nutil/source/utility/paper.cxx` |
| 位置 | 函数 `PaperInfo PaperInfo::getSystemDefaultPaper()`，hunk 起 `@@ -307`（26.8 原文约 310 行） |
| 规模 | +2 / −1 |
| 性质 | **必打**（编译期错误） |

**改了什么**

把原本的守卫

```c
#if defined(LC_PAPER) && defined(_GNU_SOURCE) && !defined(ANDROID)
```

扩展为

```c
#if defined(LC_PAPER) && defined(_GNU_SOURCE) && !defined(ANDROID) \
    && !defined(__OHOS__) && !defined(__GLIBC__)
```

即：当目标是 musl（非 glibc）时，关掉读取 `_NL_PAPER_WIDTH` / `_NL_PAPER_HEIGHT` 的 glibc 专属分支。

**为什么**

`_NL_PAPER_*` 是 glibc 的 `langinfo.h` 扩展；zig 提供的 musl 头文件里没有这两个宏。实测编译错误是 **`use of undeclared identifier '_NL_PAPER_WIDTH'`**——**编译期**失败，与运行时/链接无关，因此不存在「碰巧能过」的可能，必须改。

**为什么用 `!defined(__GLIBC__)` 而不是只写 `__OHOS__`**：我们的构建**故意不定义** `__OHOS__`（没有 ohos sysroot，目标是 `aarch64-linux-musl`）；用 `__GLIBC__` 取反识别 musl 更准确；保留 `!defined(__OHOS__)` 是为了将来若加 `-D__OHOS__` 仍然正确。

**验证状态**：真实树 `git apply --check` rc=0；编译器错误已用 zig 复现。运行期无影响（该分支只决定「如何取系统默认纸张」，headless 转换不依赖）。

---

### 1.3 补丁 0046 — 默认关闭 `USE_DOUBLE_MMAP`

| 项 | 内容 |
|---|---|
| 补丁文件 | `patches/0046-disable-use-double-mmap.patch` |
| 上游文件 | `bridges/inc/vtablefactory.hxx` |
| 位置 | `@@ -32`（26.8 原文 32–36 行的 `#if defined(LINUX) || ...` 平台分支内） |
| 规模 | +23 / −0 |
| 性质 | **必打**（不打开辟路径走不通） |
| 特殊风险 | 这是**头文件**改动，改变 `VtableFactory::Block` 的布局 ⇒ 必须整树一致 |

**改了什么**

上游在 Linux/BSD/Android/HAIKU 上无条件 `#define USE_DOUBLE_MMAP`。补丁改为三段：

```c
#if defined(LO_ENABLE_DOUBLE_MMAP)          // 显式恢复上游行为（逃生门）
#define USE_DOUBLE_MMAP
#elif !defined(__linux__) || defined(ANDROID)  // 非 Linux 与 Android 保持上游
#define USE_DOUBLE_MMAP
#endif
```

即：**Linux 上默认关闭**，只有整树加 `-DLO_ENABLE_DOUBLE_MMAP` 才恢复。

**为什么**

26.8 的 `VtableFactory::createBlock()`（`bridges/source/cpp_uno/shared/vtablefactory.cxx`）逻辑是「arena 优先、失败退 mkstemp 文件双映射」。双映射那条路要开第二个**文件背书 `PROT_EXEC`** 映射——本机内核实测**拒绝**（`EACCES 13`，`memfd+PROT_EXEC` 同样拒绝）。开着 `USE_DOUBLE_MMAP` 时，兜底路径每次都拿到 `block.exec == nullptr`，`createBlock()` 返回 false ⇒ 没有 UNO vtable ⇒ 桥直接死。

关掉后 `createBlock()` 退化为 **arena-only**：chunk 来自 `allocExec()`（匿名 RW `mmap` + `mprotect(RWX)`，`vtablefactory.cxx:62-113`，绑定点 `:202-205`）——这正是本机实测可用的路径（匿名 mmap RWX = PASS，RW→mprotect(EXEC) = PASS）。

**副产物**：因为匿名 RWX 可用，LO 的 JIT/跳板主路可跑，所以社区那套「静态 vtable 跳板表」补丁（0044/0036/0037）**不需要**打。这属于「本来要做的修改没做」，见 §2.2。

**为什么不按 `__OHOS__` 分流**：构建不定义 `__OHOS__`（见 0 节），按它分流会直接失效。

**为什么不能用「只给某个库加 `-DLO_DISABLE_DOUBLE_MMAP`」实现**：`USE_DOUBLE_MMAP` 影响头文件里的结构体布局，逐个库给宏会造成 ODR 不一致（不同 TU 看到不同的 `Block` 布局）。必须整树一致，所以补丁把默认值写进头文件，零 flag、零 reconfigure。

**验证状态**

- 真实树 `git apply --check` rc=0；
- **编译验证未做**（需要重编 `gcc3_uno` 整库约 10 个 TU；等 step2/step3 构建时随全量走）；
- 运行时验证未做（同 0038）。

---

### 1.4 补丁 0047 — LOK unipoll 路径补建 `SfxApplication`

| 项 | 内容 |
|---|---|
| 补丁文件 | `patches-delivered/0047-lok-linux-create-sfxapp.patch`（HPC 构建树；本地 `patches/` 尚未同步该文件，重建以 HPC `patches-delivered/` 为准） |
| 上游文件 | `sfx2/source/appl/appmain.cxx`（`SfxApplication::GetOrCreate()` 调用点，约 29 行） |
| 性质 | **必打**（不打则加载文档时空指针崩） |
| 相关本地脚本 | `crash-instrument/build-sfxfix.sh`（SFX-fix 增量重链） |

**改了什么 / 为什么**

LOK 在 **Linux unipoll** 路径下没有创建 `SfxApplication` 实例；随后 `SfxGetpApp()` 返回 NULL，首次加载文档即 SIGSEGV（`appmain.cxx:29`）。补丁在 unipoll 分支补一次 `SfxApplication::GetOrCreate()`，使 `SfxApplication` 非 NULL。

**验证状态**：qemu-user 可 1:1 复现（非鸿蒙特有）；打补丁后不再在 `SfxGetpApp()` 崩溃；交付版已逆向剥离核验「0047 + 配方补丁 = 上游逐字节一致」。

---

### 1.5 补丁 0049 — 静态链接 RTTI 查表（本项目最核心改动）

| 项 | 内容 |
|---|---|
| 补丁文件 | `build-recipe/patches/0049-rtti-lookup-table.patch`（10 文件段）；实现 diff 镜像 `rtti-impl/0049-impl.diff` |
| 涉及层 | `wasmbridgegen`（构建期生成器）+ UNO 桥 `getRtti`（aarch64）+ 四道注册门（`pre_BuildTools` / `RepositoryModule_build` / `Module_static` / `Repository.mk`） |
| 规模 | 新增生成器第 4 输出 `rtti-table.cxx`（247 个 UNO 异常类型）+ 桥层查表接线 |
| 性质 | **必打**（不打则所有文档加载失败） |

**故障链（gdb 单步实证）**

1. 全静态 ELF 无 `.dynsym` ⇒ `dlsym` 对所有符号返 NULL；
2. UNO 桥 `getRtti` 因此在**堆上合成** typeinfo（`typeid` 对象运行期拼出来）；
3. libc++abi 的捕获遍历 `has_unambiguous_public_base` 逐层只比较 **name 指针**（`is_equal(..., use_strcmp=false)` 硬编码）；
4. 合成 typeinfo 的名称指针必然 ≠ `catch` 侧静态 RTTI 的指针 ⇒ 派生 UNO 异常的**基类 catch 全失配**，异常逃到 worker 顶层 `catch(...)` ⇒ 文档加载失败、convert 无输出。

**修法（方案 C：让查询永不失败）**

照搬上游官方 **WASM 版 `wasmbridgegen`** 的机制：构建期枚举 `+udkapi +offapi` 全部 `SORT_EXCEPTION_TYPE`（实测 **247** 个），生成 `rtti-table.cxx`——`{裸 mangled 名 → &typeid(T)}` 查表 + `lookup` 函数，接线到 UNO 桥 `getRtti`（strdup/assert 之前）。运行时查表直接返回**真 typeinfo**，堆上合成路径成为死代码。附带收益：「取 `&typeid(T)`」这一动作本身强制链接器 emit 真 typeinfo。

**验证状态**：生成表 247 项 == exports 行数 == 247、`__ZTI` 泄漏=0；gdb `TARGET_CAUGHT`（四层派生 `InteractiveAugmentedIOException` 的 BASE_ROOT `level=4 equal=1`，修复前 `w0=0`）；真机 DOCX→PDF 6/6。证据：`rtti-impl/README.md`。**两个已踩坑**：①表 key 必须是**裸** mangled 名（`_ZTI` 前缀是 dlsym 时拼的）；②`16RuntimeException` 长度是 16 不是 12。

---

### 1.6 补丁 0050 — `--disable-lpsolve`（LGPL 许可收敛）

| 项 | 内容 |
|---|---|
| 补丁文件 | `rtti-impl/0050-disable-lpsolve-kit.patch`（**kit 配方补丁**，改 `engine/native/configure.mjs`；最终同步进 `build-recipe/patches/` 后以该路径为准） |
| 上游文件 | 无源码修改（configure 开关；autogen.input 同位插入） |
| 性质 | **许可合规必做**（66 个静态链入组件中唯一必须按 LGPL-2.1 履行义务的件 = lpsolve 5.5） |

**改了什么 / 为什么**

去掉 lpsolve 5.5（LGPL-2.1）以收敛分发义务，改用上游自己的 **MPL-clean 官方开关 `--disable-lpsolve`**；其余裁剪开关（含既有 `--disable-ext-nlpsolver`）保持不变。

**代价（发布说明必须明示）**：Calc 的 **Tools ▸ Solver** 中 **lpsolve 后端消失**；`DEPSSolverImpl` 的非线性 **swarm 求解器仍在**，其余求解路径不受影响。这是**有意功能裁剪**，不是缺陷。

**验证状态**：硬判据 `lp_solve version = 0/0`（双二进制）、`ENABLE_LPSOLVE=` 空、`BUILD_TYPE` 无 LPSOLVE；回归全绿（页数/字节数/render 瓦片/PDF 解压流与交付版一致，仅时间戳不同）。产物 `6678b389…`（2,431,430,616 B，未 strip），真机冒烟中。证据：`rtti-impl/README.md`「0050 lpsolve 合规轮」。

---

## 2. 评估过但**没有**打的修改（决策记录）

本节不是凑数：MPL 审阅者需要知道「改动集合就是这些」，而不是「可能还有藏着的」。判断依据来自本仓库 `patches/musl-gap-triage.md`、`patches/audit-static-dlsym.md`、`patches/no-double-mmap-analysis.md`。

### 2.1 社区 musl 缺口补丁：纳入 1 个，否掉 2 个

社区移植（NDK musl **动态**链接 + brew clang）有一批为「动态链接 + macOS 宿主」写的补丁。我们（zig musl **静态** + bundled 依赖）逐条判断：

| 社区补丁 | 我们是否需要 | 依据 |
|---|---|---|
| `0015` no-libintl-bindtextdomain | **不需要** | zig musl 提供 `libintl.h` 与 `bindtextdomain` stub；静态编译测试 rc=0，`nm` 见 `T bindtextdomain` |
| `0017` cairo no-xlib | **不需要** | 我们的 recipe 在 Linux 上就传 `--disable-gui` ⇒ `DISABLE_GUI=TRUE` ⇒ 上游本来就取关闭 xlib 的分支 |
| `0016` no-NL_PAPER | **需要 → 已适配为 26.8 补丁** | 见 §1.2 |

### 2.2 静态 vtable 跳板表（社区 0044 / 0036 / 0037）：**暂缓，不需要**

社区结论「鸿蒙全禁进程内 exec」成立于 **appspawn 应用沙箱**；我们的执行上下文（系统终端 hishell 派生，SELinux `u:r:hishell_hap:s0`，uid 20020100）实测：匿名 RWX `mmap` **PASS**、RW + `mprotect(EXEC)` **PASS**，只有文件背书 `PROT_EXEC` 与 `memfd+PROT_EXEC` 被拒。⇒ LO 的 arena/JIT 主路可用，静态表非必需；0044 只在「HAP 应用内」上下文才需要。

这些补丁保留在 `patches/reference/airword/` 作为参考，**未应用**。

来源与许可已核（2026-11-28）：4 个补丁与上游 gitcode `Andy88/Harmony-LibreOffice` commit
`3c4c0a9a2b79879704d6f7ba1b40c3b05ad6a93c` 的 `patches/core/` 同名文件逐字节一致，按 **MPL-2.0**
处理；逐文件哈希与证据见 `patches/reference/airword/PROVENANCE.md`。

### 2.3 构建配置差异（不算源码修改，但影响产物）

| 差异 | 值 | 来源 |
|---|---|---|
| GUI | `--disable-gui`（headless-only） | recipe `engine/native/configure.mjs:39-40,61` |
| 依赖库 | `--without-system-cairo --without-system-fontconfig --without-system-freetype --without-system-harfbuzz --without-system-graphite --without-system-zlib`（即全部 bundled、静态） | 同上 |
| 动态加载 | `DISABLE_DYNLOADING=TRUE` | `config_host.mk` |
| 合并库 | `MERGELIBS=`（关） | `config_host.mk` |
| 编译器目标 | `--target=aarch64-linux-musl`（autoconf `--host` 用 musl 名字只为让 config.sub 认识；真实目标由 CC/CXX 决定） | 构建脚本 |

**注意**：这些是**构建参数**，不是对源码的修改；但它们决定产物的能力边界（无 GUI、全静态、无插件加载），因此在此登记以便复现。

### 2.4 仍在观察、可能追加的补丁（发布前必须清零）

> 2026-11-28 更新：原计划中的 lpsolve 裁剪已落地为 **0050**（见 §1.6）；下表中的 musl/链接类补丁在完成构建中均未触发，保留作观察项。

以下补丁**尚未打**，因为还没有真实报错证据；若 step2 构建触发，**必须先更新本文件再发布**：

| 社区补丁 | 触发条件 | 当前判断 |
|---|---|---|
| `0025` argon2 `KERNEL_NAME` | 交叉编译时 argon2 跑宿主 `uname` | 预计需要，低风险 |
| `0026` fontconfig `ac_cv_va_copy` | configure 的 va_copy 检查为运行型 | 不确定，等报错 |
| `0031` vcl 显式链 zlib | 链接期 undefined symbol | 不确定，等链接 |
| `0032` freetype `--without-zlib` | 与 0031 成对 | 不确定，等链接 |

---

## 3. 源码获取与可复现重建（MPL-2.0 §3.2）

### 3.1 我们在哪里公开源码

| 内容 | 位置 |
|---|---|
| 我们的补丁（MPL-2.0） | `https://github.com/<owner>/libreoffice-ohos` → `patches/`（发布前填入真实 URL） |
| 修改说明（本文件） | 同上 → `release/MODIFICATIONS.md` |
| 构建配方（configure/工具链/打包脚本） | 同上 → `build-recipe/`（**草案**：完整补丁 + wrapper，干净 worktree apply 通过；clean 全量重编与工具 sha 固化未做） |
| 上游源码 | `https://github.com/LibreOffice/core` @ `bce0998afefdbc355585ca324285661a2170ba77` |

**合规判断（待用户/法务确认）**：MPL §3.2 要求分发二进制时「以合理方式提供 Source Code Form」。业界通行做法是「精确上游 commit + 全部修改补丁 + 可复现构建配方」，因为修改后的文件可由「上游文件 + 补丁」无损重建。我们采用该做法，并额外提供 §3.2 的构建入口。若审阅方要求交付**生成后的完整源码树**，可在发布流程里加一步 `make source-bundle`（体积约数 GB，是否随 Release 附带待定）。

### 3.2 重建步骤骨架

> 详细命令以 HPC 构建仓的实际脚本为准（`v7-build.sh` / configure receipt）；这里给出**入口与顺序**，保证任何人能沿着它走通。

1. **准备工具链**
   - zig 0.15.2（自带 clang 20.1.2 + libc++20 + musl）；不需要 NDK/ohos sysroot（静态链接使 libc 差异失效）。
   - autoconf/automake/gperf/bison/flex 等 LO 构建前置（官方 `configure` 会自检并告诉你缺什么）。

1.5. **取构建配方**：`build-recipe/`（草案：完整补丁集 + wrapper；已在独立干净 worktree 上 `git apply` 通过）+ `engine/native/`（worker.cxx、document-operations.hxx、configure receipt）。**注意配方尚未固化**：未在 clean tree 上跑过 configure + 全量重编，工具链下载的 sha256 也未固定 ⇒ 目前无法保证第三方按文档重建出同一 sha256，发布前必须补齐（见 `README.md` §14 第 9/10 条）。

2. **取上游源码**
   ```sh
   git clone https://github.com/LibreOffice/core.git libreoffice-core
   cd libreoffice-core
   git checkout bce0998afefdbc355585ca324285661a2170ba77
   git rev-parse HEAD   # 必须与上表一致
   ```

3. **应用我们的补丁**（顺序无关，互不重叠）
   ```sh
   for p in 0016-musl-no-nl-paper 0038-flushcode-no-dlsym-null 0046-disable-use-double-mmap; do
     git apply --check "/path/to/patches/$p.patch"   # 门禁：必须 rc=0
     git apply         "/path/to/patches/$p.patch"
   done
   ```
   > **不要**用 `patch -p1 --forward`：它幂等但会对已打过的块静默跳过，无法当门禁。

4. **configure**（headless + 全静态 + 交叉）
   ```sh
   # 关键参数（与 recipe 一致；完整命令行以构建仓 configure receipt 为准）
   ./autogen.sh   # 或直接 configure（源码树已带 configure）
   ./configure \
     --host=aarch64-linux-musl \
     --disable-gui \
     --without-system-cairo --without-system-fontconfig \
     --without-system-freetype --without-system-harfbuzz \
     --without-system-graphite --without-system-zlib \
     --disable-dynamic-loading \
     CC="<zig cc wrapper> --target=aarch64-linux-musl" \
     CXX="<zig c++ wrapper> --target=aarch64-linux-musl"
   ```
   - `--host` 只是给 autoconf 的平台暗示（`config.sub` 不认识 ohos），**真实 ABI 由 CC/CXX 的 `--target` 决定**。
   - 校验：构建后 `readelf -h` 看 ELF machine = AArch64、interpreter 为 musl 的 `ld-musl-aarch64.so.1`（静态产物可无 interpreter），**不要**只信 configure 参数。

5. **编译**
   ```sh
   make build            # 64 核节点全量约 8 小时；增量：打补丁后只需重编 12 个 TU + 重链一次
   ```
   - 登录节点不要直接编，用 sbatch（`-N1 --cpus-per-task=64 --mem=0 --exclusive`）。
   - 产物是可执行 worker（`LinkTarget/Executable/soffice.bin`，唯一对象是 `dsh_native_worker.o`），另需收集 `program/` 资源目录；按 kit 引擎包约定落成 `bin/libreoffice-kit` + `program/program/`。
   - 链接形态决定是否需要 `program/program/*.so`：动态版 NEEDED `libfontconfig-lo.so.1.16.1`（且二进制无 RPATH，运行时须 `LD_LIBRARY_PATH`）；静态版无 NEEDED/INTERP。

6. **签名（关键顺序）**
   ```text
   编译产物 → 剥掉旧 .codesign（若有）→ self-sign.py（ohos-bst-light）→ 打包 → 发布
   ```
   签完之后**不得再改任何字节**（内核校验 Merkle 根，改 1 字节即 `EPERM`）。同一输入两次签名逐字节相同，所以可以在构建机离线完成，不需要设备参与。

7. **打包与校验**：见 `RELEASE.md`（tar.xz 命名、内容清单、`SHA256SUMS` 生成/验证）。

8. **真机验收**（step3 门禁，缺一不测）
   - 入口条件：0038 已应用（否则 `pc=0` 崩）、产物已签名、放在 `$HOME` 或 `~/Download`、从系统终端 **hishell** 运行。
   - 验收判据：真 docx → pdf 成功；页数与 WASM 基线一致；耗时显著低于 WASM 地板（~6 s/次 + ~230 ms/页）；记录 `/system/fonts` 字体发现是否正常。

### 3.3 如果你要再分发或改造

- 你**可以**商业使用、闭源分发本引擎，前提是：保留 `LICENSE`/`NOTICE`/`MODIFICATIONS.md`，并且对你**修改过的那些 MPL 覆盖文件**以 MPL-2.0 公开源码（文件级 copyleft，不要求整个产品开源）。
- 你新增的、与 MPL 文件无派生关系的文件可以用任意许可证。
- 我们的 `install.sh`/`scripts/*`/文档是 MIT，可自由复用（保留版权声明）。
- 商标：LibreOffice 是 The Document Foundation 的注册商标；MPL-2.0 §2.3 不授予商标权。派生分发请勿暗示官方背书（见 `NOTICE` §1）。

---

## 4. 本文件修订记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1 | 2026-11-27 | 初版：3 个已应用补丁 + 未应用决策 + 源码获取/重建骨架 |
| v2 | 2026-11-28 | 回填 **0047**（unipoll SfxApplication）、**0049**（静态 RTTI 247 类型查表）、**0050**（`--disable-lpsolve` 许可收敛）；基线更新为静态交付形态 + 真机 6/6；补丁口径改为「本项目 6 + kit 配方 63 = 71 项（编号部分重叠）」 |
