# =====================================================================
# pwm_timer_test.S - Phase 7: timer (polled) and PWM set-up
#  1  timer one-shot: EXPIRED after COUNT+1 ticks, EN cleared
#  2  prescaler: COUNT = 9, PRESCALE = 9 -> about 100 clocks
#  3  auto-reload: 5 expirations, timer keeps running, then stop
#  4  timer IRQ line reaches PLIC source 3 only when IE = 1
#  5  PWM registers read back; then PWM is left running:
#     PERIOD = 99 (100 steps), DUTY = 25 / 50 / 75 / 60, ch3 disabled.
#     The testbench (+pwm) measures 25 % / 50 % / 75 % / 0 %.
# =====================================================================
        .equ TOHOST,    0x00030000
        .equ TIMER,     0x00040000
        .equ PWM,       0x00050000
        .equ PLIC_PEND, 0x0C001000

        li    s0, TIMER

# ---- test 1: one-shot ----
        li    gp, 1
        li    t1, 50
        sw    t1, 8(s0)             # COUNT
        sw    zero, 12(s0)          # PRESCALE 0
        csrr  s1, mcycle
        li    t1, 1
        sw    t1, 0(s0)             # EN
t1w:    lw    t1, 16(s0)
        beqz  t1, t1w
        csrr  s2, mcycle
        sub   s2, s2, s1
        li    t2, 50
        blt   s2, t2, fail          # not too early
        li    t2, 120
        blt   t2, s2, fail          # not too late
        lw    t1, 0(s0)
        andi  t1, t1, 1
        bnez  t1, fail              # one-shot: EN cleared
        li    t1, 1
        sw    t1, 16(s0)            # W1C
        lw    t1, 16(s0)
        bnez  t1, fail

# ---- test 2: prescaler ----
        li    gp, 2
        li    t1, 9
        sw    t1, 8(s0)
        sw    t1, 12(s0)            # one tick every 10 clocks
        csrr  s1, mcycle
        li    t1, 1
        sw    t1, 0(s0)
t2w:    lw    t1, 16(s0)
        beqz  t1, t2w
        csrr  s2, mcycle
        sub   s2, s2, s1
        li    t2, 100
        blt   s2, t2, fail
        li    t2, 170
        blt   t2, s2, fail
        li    t1, 1
        sw    t1, 16(s0)
        sw    zero, 12(s0)

# ---- test 3: auto-reload ----
        li    gp, 3
        li    t1, 60
        sw    t1, 4(s0)             # LOAD
        sw    t1, 8(s0)             # COUNT
        li    t1, 3                 # EN | AUTO_RELOAD
        sw    t1, 0(s0)
        li    s1, 0
t3w:    lw    t1, 16(s0)
        beqz  t1, t3w
        li    t1, 1
        sw    t1, 16(s0)            # clear
        addi  s1, s1, 1
        li    t2, 5
        blt   s1, t2, t3w
        lw    t1, 0(s0)
        andi  t1, t1, 1
        beqz  t1, fail              # still running
        sw    zero, 0(s0)           # stop
        li    t1, 1
        sw    t1, 16(s0)

# ---- test 4: irq line ----
        li    gp, 4
        li    t1, 3
        sw    t1, 8(s0)
        li    t1, 1                 # EN, IE = 0
        sw    t1, 0(s0)
t4w:    lw    t1, 16(s0)
        beqz  t1, t4w
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        andi  t1, t1, 8
        bnez  t1, fail              # no request without IE
        li    t1, 4
        sw    t1, 0(s0)             # IE (timer stopped, EXPIRED still set)
        nop
        lw    t1, 0(t0)
        andi  t1, t1, 8
        beqz  t1, fail
        sw    zero, 0(s0)
        li    t1, 1
        sw    t1, 16(s0)

# ---- test 5: PWM ----
        li    gp, 5
        li    s0, PWM
        li    t1, 99
        sw    t1, 4(s0)             # PERIOD
        sw    zero, 8(s0)           # PRESCALE
        li    t1, 25
        sw    t1, 16(s0)
        li    t1, 50
        sw    t1, 20(s0)
        li    t1, 75
        sw    t1, 24(s0)
        li    t1, 60
        sw    t1, 28(s0)
        li    t1, 7                 # ch0..2 on, ch3 off
        sw    t1, 0(s0)
        lw    t1, 4(s0)
        li    t2, 99
        bne   t1, t2, fail
        lw    t1, 24(s0)
        li    t2, 75
        bne   t1, t2, fail
        lw    t1, 0(s0)
        li    t2, 7
        bne   t1, t2, fail
        lw    t1, 12(s0)            # counter is moving
        lw    t2, 12(s0)
        beq   t1, t2, fail

pass:   li    t0, TOHOST
        li    t1, 1
        sw    t1, 0(t0)
pass_l: j     pass_l

fail:   slli  t1, gp, 1
        ori   t1, t1, 1
        li    t0, TOHOST
        sw    t1, 0(t0)
fail_l: j     fail_l
