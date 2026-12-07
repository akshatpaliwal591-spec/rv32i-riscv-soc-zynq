/* =====================================================================
 * boot - Phase 8 UART bootloader
 * =====================================================================
 * Lives in the first 4 KB of IMEM (0x0800_0000 - 0x0800_0FFF). Receives a
 * program over the UART, writes it into IMEM at 0x0800_1000 through the
 * IMEM data port, checks it and jumps to it. The PS does not need to be
 * involved: once the bootloader is in IMEM (bitstream init file or one PS
 * load), new programs only need a serial cable.
 *
 * Frame (tools/uart_boot.py):  "RVBL" | len u32 | crc32 u32 | len bytes
 *
 * Design points:
 *  - receive first, check later: the receive loop only assembles words
 *    and stores them, so it keeps up with the UART even at the fast
 *    simulation baud rate; the CRC runs once at the end, over IMEM itself
 *    (so it also proves the IMEM writes landed)
 *  - the UART's RX_OVERRUN flag is checked: a dropped byte is reported
 *    instead of silently running a corrupt program
 *  - the jump is an ordinary indirect call (JALR). It flushes the
 *    pipeline, so no stale instruction fetched before the writes can run
 *    (the job FENCE.I does on cores with an instruction cache)
 * ===================================================================== */
#include "lib.h"
#include "soc.h"

#define APP_BASE   0x08001000u
#define APP_MAX    (IMEM_BASE + IMEM_SIZE - APP_BASE)       /* 12 KB */
#define MAGIC      0x4C425652u                              /* "RVBL" LE */
#define UART_ERRS  (3u << 4)                                /* OVERRUN | FRAME_ERR */

static uint32_t get_u32(void)
{
    uint32_t v = 0;
    for (int i = 0; i < 4; i++)
        v = (v >> 8) | ((uint32_t)uart_getc_blocking() << 24);
    return v;
}

/* CRC-32 (IEEE, reflected, same as zlib.crc32), bit by bit: no table,
 * so the bootloader stays small. Reads IMEM back through the data port. */
static uint32_t crc32(const volatile uint8_t *p, uint32_t n)
{
    uint32_t crc = 0xFFFFFFFFu;
    while (n--) {
        crc ^= *p++;
        for (int k = 0; k < 8; k++)
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1)));
    }
    return ~crc;
}

int main(void)
{
    for (;;) {
        puts("RVBOOT: waiting for image");

        /* W1C: forget older errors BEFORE the hunt. Clearing them after
         * the magic would hide bytes dropped while the FIFO was full. */
        UART_STATUS = UART_ERRS;
        uint32_t sync = 0;                 /* hunt for the magic word */
        while (sync != MAGIC)
            sync = (sync >> 8) | ((uint32_t)uart_getc_blocking() << 24);

        uint32_t len = get_u32();
        uint32_t crc = get_u32();
        if (len == 0 || len > APP_MAX) {
            puts("ERR len");
            continue;
        }

        volatile uint32_t *dst = (volatile uint32_t *)APP_BASE;
        uint32_t w = 0, i;
        for (i = 0; i < len; i++) {
            w = (w >> 8) | ((uint32_t)uart_getc_blocking() << 24);
            if ((i & 3) == 3)
                *dst++ = w;                /* one IMEM word per 4 bytes */
        }
        if (len & 3)                       /* last partial word */
            *dst = w >> (8 * (4 - (len & 3)));

        if (UART_STATUS & UART_ERRS) {
            puts("ERR overrun");
            continue;
        }
        if (crc32((const volatile uint8_t *)APP_BASE, len) != crc) {
            puts("ERR crc");
            continue;
        }
        puts("OK");
        ((void (*)(void))APP_BASE)();      /* never returns: app ends in _exit */
    }
}
