# 0046：禁用 USE_DOUBLE_MMAP，让 UNO 桥走匿名 mmap + mprotect 路径

对象：LibreOffice core 26.8.0.3 @ `bce0998af`（`~/libreoffice-ohos/dsh-libreoffice-kit/.build/core-v1`）

## 1. 因果链（全部 file:line 实证）

**现象**：UNO 桥创建失败（`createBlock` 返 false → `std::bad_alloc` / 桥不可用）。

1. `bridges/inc/vtablefactory.hxx:31-36`
   ```c
   #if defined(LINUX) || defined(OPENBSD) || ... || defined(HAIKU)
   #define USE_DOUBLE_MMAP      // ← Linux 无条件下定义，configure 无开关
   #endif
   ```
   `USE_DOUBLE_MMAP` 只在这一处定义（`git grep -ln USE_DOUBLE_MMAP` = 本头文件 + 2 个 cpp2uno + vtablefactory.cxx），
   **不在 `config_host.mk` / `config_global.h` 里**，没有 `--disable-double-mmap` 这类 configure 选项。
2. `bridges/source/cpp_uno/shared/vtablefactory.cxx:246-325` = 唯一被编译的 `createBlock`
   （`#ifdef USE_DOUBLE_MMAP` 分支）：
   - `:255` 先试 `block.start = block.exec = rtl_arena_alloc(m_arena, &block.size)`
   - 失败后 `:277` `mkstemp()` → `:307` `mmap(PROT_READ|PROT_WRITE, MAP_SHARED, fd)`
   - **`:311` `mmap(PROT_READ|PROT_EXEC, MAP_SHARED, fd)` ← 文件背书 PROT_EXEC**
   - `:312-313` 该死 → `block.exec = nullptr`；`:317` 判 `block.start && block.exec && block.fd != -1` 不成立
     → `freeBlock` → 换目录重试一次 → `:324` `return (block.start != nullptr && block.exec != nullptr)` = **false**
3. `vtablefactory.cxx:355-360` 里 `createBlock` 失败即 `throw std::bad_alloc()` → UNO 桥不可用。
4. 设备实测：**文件背书 `PROT_EXEC` = EACCES(13)**，`memfd + PROT_EXEC` = EACCES(13)；
   但 **匿名 `mmap(RW)` + `mprotect(RWX)` = PASS，并真跑通生成代码**。

**编译证据**（不是推断）：`workdir/CxxObject/bridges/source/cpp_uno/shared/vtablefactory.o`
（15:33，562368 B）里 `strings` 命中 `/.execoooXXXXXX`、`mkstemp("%s") failed: %s`
——这两个字面量只存在于 double-mmap 分支（`vtablefactory.cxx:277-278`），
证明当前产物确实编的是双映射那版。

## 2. 禁用后走哪条分支（回答 lead 的第 2 问）

`users 分支` = `vtablefactory.cxx:338-349`：

```c
#else
bool VtableFactory::createBlock(Block &block, sal_Int32 slotCount) const
{
    block.size = getBlockSize(slotCount);              // :341 含槽位 + 代码区（getBlockSize 无 #ifdef）
    block.start = rtl_arena_alloc(m_arena, &block.size); // :342
    return block.start != nullptr;
}
void VtableFactory::freeBlock(Block const & block) const {
    rtl_arena_free(m_arena, block.start, block.size);
}
#endif
```

**这块内存可执行吗？—— 可执行，而且正是实测通过的那条。** 三条证据：

1. `vtablefactory.cxx:202-205`：`VtableFactory` 构造时
   `rtl_arena_create("...VtableFactory", sizeof(void*), 0, nullptr, allocExec, freeExec, 0)`
   ——**arena 的 source 分配器就是 `allocExec`**。
2. `sal/rtl/alloc_arena.cxx:425-461` `rtl_arena_segment_create()`：
   ```c
   if (arena->m_source_alloc) {
       ...
       span->m_addr = (arena->m_source_alloc)(arena->m_source_arena, &(span->m_size));
   ```
   `m_source_alloc` 在 `alloc_arena.cxx:632-633` 由 `rtl_arena_activate()` 绑定（= 上面传的 `allocExec`）。
3. `vtablefactory.cxx:62-113` `allocExec()`：
   `:102` `mmap(nullptr, n, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANON, -1, 0)`
   → `:107` `mprotect(p, n, PROT_READ|PROT_WRITE|PROT_EXEC)`
   → **返回的就是 RWX 匿名页**。拿不到就返回 nullptr（arena 分配失败）。

补充：`getBlockSize()`（`cpp2uno.cxx:513-517`）**没有** `#ifdef USE_DOUBLE_MMAP`，
所以单映射块里仍然预留了 `slotCount * codeSnippetSize`（每片段 32 B，`:478-501`）的代码区，
`createVtables` 里 `codeBegin`/`code` 就在这同一条映射内前移，`writetoexecdiff` 恒为 0
（`cpp2uno.cxx:538-546`），槽位直接指向同一映射里的片段 —— 写和跑是同一块 RWX 内存。

**结论：禁用后不需要额外 mprotect**（第 4 问的答案是"否"）：`allocExec` 已经对每个 arena
chunk 做过 `mprotect(RWX)`，且是按页对齐后 `*size = n` 回报的。

## 3. `rtl_arena_alloc` 的内存来源（第 3 问）

- 公开 API：`include/rtl/alloc.h` `rtl_arena_create(name, quantum, quantum_cache_max,
  source_arena, source_alloc, source_free, nFlags)`。**`nFlags` 在实现里是
  `SAL_UNUSED_PARAMETER`（`alloc_arena.cxx:613-619`）—— LO 没有"可执行 arena"这类开关**，
  唯一决定保护位的就是你传的 `source_alloc`。
- `rtl_arena_alloc`（`alloc_arena.cxx` 内）：先在 freelist 找空闲段，
  否则 `rtl_arena_segment_create` → **有 `source_alloc` 就用它**；没有才回落到
  `rtl_machdep_alloc()`，后者 `alloc_arena.cxx:986` 是 `mmap(PROT_READ|PROT_WRITE)`
  ——**不可执行**。所以「VtableFactory 必须自己带 allocExec」是这条链能成立的关键，
  而代码正是这么写的。
- 段大小：`allocExec` 会 `RTL_MEMORY_P2ROUNDUP` 到 64 KiB 粒度并按页 mprotect，
  子分配按 `quantum = sizeof(void*) = 8` 对齐。

## 4. 补丁内容与选择理由

改 1 个文件 1 处：`bridges/inc/vtablefactory.hxx`（+23/−0，hunk 起 32）——
把 `#define USE_DOUBLE_MMAP` 换成「默认关 + 可选开」：

```c
#if defined(LO_ENABLE_DOUBLE_MMAP)
#define USE_DOUBLE_MMAP
#elif !defined(__linux__) || defined(ANDROID)
#define USE_DOUBLE_MMAP     /* BSD/HAIKU/Android 保持上游行为 */
#endif
```

**为什么不用 `-DLO_DISABLE_DOUBLE_MMAP` 这种「编译期传 flag」的形态**（回答 lead 的"编译侧怎么传"）：

1. **ODR 一致性**：`USE_DOUBLE_MMAP` 会改变 `VtableFactory::Block` 的**内存布局**
   （多出 `void* exec` + `int fd`）。这个头被 `bridges/inc/cppinterfaceproxy.hxx`、
   各 arch 的 `cpp2uno.cxx`、`shared/{vtablefactory,cppinterfaceproxy}.cxx` 等包含。
   只给某个库加 `-D` 会导致同一 `Block` 在不同 TU 里 sizeof 不同 → 跨 TU 传 Block 时栈/堆错位，
   属于最难查的一类崩溃。改成头文件里的默认值，**所有 TU 天然一致**，零 flag、零 reconfigure。
2. **不改构建系统**：`config_host.mk` 是 configure 生成物，改它需要重跑 configure（8h 作业的前置）；
   `gb_Library_add_defs` 只作用于单库，回到第 1 条的 ODR 风险。
3. **可逆**：要恢复上游行为，整树加 `-DLO_ENABLE_DOUBLE_MMAP` 即可（第一分支优先）。
4. 用编译器内建的 `__linux__` 而不是 LO 的 `LINUX` 宏做判据（`LINUX` 由
   `gb_OSDEFS` 在构建命令行注入，不在 config_host 头里，本机 grep 全树无 `#define LINUX`），
   避免"宏没定义 → 补丁静默失效"。
5. 明确**不**用 `__OHOS__`（本构建不定义它，社区补丁全线失效的根因）。

## 5. 验证状态

- 本机与真树 `git apply --check`：**OK**（rc=0，见 README）
- 反向应用检查：OK
- **编译验证：未做**（改的是头文件，需在构建环境里编 `gcc3_uno` 的 ~10 个 TU 才算验证；
  按增量重编 5–20 分钟可完成）。风险已评估：所有 `block.exec` / `block.fd` /
  `writetoexecdiff` 引用点（vtablefactory.cxx:252-335、379-392；cpp2uno.cxx:539,545,560,565,572）
  全部在 `#ifdef USE_DOUBLE_MMAP` 内，见下表；无未受保护的引用。

| 文件 | 行 | 是否受 #ifdef 保护 |
|---|---|---|
| `shared/vtablefactory.cxx` | 252,255,277,279,293,297,303,304,307,311,312,313,317,324,329,334,335 | 是（246-349 的 double 分支） |
| `shared/vtablefactory.cxx` | 380,391 | 是（各自 `#ifdef`） |
| `gcc3_linux_aarch64/cpp2uno.cxx` | 539,545,560,565,572 | 是（536-578 的 `#ifdef`/`#ifndef`） |
| `inc/cppinterfaceproxy.hxx`、`shared/cppinterfaceproxy.cxx` | 仅 include 头，不引用这些成员 | — |
