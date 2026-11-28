# 上游如何在「无 dlopen / 全静态」环境让 UNO 异常正常工作 —— 源码取证报告

源码树：`~/libreoffice-ohos/dsh-libreoffice-kit/.build/core-v1`（git HEAD = `bce0998af Version 26.8.0.3, tag libreoffice-26.8.0.3`）
只读调查，未改任何文件。所有 `git diff` 用于区分「上游原始」与「我们的 LO-OHOS 补丁」。

---

## 0. 一句话结论（先看这个）

**上游确实处理了，而且处理得很彻底 —— 但它修的不是「比较」，而是「保证查得到」。**

- 每个平台的 `getRtti` 都是同一套三段式：`dlopen(nullptr)` → `dlsym("_ZTIN...")` → **只有 dlsym 失败才在堆上合成** type_info。
- Emscripten/WASM 因为**没有 dlsym**，上游的做法是：**构建期枚举全部 UNO 异常类型，算出 `_ZTI...` 符号名写进一个 exports 清单，再用 `-s EXPORTED_FUNCTIONS=@清单` 强制把这些符号塞进 WASM 导出表**。于是运行期 `jsGetExportedSymbol` 一定能查到**真正的静态 type_info**，合成路径永不触发，指针天然同一。
- iOS **不是**「无 dlopen」先例：iOS 桥代码里就是 `dlopen(nullptr)` + `dlsym`，与桌面 Linux/macOS 完全一样。iOS App 本身是动态链接 Mach-O，`dlopen(NULL)` 搜主镜像的 export trie 是合法的。**iOS 对我们这个 musl 全静态问题没有借鉴价值。**
- 我们 0048 补丁（把 `#if defined MACOSX` 扩成 `#if defined MACOSX || defined(__linux__)`，打 non-unique 高位）**不是上游的做法**，是 Apple ARM64 专用机制的外推；实测无效完全可解释（见 §5）。
- **可照搬的那一半是 `wasmbridgegen` 的思路**：静态构建也能在编译期生成「名字 → &typeid(T)」表，让 `getRtti` 查表返回真对象，而不是阻断合成。见 §6 的最小实现方案（比想象的小得多）。

---

## 1. 所有 getRtti 实现与平台分支

### 1.1 平台目录总览

`bridges/source/cpp_uno/` 下有 24 个桥目录：

```
gcc3_ios  gcc3_wasm  shared  msvc_shared
gcc3_linux_{aarch64,alpha,arm,hppa,ia64,intel,loongarch64,m68k,mips,mips64,
            powerpc,powerpc64,riscv64,s390x,sparc,sparc64,x86-64}
gcc3_macosx_x86-64
msvc_win32_{arm64,intel,x86-64}
```

按 `getRtti` 出现在哪，分成 **4 种实现形态**：

| # | 形态 | 文件 | dlopen | 合成 fallback | non-unique 位 |
|---|------|------|--------|---------------|----------------|
| A | 现代 gcc3（ARM64 系） | `gcc3_linux_aarch64/abi.cxx` | 有 | 有 | **有（仅 MACOSX）** |
| B | 经典 gcc3（x86-64 等） | `gcc3_linux_x86-64/rtti.cxx` + `except.cxx` | 有 | 有 | 无 |
| C | **WASM** | `gcc3_wasm/cpp2uno.cxx` | **无** | 有（几乎不触发） | **无** |
| D | iOS | `gcc3_ios/except.cxx`（类名 `RTTI`） | 有 | 有（+ 运行期缓存） | 无 |

注意 `gcc3_wasm/` 里**没有 `except.cxx`**（`Library_cpp_uno.mk:86`：`bridge_exception_objects := abi cpp2uno uno2cpp`）。WASM 不用自定义 except 汇编，直接用 `__cxa_throw` + `-fwasm-exceptions`。

### 1.2 A 型（aarch64）原文 —— 我们打补丁的那一处

`bridges/source/cpp_uno/gcc3_linux_aarch64/abi.cxx:76-80`
```cpp
class Rtti {
public:
    Rtti(): app_(dlopen(nullptr, RTLD_LAZY)) {}

    ~Rtti() { dlclose(app_); }
```

`:104-110`（查符号）
```cpp
        OString sym(b.makeStringAndClear());
        std::type_info * rtti = static_cast<std::type_info *>(
            dlsym(app_, sym.getStr()));
```

`:112-146`（合成 fallback，**含我们的 0048 补丁**）
```cpp
        if (rtti == nullptr) {
            char const * rttiName = strdup(sym.getStr() + std::strlen("_ZTI"));
            if (rttiName == nullptr) {
                throw std::bad_alloc();
            }
#if defined MACOSX || defined(__linux__)          // ← 上游只有 "defined MACOSX"
            // For the Apple ARM64 ABI, if the most significant ("non-unique RTTI") bit is set, it
            // means that the instance of the name is not unique (and thus RTTI equality needs to be
            // determined by string comparison rather than by pointer comparison):
            // LO-OHOS (step3, 0048): ... （我们的注释）
            rttiName = reinterpret_cast<char const *>(
                reinterpret_cast<std::uintptr_t>(rttiName) | 0x8000'0000'0000'0000);
#endif
            assert(type.eTypeClass == typelib_TypeClass_EXCEPTION);
            typelib_CompoundTypeDescription const & ctd = ...;
            if (ctd.pBaseTypeDescription == nullptr) {
                rtti = new __cxxabiv1::__class_type_info(rttiName);
            } else {
                std::type_info * base = getRtti(ctd.pBaseTypeDescription->aBase);
                rtti = new __cxxabiv1::__si_class_type_info(rttiName, ...);
            }
        }
```

`git diff` 已确认：`#if defined MACOSX` 是**上游原文**，`|| defined(__linux__)` 与 LO-OHOS 注释块是我们加的。

### 1.3 C 型（WASM）原文 —— 关键差异

`bridges/source/cpp_uno/gcc3_wasm/cpp2uno.cxx:32-38`（dlsym 的 WASM 替代品）
```cpp
EM_JS(void*, jsGetExportedSymbol, (char const* name),
      // clang-format off
{
    const val = Module["_" + UTF8ArrayToString(HEAPU8, name)];
    return typeof val === "number" || typeof val === "bigint" ? val : 0;
}
      // clang-format on
);
```

`:114-142`（同一套三段式，但**完全没有 non-unique 补丁**）
```cpp
        std::type_info* rtti = static_cast<std::type_info*>(jsGetExportedSymbol(sym.getStr()));
        if (rtti == nullptr)
        {
            char const* rttiName = strdup(sym.getStr() + std::strlen("_ZTI"));
            ...
            if (ctd.pBaseTypeDescription == nullptr)
            {
                rtti = new __cxxabiv1::__class_type_info(rttiName);
            }
            else
            {
                std::type_info* base = getRtti(ctd.pBaseTypeDescription->aBase);
                auto const sicti = new __cxxabiv1::__si_class_type_info(rttiName);
                sicti->__base_type = static_cast<__cxxabiv1::__class_type_info*>(base);
                rtti = sicti;
            }
        }
```

**∴ WASM 分支对「dlsym 失败」的处理与 Linux 完全一致：还是堆上合成、还是返回非 NULL、没有任何特殊机制。**
它之所以不出问题，是因为**上游不允许它失败**（§2）。

### 1.4 D 型（iOS）原文 —— 为什么它不是先例

`bridges/source/cpp_uno/gcc3_ios/except.cxx:162`
```cpp
RTTI::RTTI()
    : m_hApp( dlopen( nullptr, RTLD_LAZY ) )
```

`:197`
```cpp
        rtti = static_cast<std::type_info *>(dlsym( m_hApp, symName.getStr() ));
```

`:219-252` 失败后的路径：先查运行期缓存 `m_generatedRttis`，查不到就 `createFake_si_class_type_info(rttiName, base_rtti)` / `createFake_class_type_info(rttiName)` 并塞进缓存。

**关键：`m_generatedRttis` 是运行期 memo 缓存，不是构建期生成的表。** iOS 只是「同一个 fallback + 一个缓存 + ARM64 手工 fake 对象」，机制上与 Linux 无本质差别。

**结论：iOS 不提供「静态无 dlopen」的解法。** 真正的先例只有 WASM 一个。

---

## 2. Emscripten/WASM 的真实做法：构建期强制导出全部异常 RTTI

这是本次调查最重要的发现。完整链路 5 步：

### 步骤 1 —— 代码生成器 `wasmbridgegen`（host 工具）

注册：`solenv/gbuild/extensions/pre_BuildTools.mk:19`
```make
		$(if $(filter EMSCRIPTEN,$(BUILD_TYPE_FOR_HOST)),embindmaker wasmbridgegen) \
```

定义：`static/Executable_wasmbridgegen.mk`（用 `sal salhelper unoidl codemaker`）

用法说明（`static/source/wasmbridgegen/wasmbridgegen.cxx:50-58`）—— 注意最后一句
```
  wasmbridgegen <cpp-output> <asm-output> <exp-output> <registries>

where each <registry> is '+' (primary) or ':' (secondary), followed by: either a
new- or legacy-format .rdb file, a single .idl file, or a root directory of an
.idl file tree.  For all primary registries, Wasm UNO bridge code is written to
<cpp-output>/<asm-output>, and to-be-exported exception RTTI symbols are written
to <exp-output>.
```

### 步骤 2 —— 枚举：读 UNO 注册表，只挑 SORT_EXCEPTION_TYPE

`static/source/wasmbridgegen/wasmbridgegen.cxx:671-698`（main）
```cpp
        rtl::Reference<TypeManager> mgr(new TypeManager);
        for (sal_uInt32 i = 3; i != args; ++i)
        {
            auto const & [ uri, primary ] = parseRegistryArgument(i);
            mgr->loadProvider(uri, primary);
        }
        ...
        for (auto const& prov : mgr->getPrimaryProviders())
            scan(mgr, prov->createRootCursor(), path, callSignatures, slotSignatures, rttis);
```

`:617-640`（scan：**唯一收集 rtti 的地方**）
```cpp
void scan(..., std::set<OString>& rttis)
{
        switch (ent->getSort())
        {
            case unoidl::Entity::SORT_MODULE:
                path.push_back(id);
                scan(..., path, ...);
                path.pop_back();
                break;
            case unoidl::Entity::SORT_EXCEPTION_TYPE:
                rttis.insert(computeRttiSymbol(path, id));
                break;
```

输入来自构建系统：`bridges/CustomTarget_gcc3_wasm.mk:20-30`
```make
$(gb_CustomTarget_workdir)/bridges/gcc3_wasm/generated-asm.s \
$(gb_CustomTarget_workdir)/bridges/gcc3_wasm/generated-cxx.cxx \
$(gb_CustomTarget_workdir)/bridges/gcc3_wasm/exports: \
        $(call gb_Executable_get_target_for_build,wasmbridgegen) \
        $(call gb_UnoApi_get_target,udkapi) \
        $(call gb_UnoApi_get_target,offapi)
	$(call gb_Executable_get_command,wasmbridgegen) \
        .../generated-cxx.cxx .../generated-asm.s .../exports \
        +$(call gb_UnoApi_get_target,udkapi) +$(call gb_UnoApi_get_target,offapi)
```
即输入是 **udkapi/offapi 合并后的 `.rdb` 注册表**，`+` 前缀 = primary。`parseRegistryArgument`（`:77-97`）也支持直接传 `.idl` 或 IDL 根目录。

### 步骤 3 —— 算符号名：Itanium mangling 的 `_ZTI` + 嵌套名

`:589-611`
```cpp
void appendRttiSymbolSegment(OStringBuffer& buffer, OUString const& id)
{
    OString s(OUStringToOString(id, RTL_TEXTENCODING_ASCII_US));
    buffer.append(OString::number(s.getLength()) + s);
}

OString computeRttiSymbol(std::vector<OUString> const& path, OUString const& id)
{
    OStringBuffer buf("__ZTI");
    if (!path.empty())
    {
        buf.append('N');
        for (auto const& i : path)
            appendRttiSymbolSegment(buf, i);
    }
    appendRttiSymbolSegment(buf, id);
    if (!path.empty())
        buf.append('E');
    return buf.makeStringAndClear();
}
```

对 `com.sun.star.uno.Exception`（path=[com,sun,star,uno], id=Exception）输出：
**`__ZTIN3com3sun4star3uno9ExceptionE`**

为什么是两个下划线：这一行写的是 **emscripten 的 JS 导出名**（= JS 侧名字），而 `jsGetExportedSymbol` 里取的是 `Module["_" + name]`，其中 `name` 是 C++ 符号 `_ZTIN...`。两侧对齐：`Module["_" + "_ZTIN..."]` = `Module["__ZTIN..."]` = 文件里那一行。

`:595` 同时对应 `cpp2uno.cxx` 里自己拼 C++ 符号名的那段（`OStringBuffer b("_ZTI")`，:100-110），两处 mangling 规则必须一致。

### 步骤 4 —— 写进 exports 清单（一行一个符号名）

`:1016-1021`
```cpp
        for (auto const& rtti : rttis)
        {
            expOut << rtti.getStr() << "\n";
        }
```

格式就是**纯文本、一行一个名字**，与静态部分拼接时可以直接 `cat`。

### 步骤 5 —— 进最终链接：`-s EXPORTED_FUNCTIONS=@文件`

合并：`desktop/CustomTarget_soffice_bin-emscripten-exports.mk:16-24`
```make
$(gb_CustomTarget_workdir)/desktop/soffice_bin-emscripten-exports/exports: \
        $(SRCDIR)/desktop/util/Executable_soffice_bin-emscripten-exports \
        $(gb_CustomTarget_workdir)/bridges/gcc3_wasm/exports
	# Prior to <...emscripten commit...> "Allow comments in response files. (#21330)" ...
	grep -v '^#' $(SRCDIR)/desktop/util/Executable_soffice_bin-emscripten-exports >$@
	cat $(gb_CustomTarget_workdir)/bridges/gcc3_wasm/exports >>$@
```
静态部分（`desktop/util/Executable_soffice_bin-emscripten-exports`，14 行）就是手写的 `_main` `_libreofficekit_hook` `_lok_preinit` `_malloc` `_free` 等。

链接：`desktop/Executable_soffice_bin.mk:93-97`
```make
$(call gb_Executable_get_linktarget_target,soffice_bin): \
    $(gb_CustomTarget_workdir)/desktop/soffice_bin-emscripten-exports/exports

$(eval $(call gb_Executable_add_ldflags,soffice_bin,\
	-s EXPORTED_FUNCTIONS=@$(gb_CustomTarget_workdir)/desktop/soffice_bin-emscripten-exports/exports -Wl$(COMMA)--whole-archive ...
```

**∴ 机制闭环**：真 type_info 对象被强制导出 → `jsGetExportedSymbol` 必成功 → `getRtti` 从不合成 → 抛/捕两侧指向同一个静态对象。

---

## 3. Emscripten 的异常/RTTI 编译开关

`solenv/gbuild/platform/EMSCRIPTEN_INTEL_GCC.mk`
- `:44` `gb_EMSCRIPTEN_EXCEPT = -fwasm-exceptions -s SUPPORT_LONGJMP=wasm`
- `:48-50`
```make
# Here we don't use += because gb_LinkTarget_EXCEPTIONFLAGS from com_GCC_defs.mk contains -fexceptions and
# gb_EMSCRIPTEN_EXCEPT already has -fwasm-exceptions
gb_LinkTarget_EXCEPTIONFLAGS = $(gb_EMSCRIPTEN_EXCEPT)
```
（即**赋值覆盖**掉默认的 `-fexceptions`，不是叠加）
- `:53` `gb_LinkTarget_CXXFLAGS += $(gb_EMSCRIPTEN_CPPFLAGS) $(gb_EMSCRIPTEN_EXCEPT)`
- `:59` 链接还加 `-sEXPORT_EXCEPTION_HANDLING_HELPERS`

默认值来源：`solenv/gbuild/platform/com_GCC_defs.mk:203-204`
```make
gb_LinkTarget_EXCEPTIONFLAGS := \
	-fexceptions
```

**全局搜索结论（`solenv/` `configure.ac` `bridges/`）：**
- `-frtti` / `-fno-rtti`：**0 处**。LO 从不显式开关 RTTI，用编译器默认（开）。
- `__GXX_MERGED_TYPEINFO_NAMES` / `_LIBCPP_TYPEINFO_COMPARISON_IMPLEMENTATION` / `_LIBCPP_TYPEINFO`：**0 处**。上游**没有**去改 libstdc++/libc++abi 的 typeinfo 比较实现。
- `-rdynamic` / `--export-dynamic`：**0 处**。
- `-fvisibility`：只有 `com_GCC_defs.mk:153-157` 的全局 `-fvisibility=hidden` / `-fvisibility-inlines-hidden`，**没有**给 UNO 桥单独开 `=default`。

即：**上游没有靠「改可见性 / 改名字合并 / 改比较语义」来解决，完全靠「导出表里有这个名字」。**

---

## 4. `--disable-dynamic-loading` 在上游的语义

### 4.1 定义与定性

`configure.ac:1655-1658`
```
AC_ARG_ENABLE(dynamic-loading,
    AS_HELP_STRING([--disable-dynamic-loading],
        [Disable any use of dynamic loading of code. Work in progress, use only if you are hacking on it.])
)
```

**上游自己标为 "Work in progress, use only if you are hacking on it"。** 也就是说：**上游没有把「全静态」当成受支持的产品形态**，只在 WASM 和部分嵌入式/移动目标上用它。

### 4.2 静态构建官方原话（最重要的一条）

`static/README.wasm.md`（原文，未改）
> FWIW: it's also possible to build an almost static Linux LibreOffice by just using
> `--disable-dynamic-loading --enable-customtarget-components`. System externals are still
> linked dynamically, but everything else is static.

**"almost static"、"System externals are still linked dynamically"** —— 上游的静态目标从来不追求「零 NEEDED / 零动态输入」。这正好解释为什么上游的 RTTI 合成路径从来没被真正暴露过（见 §5）。

### 4.3 配套开关：静态组件表

`configure.ac:2368-2371`
```
AC_ARG_ENABLE(customtarget-components,
    AS_HELP_STRING([--enable-customtarget-components],
        [Generates the static UNO object constructor mapping from the build.])
)
```
**强耦合**：`solenv/gbuild/LinkTarget.mk:1323-1325`
```make
ifeq ($(ENABLE_CUSTOMTARGET_COMPONENTS),TRUE)
$$(error ENABLE_CUSTOMTARGET_COMPONENTS just works with DISABLE_DYNLOADING)
```
（反了也要报错：`configure.ac:3571` 里 `ENABLE_CUSTOMTARGET_COMPONENTS=TRUE` 由 `--disable-dynamic-loading` 隐含开启。）

### 4.4 无动态加载时组件怎么找 —— 不是静态表查名字，而是「链接器的构造器映射」

`cppuhelper` 里的 `DISABLE_DYNLOADING` 分支（`grep` 全量结果）：

| 文件:行 | 作用 |
|---|---|
| `cppuhelper/source/paths.cxx:56` | `#if defined(DISABLE_DYNLOADING) && (defined(MACOSX) \|\| defined(_WIN32) \|\| defined(LINUX))` —— 库路径解析走另一套 |
| `cppuhelper/source/shlib.cxx:46` / `:252` | 正分支：**不做 dlopen/dlsym**，改用一个「静态映射」查 |
| `cppuhelper/source/shlib.cxx:72` / `:170` / `:371` | `#if !defined DISABLE_DYNLOADING` —— 正常加载路径 |
| `cppuhelper/source/servicemanager.cxx:317` | 解析 `.component` 文件时**跳过 `rtl::Uri::convertRelToAbs`**（静态构建 URI 不是相对路径） |
| `cppuhelper/source/servicemanager.cxx:1787` | `simplifyModule`（给 preload 打日志用）在静态下不编译 |
| `cppuhelper/source/servicemanager.cxx:1816-1818` | **`preloadImplementations()` 在静态构建下直接 `abort()`** |

`servicemanager.cxx:1813-1818` 原文：
```cpp
/// Used only by LibreOfficeKit when used by Online to pre-initialize
void cppuhelper::ServiceManager::preloadImplementations() {
#ifdef DISABLE_DYNLOADING
    abort();
#else
```

`shlib.cxx:46` 附近的「静态映射」是构建期生成的（`--enable-customtarget-components` = "static UNO object constructor mapping from the build"），机制是**把每个组件的构造函数指针编成一张表**，链接期填进 `cppu` 的 `getComponentContext` 路径，运行期按组件名/实现名查这张表 —— 不是「静态表里存 dlopen 参数」。

**有没有注释说静态构建需要额外做什么？**
只有上面 `README.wasm.md` 那一句「almost static + system externals still dynamic」。**除此之外，整个源码树里没有任何注释讨论「静态构建下 dlsym 查不到 typeinfo 怎么办」** —— 因为上游从没遇到过这个问题（它的「静态」始终留着系统库动态链接，且 WASM 侧用导出表把问题提前消掉了）。

---

## 5. 为什么我们的 0048 补丁无效（现在可以给出机制层解释）

1. **上游把 non-unique 位只用在 Apple ARM64**（`abi.cxx:114` 原始为 `#if defined MACOSX`）。这是 Apple ARM64 ABI 的「非唯一 RTTI 名字」约定：名字指针最高位置 1，意思是「这个名字实例不唯一，比较请用字符串」。
2. 它生效的前提是 **libc++abi 的比较函数走进 `use_strcmp` 分支**。而 `use_strcmp` 是由**抛出的 type_info 自身**是否被标记为「非唯一」决定的，只在 `is_equal(<两方>)` 这一层起作用。
3. 但 `can_catch` 对**类继承**的判定不是一次名字比较，而是逐层走基类链（`__si_class_type_info::search_below_dst` / `has_unambiguous_public_base`），每一层拿 `__base_type` 去和 catch 子句的 type_info 比。
4. 我们打标记的是**合成对象的 name 指针**，而 catch 子句用的是**编译期静态 type_info 对象**（名字指针不带标记）。两边一个「带标记名字 + 堆对象」，一个「不带标记名字 + 静态对象」——`use_strcmp` 的判定在两方不对称，且基类链上的每一层合成对象都是新的堆对象，比较仍然逐层断。
5. 更根本的：**修比较是治症状**。上游的思路是「让合成路径根本不发生」，一次消掉所有层级的比较问题。

**证据补充（我方静态产物实测，只读，未改构建产物）：**

产物 `native-ohos-v6-zig/instdir/program/soffice.bin`（2,434,842,920 B）：
```
readelf -h : Type: EXEC (Executable file)   Machine: AArch64
readelf -d : There is no dynamic section in this file.
readelf -S : 有 .symtab (1,584,771 条符号) / .strtab，无 .dynsym
```
符号字符串实测（`grep -ao <mangled> soffice.bin | wc -l`，用正确的 `com::sun::star` mangling）：
```
_ZTIN3com3sun4star3uno9ExceptionE            1     ← 基类真 type_info 存在（被 catch 子句引用，链接成功即已定义）
_ZTIN3com3sun4star3uno12RuntimeExceptionE    0     ← 派生异常真 type_info 根本没被生成
_ZTIN3com3sun4star6helper12IOExceptionE      0
```
对照：`com.sun.star.uno.Exception` 字符串出现 3049 次（typelib 名字，说明 grep 有效）、`St9bad_alloc` 4 次、`St13runtime_error` 3 次（libc++ 自己的 typeinfo 有）。

**三条硬结论：**
- **没有 `.dynsym` ⇒ `dlopen(nullptr)+dlsym` 在本产物上不可能成功**（`dlopen` 在纯静态 EXEC 上本来也不可用）。
- **`getRtti` 因此 100% 走合成分支**（动态构建上这条分支基本是死代码，所以上游的缺陷从未暴露）。
- **派生异常的真 type_info 压根没被 emit**（没有任何 TU odr-use 它们的 `typeid`）—— 这既解释了为什么合成路径必被触发，也说明**「查表返回真对象」方案里，表本身就是让真对象被 emit 的手段**（对表项取 `&typeid(T)` 就 odr-use 了它）。

---

## 6. 能不能照搬到 musl 静态？—— 能，而且比预想的小

### 6.1 先明确 `getRtti` 的契约（决定表里存什么）

**返回类型：`std::type_info*`。唯一消费者是 `__cxa_throw` 的第二个参数。**

`gcc3_linux_aarch64/abi.cxx:316-330`
```cpp
void raiseException(uno_Any * any, uno_Mapping * mapping) {
    typelib_TypeDescription * td = nullptr;
    TYPELIB_DANGER_GET(&td, any->pType);
    ...
    void * exc = __cxxabiv1::__cxa_allocate_exception(td->nSize);
    uno_copyAndConvertData(exc, any->pData, td, mapping);
    uno_any_destruct(any, nullptr);
    std::type_info * rtti = getRtti(*td);
    TYPELIB_DANGER_RELEASE(td);
    __cxxabiv1::__cxa_throw(exc, rtti, deleteException);
}
```
全桥里 `getRtti` 的调用点只有两处：上面这处 + 合成时的递归（`abi.cxx:136`）。**没有任何地方把 type_info 用于别途**（`deleteException` / `mapException` 走的是 `exceptionType->name()` → `toUnoName()` → typelib 按名查，与 type_info 指针无关）。

⇒ **表里存 `const std::type_info*` 即可，直接用 `&typeid(T)`。**

### 6.2 合成对象的「结构」不是问题，「身份」才是问题

`__si_class_type_info` 的构造在我们的构建里是 LO 自己的声明（`generated config_host/config_cxxabi.h`：`HAVE_CXXABI_H_SI_CLASS_TYPE_INFO 0`、`HAVE_CXXABI_H_CLASS_TYPE_INFO 0`），见 `abi.hxx:52-70`：
```cpp
#if !HAVE_CXXABI_H_SI_CLASS_TYPE_INFO
namespace __cxxabiv1 {
class __si_class_type_info: public __class_type_info {
public:
    __class_type_info const * __base_type;
    explicit __si_class_type_info(char const * n, __class_type_info const *base):
        __class_type_info(n), __base_type(base) {}
```
布局与 libc++abi 的 `private_typeinfo.h` 一致；构造时 vptr 指向的 vtable 符号 `_ZTVN10__cxxabiv117__si_class_type_infoE` 由 libc++abi 提供，**所以 `can_catch` 的虚派发是正常的**。合成的对象「功能上」没问题，**唯一坏的是身份**（指针/名字与 catch 侧不同）。

⇒ **不需要去伪造结构，只需要把身份换成真对象。**

### 6.3 最小可行补丁（推荐先做这个）

关键洞察：**`catch (const css::uno::Exception&)` 只需要基类链的最底端是真对象。** 派生异常类型的合成对象即使身份是假的，`can_catch` 也会沿 `__base_type` 往下走，只要走到某一层时 `__base_type` 与 catch 子句的 type_info 是**同一个静态对象**，就命中。

所以只改 `getRtti`：查表命中就返回真对象；未命中继续合成（递归会自然降到真基类）。

```cpp
// abi.cxx 里加：几行表 + 查表
namespace {
struct RttiEntry { char const* mangledName; std::type_info const* ti; };
RttiEntry const kRttiTable[] = {
  { "N3com3sun4star3uno9ExceptionE",        &typeid(::com::sun::star::uno::Exception) },
  { "N3com3sun4star3uno12RuntimeExceptionE",&typeid(::com::sun::star::uno::RuntimeException) },
  // ... 其余根异常
};
}
```
在 `if (rtti == nullptr) {` 之后、`strdup` 之前插：
```cpp
            if (char const* n = sym.getStr() + std::strlen("_ZTI")) {
                for (auto const& e : kRttiTable)
                    if (std::strcmp(e.mangledName, n) == 0) { rtti = const_cast<std::type_info*>(e.ti); break; }
            }
```
覆盖范围：`uno::Exception` + 其直接派生（`RuntimeException`、`helper::IOException`…）。**`_ZTIN3com3sun4star3uno9ExceptionE` 在我们的静态产物里已经存在**（§5 实测），所以连「强制 emit」都不必担心它。

**代价**：`catch (const RuntimeException&)` 这类**派生类型直接 catch** 仍然不命中（需要表里有该派生类型）。若只要修「基类 catch」，这个版本就够。

### 6.4 完整版：照抄 `wasmbridgegen` 做构建期生成表（推荐作为终态）

把 `wasmbridgegen` 的枚举循环（§2 步骤 2/3）复用到我们的构建里，产出一个 C++ 文件：

```cpp
// 自动生成，勿手改
#include <com/sun/star/uno/Exception.hpp>
#include <com/sun/star/uno/RuntimeException.hpp>
/* ... 每个异常一个 include ... */
static const loohos::RttiEntry kRttiTable[] = {
  { "N3com3sun4star3uno9ExceptionE",        &typeid(::com::sun::star::uno::Exception) },
  { "N3com3sun4star3uno12RuntimeExceptionE",&typeid(::com::sun::star::uno::RuntimeException) },
  ...
};
```

三种落地方式，按改动量从小到大：
1. **给 `wasmbridgegen` 加第 4 个输出**（它已经有 cpp/asm/exports 三个输出通道，加一个 `rtti-table.cxx` 是纯增量），再在 `bridges/Library_cpp_uno.mk` 的 `gcc3_linux_aarch64` 分支里 `gb_Library_add_generated_exception_objects` 引进来。**注意：`wasmbridgegen` 只在 `BUILD_TYPE_FOR_HOST == EMSCRIPTEN` 才被注册**（`pre_BuildTools.mk:19`），我们得把这个条件放宽成「也要」。
2. 写一个独立小工具（复用 `unoidl` + `codemaker` 库，约 200 行，几乎是 `wasmbridgegen` 的裁剪版）。
3. 用现成的 `unoidl-read`/`cppumaker` 产物 + 脚本生成（最脆，不推荐）。

**输入不用新建**：`udkapi`/`offapi` 的 `.rdb` 或 IDL 树在构建里已有（`gb_UnoApi_get_target`）。

### 6.5 需要提前确认/可能有坑的点

1. **`&typeid(T)` 会 odr-use 并 emit 真 typeinfo** —— 这正是我们要的副作用（§5 已证派生异常现在 0 emit）。但要确认这些 typeinfo 在最终静态链接里**合并成单一副本**（weak 符号 + `-fvisibility=hidden` 在单链接单元内仍会合并；风险低，但要用 `nm` 验一次：表生成后重新 `grep -ao _ZTIN3com...` 应变成「每个类型 1 条」且地址与表项一致）。
2. **不要在表里放 `const` 修饰导致的类型不匹配**：`typeid(T)` 返回 `std::type_info const&`，`__cxa_throw` 要 `std::type_info*`，需 `const_cast`（上游合成路径本来也是把 `strdup` 的可写指针塞进去，等价）。
3. **递归顺序**：查表必须在 `strdup`/`assert(type.eTypeClass == EXCEPTION)` 之前，否则非异常类型（`SORT_STRUCT` 等）会误入。
4. **别碰 `#if defined MACOSX` 那处补丁**：先把 0048 撤掉再上查表方案，两者叠加会让人误判（且 non-unique 名字指针会让 `strcmp(e.name, n)` 失配 —— 因为 n 的最高位被打过标记，**这是 0048 与查表方案直接冲突的技术点**，必须先删 0048）。
5. **`-fvisibility=hidden` 无碍**：静态单链接内 weak 合并即可，不需要 `-rdynamic`。

### 6.6 与 WASM 的差异（为什么不能 1:1 照抄）

| | WASM | musl 静态 ELF |
|---|---|---|
| 「查得到」的机制 | WASM 导出表（链接期可控，`EXPORTED_FUNCTIONS`） | **无**（无 `.dynsym`，`dlopen` 不可用） |
| 上游解法 | 强制导出真 typeinfo，运行期按名查导出表 | **不存在**（上游没做过全静态 ELF） |
| 我们能搬的 | ①「构建期枚举异常类型」的代码生成器 ②「让查表命中真对象」的设计思想 | 同左，但**查表必须在进程内**（不能靠符号表） |
| 搬不了的 | `jsGetExportedSymbol` / `EXPORTED_FUNCTIONS` 这一层 | — |
| 额外好处 | 无 | 静态链接下 **catch 侧与表项天然是同一副本**，比 WASM 的「导出名查找」更强 |

---

## 7. 上游 vs 我们：谁该做什么（明确区分）

| 问题 | 上游有处理吗 | 证据 |
|---|---|---|
| 静态/无 dlsym 下 `getRtti` 查不到 typeinfo | **WASM 有处理**（构建期导出表）；**Linux 全静态没有处理**（不存在这个形态） | §2 五步链路；`README.wasm.md` 的 "almost static" |
| `can_catch` 逐层指针比较导致基类 catch 失败 | **没有处理**（不需要，因为不让合成路径触发） | §3：`__GXX_MERGED_TYPEINFO_NAMES` 等 0 处命中 |
| iOS 无 dlopen 的替代机制 | **不存在**，iOS 就是 dlopen+dlsym | `gcc3_ios/except.cxx:162,197` |
| Apple ARM64 non-unique 位 | **有**（`#if defined MACOSX`） | `abi.cxx:114` |
| 静态构建的组件发现 | **有**（`--disable-dynamic-loading` + `--enable-customtarget-components` 的 constructor mapping） | §4 |
| 静态构建需要「额外做什么」的文档 | **只有一句**："almost static… System externals are still linked dynamically" | `README.wasm.md` |
| 全静态 ELF（零 NEEDED/INTERP）的 UNO 异常 | **上游完全没有这个形态**，没有先例 | 全树无相关注释/分支 |

**最终判断：WASM 的「导出表」这一半搬不过来；但 `wasmbridgegen` 的「构建期枚举 + 生成表」这一半可以照抄，且恰好能同时解决「真 typeinfo 没被 emit」和「身份不一致」两个问题。我们不是在自己发明，是在把上游为 WASM 造的工具换个输出目标复用。**

---

## 附：完整文件清单（便于复核）

```
bridges/source/cpp_uno/gcc3_wasm/cpp2uno.cxx:32-38, 81-148, 176, 191-198
bridges/source/cpp_uno/gcc3_wasm/abi.cxx, abi.hxx
bridges/source/cpp_uno/gcc3_linux_aarch64/abi.cxx:76-151, 316-330
bridges/source/cpp_uno/gcc3_linux_aarch64/abi.hxx:52-70
bridges/source/cpp_uno/gcc3_linux_x86-64/rtti.cxx:266 / except.cxx:179
bridges/source/cpp_uno/gcc3_ios/except.cxx:162, 197, 219-252
bridges/source/emscriptencxxabi/cxxabi.cxx  (toUnoName)
include/bridges/emscriptencxxabi/cxxabi.hxx
bridges/CustomTarget_gcc3_wasm.mk:20-30
bridges/Library_cpp_uno.mk:85-95
static/source/wasmbridgegen/wasmbridgegen.cxx:50-58, 589-611, 617-640, 671-698, 1016-1021
static/Executable_wasmbridgegen.mk
static/README.wasm.md
desktop/CustomTarget_soffice_bin-emscripten-exports.mk:16-24
desktop/Executable_soffice_bin.mk:93-97
desktop/util/Executable_soffice_bin-emscripten-exports
solenv/gbuild/platform/EMSCRIPTEN_INTEL_GCC.mk:44-59
solenv/gbuild/platform/com_GCC_defs.mk:203-204
solenv/gbuild/extensions/pre_BuildTools.mk:19
solenv/gbuild/LinkTarget.mk:1323-1325
configure.ac:1655-1658, 2368-2371, 3571
cppuhelper/source/shlib.cxx:46, 72, 170, 252, 371
cppuhelper/source/paths.cxx:56
cppuhelper/source/servicemanager.cxx:317, 1787, 1816-1818
config_host/config_cxxabi.h.in (及 native-ohos-v6-zig/config_host/config_cxxabi.h 实际生成值)
```
