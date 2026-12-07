/* =====================================================================
 * irqc - interrupts and exceptions handled in C
 * =====================================================================
 * __attribute__((interrupt("machine"))) makes GCC:
 *   - save/restore EVERY register the handler touches (also the
 *     caller-saved ones, since the interrupted code did not expect a call)
 *   - end the function with MRET instead of RET
 * so a plain C function can be put in mtvec directly.
 *
 *   1  CLINT machine timer   (MTI, mcause 0x8000_0007), 5 periodic ticks
 *   2  CLINT software irq    (MSI, mcause 0x8000_0003)
 *   3  PLIC: timer peripheral -> source 3 -> MEI (mcause 0x8000_000B),
 *      claim / complete
 *   4  ECALL exception (mcause 11): handler skips it via mepc += 4
 *   5  interrupts arrive while main() is busy in a C loop and must not
 *      corrupt its registers
 * ===================================================================== */
#include "lib.h"
#include "soc.h"

#define TICK 300                         /* CLINT ticks between MTIs */

static volatile int n_mti, n_msi, n_mei, n_ecall, last_claim;

void __attribute__((interrupt("machine"), aligned(4))) trap_handler(void)
{
    uint32_t cause = csr_read(mcause);

    if (cause & MCAUSE_IRQ) {
        switch (cause & 0xFF) {
        case 7:                                     /* MTI */
            n_mti++;
            if (n_mti < 5)
                clint_set_mtimecmp(clint_mtime() + TICK);
            else
                csr_clear(mie, MIE_MTIE);           /* done: stop it */
            break;
        case 3:                                     /* MSI */
            n_msi++;
            CLINT_MSIP = 0;
            break;
        case 11: {                                  /* MEI via the PLIC */
            uint32_t id = PLIC_CLAIM;
            last_claim = (int)id;
            if (id == IRQ_TIMER) {
                TIMER_STATUS = 1;                   /* clear the source first */
                TIMER_CTRL = 0;
            }
            n_mei++;
            PLIC_CLAIM = id;                        /* complete */
            break;
        }
        default:
            _exit(0x800 | (int)(cause & 0xFF));
        }
    } else if (cause == 11) {                       /* ECALL from M-mode */
        n_ecall++;
        csr_write(mepc, csr_read(mepc) + 4);        /* resume after it */
    } else {
        _exit(0x100 | (int)cause);
    }
}

static void wait_for(volatile int *ctr, int target, int test)
{
    for (int i = 0; i < 200000 && *ctr < target; i++)
        ;
    CHECK(test, *ctr >= target);
}

int main(void)
{
    printf("irqc: interrupts in C\n");
    csr_write(mtvec, (uint32_t)(uintptr_t)trap_handler);
    csr_set(mstatus, MSTATUS_MIE);

    /* 1: periodic machine timer */
    clint_set_mtimecmp(clint_mtime() + TICK);
    csr_set(mie, MIE_MTIE);
    wait_for(&n_mti, 5, 1);
    printf("  MTI x%d\n", n_mti);

    /* 2: software interrupt */
    csr_set(mie, MIE_MSIE);
    CLINT_MSIP = 1;
    wait_for(&n_msi, 1, 2);
    CHECK(2, n_msi == 1);
    printf("  MSI x%d\n", n_msi);

    /* 3: peripheral timer through the PLIC */
    PLIC_PRIORITY(IRQ_TIMER) = 1;
    PLIC_THRESHOLD = 0;
    PLIC_ENABLE = 1u << IRQ_TIMER;
    csr_set(mie, MIE_MEIE);
    TIMER_PRESCALE = 0;
    TIMER_LOAD = 200;
    TIMER_COUNT = 200;
    TIMER_CTRL = 0x5;                               /* EN | IE, one-shot */
    wait_for(&n_mei, 1, 3);
    CHECK(3, last_claim == IRQ_TIMER && n_mei == 1);
    printf("  MEI x%d (PLIC id %d)\n", n_mei, last_claim);

    /* 4: ecall */
    __asm__ volatile ("ecall");
    __asm__ volatile ("ecall");
    CHECK(4, n_ecall == 2);

    /* 5: heavy C work while timer interrupts keep arriving */
    n_mti = 0;
    clint_set_mtimecmp(clint_mtime() + TICK);
    csr_set(mie, MIE_MTIE);
    uint32_t acc = 0;
    for (uint32_t i = 1; i <= 800; i++)
        acc += i * i ^ (acc >> 3);                  /* __mulsi3 calls too */
    uint32_t ref = 0;
    csr_clear(mstatus, MSTATUS_MIE);                /* recompute without irqs */
    for (uint32_t i = 1; i <= 800; i++)
        ref += i * i ^ (ref >> 3);
    CHECK(5, n_mti >= 1 && acc == ref);
    printf("  %d timer irqs during the loop, result %x ok\n", n_mti, (unsigned)acc);

    printf("irqc: all 5 tests passed\n");
    return 0;
}
