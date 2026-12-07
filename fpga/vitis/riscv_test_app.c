/*
 * riscv_test_app.c - Vitis bare-metal test harness (Cortex-A53, standalone)
 * ==========================================================================
 * Loads a RISC-V program into the riscv_soc_axi IP over AXI, runs it and
 * reports the result on the board's PS USB-UART (115200 8N1).
 *
 * Files to add to the Vitis application's src/ folder:
 *     riscv_test_app.c   (this file, replaces helloworld.c)
 *     program.h          (generate with tools/hex2header.py)
 *
 *     python tools/hex2header.py programs/selftest/selftest.hex fpga/vitis/program.h
 *
 * The selftest program expects gpio_in = 0x5A. In the block design tie the
 * IP's gpio_in to a Constant IP (width 8, value 0x5A), otherwise test 10
 * reports a failure (that is expected and proves fail detection works).
 */
#include "xparameters.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "sleep.h"
#include "program.h"

/*
 * Base address of the IP: assigned in Vivado's Address Editor. The macro
 * name depends on the instance name (riscv_soc_axi_0 by default); check
 * xparameters.h in the platform's BSP. Fallback is the usual HPM0_FPD
 * base, change it if your Address Editor shows something else.
 */
#if defined(XPAR_RISCV_SOC_AXI_0_BASEADDR)
#define RV_BASE XPAR_RISCV_SOC_AXI_0_BASEADDR
#elif defined(XPAR_RISCV_SOC_AXI_0_S_AXI_BASEADDR)
#define RV_BASE XPAR_RISCV_SOC_AXI_0_S_AXI_BASEADDR
#else
#define RV_BASE 0xA0000000U
#endif

#define RV_CTRL    (RV_BASE + 0x000U)   /* bit0 HOLD (1 = CPU in reset)        */
#define RV_STATUS  (RV_BASE + 0x004U)   /* bit0 RUNNING, bit1 DONE             */
#define RV_PC      (RV_BASE + 0x008U)   /* current fetch PC                    */
#define RV_CYCLES  (RV_BASE + 0x00CU)   /* cycles since HOLD released          */
#define RV_GPIO    (RV_BASE + 0x010U)   /* gpio_out[7:0]                       */
#define RV_TOHOST  (RV_BASE + 0x014U)   /* value written to 0x0003_0000        */
#define RV_ID      (RV_BASE + 0x018U)   /* 0x52563332 "RV32"                   */
#define RV_IMEM    (RV_BASE + 0x8000U)  /* Phase 8: IMEM window, 4096 words    */
#define RV_IMEM_WORDS 4096U             /* 16 KB (old 0x1000 window: 1024)     */

#define RV_ID_VALUE      0x52563332U
#define STATUS_RUNNING   0x1U
#define STATUS_DONE      0x2U
#define TIMEOUT_US       1000000U        /* 1 s */

static int run_program(const u32 *prog, u32 n_words)
{
    u32 i, t, r, status;

    if (n_words > RV_IMEM_WORDS) {
        xil_printf("ERROR: program has %d words, IMEM holds %d\r\n", (int)n_words, (int)RV_IMEM_WORDS);
        return -1;
    }

    Xil_Out32(RV_CTRL, 1U);                              /* hold CPU in reset */
    for (i = 0; i < n_words; i++)
        Xil_Out32(RV_IMEM + 4U * i, prog[i]);
    xil_printf("Loaded  : %d words\r\n", (int)n_words);

    Xil_Out32(RV_CTRL, 0U);                              /* run */

    t = 0;
    do {
        status = Xil_In32(RV_STATUS);
        if (status & STATUS_DONE)
            break;
        usleep(1);
    } while (++t < TIMEOUT_US);

    xil_printf("STATUS  : 0x%08x\r\n", (unsigned)Xil_In32(RV_STATUS));
    xil_printf("PC      : 0x%08x\r\n", (unsigned)Xil_In32(RV_PC));
    xil_printf("CYCLES  : %d\r\n",     (int)Xil_In32(RV_CYCLES));
    xil_printf("GPIO_OUT: 0x%02x\r\n", (unsigned)Xil_In32(RV_GPIO));

    if (!(status & STATUS_DONE)) {
        xil_printf("RESULT  : TIMEOUT - program never wrote TOHOST (0x00030000)\r\n");
        xil_printf("          read PC a few times: a constant PC means the CPU is stuck\r\n");
        return -1;
    }

    r = Xil_In32(RV_TOHOST);
    if (r == 1U) {
        xil_printf("RESULT  : PASS\r\n");
        return 0;
    }
    xil_printf("RESULT  : FAIL at test %d (TOHOST = 0x%08x)\r\n", (int)(r >> 1), (unsigned)r);
    return 1;
}

int main(void)
{
    u32 id;

    xil_printf("\r\n=== RISC-V IP core on Zynq UltraScale+ ===\r\n");
    xil_printf("IP base : 0x%08x\r\n", (unsigned)RV_BASE);

    id = Xil_In32(RV_ID);
    xil_printf("ID      : 0x%08x %s\r\n", (unsigned)id,
               id == RV_ID_VALUE ? "(OK)" : "(BAD: wrong base address or PL not programmed)");
    if (id != RV_ID_VALUE)
        return 1;

    run_program(rv_prog, RV_PROG_WORDS);

    xil_printf("=== done ===\r\n");
    return 0;
}
