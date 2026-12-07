/* =====================================================================
 * ctest - self-checking test of the C runtime and the compiler output
 * =====================================================================
 * Each CHECK(n, ...) exits with TOHOST = (n << 1) | 1 on failure.
 * The tests target exactly the things crt0/link.ld/lib.c must get right
 * and the instruction mixes GCC produces that hand-written asm tests
 * rarely do.
 * ===================================================================== */
#include "lib.h"
#include "soc.h"

/* 1-2: .data copied from ROM, .bss zeroed by crt0 */
int             g_init  = 0x12345678;   /* non-static: GCC cannot fold it */
static char     g_str[] = "writable";          /* .data, not .rodata   */
uint32_t        g_zero[16];                    /* .bss                 */
int             g_small;                       /* .sbss (gp-relative)  */

/* 3: const tables live in ROM (IMEM data port at 0x0800_0000) */
static const uint16_t crc_table_part[8] = { 0x0000, 0x1021, 0x2042, 0x3063,
                                            0x4084, 0x50a5, 0x60c6, 0x70e7 };

/* 5: switch -> jump table in .rodata (an indirect jalr through ROM) */
static int classify(int x)
{
    switch (x) {
    case 0: return 11;
    case 1: return 22;
    case 2: return 33;
    case 3: return 44;
    case 4: return 55;
    case 5: return 66;
    case 6: return 77;
    default: return -1;
    }
}

/* 6: recursion (stack frames, ra save/restore) */
static unsigned fib(unsigned n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }

/* 7: function pointers */
static int add(int a, int b) { return a + b; }
static int sub(int a, int b) { return a - b; }
static int (*const ops[2])(int, int) = { add, sub };

/* 8: struct copy (GCC emits memcpy or word copies) */
struct point { int x, y, z; char tag[6]; };

/* 11: volatile in RAM, every access must hit the bus */
static volatile uint8_t vbuf[8];

static uint32_t crc16(const uint8_t *p, int n)
{
    uint32_t crc = 0xFFFF;
    while (n--) {
        crc ^= (uint32_t)*p++ << 8;
        for (int i = 0; i < 8; i++)
            crc = (crc & 0x8000) ? ((crc << 1) ^ 0x1021) & 0xFFFF : (crc << 1) & 0xFFFF;
    }
    return crc;
}

int main(void)
{
    char buf[48];

    printf("ctest: C runtime self-test\n");

    CHECK(1, g_init == 0x12345678 && strcmp(g_str, "writable") == 0);
    g_str[0] = 'W';                               /* really in RAM? */
    CHECK(1, g_str[0] == 'W');

    int zero = 1;
    for (int i = 0; i < 16; i++) zero &= (g_zero[i] == 0);
    CHECK(2, zero && g_small == 0);

    /* 3: halfword loads from ROM through the IMEM data port */
    uint32_t sum = 0;
    for (int i = 0; i < 8; i++) sum += crc_table_part[i];
    CHECK(3, sum == 0x1021u * 28);
    CHECK(3, (uintptr_t)crc_table_part >= IMEM_BASE);

    /* 4: software mul / div / mod (libgcc __mulsi3 / __divsi3 / ...) */
    volatile int a = -1234567, b = 89;            /* volatile: no constant folding */
    CHECK(4, a * b == -109876463);
    CHECK(4, a / b == -13871 && a % b == -48);
    volatile uint32_t ua = 0xFFFFFFF0u, ub = 7;
    CHECK(4, ua / ub == 613566754u && ua % ub == 2u);
    volatile uint64_t big = 0x123456789ull;       /* 64-bit: __muldi3 / __udivdi3 */
    CHECK(4, big * 3 == 0x369D0369Bull && big / 10 == 488671834ull);

    /* 5: jump table */
    int js = 0;
    for (int i = -1; i <= 7; i++) js += classify(i);
    CHECK(5, js == 11 + 22 + 33 + 44 + 55 + 66 + 77 - 2);

    /* 6: recursion */
    CHECK(6, fib(15) == 610);

    /* 7: function pointers from a const table in ROM */
    CHECK(7, ops[0](40, 2) == 42 && ops[1](40, 2) == 38);

    /* 8: struct copy + memcmp */
    struct point p = { 1, -2, 3, "abcde" }, q;
    q = p;
    CHECK(8, memcmp(&p, &q, sizeof p) == 0 && q.y == -2 && q.tag[4] == 'e');

    /* 9: printf formatting into a buffer */
    snprintf(buf, sizeof buf, "%d|%u|%x|%X|%5d|%-4s|%04d|%c|%%",
             -42, 3000000000u, 0xbeef, 0xCAFE, 77, "ab", -42, 'Z');
    CHECK(9, strcmp(buf, "-42|3000000000|beef|CAFE|   77|ab  |-042|Z|%") == 0);
    CHECK(9, snprintf(buf, 6, "%s", "truncate me") == 11 && strcmp(buf, "trunc") == 0);

    /* 10: byte / halfword stores and sign extension */
    uint32_t w = 0;
    uint8_t *bp = (uint8_t *)&w;
    bp[0] = 0x11; bp[1] = 0x22; bp[2] = 0x33; bp[3] = 0x84;
    CHECK(10, w == 0x84332211u);
    CHECK(10, (int8_t)bp[3] == -124 && *(int16_t *)(bp + 2) == (int16_t)0x8433);
    *(uint16_t *)bp = 0xBEEF;
    CHECK(10, w == 0x8433BEEFu);

    /* 11: volatile bytes, memset/memcpy/memmove */
    for (int i = 0; i < 8; i++) vbuf[i] = (uint8_t)(i * 3);
    CHECK(11, vbuf[7] == 21);
    char m[16] = "0123456789";
    memmove(m + 2, m, 8);                         /* overlapping, forwards */
    CHECK(11, memcmp(m, "0101234567", 10) == 0);
    memset(m, 'x', 3);
    CHECK(11, m[0] == 'x' && m[2] == 'x' && m[3] == '1');

    /* 12: a real algorithm: CRC-16/CCITT of "123456789" = 0x29B1 */
    CHECK(12, crc16((const uint8_t *)"123456789", 9) == 0x29B1);

    /* 13: CSRs from C: minstret and mcycle must move forward */
    uint32_t c0 = csr_read(mcycle), i0 = csr_read(minstret);
    for (volatile int i = 0; i < 10; i++) ;
    uint32_t c1 = csr_read(mcycle), i1 = csr_read(minstret);
    CHECK(13, c1 > c0 && i1 > i0 + 10 && (c1 - c0) >= (i1 - i0));
    printf("  CPI of a small loop: %u.%02u\n",
           (unsigned)((c1 - c0) / (i1 - i0)),
           (unsigned)((c1 - c0) * 100 / (i1 - i0) % 100));

    printf("ctest: all 13 tests passed\n");
    return 0;
}
