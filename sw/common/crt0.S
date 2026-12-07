/* =====================================================================
 * crt0.S  -  Phase 8: C runtime start-up ("C RunTime zero")
 * =====================================================================
 * Runs before main(). The hardware only gives us: PC = 0 after reset,
 * all registers 0. C needs more than that:
 *
 *   1. jump to the address the code was LINKED for (0x0800_0000)
 *   2. gp = __global_pointer$   (linker relaxation uses gp-relative
 *                                accesses to small globals)
 *   3. sp = top of RAM          (C keeps locals and return addresses
 *                                on the stack)
 *   4. mtvec = _trap_default    (an unexpected trap reports itself
 *                                instead of running off into garbage)
 *   5. copy .data from ROM to RAM (initialised globals: their start
 *                                values are stored in ROM, but the
 *                                variables must be writable)
 *   6. zero .bss                (C promises uninitialised globals = 0)
 *   7. call main, then report its return value through TOHOST
 *
 * Why step 1: the IMEM is visible twice. Instruction fetch ignores the
 * upper PC bits, so the CPU starts at 0x0000_0000, but the data bus sees
 * the same IMEM at 0x0800_0000 (0x0000_0000 is the SRAM). The program is
 * linked at 0x0800_0000 so that AUIPC-relative addresses of constants
 * point at the IMEM data port. lui+jalr is an absolute jump, so after it
 * the PC is in the 0x0800_0000 alias and every AUIPC is correct.
 * ===================================================================== */

    .section .text.init, "ax", @progbits
    .globl  _start
_start:
    lui     t0, %hi(1f)
    jalr    zero, %lo(1f)(t0)
1:
    /* gp must be set with relaxation off, or the assembler would turn
     * "la gp, __global_pointer$" into "addi gp, gp, 0" (gp-relative!) */
    .option push
    .option norelax
    la      gp, __global_pointer$
    .option pop
    la      sp, __stack_top
    la      t0, _trap_default
    csrw    mtvec, t0

    /* copy .data: ROM image [__data_load] -> RAM [__data_start, __data_end) */
    la      a0, __data_load
    la      a1, __data_start
    la      a2, __data_end
2:  bgeu    a1, a2, 3f
    lw      t0, 0(a0)
    sw      t0, 0(a1)
    addi    a0, a0, 4
    addi    a1, a1, 4
    j       2b

    /* zero .bss */
3:  la      a1, __bss_start
    la      a2, __bss_end
4:  bgeu    a1, a2, 5f
    sw      zero, 0(a1)
    addi    a1, a1, 4
    j       4b

5:  li      a0, 0                   /* argc = 0, argv = NULL */
    li      a1, 0
    call    main
    /* fall through: exit(main's return value) */

/* ---------------------------------------------------------------------
 * void _exit(int status)  -  never returns
 *   status 0  -> TOHOST = 1             (PASS)
 *   status n  -> TOHOST = (n << 1) | 1  (FAIL in test n)
 * Waits for the UART to finish sending first, so the last printf()
 * characters are on the wire before the testbench / PS sees "done".
 * --------------------------------------------------------------------- */
    .globl  _exit
    .type   _exit, @function
_exit:
    li      t1, 0x00010000          /* UART_BASE */
6:  lw      t2, 4(t1)               /* STATUS */
    andi    t2, t2, 1               /* TX_BUSY */
    bnez    t2, 6b
    li      t2, 1
    beqz    a0, 7f
    slli    t2, a0, 1
    ori     t2, t2, 1
7:  li      t1, 0x00030000          /* TOHOST */
    sw      t2, 0(t1)
8:  j       8b
    .size   _exit, . - _exit

/* ---------------------------------------------------------------------
 * Default trap handler: any trap the program did not ask for ends the
 * run with status 0x100 + mcause[7:0]  (0x8xx for interrupts), i.e.
 * TOHOST = ((0x100 + cause) << 1) | 1. mepc is left in s11 for a
 * debugger / waveform.
 * --------------------------------------------------------------------- */
    .align  2
    .globl  _trap_default
    .weak   _trap_default
_trap_default:
    csrr    s11, mepc
    csrr    a0, mcause
    srli    t0, a0, 31              /* 1 for an interrupt */
    slli    t0, t0, 11              /* -> 0x800 */
    andi    a0, a0, 0xff
    ori     a0, a0, 0x100
    or      a0, a0, t0
    j       _exit
