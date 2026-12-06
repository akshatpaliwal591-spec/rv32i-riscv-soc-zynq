// boot.S - Minimal startup code
.section .text.init
.global _start

_start:
    // Initialize stack pointer to end of 1KB SRAM (0x00000400)
    li sp, 0x00000400
    
    // Jump to main C function
    call main
    
    // If main returns, loop forever
1:  j 1b
