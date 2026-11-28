#!/usr/bin/env python3
"""Generate vtablesnippets.s (explicit, 32768 entries x 3 instructions).
Grid must stay in sync with cpp2uno.cxx: VSNIP_FI_MAX=512, VSNIP_VO_MAX=64, entry=12 bytes.
Usage: python3 gen_vtablesnippets.py > vtablesnippets.s
The compact equivalent (.rept/.set form) is shipped as vtablesnippets.s; diff the
assembled objects to cross-check.
"""
FI_MAX, VO_MAX = 512, 64

print("    .arch armv8-a")
print("    .text")
print("    .balign 4")
print("    .globl __vtableSnippetBase")
print("    .hidden __vtableSnippetBase")
print("    .type __vtableSnippetBase, %function")
print("__vtableSnippetBase:")
print("    .set fi, 0")
for fi in range(FI_MAX):
    for vo in range(VO_MAX):
        print(f"    movz x9, #{fi}")
        print(f"    movz x10, #{vo*8}")
        print("    b vtableSlotCall")
print("    .size __vtableSnippetBase, .-__vtableSnippetBase")
print('    .section .note.GNU-stack, "", @progbits')
