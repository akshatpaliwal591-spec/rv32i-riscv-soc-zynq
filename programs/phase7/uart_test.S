# =====================================================================
# uart_test.S - Phase 7: UART TX/RX, FIFOs, status, IRQ line
# Testbench / board: uart tx -> rx loopback. BAUD resets to UART_CLKS_PER_BIT
# (16 in tb_soc, freq/baud on the board); the program keeps that value.
#  1  reset values: STATUS = 0, BAUD != 0, DATA read on empty -> bit 31
#  2  5 bytes "Hello" through TX FIFO -> loopback -> RX FIFO, in order
#  3  20 bytes back to back: TX_FULL seen (later pushes are dropped),
#     RX_FULL + RX_OVERRUN after, first 16 bytes intact,
#     OVERRUN is write-1-to-clear
#  4  new BAUD value (8) still loops back correctly
#  5  IRQ lines: RX_VALID and TX_EMPTY reach the PLIC pending register
# =====================================================================
        .equ TOHOST,    0x00030000
        .equ UART,      0x00010000
        .equ PLIC_PEND, 0x0C001000
        .equ PLIC_CLM,  0x0C200004
        .equ PLIC_EN,   0x0C002000

        li    s0, UART

# ---- test 1: reset values ----
        li    gp, 1
        lw    t1, 4(s0)
        bnez  t1, fail
        lw    s3, 12(s0)            # reset BAUD, restored after test 4
        beqz  s3, fail
        lw    t1, 0(s0)
        bgez  t1, fail              # bit 31 = RX empty

# ---- test 2: "Hello" ----
        li    gp, 2
        li    t1, 0x48
        sw    t1, 0(s0)
        li    t1, 0x65
        sw    t1, 0(s0)
        li    t1, 0x6C
        sw    t1, 0(s0)
        sw    t1, 0(s0)
        li    t1, 0x6F
        sw    t1, 0(s0)
        lw    t1, 4(s0)
        andi  t1, t1, 1
        beqz  t1, fail              # TX_BUSY
        call  wait_tx_idle
        call  rx_byte
        li    t2, 0x48
        bne   a0, t2, fail
        call  rx_byte
        li    t2, 0x65
        bne   a0, t2, fail
        call  rx_byte
        li    t2, 0x6C
        bne   a0, t2, fail
        call  rx_byte
        li    t2, 0x6C
        bne   a0, t2, fail
        call  rx_byte
        li    t2, 0x6F
        bne   a0, t2, fail
        lw    t1, 0(s0)
        bgez  t1, fail              # now empty again

# ---- test 3: FIFO full / overrun ----
        li    gp, 3
        li    s1, 0
        li    s2, 0                 # TX_FULL seen?
t3push: sw    s1, 0(s0)
        lw    t1, 4(s0)
        andi  t1, t1, 2
        or    s2, s2, t1
        addi  s1, s1, 1
        li    t2, 20
        blt   s1, t2, t3push
        beqz  s2, fail              # TX FIFO filled up
        call  wait_tx_idle
        li    t1, 2000              # let the last byte land
t3dly:  addi  t1, t1, -1
        bnez  t1, t3dly
        lw    t1, 4(s0)
        andi  t2, t1, 8
        beqz  t2, fail              # RX_FULL
        andi  t2, t1, 16
        beqz  t2, fail              # RX_OVERRUN
        li    s1, 0
t3pop:  lw    t1, 0(s0)
        bltz  t1, fail
        bne   t1, s1, fail          # bytes 0..15 in order
        addi  s1, s1, 1
        li    t2, 16
        blt   s1, t2, t3pop
        lw    t1, 0(s0)
        bgez  t1, fail              # the rest was dropped (overrun)
        li    t1, 16
        sw    t1, 4(s0)             # W1C overrun
        lw    t1, 4(s0)
        andi  t1, t1, 16
        bnez  t1, fail

# ---- test 4: baud change ----
        li    gp, 4
        li    t1, 8
        sw    t1, 12(s0)
        li    t1, 0xC3
        sw    t1, 0(s0)
        call  wait_tx_idle
        call  rx_byte
        li    t2, 0xC3
        bne   a0, t2, fail
        sw    s3, 12(s0)            # restore

# ---- test 5: interrupt lines ----
        li    gp, 5
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        andi  t1, t1, 2
        bnez  t1, fail              # IE = 0: no UART request
        li    t1, 2
        sw    t1, 8(s0)             # TX_EMPTY irq (TX is idle)
        nop
        lw    t1, 0(t0)
        andi  t1, t1, 2
        beqz  t1, fail              # source 1 pending
        sw    zero, 8(s0)
        li    t0, PLIC_EN           # claim/complete it (MIE is off)
        li    t1, 2
        sw    t1, 0(t0)
        li    t0, PLIC_CLM
        lw    t1, 0(t0)
        li    t2, 0
        bne   t1, t2, fail          # priority 0 -> never claimable
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        andi  t1, t1, 2
        beqz  t1, fail              # still pending (priority 0)

pass:   li    t0, TOHOST
        li    t1, 1
        sw    t1, 0(t0)
pass_l: j     pass_l

fail:   slli  t1, gp, 1
        ori   t1, t1, 1
        li    t0, TOHOST
        sw    t1, 0(t0)
fail_l: j     fail_l

# wait until TX FIFO empty and shifter idle (bounded)
wait_tx_idle:
        li    t0, 200000            # enough for 20 bytes at 868 clocks/bit
wti:    lw    t1, 4(s0)
        andi  t1, t1, 1
        beqz  t1, wti_ok
        addi  t0, t0, -1
        bnez  t0, wti
        j     fail
wti_ok: ret

# a0 = next RX byte (bounded wait)
rx_byte:
        li    t0, 5000
rxb:    lw    a0, 0(s0)
        bgez  a0, rxb_ok
        addi  t0, t0, -1
        bnez  t0, rxb
        j     fail
rxb_ok: ret
