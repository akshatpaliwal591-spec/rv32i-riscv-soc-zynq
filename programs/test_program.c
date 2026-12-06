/* =============================================================
 * test_program.c – A real C program that runs on your CPU!
 * =============================================================
 * This program exercises the processor with a meaningful
 * computation. After running, specific registers hold known
 * values that the self-checking testbench will verify.
 *
 * PROGRAM LOGIC:
 *   1. Sum 1+2+3+...+10 → expected result: 55
 *   2. Compute fibonacci(7) → expected result: 13
 *      (0,1,1,2,3,5,8,13 → fib(7) = 13, 0-indexed)
 *
 * WHY THIS PROGRAM? (Interview talking point)
 *   - The loop SUM exercises: ADDI, BLT (branch), ADD (data dep)
 *   - Fibonacci exercises: SW, LW (memory), load-use stall hazard
 *   - Together they touch almost every pipeline path.
 * =============================================================*/

/* Disable standard library – we have no OS */
/* All I/O is done by writing to known register values */

int sum_1_to_n(int n) {
    int total = 0;
    int i;
    /* This loop will be compiled to: ADDI, BLT, ADD instructions */
    for (i = 1; i <= n; i++) {
        total = total + i;
    }
    return total;
}

int fibonacci(int n) {
    /* Base cases */
    if (n == 0) return 0;
    if (n == 1) return 1;
    
    int a = 0;
    int b = 1;
    int c;
    int i;
    /* This loop will be compiled to: ADD, SW, LW – tests memory hazard */
    for (i = 2; i <= n; i++) {
        c = a + b;
        a = b;
        b = c;
    }
    return b;
}

int main() {
    /* These return values will end up in caller-saved registers.
     * With -O0, the compiler stores them in a0/a1 (x10/x11).
     * Our testbench checks x10 == 55, x11 == 13               */
    int sum = sum_1_to_n(10);   /* Expected: 55 → stored in x10 */
    int fib = fibonacci(7);      /* Expected: 13 → stored in x11 */
    
    /* Arithmetic verify: store difference to catch wrong paths */
    int diff = sum - fib;        /* Expected: 42 → stored in x12 */

    /* Prevent compiler from optimizing these away */
    /* In bare-metal with no OS these are just register values  */
    return diff;
}
