/* =============================================================
 * linker.ld  –  Linker Script for bare-metal RISC-V simulation
 * =============================================================
 * PURPOSE:
 *   The linker needs to know WHERE in the address space to place
 *   each section of the compiled program.
 *
 * WHY IS THIS NEEDED? (Interview talking point)
 *   A standard computer has an OS that loads your binary anywhere
 *   in memory. Our CPU has no OS. The Instruction Memory starts at
 *   address 0x00000000 and our Data Memory is a separate module.
 *   This script forces the linker to place:
 *     .text (code)  at 0x00000000  → goes into Instruction Memory
 *     .data (globals) follow after  → loaded by startup if needed
 *
 *   Without this, the linker may place code at 0x80000000 (Linux
 *   default) and the processor would never find it.
 * =============================================================*/

ENTRY(_start)

MEMORY
{
    IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 1K   /* Instruction Memory: 1 KB */
    DMEM (rw)  : ORIGIN = 0x00001000, LENGTH = 1K   /* Data Memory: 1 KB        */
}

SECTIONS
{
    /* ----------------------------------------------------------
     * .text section: all executable code
     * ---------------------------------------------------------- */
    .text :
    {
        *(.text.startup)   /* startup.S goes first */
        *(.text*)          /* then the rest of the code */
    } > IMEM

    /* ----------------------------------------------------------
     * .rodata section: read-only constants (string literals etc.)
     * ---------------------------------------------------------- */
    .rodata :
    {
        *(.rodata*)
    } > IMEM

    /* ----------------------------------------------------------
     * .data section: initialized global/static variables
     * ---------------------------------------------------------- */
    .data :
    {
        *(.data*)
    } > DMEM

    /* ----------------------------------------------------------
     * .bss section: un-initialized global/static variables
     * startup.S must zero this region before calling main()
     * ---------------------------------------------------------- */
    .bss :
    {
        *(.bss*)
        *(COMMON)
    } > DMEM
}
