/* =====================================================================
 * lib.c  -  Phase 8: tiny freestanding C library (see lib.h)
 * =====================================================================
 * Built with -fno-tree-loop-distribute-patterns: otherwise GCC spots the
 * byte loop inside memset() and replaces it with ... a call to memset().
 * ===================================================================== */
#include "lib.h"
#include "soc.h"

/* ---------------------------------------------------------------- UART */
void uart_putc(char c)
{
    while (UART_STATUS & UART_TX_FULL)
        ;                               /* 16-byte TX FIFO full: wait */
    UART_DATA = (uint8_t)c;
}

int uart_getc(void)
{
    uint32_t d = UART_DATA;             /* a read pops the RX FIFO */
    return (d & UART_RX_EMPTY) ? -1 : (int)(d & 0xFF);
}

int uart_getc_blocking(void)
{
    int c;
    while ((c = uart_getc()) < 0)
        ;
    return c;
}

int putchar(int c)
{
    if (c == '\n')
        uart_putc('\r');                /* terminals want CR LF */
    uart_putc((char)c);
    return (unsigned char)c;
}

int puts(const char *s)
{
    while (*s)
        putchar(*s++);
    putchar('\n');
    return 1;
}

/* ---------------------------------------------------------------- printf
 * One formatter, two outputs: the console (printf) or a buffer
 * (snprintf). The output goes through a small "sink" struct.        */
struct sink {
    char  *buf;          /* NULL -> console */
    size_t cap, len;
};

static void emit(struct sink *s, char c)
{
    if (s->buf) {
        if (s->len + 1 < s->cap)
            s->buf[s->len] = c;
    } else {
        putchar(c);
    }
    s->len++;
}

static void emit_field(struct sink *s, const char *str, int n,
                       int width, int left, char pad)
{
    int fill = width > n ? width - n : 0;
    /* keep a '-' sign in front of zero padding: -0042, not 00-42 */
    if (pad == '0' && n > 0 && str[0] == '-') {
        emit(s, '-');
        str++;
        n--;
    }
    if (!left)
        while (fill--) emit(s, pad);
    while (n--)
        emit(s, *str++);
    if (left)
        while (fill-- > 0) emit(s, ' ');
}

/* unsigned -> text, digits written backwards into the end of tmp */
static int utoa(char *end, uint32_t v, unsigned base, int upper)
{
    const char *dig = upper ? "0123456789ABCDEF" : "0123456789abcdef";
    int n = 0;
    do {
        *--end = dig[v % base];         /* % and / call libgcc (no RV32M) */
        v /= base;
        n++;
    } while (v);
    return n;
}

static int format(struct sink *s, const char *fmt, va_list ap)
{
    char tmp[12];                       /* "-2147483648" + spare */

    for (; *fmt; fmt++) {
        if (*fmt != '%') {
            emit(s, *fmt);
            continue;
        }
        fmt++;
        int left = 0, width = 0;
        char pad = ' ';
        for (;; fmt++) {
            if (*fmt == '-')      left = 1;
            else if (*fmt == '0') pad = '0';
            else break;
        }
        while (*fmt >= '0' && *fmt <= '9')
            width = width * 10 + (*fmt++ - '0');
        while (*fmt == 'l')             /* long == int on RV32 */
            fmt++;
        if (left)
            pad = ' ';

        char *end = tmp + sizeof tmp;
        int n;
        switch (*fmt) {
        case 'd': case 'i': {
            int32_t v = va_arg(ap, int32_t);
            uint32_t u = v < 0 ? 0u - (uint32_t)v : (uint32_t)v;
            n = utoa(end, u, 10, 0);
            if (v < 0) { *(end - n - 1) = '-'; n++; }
            emit_field(s, end - n, n, width, left, pad);
            break;
        }
        case 'u':
            n = utoa(end, va_arg(ap, uint32_t), 10, 0);
            emit_field(s, end - n, n, width, left, pad);
            break;
        case 'x': case 'X':
            n = utoa(end, va_arg(ap, uint32_t), 16, *fmt == 'X');
            emit_field(s, end - n, n, width, left, pad);
            break;
        case 'p':
            emit(s, '0'); emit(s, 'x');
            n = utoa(end, (uint32_t)(uintptr_t)va_arg(ap, void *), 16, 0);
            emit_field(s, end - n, n, 8, 0, '0');
            break;
        case 'c':
            tmp[0] = (char)va_arg(ap, int);
            emit_field(s, tmp, 1, width, left, ' ');
            break;
        case 's': {
            const char *str = va_arg(ap, const char *);
            if (!str) str = "(null)";
            emit_field(s, str, (int)strlen(str), width, left, ' ');
            break;
        }
        case '%':
            emit(s, '%');
            break;
        case '\0':
            return (int)s->len;
        default:                        /* unknown: print it as is */
            emit(s, '%');
            emit(s, *fmt);
        }
    }
    return (int)s->len;
}

int vprintf(const char *fmt, va_list ap)
{
    struct sink s = { NULL, 0, 0 };
    return format(&s, fmt, ap);
}

int printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vprintf(fmt, ap);
    va_end(ap);
    return n;
}

int vsnprintf(char *buf, size_t cap, const char *fmt, va_list ap)
{
    struct sink s = { buf, cap, 0 };
    int n = format(&s, fmt, ap);
    if (cap)
        buf[s.len < cap ? s.len : cap - 1] = '\0';
    return n;
}

int snprintf(char *buf, size_t cap, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, cap, fmt, ap);
    va_end(ap);
    return n;
}

/* ---------------------------------------------------------------- string */
void *memcpy(void *dst, const void *src, size_t n)
{
    uint8_t *d = dst;
    const uint8_t *p = src;
    /* word copy when both pointers are aligned: 4x fewer bus accesses */
    if ((((uintptr_t)d | (uintptr_t)p) & 3) == 0) {
        for (; n >= 4; n -= 4, d += 4, p += 4)
            *(uint32_t *)d = *(const uint32_t *)p;
    }
    while (n--)
        *d++ = *p++;
    return dst;
}

void *memmove(void *dst, const void *src, size_t n)
{
    uint8_t *d = dst;
    const uint8_t *p = src;
    if (d <= p || d >= p + n)
        return memcpy(dst, src, n);
    while (n--)                         /* overlap, dst after src: go backwards */
        d[n] = p[n];
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    uint8_t *d = dst;
    while (n--)
        *d++ = (uint8_t)c;
    return dst;
}

int memcmp(const void *a, const void *b, size_t n)
{
    const uint8_t *x = a, *y = b;
    for (; n; n--, x++, y++)
        if (*x != *y)
            return *x - *y;
    return 0;
}

size_t strlen(const char *s)
{
    const char *p = s;
    while (*p)
        p++;
    return (size_t)(p - s);
}

int strcmp(const char *a, const char *b)
{
    while (*a && *a == *b)
        a++, b++;
    return (unsigned char)*a - (unsigned char)*b;
}
