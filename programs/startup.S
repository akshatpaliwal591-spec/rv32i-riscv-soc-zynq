/* =============================================================
 * startup.S  –  Minimal RISC-V startup file
 * =============================================================
 * PURPOSE:
 *   A C program can't just start running from address 0. The
 *   processor has no OS to set up the stack pointer or zero out
 *   registers. This file does exactly that before calling main().
 *
 * WHY IS THIS NEEDED? (Interview talking point)
 *   In a real embedded system, a "crt0" (C RunTime zero) file
 *   performs this job. We write our own minimal version because:
 *     1. We are running "bare-metal" – there is no OS.
 *     2. Our linker.ld defines a stack area; we must point sp to it.
 *     3. C assumes the .bss section (un-initialized globals) is
 *        zeroed at startup. We clear it here.
 * =============================================================*/

    .section .text
    .global _start
    .global main

_start:
    /* Set stack pointer to top of data memory (0x3FF * 4 = 0xFFC) */
    lui  sp, 0
    addi sp, sp, 0x3FC   /* stack pointer = 0x3FC (top of 1KB DMEM) */

    /* Zero out all general-purpose registers for clean state */
    addi x1,  x0, 0
    addi x2,  x0, 0
    addi x3,  x0, 0
    addi x4,  x0, 0
    addi x5,  x0, 0
    addi x6,  x0, 0
    addi x7,  x0, 0
    addi x8,  x0, 0
    addi x9,  x0, 0
    addi x10, x0, 0
    addi x11, x0, 0
    addi x12, x0, 0
    addi x13, x0, 0
    addi x14, x0, 0
    addi x15, x0, 0
    addi x16, x0, 0
    addi x17, x0, 0
    addi x18, x0, 0
    addi x19, x0, 0
    addi x20, x0, 0
    addi x21, x0, 0
    addi x22, x0, 0
    addi x23, x0, 0
    addi x24, x0, 0
    addi x25, x0, 0
    addi x26, x0, 0
    addi x27, x0, 0
    addi x28, x0, 0
    addi x29, x0, 0
    addi x30, x0, 0
    addi x31, x0, 0

    /* Call main() – where our C code lives */
    jal  ra, main

    /* Halt: if main() returns, loop forever */
_halt:
    jal  x0, _halt
