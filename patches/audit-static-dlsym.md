# 静态链接下的 `dlsym` / 符号缺口全树审计（26.8.0.3 @ bce0998a）

审计命令（在 `core-v1` 内，索引级，不碰工作树改动）：
`git grep -n "dlsym *( *RTLD_DEFAULT" -- .` / `git grep -c "dlsym *(" -- .` / `git grep -n "dlopen *(" -- sal/ bridges/ cppuhelper/ cppu/ comphelper/ unotools/`

前提事实：静态 musl 链接**没有动态符号表** ⇒ `dlsym(RTLD_DEFAULT, anything) == NULL`，
`dlopen(NULL) == NULL`。所以「取了返回值不判空」的调用点全部是运行期炸弹；
「判空/有兜底」的只是功能降级。这与 `__clear_cache` 是同一类问题（动态查不到 vs 静态不存在）。

## 1. 会编译进我们产物的 aarch64/headless 路径

| # | 位置 | 取什么 | 判空/兜底 | 判定 |
|---|---|---|---|---|
| 1 | `bridges/source/cpp_uno/gcc3_linux_aarch64/cpp2uno.cxx:589` | `__clear_cache` | **无** | **致命**，首个 vtable flush 即 pc=0 → 已由 `0038` 修复 |
| 2 | `bridges/source/cpp_uno/gcc3_linux_aarch64/abi.cxx:78` `:99` | `dlopen(nullptr)` + `dlsym(app_, "_ZTIN…")`（RTTI） | 有：NULL 时 `new __cxxabiv1::__class_type_info(name)` 合成 RTTI（`abi.cxx:104-136`） | 不崩；语义降级（异常类 `dynamic_cast` 退化为名字比较）。**已知可接受** |
| 3 | `sal/osl/unx/random.cxx:25` | `lok_open_urandom` | 有：`if (!lok_open_urandom \|\| ...) fd = open("/dev/urandom")` | 安全（退 /dev/urandom） |
| 4 | `sal/osl/unx/process_impl.cxx:110` `:133` | `JNI_OnLoad` / `main` | Linux 分支先走 `readlink("/proc/self/exe")` 并提前 return；`addr==nullptr` 只是 `osl_Process_E_NotFound` | 安全 |
| 5 | `vcl/source/window/builder.cxx:1086` | `.ui` 里自定义控件工厂函数名 | 取不到就跳过该控件属性 | 仅 GUI；headless 不触达 |
| 6 | `external/nss/nss.getrandom.patch:16` | `lok_open_urandom` | — | NSS 已 disable，不编译 |
| 7 | `desktop/source/app/dsh_native_worker.cxx:283-292` | `lok_dlopen/lok_dlsym`（PDF worker） | 需看调用方 | **本 fork 自加文件**，若 headless 不走 `dsh_native_pdf_*` 则无影响；待确认 |

## 2. 只在其它架构编译（对我们零影响）

`bridges/source/cpp_uno/gcc3_linux_arm/{cpp2uno,except}.cxx`、`gcc3_linux_intel/except.cxx`、
`gcc3_linux_x86-64/rtti.cxx`、alpha/hppa/ia64/loongarch64/m68k/mips*/powerpc*/riscv64/s390x/sparc* 的
`except.cxx` —— 全是按 `CPUNAME` 选中的，aarch64 构建不编。

## 3. `dlopen` 侧

- `bridges/source/cpp_uno/gcc3_linux_aarch64/abi.cxx:78`：见 #2。
- 其余 `dlopen` 集中在 `sal/osl/unx/module.cxx`（`osl_loadModule`）。我们 `DISABLE_DYNLOADING=TRUE`
  + `--disable-dynamic-loading`，LO 走静态组件注册（`bridges/source/cpp_uno/shared/component.cxx:146,165`
  的 `#ifdef DISABLE_DYNLOADING` 就是为此），`osl_loadModule` 不会被组件加载路径调用。
- `include/LibreOfficeKit/LibreOfficeKitInit.h` 的 6 处 `dlsym` 是 LOK C API 初始化宏，headless CLI 不用。

## 4. 静态 musl 的「符号根本不存在」类缺口（与 dlsym 是姊妹问题）

用 zig 实测（`-target aarch64-linux-musl -static`）：

| 符号/宏 | musl 里有吗 | 实测 | 影响 |
|---|---|---|---|
| `_NL_PAPER_WIDTH` / `_NL_PAPER_HEIGHT`（langinfo.h） | **无** | 编译错误 `use of undeclared identifier` | 编译期即炸 → `0016` 必打 |
| `bindtextdomain` / `bind_textdomain_codeset`（libintl.h） | **有**（musl 带 stub 头 + 空实现） | `nm` 静态产物见 `T bindtextdomain`；链接 rc=0 | **不需要** `0015` |
| `__clear_cache` | 不在 libc，在 zig 的 compiler_rt；**静态链接不会自动拉入** | 用 `__builtin___clear_cache` 时才被拉入（`nm` 见 `t __clear_cache`） | dlsym 取不到 → `0038` 修的是这个 |
| `backtrace` / `backtrace_symbols` | 无（glibc 扩展） | **未证实**（LO 的 `sal/osl/unx/backtrace.cxx` 有自己的实现/`libunwind` 路径） | 待链接时确认；若 undefined，属同类缺口 |
| `iconv`、`newlocale/nl_langinfo_l`、`posix_fallocate`、`futimens`、`dladdr` | 有 | 未逐一实测 | 低风险 |

结论：**这一轮只需要 0038 + 0016**；`__clear_cache` 之外没有发现第二个「编译通过但运行期 NULL/缺符号」的
致命点（#2 RTTI 是唯一的功能降级项，且有上游兜底）。
