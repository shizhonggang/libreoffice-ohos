/* -*- tab-width: 4; indent-tabs-mode: nil; fill-column: 100 -*-
 * LibreOffice AArch64 UNO bridge: static vtable snippet table (AirWord 0044 形态)
 *
 * 【状态：暂缓 · 仅 HAP/appspawn 上下文需要】我们的执行上下文 hishell_hap 里
 * 匿名 RWX mmap 与 mprotect(PROT_EXEC) 都通过（2026-11-27 实测），主路 JIT 可用，
 * 因此这张表当前不进构建。若将来必须跑在 app 沙箱（全禁 exec）里再启用。
 *
 * 条目布局 = [functionIndex][vtableOffset/8]，定长 12 字节：
 *     movz x9, #functionIndex
 *     movz x10, #(vtableOffset)      // 字节偏移，必须是 8 的倍数、< 512
 *     b    vtableSlotCall            // 同库内 PC 相对跳转，无需重定位
 * 与 cpp2uno.cxx 里
 *     __vtableSnippetBase + (fi * VSNIP_VO_MAX + vo/8) * 12
 * 一一对应；界格 512x64 = 32768 项 x 12 B = 393216 B。
 *
 * 用 .rept + .set 生成（zig/clang 内置汇编器实测接受），文件小且可审计；
 * 等价显式展开版由同目录 gen_vtablesnippets.py 产出，可用 diff 交叉验证。
 * 已实测：zig cc -target aarch64-linux-musl -c 该文件 -> __vtableSnippetBase
 *         符号大小 0x60000 = 393216 字节（2026-11-27，见 README）。
 */
    .arch armv8-a
    .text
    .balign 4
    .globl __vtableSnippetBase
    .hidden __vtableSnippetBase
    .type __vtableSnippetBase, %function
__vtableSnippetBase:
    .set fi, 0
    .rept 512
      .set vo, 0
      .rept 64
        movz x9, #fi
        movz x10, #(vo*8)
        b vtableSlotCall
        .set vo, vo+1
      .endr
      .set fi, fi+1
    .endr
    .size __vtableSnippetBase, .-__vtableSnippetBase
    .section .note.GNU-stack, "", @progbits
