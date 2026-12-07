/* hello - the smallest useful C program on the SoC */
#include "lib.h"
#include "soc.h"

int main(void)
{
    printf("Hello from C on the RISC-V SoC!\n");
    printf("RV32I core, mcycle = %u\n", (unsigned)csr_read(mcycle));
    GPIO_OUT = 0xA5;
    return 0;                       /* -> TOHOST = 1 (PASS) */
}
