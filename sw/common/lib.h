/* =====================================================================
 * lib.h  -  Phase 8: tiny freestanding C library
 * =====================================================================
 * No newlib: the program is linked with -nostdlib, so everything a C
 * program needs is either here or in libgcc (integer mul/div helpers
 * __mulsi3, __divsi3, ... because RV32I has no M extension yet).
 * ===================================================================== */
#ifndef LIB_H
#define LIB_H

#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>

/* UART console */
void uart_putc(char c);
int  uart_getc(void);                 /* -1 if nothing received */
int  uart_getc_blocking(void);

/* stdio subset: %d %i %u %x %X %c %s %p %%, flags '-' '0', width, 'l' */
int  putchar(int c);
int  puts(const char *s);             /* adds '\n', like the real one */
int  printf(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
int  vprintf(const char *fmt, va_list ap);
int  snprintf(char *buf, size_t n, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
int  vsnprintf(char *buf, size_t n, const char *fmt, va_list ap);

/* string.h subset (GCC may emit calls to the first four on its own) */
void  *memcpy(void *dst, const void *src, size_t n);
void  *memmove(void *dst, const void *src, size_t n);
void  *memset(void *dst, int c, size_t n);
int    memcmp(const void *a, const void *b, size_t n);
size_t strlen(const char *s);
int    strcmp(const char *a, const char *b);

void _exit(int status) __attribute__((noreturn));   /* crt0.S */

/* self-checking test helper: on failure print and exit with test id */
#define CHECK(id, cond) do { if (!(cond)) { \
        printf("FAIL test %d: %s (line %d)\n", (id), #cond, __LINE__); \
        _exit(id); } } while (0)

#endif
