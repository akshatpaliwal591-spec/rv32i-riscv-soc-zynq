OUTPUT_ARCH( "riscv" )
ENTRY( _start )

MEMORY
{
  ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 1K
  RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 1K
}

SECTIONS
{
  .text : {
    *(.text.init)
    *(.text*)
  } > ROM

  /* Note: Because this processor's instruction ROM is not mapped to the 
     data AXI bus, .rodata cannot be accessed by load instructions if placed in ROM. 
     For this simple test, we don't have .rodata. */
  
  .data : {
    *(.data)
  } > RAM

  .bss : {
    *(.bss)
  } > RAM
}
