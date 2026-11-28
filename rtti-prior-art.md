# 静态链接导致 C++ 异常类型识别（type_info/RTTI）失效：先例与标准解法

> 纯检索报告。每条结论附 URL + 原文引用；未找到的明确标注「未找到」。
> 可信度分级：**[官方源码/文档]** > **[项目 issue/PR]** > **[博客/论坛]**。本报告几乎全部来自前两档。
> 检索时间：2026-11-28。检索环境：见 §0（有严重网络限制，故证据面为 GitHub REST API + llvm.org + gcc.gnu.org + LibreOffice 官方源码镜像 + LO Bugzilla）。

---

## §0 检索环境与方法学声明（先说限制，避免把「没搜到」当「不存在」）

- **代理 127.0.0.1:7890 全程不可用**：对该端口的 CONNECT 请求全部返回 `000`（http/https 均不通），端口扫描 7890/7891/7892/7893/7897/1080/2080/8080/8889 全部 `000`。任务书里说的「必须走代理」在本机当前状态已不成立。
- **直连可用域（实测 HTTP 200）**：`api.github.com`、`llvm.org`、`gcc.gnu.org`、`opengrok.libreoffice.org`（但 API 403）、`git.libreoffice.org`（被 Anubis 反爬挡）、`gerrit.libreoffice.org`、`bugs.documentfoundation.org`（REST 可用）、`www.libreoffice.org`、`api.libreoffice.org`。
- **直连不可用域（实测）**：`github.com`（TCP 20.205.243.166:443 超时）、`raw.githubusercontent.com`、`www.google.com`、`duckduckgo.com`、`search.brave.com`、`stackoverflow.com`（403 Cloudflare）。**Bing 可用但结果被劫持/本地化污染**（对 `"__GXX_MERGED_TYPEINFO_NAMES"` 返回「GXX 传奇引擎」「CSGO 选手 gxx」），故未把 Bing 当作检索源。
- 因此：**GitHub 代码搜索（需要鉴权）不可用**，只能用「仓库 issue 搜索 API + contents API 按已知路径取文件」。这带来一个盲区：**无法穷举某仓库里所有 `getRtti`/`type_info` 调用点**，只能按目录树定位。凡涉及「上游是否在别处处理过 X」的否定结论，都受此限制。
- 一个重要更正：libc++ 源码注释里引用的 `llvm.org/PR37398` 是**旧 Bugzilla 编号**，它 301 到 GitHub `llvm/llvm-project#36746`（不是 GitHub 的 #37398）。见 §1.2。

---

## §1 机制：为什么静态链接 + hidden visibility 会让 type_info 认不出自己（全部官方源码）

### 1.1 前提：伊塔宁 ABI 允许「比地址」，且只对完整类型成立

libc++ 源码注释与 LLVM issue 引用的 ABI 原文（**[项目 issue]**，转引自伊塔宁 ABI 规范）：

> "After linking and loading, only one std::type_info structure is accessible via the external name defined by this ABI for any particular complete type symbol (see Vague Linkage). Therefore, except for direct or indirect pointers to incomplete types, the equality and inequality operators can be written as address comparisons when operating on those type_info objects: two type_info structures describe the same type if and only if they are the same structure (at the same address)."
> — https://github.com/llvm/llvm-project/issues/36746 （原 llvm.org/PR37398）

即：**「比地址」不是实现偷懒，而是 ABI 的合法性前提**——前提是「链接后同名 type_info 只有一份」。静态链接/隐藏可见性把前提打破，ABI 层面的推论就失效。

### 1.2 libc++ 的三种实现与默认档位（**[官方源码]**）

`llvm-project/libcxx/include/typeinfo`（我们取的是 `main` 分支原文）：

> "**Unique** (`_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION = 1`): This implementation of type_info assumes a unique copy of the RTTI for a given type inside a program. This is a valid assumption when abiding to the Itanium ABI... Under this assumption, we can always compare the addresses of the type names to implement equality-comparison of type_infos instead of having to perform a deep string comparison."
>
> "**NonUnique** (`= 2`): This implementation of type_info does not assume there is always a unique copy of the RTTI for a given type inside a program. For various reasons the linker may have failed to merge every copy of a types RTTI (For example: -Bsymbolic or llvm.org/PR37398). Under this assumption, two type_infos are equal if their addresses are equal **or if a deep string comparison is equal**."
>
> "**NonUniqueARMRTTIBit** (`= 3`): This implementation is specific to ARM64 on Apple platforms... if one of the RTTIs is guaranteed unique and the other one isn't, then both RTTIs are necessarily not to be considered equal."

默认值选择（同文件）：

> "// Windows and AIX binaries can't merge typeinfos, so use the NonUnique implementation.
> `# if defined(_LIBCPP_OBJECT_FORMAT_COFF) || defined(_LIBCPP_OBJECT_FORMAT_XCOFF)` → 2
> // On arm64 on Apple platforms, use the special NonUniqueARMRTTIBit implementation.
> `# elif defined(__APPLE__) && defined(__LP64__) && !defined(__x86_64__)` → 3
> // On all other platforms, assume the Itanium C++ ABI and use the Unique implementation.
> `# else` → **1**"

⇒ **ELF/Linux/musl/aarch64 全套走的是 1（比地址）**。这就是我们命中的默认档，不是配置错误。

同一注释里点名的「linker 未能合并」实例 `llvm.org/PR37398` = `llvm/llvm-project#36746`「Incorrect std::type_info comparison and hash_code for pointer to incomplete type」，其正文：

> "Actual result: Types are considered to be different, hash codes are different. **std::type_info::name() are equal by value, char* pointers are different.**"
> "In this case clang emits type info with internal linkage [1] which is correct according to my understanding of Itanium C++ ABI."
> — https://github.com/llvm/llvm-project/issues/36746

**「name 相同、指针不同」这个形态，libc++ 官方就是承认的**，这正是我们 gdb 观测到的形态。

### 1.3 捕获路径：can_catch → has_unambiguous_public_base → is_equal(use_strcmp=false) → operator==

libc++abi `libcxxabi/src/private_typeinfo.cpp`（**[官方源码]**，`main`）：

```cpp
static inline bool is_equal(const std::type_info* x, const std::type_info* y, bool use_strcmp) {
  // Use std::type_info's default comparison unless we've explicitly asked
  // for strcmp.
  if (!use_strcmp)
    return *x == *y;
  // Still allow pointer equality to short circut.
  return x == y || strcmp(x->name(), y->name()) == 0;
}
```

```cpp
// Handles bullets 1 and 2
bool __class_type_info::can_catch(const __shim_type_info* thrown_type, void*& adjustedPtr) const {
  // bullet 1
  if (is_equal(this, thrown_type, false))
    return true;
  const __class_type_info* thrown_class_type = dynamic_cast<const __class_type_info*>(thrown_type);
  if (thrown_class_type == 0)
    return false;
  // bullet 2
  _LIBCXXABI_ASSERT(adjustedPtr, "catching a class without an object?");
  catch_info info = {this, nullptr, nullptr, path_kind::unknown, 0, true, nullptr};
  if (thrown_class_type->has_unambiguous_public_base(&info, adjustedPtr, path_kind::public_path) == result::failure)
    return false;
  ...
}

result __class_type_info::has_unambiguous_public_base(catch_info* info, void* adjustedPtr, path_kind path_below) const {
  if (is_equal(this, info->static_type, false))
    return process_found_base_class(info, adjustedPtr, path_below);
  return result::unknown;
}

result __si_class_type_info::has_unambiguous_public_base(catch_info* info, void* adjustedPtr, path_kind path_below) const {
  if (is_equal(this, info->static_type, false))
    return process_found_base_class(info, adjustedPtr, path_below);
  else
    return __base_type->has_unambiguous_public_base(info, adjustedPtr, path_below);
}
```

⇒ 三个关键事实：
1. 捕获遍历里 `is_equal` 的第三参数**硬编码 `false`**（不是运行时开关）。
2. `use_strcmp=false` 时走的是 `*x == *y`，即 `std::type_info::operator==` 本身。
3. 同文件的开头注释**预先写下了我们的症状**：

> "On Windows, typeids are different between DLLs and EXEs, so comparing type_info* will work for typeids from the same compiled file but fail for typeids from a DLL and an executable. Among other things, **exceptions are not caught by handlers since can_catch() returns false.**"
> "Defining _LIBCXXABI_FORGIVING_DYNAMIC_CAST does not help since **can_catch() calls is_equal() with use_strcmp=false so the string names are not compared.**"

⇒ **上游明确知道「can_catch 只比指针、名字不比」，并且把 strcmp 回退限定在 `_LIBCXXABI_FORGIVING_DYNAMIC_CAST`（仅 dynamic_cast、默认关闭）**。所以「打 non-unique 高位标记」这类在 impl 1 下的动作不可能触发 strcmp —— 与我们实测「0048 无效」一致。

### 1.4 ⇒ 决定性衔接：impl 2 下 operator== 自带 strcmp，所以 use_strcmp=false 也会深比较

libc++ `include/typeinfo`（Itanium 分支，**[官方源码]**）：

```cpp
_LIBCPP_HIDE_FROM_ABI _LIBCPP_CONSTEXPR_SINCE_CXX23 bool operator==(const type_info& __arg) const _NOEXCEPT {
  // When evaluated in a constant expression, both type infos simply can't come
  // from different translation units, so it is sufficient to compare their addresses.
  if (__libcpp_is_constant_evaluated()) {
    return this == &__arg;
  }
  return __impl::__eq(__type_name, __arg.__type_name);
}
```

```cpp
struct __unique_impl : __string_impl_base {          // impl 1
  static bool __eq(__type_name_t __lhs, __type_name_t __rhs) { return __lhs == __rhs; }
};
struct __non_unique_impl : __string_impl_base {      // impl 2
  static bool __eq(__type_name_t __lhs, __type_name_t __rhs) {
    return __lhs == __rhs || __builtin_strcmp(__lhs, __rhs) == 0;
  }
  static bool __lt(...) { return __builtin_strcmp(__lhs, __rhs) < 0; }
};
typedef
#if _LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION == 1
    __unique_impl
#elif _LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION == 2
    __non_unique_impl
#elif _LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION == 3
    __non_unique_arm_rtti_bit_impl
#endif
        __impl;
```

**衔接链（逐层）**：
`private_typeinfo.cpp: is_equal(x,y,false)` → `*x == *y` → `type_info::operator==`（头文件内联）→ `__impl::__eq(__type_name, __arg.__type_name)` → impl 2 时＝`ptr==ptr || strcmp(name,name)==0`。
⇒ **impl 2 下「堆上合成、名字相同、指针不同」的 type_info 会被判等**；`use_strcmp=false` 不再是障碍。

**但必须同时满足的额外条件（源码推出的，不是猜的）**：
- (a) **name 逐字节相同**。impl 2 是裸 `strcmp`，**没有** GCC 的 `'*'` non-unique 前缀约定（GCC 侧见 §1.5）。合成方若给名字加前缀/改写，永远不会相等。
- (b) **合成对象必须是真 `__class_type_info`/`__si_class_type_info` 形状**：`can_catch` 第 2 步 `dynamic_cast<const __class_type_info*>(thrown_type)` 依赖对象 vtable 是货真价实的类 typeinfo vtable；LO 的做法是**拷贝 `typeid(Base)`/`typeid(Derived)` 的 vtable**（见 §3.1）。
- (c) **基类链必须递归建全**：`has_unambiguous_public_base` 靠 `__base_type` 逐层下溯；基链缺环则永远找不到 catch 类型。
- (d) 对象分配在堆还是静态**无关**：比较只读 `__type_name` 字段。
- (e) 常量求值上下文走地址比较（`__libcpp_is_constant_evaluated()`），运行期异常分发不走这条。

### 1.5 对照组：GCC libstdc++ 的默认策略就是「永远 strcmp」

`gcc/libstdc++-v3/libsupc++/typeinfo`（master，**[官方源码]**；可从 gcc.gnu.org gitweb 取 plain）：

> "Determine whether typeinfo names for the same type are merged (in which case comparison can just compare pointers) or not (in which case strings must be compared)... We used to do inline pointer comparison by default if weak symbols are available, but even with weak symbols sometimes names are not merged when objects are loaded with RTLD_LOCAL, **so now we always use strcmp by default.**"
>
> `#ifndef __GXX_MERGED_TYPEINFO_NAMES`
> `// By default, typeinfo names are not merged.`
> `#define __GXX_MERGED_TYPEINFO_NAMES 0`
> `#endif`

```cpp
type_info::operator==(const type_info& __arg) const {
    if (__name == __arg.__name) return true;
#if !__GXX_TYPEINFO_EQUALITY_INLINE
    return __equal(__arg);
#elif !__GXX_MERGED_TYPEINFO_NAMES
    // Need to do string comparison.
    return __name[0] != '*' && __builtin_strcmp (__name, __arg.name()) == 0;
#else
    return false;
#endif
}
```

⇒ 两个生态的选择对照很清楚：**GCC 已经把「名字不合并」当常态，默认 strcmp**；**libc++ 把「合并」当常态，默认比地址**，仅对「链接器已知无法合并」的目标（COFF/XCOFF、Apple arm64）切换。我们的平台（ELF/musl/aarch64）落在 libc++ 的乐观假设里，而我们的构建（全静态 + 桥自造 RTTI）恰好违反该假设。

### 1.6 静态链接具体怎么造出「多份 typeinfo」：zig 的 readelf 证据（**[项目 issue]**，与我们的工具链同源）

`ziglang/zig#25519`「C++ RTTI type_info is invalid across shared library boundary」(open, 2025-10-09)：

> "This has the additional consequence that exceptions don't work properly across this boundary either; the type used in catch-clauses **never matches** the type thrown from within a library so only catch-all clauses `catch (...)` work."
> "**Type info equality is checked by comparing pointers to the type info as opposed to going by name**, so having multiple separate instances of type info for the same types means they are treated as different types."
> readelf 证据：zig 编出的 `_ZTIi` 是 `LOCAL HIDDEN`，而 g++/clang++ 是 `WEAK DEFAULT`。
> — https://github.com/ziglang/zig/issues/25519

相关：`ziglang/zig#12147`「zig cc/c++: Statically linking libc++ can change program semantics」(open) —— 同一根因的另一面（`std::error_category` 身份也丢）。https://github.com/ziglang/zig/issues/12147

⇒ **机制一句话**：静态链接把 typeinfo 变成每个链接单元内的 `LOCAL HIDDEN` 副本，链接器无从合并（不参与跨模块 dedup）；而 hidden visibility 又让它无法像 `WEAK DEFAULT` 那样被合并。加上我们这边还有一条「桥在堆上用 `new` 造 type_info」的路径——**这类对象天生不可能被任何链接器合并**。

---

## §2 标准解法清单（按可行性排序，附来源与代价）

### 方案 A（推荐，直接对症）：把 libc++ 的 typeinfo 比较实现切成 impl 2

- **做法（官方支持的开关，不是 hack）**：libc++ CMake 选项 `LIBCXX_TYPEINFO_COMPARISON_IMPLEMENTATION`，取值 `default;1;2;3`（**[官方源码]** `libcxx/CMakeLists.txt:232-243`）：
  > `set(LIBCXX_TYPEINFO_COMPARISON_IMPLEMENTATION "default" CACHE STRING "Override the implementation to use for comparing typeinfos. By default, this is detected automatically by the library, but this option allows overriding which implementation is used unconditionally. See the documentation in <libcxx/include/typeinfo> for details on what each value means.")`
  > `set(TYPEINFO_COMPARISON_VALUES "default;1;2;3")`
  落到 `__config_site`：`libcxx/include/__config_site.in:27` = `#cmakedefine _LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION @_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION@`；CMakeLists:732-734 —— `if (NOT ... STREQUAL "default") config_define("${...}" _LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION)`。
  ⇒ 构建 libc++ 时 `-DLIBCXX_TYPEINFO_COMPARISON_IMPLEMENTATION=2`。
- **生效范围**：这是 **头文件可见的构建期配置**（写进生成出来的 `__config_site`），因此必须**用同一份头重编 libc++ + libc++abi + 我们全部 C++ 代码**。libc++abi 是执行捕获遍历的那一方，它里面的 `*x == *y` 是在 libc++abi 编译期定型的，所以**不能只换用户代码的头**。混用两种 impl 编译的 TU 会出现「同一对 type_info 在两个 TU 判等结果不同」的 ODR 级不一致。
- **ABI**：`__type_name` 字段类型在 impl 1/2 都是 `const char*`（impl 3 是 `uintptr_t`，64 位同宽），**布局不变**；变的是内联函数语义（`operator==` / `before` / `hash_code`）。所以是「源码级/header 级」而非「二进制接口级」变化——但因为内联，实际上等于全量重编。
- **性能代价**：所有 type_info 相等比较变 strcmp（异常分发、`dynamic_cast`、`typeid` 比较）；`hash_code` 从「取指针」变「算 djb2 字符串哈希」。
- **已知兼容坑（[项目 issue]，必须知道）**：`llvm/llvm-project#79367`「[libc++] std::type_index equality broken for anonymous namespace classes with same name with NonUnique implementation」https://github.com/llvm/llvm-project/issues/79367 —— impl 2 的固有代价是**假相等**：不同匿名命名空间里同名类会被判成同一类型。对我们（LO 一个巨大单体、几乎没有匿名命名空间跨模块比较的场景）风险低，但要写进验收清单。
- **先例**：**未找到**公开项目「为了兼容堆上合成 type_info 而显式选 impl 2」的报告。找到的都是「多份 DSO 副本 → 导出符号让动态装载器合并」（见 §2-B）。**这条要如实记账：impl 2 在语义上完全对症（官方注释点名「linker 未能合并 RTTI」就是它的适用场景），但没有同场景的现成成功案例可抄。**

### 方案 B（工程界最常见）：让 typeinfo 真的合并（恢复 ABI 前提）

- **B1 让 typeinfo 保持 default 可见性/弱符号**：zig#25519 的 readelf 对照说明问题就在 `LOCAL HIDDEN` vs `WEAK DEFAULT`；对应做法是别给 typeinfo 加 hidden（避免 `-fvisibility=hidden`/`-fvisibility-inlines-hidden` 把它们也藏掉，或显式 `__attribute__((visibility("default")))`），并让静态链接器做 linkonce/dedup。
- **B2 把 C++ 运行时从「hermetic」改成「导出符号」**（同行做法，原文）：
  > "Because libc++ was built as a **hermetic library**, each CUDA-Q library and test executable got its own **hidden copy of the RTTI** for standard types. libc++ compares that RTTI by address, so a `std::runtime_error` thrown in `libcudaq.so` was not caught by type in another module. Here we build `libc++` and `libc++abi` as **non-hermetic**, so their symbols are exported and the dynamic loader merges the copies."
  > 代价（作者自己写的）：「CUDA-Q libraries now export the libc++ symbols, which can **conflict with a different C++ runtime in the host process**.」
  > — https://github.com/NVIDIA/cuda-quantum/pull/5750
- **B3 `-Wl,--export-dynamic` / 合并静态运行时的语义**（同类材料）：
  - https://github.com/hermeticbuild/hermetic-llvm/issues/1005 —— "Linux: C++ shared libraries export the statically linked C++ runtime"：讲清了 hermetic 静态运行时的符号可见性为何会把 `std::` 符号（含 510 个 typeinfo/vtable）泄露到全局作用域，以及 `LIBCXX_HERMETIC_STATIC_LIBRARY`/`LIBCXXABI_HERMETIC_STATIC_LIBRARY`/`LIBUNWIND_HIDE_SYMBOLS` 这组开关。
  - https://github.com/conda-forge/zig-feedstock/pull/234 —— "fix osx static libc++ cross-dylib exceptions"（zig 生态的同类修法，PR 正文偏打包记录，机制描述较少）。
- **对我们的适用性判断（重要）**：B 类方案的前提是「存在一个能执行合并的链接期/装载期机制」。我们是**单 ELF、无 PT_INTERP、无动态装载器**——B2/B3 依赖的动态装载器合并**完全不存在**；B1 的静态链接器合并只对**编译器发射的 linkonce_odr 副本**有效，**对 UNO 桥用 `new` 在堆上造的 type_info 彻底无效**。⇒ **B 只能解决「编译器发的副本之间不一致」，解决不了我们这条合成 RTTI 路径。**

### 方案 C（治本）：让 getRtti 返回真正的 type_info，而不是合成

- 现状：LO 桥在 `dlsym` 失败时合成（§3.1/§3.2）。要治本，就得让静态 ELF 里存在可被取到的真 `_ZTIN...E` 对象（例如把需要的 UNO 异常类型的 typeinfo 显式实例化并给 default 可见性/放进符号表，再让桥改用「查表」而不是 `dlsym`），或改造桥在编译期生成映射表（LO 的 WASM 路径部分体现了这个方向，但它仍是运行期 `new`）。
- 代价：需要覆盖 LO 全部 UNO 异常类型（几十个基础 + 无数派生），且桥代码要改；风险是「漏一个类型 = 一条静默的 catch 失效」。**没有找到任何项目做过这件事的公开先例。**

### 方案 D（架构性绕开）：异常跨边界时按「名字」映射，不依赖 type_info 身份

- LO 自己的 WASM 桥就是这么干的：`abi_wasm::mapException()` 从**抛出对象自带的 `type->name()`** 反解 UNO 名，而不是去「找一个匹配的 type_info」：
  > `OUString unoName(emscriptencxxabi::toUnoName(type->name()));`
  > — https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_wasm/abi.cxx
  配合 `emscriptencxxabi::toUnoName()` 手工解析伊塔宁 mangled name（`N3com3sun4star3uno9ExceptionE` → `com.sun.star.uno.Exception`）：https://github.com/LibreOffice/core/blob/master/bridges/source/emscriptencxxabi/cxxabi.cxx
- 适用性：只解决「C++ 异常 → UNO Any」方向；反方向（UNO → `throw` 一个 C++ 类型让 C++ 侧 `catch`）仍然需要 type_info（见 §3.2 的 `__cxa_throw(exc, rtti, ...)`）。所以 D 是**减面**，不是全解。

---

## §3 LibreOffice / UNO 桥在「无 dlopen」环境下的官方设计意图（这是最直接的先例）

### 3.1 iOS 桥：`Fake_type_info` + 拷贝真 vtable + 递归建基链（**[官方源码]**）

`bridges/source/cpp_uno/gcc3_ios/except.cxx`（https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_ios/except.cxx）：

```cpp
struct Fake_type_info {
    virtual ~Fake_type_info() = delete;
    char const * name;
};
struct Fake_class_type_info: Fake_type_info { ... };
struct Fake_si_class_type_info: Fake_class_type_info {
    virtual ~Fake_si_class_type_info() override = delete;
    void const * base;
};

std::type_info * createFake_class_type_info(char const * name) {
    char * buf = new char[sizeof (Fake_class_type_info)];
    *reinterpret_cast<void **>(buf) = *reinterpret_cast<void * const *>(&typeid(Base));
        // copy __cxxabiv1::__class_type_info vtable into place
    ...
}
std::type_info * createFake_si_class_type_info(char const * name, std::type_info const * base) { ... }
```

`getRTTI()` 的查找/合成逻辑（同文件）：

```cpp
RTTI::RTTI() : m_hApp( dlopen( nullptr, RTLD_LAZY ) ) {}
...
OStringBuffer buf( 64 );           // 由 UNO 名拼 _ZTIN...E
buf.append( "_ZTIN" ); ... buf.append( 'E' );
rtti = static_cast<std::type_info *>(dlsym( m_hApp, symName.getStr() ));
if (rtti) { /* 缓存真 typeinfo */ }
else {
   // we must generate it !
   char * rttiName = strdup(symName.getStr() + 4);      // 去掉 _ZTI，留下伊塔宁 mangled name
   if (pTypeDescr->pBaseTypeDescription) {
       std::type_info * base_rtti = getRTTI( pTypeDescr->pBaseTypeDescription );   // 递归
       rtti = createFake_si_class_type_info(rttiName, base_rtti);
   } else {
       rtti = createFake_class_type_info(rttiName);
   }
}
```

**这就是我们静态构建实际命中的那条路**（`dlsym` 找不到 → `else` 分支）。它同时给出了 §1.4 条件 (a)(b)(c) 的天然满足方式：名字是真 mangled name；vtable 拷真的；基链递归建。
**但它没做任何 non-unique 标记**（`fake->name = name` 是裸指针）。在 Apple（impl 3）语义下，「一侧 unique、一侧非 unique 直接判不等」——所以**我没有找到证据表明这条 fake 路径单独被验证过能 catch**；它在 iOS 上能否工作，很可能依赖 `dlopen(nullptr)+dlsym` 先命中真符号（需要 `-Wl,-export_dynamic` 之类），fake 只是兜底。

### 3.2 WASM 桥：合成方式更「正规」，但仍无 non-unique 处理

`bridges/source/cpp_uno/gcc3_wasm/cpp2uno.cxx`（https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_wasm/cpp2uno.cxx）：

```cpp
if (ctd.pBaseTypeDescription == nullptr) {
    rtti = new __cxxabiv1::__class_type_info(rttiName);
} else {
    std::type_info* base = getRtti(ctd.pBaseTypeDescription->aBase);
    auto const sicti = new __cxxabiv1::__si_class_type_info(rttiName);
    sicti->__base_type = static_cast<__cxxabiv1::__class_type_info*>(base);
    rtti = sicti;
}
...
void raiseException(uno_Any* any, uno_Mapping* mapping) {
    ...
    void* exc = __cxxabiv1::__cxa_allocate_exception(td->nSize);
    uno_copyAndConvertData(exc, any->pData, td, mapping);
    std::type_info* rtti = getRtti(*td);
    __cxxabiv1::__cxa_throw(exc, rtti, deleteException);
}
```

⇒ **上游在「无 dlopen」平台的官方答案 = 「运行期按 UNO 名合成 type_info，并且递归建好基链、用真实 __class_type_info/__si_class_type_info 类」**。这比 iOS 版更干净（直接用 libc++abi 的类，因为 Emscripten 的 cxxabi.h 暴露了它们），但**依然没有处理「合成副本 vs 编译期副本」的相等判定**。

**关键对照结论（我核过，不是推测）**：Emscripten **没有**改 libc++ 的 typeinfo 比较档位——`emscripten-core/emscripten/tools/system_libs.py` 里对 `TYPEINFO|COMPARISON|MERGE` 做 grep，命中的只有两个**源文件名**（`stdlib_typeinfo.cpp`、`private_typeinfo.cpp`），**没有任何 `_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION` 或同类 COMPARISON define**；libcxxabi 的 cflags 是 `-D_LIBCXXABI_USE_FUTEX` / `-DLIBCXXABI_BUILDING_LIBRARY` / `-DLIBCXXABI_NON_DEMANGLING_TERMINATE` / `-DLIBCXXABI_HAS_NO_THREADS` / `-DLIBCXXABI_NO_EXCEPTIONS` / `-DLIBCXXABI_SILENT_TERMINATE` 这一组，与 typeinfo 比较无关。⇒ WASM 走的是默认 impl 1。那么 §3.2 合成的 typeinfo 在 catch 时的严格相等判定**同样不可能命中**；WASM 之所以看起来没事，最可能是「WASM 里全是 C++、跨语言边界罕见」，而不是「这条路径被验证过了」。**别把 WASM 当成功先例**——它是一个「同样有这个问题、只是没被触发」的对照。

### 3.3 `--disable-dynamic-loading` 上游态度（**[官方源码]**，权威）

`configure.ac`：

> `AS_HELP_STRING([--disable-dynamic-loading], [Disable any use of dynamic loading of code. **Work in progress, use only if you are hacking on it.**])`

且非 iOS/Darwin/Android/WINNT 平台上开启它会**强制关掉**：`enable_database_connectivity=no / enable_nss=no / enable_odk=no / enable_python=no / enable_skia=no / with_java=no`；另外 `--disable-dynamic-loading` 要求 `--disable-gui` 且只能有一个 VCL plugin，否则 `AC_MSG_ERROR`。
— https://github.com/LibreOffice/core/blob/master/configure.ac

⇒ 上游口径明确：**这不是受支持的产品形态**。我们走静态全链接＝自己承担这条 WIP 路径的全部未验证面。

### 3.4 LibreOffice / LOK / Collabora 全静态构建先例

- **未找到**任何「LibreOffice 全静态（`DT_NEEDED=0`、无 PT_INTERP）成功」的公开记录。GitHub issue 搜索 `repo:LibreOffice/core static linking exceptions` → total 0；`libreoffice --disable-dynamic-loading` → 只有 WASM 相关 bug（`bugs.documentfoundation.org` #174440「WASM: qt_vcldemo.html fails with "Cannot open uno ini"」，UNCONFIRMED）。Bugzilla quicksearch `static linking exception` 同样只回 WASM 那条。
- 已知的「准静态」形态是 **iOS / Android / WASM / Windows** 四个 `DISABLE_DYNLOADING` 平台（configure.ac 的显式豁免名单），它们都**不是**全静态单 ELF（仍各自依赖平台运行时/动态 libc）。
- 结论：**我们这条路没有可抄的完整先例**；能抄的只有「合成 type_info 该长什么样」（§3.1/3.2）与「类型判定该怎么比」（§1.4 方案 A）。

### 3.5 Qt 静态构建经验

**未找到**可引用的、关于「Qt 静态构建导致异常/typeinfo 失效」的具体 issue 或官方文档（GitHub issue 搜索 `repo:qt/qtbase static type_info exception` → total 0）。按证据不足处理，**不做推理填空**。可参照的只有 zig#25519/#12147 这类「静态 libc++ 改变程序语义」的通用结论。

### 3.6 musl + libc++ 静态的具体案例

**未找到**「musl + libc++ 全静态下异常捕获失效」的专门 issue 报告（搜索 `musl libc++ exception catch` 的 3099 条结果里前 5 条均非该场景；`_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION` 全站 issue 搜索 total=1，且是重构 PR #112094）。
但间接证据充分：libc++ 官方支持 musl（CMake `LIBCXX_HAS_MUSL_LIBC` → `_LIBCPP_HAS_MUSL_LIBC`），而 musl 平台落在 impl 1 分支；**「musl 本身」不是病灶，「静态 + 多份 RTTI」才是**。最贴近我们工具链的公开案例就是 zig#25519（zig c++ = libc++ + 静态链接 + typeinfo 变 LOCAL HIDDEN）。

---

## §4 「别人怎么解决的」——按可行性排序的方案清单

| # | 方案 | 来源 | 代价 / 适用性 |
|---|---|---|---|
| 1 | **libc++ 切 impl 2**（`-DLIBCXX_TYPEINFO_COMPARISON_IMPLEMENTATION=2`） | 官方选项：libcxx/CMakeLists.txt:232-243 + include/typeinfo 注释 + `__config_site.in:27` | 需重编 libc++/libc++abi/全部 C++ 代码（header 级配置）；运行期比较变 strcmp；假相等风险（#79367）。**唯一能对付堆上合成 RTTI 的路** |
| 2 | 让 typeinfo default 可见/弱符号，靠静态链接器合并 | zig#25519（`WEAK DEFAULT` vs `LOCAL HIDDEN`） | 成本最低（改 visibility/编译选项），但**对堆上 `new` 出来的 type_info 无效**；且我们单 ELF 无动态装载器可借力 |
| 3 | 导出 C++ 运行时符号让装载器合并（non-hermetic libc++） | NVIDIA/cuda-quantum#5750；hermetic-llvm#1005；conda-forge/zig-feedstock#234 | 单 ELF 无装载器 ⇒ 直接不适用；且会与宿主进程的 C++ 运行时符号冲突 |
| 4 | 修 getRtti 返回真 type_info（编译期生成映射表/显式实例化） | 无公开先例（只有 LO 合成路径可参照） | 工程量大、易漏类型、静默失效风险高 |
| 5 | 异常跨边界改走「按 name 映射」而非 type_info 身份 | LO WASM `abi_wasm::mapException` + `toUnoName` | 只解决 C++→UNO 方向；UNO→C++ `throw` 仍需 type_info |
| 6 | 让 `__cxa_throw` 的 rtti 与 catch 侧同源（把合成 RTTI 缓存成唯一实例并让 catch 侧也用它） | LO 的 `m_generatedRttis` 缓存说明上游想过「唯一化」 | 只对「同一进程内自己造的 typeinfo」有效；catch 侧用的是编译器静态 typeinfo，无法替换 |

---

## §5 未找到 / 待验证（明确不填空）

1. **未找到**：任何人「为兼容堆上合成 type_info 而显式设 `_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION=2`」的公开记录（只有「多 DSO 副本合并」类先例）。
2. **未找到**：LibreOffice/LOK/Collabora 全静态单 ELF 成功案例；也未找到「静态构建下 UNO 异常 catch 失效」的上游 issue（LO Bugzilla 与 GitHub issue 搜索均无）。
3. **未找到**：musl + libc++ 静态异常失效的专门 issue（最接近的是 zig#25519）。
4. **未找到**：Qt 静态构建 typeinfo/异常问题的可引用材料。
5. **待验证（我们的动手项，检索无法替代实测）**：
   - impl 2 下 LO 合成 type_info 的 `name` 是否与编译器发射的 `typeid(css::uno::Exception).name()` **逐字节**相同（含 `St`/`N...E` 前缀形态）。这是方案 A 是否奏效的第一判据。
   - libc++abi 的 `__class_type_info::can_catch` 第 2 步 `dynamic_cast<const __class_type_info*>` 对 LO `Fake_*`（vtable 拷贝）对象是否成立——iOS 版是自造 struct + vtable 拷贝，WASM 版是真类；**两者行为可能在 libc++abi 版本差异下不同**（vtable 里 RTTI 指针指向的是 `typeid(Base)` 的 typeinfo，`dynamic_cast` 到 `__class_type_info*` 是否稳定成立需要实测）。
   - impl 2 是否会让既有 `typeid` 语义相关代码（`std::type_index` 容器、demangle 路径）出现行为变化。
6. **检索盲区**：GitHub 代码搜索需鉴权（本轮无 token），因此「LO 上游是否在别处已处理过 typeinfo 唯一性」无法穷举否定。

---

## §6 关键 URL 索引（便于复核）

- libc++ `<typeinfo>` 三实现注释 + 默认档位 + operator==：https://github.com/llvm/llvm-project/blob/main/libcxx/include/typeinfo
- libc++ CMake 选项 `LIBCXX_TYPEINFO_COMPARISON_IMPLEMENTATION`：https://github.com/llvm/llvm-project/blob/main/libcxx/CMakeLists.txt#L232-L243
- libc++ `__config_site.in`：https://github.com/llvm/llvm-project/blob/main/libcxx/include/__config_site.in
- libc++abi `private_typeinfo.cpp`（is_equal / can_catch / has_unambiguous_public_base / 开头注释）：https://github.com/llvm/llvm-project/blob/main/libcxxabi/src/private_typeinfo.cpp
- GCC libstdc++ `libsupc++/typeinfo`（`__GXX_MERGED_TYPEINFO_NAMES` 默认 0 + strcmp 回退）：https://gcc.gnu.org/git/?p=gcc.git;a=blob_plain;f=libstdc%2B%2B-v3/libsupc%2B%2B/typeinfo;hb=refs/heads/master
- LLVM #36746（= 旧 PR37398，「name 相同指针不同」官方承认）：https://github.com/llvm/llvm-project/issues/36746
- LLVM #79367（impl 2 的假相等坑）：https://github.com/llvm/llvm-project/issues/79367
- zig #25519（zig c++ 静态 libc++，typeinfo LOCAL HIDDEN，catch 全失效）：https://github.com/ziglang/zig/issues/25519
- zig #12147（statically linking libc++ changes program semantics）：https://github.com/ziglang/zig/issues/12147
- NVIDIA/cuda-quantum #5750（hermetic libc++ → hidden RTTI 副本 → 跨模块 catch 失败 → non-hermetic 修法）：https://github.com/NVIDIA/cuda-quantum/pull/5750
- hermeticbuild/hermetic-llvm #1005（静态运行时符号导出机制）：https://github.com/hermeticbuild/hermetic-llvm/issues/1005
- LO `gcc3_ios/except.cxx`（Fake_type_info / getRTTI 合成路径）：https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_ios/except.cxx
- LO `gcc3_wasm/cpp2uno.cxx`（`getRtti` 合成 + `__cxa_throw`）：https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_wasm/cpp2uno.cxx
- LO `gcc3_wasm/abi.cxx`（`mapException` 按 name 映射）：https://github.com/LibreOffice/core/blob/master/bridges/source/cpp_uno/gcc3_wasm/abi.cxx
- LO `emscriptencxxabi/cxxabi.cxx`（`toUnoName` 解析 mangled name）：https://github.com/LibreOffice/core/blob/master/bridges/source/emscriptencxxabi/cxxabi.cxx
- LO `configure.ac`（`--disable-dynamic-loading` = "Work in progress"）：https://github.com/LibreOffice/core/blob/master/configure.ac
- Emscripten `tools/system_libs.py`（未覆盖 typeinfo 比较档位）：https://github.com/emscripten-core/emscripten/blob/main/tools/system_libs.py
