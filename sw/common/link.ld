/* =====================================================================
 * link.ld  -  Phase 8 linker script
 * =====================================================================
 * Two memories, as the SoC sees them on the DATA bus:
 *
 *   ROM  0x0800_0000  16 KB  the IMEM (code, constants, .data image)
 *   RAM  0x0000_0010  16 KB  the AXI SRAM (variables + stack)
 *
 * The CPU fetches instructions from the same IMEM at 0x0000_0000 after
 * reset; crt0.S jumps to the 0x0800_0000 alias first.
 *
 * VMA vs LMA: .data RUNS in RAM (VMA) but its start values are STORED in
 * ROM (LMA, "AT> ROM"). crt0 copies LMA -> VMA before main().
 *
 * RAM starts at 0x10, not 0x0: a variable at address 0 would compare
 * equal to NULL, and GCC assumes no object lives there.
 * ===================================================================== */

OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    ROM (rx)  : ORIGIN = 0x08000000, LENGTH = 16K
    RAM (rwx) : ORIGIN = 0x00000010, LENGTH = 16K - 16
}

__min_stack = 1K;

SECTIONS
{
    .text : {
        KEEP(*(.text.init))          /* crt0 MUST be IMEM word 0 */
        *(.text .text.*)
    } > ROM

    .rodata : ALIGN(4) {
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
    } > ROM

    .data : ALIGN(4) {
        __data_start = .;
        *(.data .data.*)
        . = ALIGN(8);
        /* gp points 2 KB into the small-data area: a 12-bit signed
         * offset from gp then reaches 4 KB of globals in ONE instruction */
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.*)
        . = ALIGN(4);
        __data_end = .;
    } > RAM AT> ROM
    __data_load = LOADADDR(.data);

    .bss (NOLOAD) : ALIGN(4) {
        __bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > RAM

    __heap_start = .;
    __stack_top  = ORIGIN(RAM) + LENGTH(RAM);   /* 0x4000, grows down */
    __rom_end    = __data_load + SIZEOF(.data);

    ASSERT(__stack_top - __bss_end >= __min_stack, "RAM full: less than 1 KB left for the stack")

    /DISCARD/ : { *(.comment) *(.note .note.*) *(.eh_frame*) }
}
