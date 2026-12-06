# =====================================================================
# spi_test.S - Phase 7: SPI master in all four modes
# Testbench: mosi -> miso loopback, plus a wire-level monitor (+spi)
# that samples MOSI on the correct edge for each mode.
#  1  reset values: CS = 1 (deselected), STATUS = 0
#  2  modes 0..3: send 0xA5 and 0x3C with CS low, read back each byte
#  3  DONE flag is write-1-to-clear, IRQ reaches PLIC source 4
#  4  writes to DATA while BUSY are ignored
# =====================================================================
        .equ TOHOST,    0x00030000
        .equ SPI,       0x00060000
        .equ PLIC_PEND, 0x0C001000

        li    s0, SPI

# ---- test 1: reset values ----
        li    gp, 1
        lw    t1, 16(s0)
        li    t2, 1
        bne   t1, t2, fail
        lw    t1, 4(s0)
        bnez  t1, fail
        li    t1, 2
        sw    t1, 12(s0)            # CLKDIV = 2 -> SCK = clk / 6

# ---- test 2: all modes ----
        li    gp, 2
        li    s1, 0                 # mode
t2mode: sw    s1, 8(s0)             # CPOL/CPHA
        sw    zero, 16(s0)          # CS low
        li    a0, 0xA5
        call  xfer
        li    t2, 0xA5
        bne   a0, t2, fail
        li    a0, 0x3C
        call  xfer
        li    t2, 0x3C
        bne   a0, t2, fail
        li    t1, 1
        sw    t1, 16(s0)            # CS high
        addi  s1, s1, 1
        li    t2, 4
        blt   s1, t2, t2mode

# ---- test 3: DONE / irq ----
        li    gp, 3
        lw    t1, 4(s0)
        andi  t1, t1, 2
        beqz  t1, fail              # DONE set
        li    t1, 4
        sw    t1, 8(s0)             # IE, mode 0
        nop
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        andi  t1, t1, 16
        beqz  t1, fail              # PLIC source 4 pending
        li    t1, 2
        sw    t1, 4(s0)             # W1C
        lw    t1, 4(s0)
        andi  t1, t1, 2
        bnez  t1, fail
        sw    zero, 8(s0)

# ---- test 4: write while busy is ignored ----
        li    gp, 4
        li    t1, 20
        sw    t1, 12(s0)            # slow clock
        li    t1, 0x0F
        sw    t1, 0(s0)             # starts
        li    t1, 0xF0
        sw    t1, 0(s0)             # ignored (busy)
t4w:    lw    t1, 4(s0)
        andi  t1, t1, 1
        bnez  t1, t4w
        lw    t1, 0(s0)
        li    t2, 0x0F
        bne   t1, t2, fail
        li    t1, 2
        sw    t1, 12(s0)

pass:   li    t0, TOHOST
        li    t1, 1
        sw    t1, 0(t0)
pass_l: j     pass_l

fail:   slli  t1, gp, 1
        ori   t1, t1, 1
        li    t0, TOHOST
        sw    t1, 0(t0)
fail_l: j     fail_l

# a0 = byte to send -> a0 = byte received
xfer:   sw    a0, 0(s0)
        li    t0, 2000
xw:     lw    t1, 4(s0)
        andi  t1, t1, 1
        beqz  t1, xdone
        addi  t0, t0, -1
        bnez  t0, xw
        j     fail
xdone:  lw    a0, 0(s0)
        ret
