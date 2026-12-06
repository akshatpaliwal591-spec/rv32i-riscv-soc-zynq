# =====================================================================
# plic_test.S - Phase 7: PLIC + external interrupts end to end
# ---------------------------------------------------------------------
# Testbench wiring: uart tx->rx, gpio_out->gpio_in, ext_irq = gpio_out[7]
#  1  timer one-shot -> PLIC id 3 -> MEI (mcause 0x8000000B)
#  2  UART RX (loopback) -> id 1, handler reads the byte (0x5A)
#  3  GPIO rising edge on pin 0 -> id 2
#  4  GPIO falling edge on pin 1 -> id 2
#  5  ext_irq (gpio_out[7]) -> id 6
#  6  priority: GPIO (prio 1) + ext (prio 5) at once -> claimed 6 then 2
#  7  threshold blocks priority <= threshold, lowering it releases
#  8  enable mask blocks a source, enabling it releases
#  9  timer auto-reload: 3 interrupts, then stop
# 10  claim with nothing pending returns 0; pending bits clear
# Handler log: claimed ids stored at LOG + 4*n, s7 = n
# =====================================================================
        .equ TOHOST,   0x00030000
        .equ UART,     0x00010000
        .equ GPIO,     0x00020000
        .equ TIMER,    0x00040000
        .equ PLIC,     0x0C000000
        .equ PLIC_PEND,0x0C001000
        .equ PLIC_EN,  0x0C002000
        .equ PLIC_TH,  0x0C200000
        .equ PLIC_CLM, 0x0C200004
        .equ LOG,      0x200

        li    s7, 0
        la    t0, trap
        csrw  mtvec, t0
        # priorities: 1 uart=2, 2 gpio=1, 3 timer=3, 4 spi=1, 5 i2c=1, 6 ext=5
        li    t0, PLIC
        li    t1, 2
        sw    t1, 4(t0)
        li    t1, 1
        sw    t1, 8(t0)
        li    t1, 3
        sw    t1, 12(t0)
        li    t1, 1
        sw    t1, 16(t0)
        sw    t1, 20(t0)
        li    t1, 5
        sw    t1, 24(t0)
        li    t0, PLIC_EN
        li    t1, 0x7E              # sources 1..6
        sw    t1, 0(t0)
        li    t0, PLIC_TH
        sw    zero, 0(t0)
        li    t0, GPIO              # clear any stale GPIO edges
        li    t1, 0xFF
        sw    t1, 12(t0)
        li    t1, 0x800
        csrw  mie, t1               # MEIE
        csrsi mstatus, 8

# ---- test 1: timer one-shot ----
        li    gp, 1
        li    t0, TIMER
        li    t1, 20
        sw    t1, 8(t0)             # COUNT
        sw    zero, 12(t0)          # PRESCALE
        li    t1, 5                 # EN | IE
        sw    t1, 0(t0)
        li    t3, 1
        call  wait_log
        lw    t1, 0x200(zero)
        li    t2, 3
        bne   t1, t2, fail
        li    t0, TIMER
        lw    t1, 0(t0)
        andi  t1, t1, 1
        bnez  t1, fail              # one-shot cleared EN
        li    t1, 0x8000000B
        bne   a7, t1, fail

# ---- test 2: UART RX ----
        li    gp, 2
        li    a4, 0
        li    t0, UART
        li    t1, 1
        sw    t1, 8(t0)             # IE = RX
        li    t1, 0x5A
        sw    t1, 0(t0)             # send -> loops back
        li    t3, 2
        call  wait_log
        lw    t1, 0x204(zero)
        li    t2, 1
        bne   t1, t2, fail
        li    t2, 0x5A
        bne   a4, t2, fail
        li    t0, UART
        sw    zero, 8(t0)

# ---- test 3: GPIO rising edge, pin 0 ----
        li    gp, 3
        li    t0, GPIO
        sw    zero, 16(t0)          # all rising
        li    t1, 1
        sw    t1, 8(t0)             # IRQ_EN pin 0
        sw    t1, 0(t0)             # gpio_out[0] = 1
        li    t3, 3
        call  wait_log
        lw    t1, 0x208(zero)
        li    t2, 2
        bne   t1, t2, fail

# ---- test 4: GPIO falling edge, pin 1 ----
        li    gp, 4
        li    t0, GPIO
        li    t1, 3
        sw    t1, 0(t0)             # pin 1 high (rising: not enabled for pin 1)
        li    t1, 2
        sw    t1, 16(t0)            # pin 1 falling
        li    t2, 0xFF
        sw    t2, 12(t0)            # clear the rising-edge pending bit first
        sw    t1, 8(t0)             # then IRQ_EN pin 1 only
        nop
        nop
        bne   s7, t3, fail          # nothing yet
        li    t1, 1
        sw    t1, 0(t0)             # pin 1 falls
        li    t3, 4
        call  wait_log
        lw    t1, 0x20C(zero)
        li    t2, 2
        bne   t1, t2, fail

# ---- test 5: external interrupt ----
        li    gp, 5
        li    t0, GPIO
        sw    zero, 8(t0)           # GPIO irqs off
        li    t1, 0x81
        sw    t1, 0(t0)             # ext_irq = 1
        li    t3, 5
        call  wait_log
        lw    t1, 0x210(zero)
        li    t2, 6
        bne   t1, t2, fail

# ---- test 6: priority ----
        li    gp, 6
        csrci mstatus, 8
        li    t0, GPIO
        li    t1, 1
        sw    t1, 16(t0)            # pin 0 falling
        sw    t1, 8(t0)             # IRQ_EN pin 0
        li    t1, 0xFF
        sw    t1, 12(t0)
        li    t1, 0x80              # pin 0 falls (GPIO irq) and ext_irq rises
        sw    t1, 0(t0)
        nop
        nop
        nop
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        li    t2, 0x44              # ids 2 and 6 pending
        bne   t1, t2, fail
        csrr  t1, mip
        li    t2, 0x800
        bne   t1, t2, fail          # MEIP visible in mip
        csrsi mstatus, 8
        li    t3, 7
        call  wait_log
        lw    t1, 0x214(zero)
        li    t2, 6
        bne   t1, t2, fail          # highest priority first
        lw    t1, 0x218(zero)
        li    t2, 2
        bne   t1, t2, fail

# ---- test 7: threshold ----
        li    gp, 7
        li    t0, PLIC_TH
        li    t1, 1
        sw    t1, 0(t0)             # threshold 1 blocks GPIO (prio 1)
        li    t0, GPIO
        li    t1, 1
        sw    t1, 0(t0)
        sw    zero, 0(t0)           # falling edge on pin 0
        nop
        nop
        nop
        nop
        li    t3, 7
        bne   s7, t3, fail          # not taken
        csrr  t1, mip
        bnez  t1, fail
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        li    t2, 4
        bne   t1, t2, fail          # but pending
        li    t0, PLIC_TH
        sw    zero, 0(t0)           # release
        li    t3, 8
        call  wait_log
        lw    t1, 0x21C(zero)
        li    t2, 2
        bne   t1, t2, fail

# ---- test 8: enable mask ----
        li    gp, 8
        li    t0, PLIC_EN
        li    t1, 0x7A              # source 2 disabled
        sw    t1, 0(t0)
        li    t0, GPIO
        li    t1, 1
        sw    t1, 0(t0)
        sw    zero, 0(t0)           # falling edge
        nop
        nop
        nop
        nop
        li    t3, 8
        bne   s7, t3, fail
        li    t0, PLIC_EN
        li    t1, 0x7E
        sw    t1, 0(t0)             # enable -> taken
        li    t3, 9
        call  wait_log
        lw    t1, 0x220(zero)
        li    t2, 2
        bne   t1, t2, fail
        li    t0, GPIO
        sw    zero, 8(t0)

# ---- test 9: timer auto-reload, 3 interrupts ----
        li    gp, 9
        li    t0, TIMER
        li    t1, 400               # period > handler time
        sw    t1, 4(t0)             # LOAD
        sw    t1, 8(t0)             # COUNT
        li    t1, 7                 # EN | AUTO_RELOAD | IE
        sw    t1, 0(t0)
        li    t3, 12
        call  wait_log
        li    t0, TIMER
        sw    zero, 0(t0)           # stop
        li    t3, 12
        bne   s7, t3, fail          # exactly 3 timer interrupts
        li    t1, 1
        sw    t1, 16(t0)
        lw    t1, 0x224(zero)
        li    t2, 3
        bne   t1, t2, fail
        lw    t1, 0x22C(zero)
        bne   t1, t2, fail
        lw    t1, 0(t0)
        andi  t1, t1, 1
        bnez  t1, fail

# ---- test 10: nothing pending ----
        li    gp, 10
        csrci mstatus, 8
        nop
        nop
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        bnez  t1, fail
        li    t0, PLIC_CLM
        lw    t1, 0(t0)
        bnez  t1, fail              # claim returns 0

pass:   li    t0, TOHOST
        li    t1, 1
        sw    t1, 0(t0)
pass_l: j     pass_l

fail:   csrci mstatus, 8
        slli  t1, gp, 1
        ori   t1, t1, 1
        li    t0, TOHOST
        sw    t1, 0(t0)
fail_l: j     fail_l

# wait until s7 >= t3 (bounded); clobbers t0
wait_log:
        li    t0, 3000
wl:     bge   s7, t3, wl_ok
        addi  t0, t0, -1
        bnez  t0, wl
        j     fail
wl_ok:  ret

# ---------------------------------------------------------------------
# machine external interrupt handler: claim, log, service, complete
# ---------------------------------------------------------------------
trap:   csrr  a7, mcause
        li    t5, 0x8000000B
        bne   a7, t5, fail
        li    t5, PLIC_CLM
        lw    a6, 0(t5)             # claim
        slli  t6, s7, 2
        addi  t6, t6, LOG
        sw    a6, 0(t6)
        addi  s7, s7, 1
        li    t6, 1
        beq   a6, t6, h_uart
        li    t6, 2
        beq   a6, t6, h_gpio
        li    t6, 3
        beq   a6, t6, h_tmr
        li    t6, 6
        beq   a6, t6, h_ext
        j     h_done
h_uart: li    t6, UART
        lw    a4, 0(t6)             # pop RX FIFO -> line drops
        andi  a4, a4, 0xFF
        j     h_done
h_gpio: li    t6, GPIO
        li    a2, 0xFF
        sw    a2, 12(t6)            # W1C pending
        j     h_done
h_tmr:  li    t6, TIMER
        li    a2, 1
        sw    a2, 16(t6)            # W1C expired
        j     h_done
h_ext:  li    t6, GPIO
        lw    a2, 0(t6)
        andi  a2, a2, 0x7F          # drop ext_irq
        sw    a2, 0(t6)
h_done: li    t5, PLIC_CLM
        sw    a6, 0(t5)             # complete
        mret
