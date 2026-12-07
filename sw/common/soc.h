/* =====================================================================
 * soc.h  -  Phase 8: memory map + register access for C programs
 * =====================================================================
 * Mirrors the address map of top_soc.v. Every register is 32 bits wide
 * and must be accessed with a full-word load/store (the peripherals do
 * not decode byte lanes), which REG32() guarantees.
 *
 * "volatile" tells GCC that each access has a side effect (the value can
 * change behind the compiler's back, a write starts a transfer), so it
 * must not cache, merge, reorder or delete these accesses.
 * ===================================================================== */
#ifndef SOC_H
#define SOC_H

#include <stdint.h>

#define REG32(addr) (*(volatile uint32_t *)(uintptr_t)(addr))

/* ---------------- memories ---------------- */
#define RAM_BASE        0x00000000u   /* 16 KB SRAM: .data .bss stack  */
#define IMEM_BASE       0x08000000u   /* 16 KB IMEM via the data bus    */
#define IMEM_SIZE       0x4000u

/* ---------------- UART (PLIC source 1) ---------------- */
#define UART_BASE       0x00010000u
#define UART_DATA       REG32(UART_BASE + 0x00)  /* W push TX, R pop RX   */
#define UART_STATUS     REG32(UART_BASE + 0x04)
#define UART_IE         REG32(UART_BASE + 0x08)
#define UART_BAUD       REG32(UART_BASE + 0x0C)  /* clocks per bit         */
#define UART_TX_BUSY    (1u << 0)
#define UART_TX_FULL    (1u << 1)
#define UART_RX_VALID   (1u << 2)
#define UART_RX_EMPTY   (1u << 31)               /* in a DATA read         */

/* ---------------- GPIO (PLIC source 2) ---------------- */
#define GPIO_BASE       0x00020000u
#define GPIO_OUT        REG32(GPIO_BASE + 0x00)
#define GPIO_IN         REG32(GPIO_BASE + 0x04)
#define GPIO_IRQ_EN     REG32(GPIO_BASE + 0x08)
#define GPIO_IRQ_PEND   REG32(GPIO_BASE + 0x0C)  /* W1C */
#define GPIO_IRQ_EDGE   REG32(GPIO_BASE + 0x10)

/* ---------------- mailbox ---------------- */
#define TOHOST          REG32(0x00030000u)       /* 1 = PASS, (n<<1)|1 = FAIL n */

/* ---------------- timer (PLIC source 3) ---------------- */
#define TIMER_BASE      0x00040000u
#define TIMER_CTRL      REG32(TIMER_BASE + 0x00) /* [0]EN [1]AUTO [2]IE    */
#define TIMER_LOAD      REG32(TIMER_BASE + 0x04)
#define TIMER_COUNT     REG32(TIMER_BASE + 0x08)
#define TIMER_PRESCALE  REG32(TIMER_BASE + 0x0C)
#define TIMER_STATUS    REG32(TIMER_BASE + 0x10) /* [0] EXPIRED, W1C       */

/* ---------------- PWM ---------------- */
#define PWM_BASE        0x00050000u
#define PWM_CTRL        REG32(PWM_BASE + 0x00)
#define PWM_PERIOD      REG32(PWM_BASE + 0x04)
#define PWM_PRESCALE    REG32(PWM_BASE + 0x08)
#define PWM_DUTY(n)     REG32(PWM_BASE + 0x10 + 4 * (n))

/* ---------------- SPI master (PLIC source 4) ---------------- */
#define SPI_BASE        0x00060000u
#define SPI_DATA        REG32(SPI_BASE + 0x00)
#define SPI_STATUS      REG32(SPI_BASE + 0x04)   /* [0] BUSY [1] DONE W1C  */
#define SPI_CTRL        REG32(SPI_BASE + 0x08)
#define SPI_CLKDIV      REG32(SPI_BASE + 0x0C)
#define SPI_CS          REG32(SPI_BASE + 0x10)

/* ---------------- I2C master (PLIC source 5) ---------------- */
#define I2C_BASE        0x00070000u
#define I2C_CLKDIV      REG32(I2C_BASE + 0x00)
#define I2C_TXDATA      REG32(I2C_BASE + 0x04)
#define I2C_CMD         REG32(I2C_BASE + 0x08)
#define I2C_RXDATA      REG32(I2C_BASE + 0x0C)
#define I2C_STATUS      REG32(I2C_BASE + 0x10)
#define I2C_CTRL        REG32(I2C_BASE + 0x14)

/* ---------------- CLINT (mip.MSIP / mip.MTIP) ---------------- */
#define CLINT_BASE      0x02000000u
#define CLINT_MSIP      REG32(CLINT_BASE + 0x0000)
#define CLINT_MTIMECMP  REG32(CLINT_BASE + 0x4000)
#define CLINT_MTIMECMPH REG32(CLINT_BASE + 0x4004)
#define CLINT_MTIME     REG32(CLINT_BASE + 0xBFF8)
#define CLINT_MTIMEH    REG32(CLINT_BASE + 0xBFFC)

/* ---------------- PLIC (mip.MEIP) ---------------- */
#define PLIC_BASE       0x0C000000u
#define PLIC_PRIORITY(id) REG32(PLIC_BASE + 4 * (id))
#define PLIC_PENDING    REG32(PLIC_BASE + 0x001000)
#define PLIC_ENABLE     REG32(PLIC_BASE + 0x002000)
#define PLIC_THRESHOLD  REG32(PLIC_BASE + 0x200000)
#define PLIC_CLAIM      REG32(PLIC_BASE + 0x200004)
enum { IRQ_UART = 1, IRQ_GPIO, IRQ_TIMER, IRQ_SPI, IRQ_I2C, IRQ_EXT };

/* ---------------- CSR access (Zicsr) ----------------
 * The CSR name is pasted into the instruction text, so it must be a
 * literal like mstatus, not a variable. */
#define csr_read(csr)       ({ uint32_t __v; \
                               __asm__ volatile ("csrr %0, " #csr : "=r"(__v)); __v; })
#define csr_write(csr, val) __asm__ volatile ("csrw " #csr ", %0" :: "rK"(val))
#define csr_set(csr, bits)  __asm__ volatile ("csrs " #csr ", %0" :: "rK"(bits))
#define csr_clear(csr, bits) __asm__ volatile ("csrc " #csr ", %0" :: "rK"(bits))

#define MSTATUS_MIE  (1u << 3)
#define MIE_MSIE     (1u << 3)
#define MIE_MTIE     (1u << 7)
#define MIE_MEIE     (1u << 11)
#define MCAUSE_IRQ   (1u << 31)

static inline uint64_t clint_mtime(void)
{
    uint32_t hi, lo;
    do {                        /* re-read if the low word wrapped */
        hi = CLINT_MTIMEH;
        lo = CLINT_MTIME;
    } while (hi != CLINT_MTIMEH);
    return ((uint64_t)hi << 32) | lo;
}

static inline void clint_set_mtimecmp(uint64_t t)
{
    CLINT_MTIMECMPH = 0xFFFFFFFFu;     /* no spurious IRQ while half-written */
    CLINT_MTIMECMP  = (uint32_t)t;
    CLINT_MTIMECMPH = (uint32_t)(t >> 32);
}

#endif
