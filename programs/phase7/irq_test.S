# =====================================================================
# irq_test.S - Phase 7: end-to-end test of the trap path
# ---------------------------------------------------------------------
#  1  ECALL: mcause = 11, mepc = PC of ecall, returns once
#  2  EBREAK: mcause = 3, mtval = PC
#  3  illegal instructions (0x00000000, 0xFFFFFFFF, MUL, bad SYSTEM)
#  4  CSR write immediately before a trap is not lost (bug T3):
#     "csrw mtvec, new ; ecall" must enter the NEW handler; that handler
#     does "csrw mepc ; mret" back to back
#  5  instruction after ECALL executes exactly once
#  6  MSI via CLINT msip: masked by mie, visible in mip, taken as soon
#     as mstatus.MIE is set, mcause = 0x80000003
#  7  vectored mtvec: MSI enters BASE+4*3, ECALL still enters BASE
#  8  MTI via CLINT mtimecmp: mcause = 0x80000007
#  9  interrupt stress: the same computation (loads, stores, load-use,
#     branches) with and without ~100 timer interrupts must give the
#     same checksum (bugs T1, T4, T5: no lost / doubled instructions)
# 10  WFI executes as a NOP (no trap)
# 11  minstret / mcycle count
# 12  misa / mstatus.MPP read values
# 13  no instruction after an MRET ever executed (bug T2)
#
# Register use: main code s0-s6, t0-t4, ra; the trap handler only
# touches t5, t6, a2-a7, s7-s11:
#   s10 exceptions taken   s11 interrupts taken   s9 timer re-arm delta
#   a7 last mcause   a6 last mepc   a5 last mtval   a3 vector marker
#   a4 set to 0x22 by trap2   s8 wrong-path counter (must stay 0)
# Build: python tools/rvasm.py programs/phase7/irq_test.S programs/phase7/irq_test.hex
# =====================================================================
        .equ TOHOST,   0x00030000
        .equ MSIP,     0x02000000
        .equ MTIMECMP, 0x02004000
        .equ MTIMECMPH,0x02004004
        .equ MTIME,    0x0200BFF8

        li    s8, 0
        li    s9, 0
        li    s10, 0
        li    s11, 0
        la    t0, trap
        csrw  mtvec, t0
        li    t0, MTIMECMPH          # mtimecmp = 0x00000000_FFFFFFFF (far away)
        sw    zero, 0(t0)
        li    t0, MTIMECMP
        li    t1, -1
        sw    t1, 0(t0)

# ---- test 1: ecall ----
        li    gp, 1
ecall1: ecall
        li    t1, 1
        bne   s10, t1, fail
        li    t1, 11
        bne   a7, t1, fail
        la    t1, ecall1
        bne   a6, t1, fail

# ---- test 2: ebreak ----
        li    gp, 2
ebrk:   ebreak
        li    t1, 2
        bne   s10, t1, fail
        li    t1, 3
        bne   a7, t1, fail
        la    t1, ebrk
        bne   a5, t1, fail

# ---- test 3: illegal instructions ----
        li    gp, 3
ill1:   .word 0x00000000
        li    t1, 2
        bne   a7, t1, fail
        la    t1, ill1
        bne   a6, t1, fail
        .word 0xFFFFFFFF
        .word 0x02208033            # mul x0, x1, x2 (M not implemented)
        .word 0x00004073            # SYSTEM funct3 = 4 (reserved)
        .word 0x00200073            # unknown privileged instruction
        li    t1, 7
        bne   s10, t1, fail
        li    t1, 2
        bne   a7, t1, fail

# ---- test 4: CSR write right before a trap ----
        li    gp, 4
        li    a4, 0
        la    t0, trap2
        csrw  mtvec, t0
        ecall                       # must use the new mtvec
        bne   a4, zero, t4ok        # a4 = 0x22 only if trap2 ran
        j     fail
t4ok:   li    t1, 0x22
        bne   a4, t1, fail
        la    t0, trap
        csrw  mtvec, t0

# ---- test 5: instruction after a trap executes once ----
        li    gp, 5
        li    s7, 0
        ecall
        addi  s7, s7, 1
        addi  s7, s7, 1
        li    t1, 2
        bne   s7, t1, fail

# ---- test 6: machine software interrupt ----
        li    gp, 6
        csrw  mie, zero
        csrsi mstatus, 8            # MIE = 1, but MSIE = 0
        li    t0, MSIP
        li    t1, 1
        sw    t1, 0(t0)             # raise msip
        lw    t1, 0(t0)
        nop
        nop
        bne   s11, zero, fail       # masked by mie: not taken
        csrr  t1, mip
        andi  t1, t1, 8
        beqz  t1, fail              # but pending in mip
        csrci mstatus, 8            # MIE = 0
        li    t1, 8
        csrw  mie, t1               # MSIE = 1
        nop
        nop
        bne   s11, zero, fail       # still masked by mstatus.MIE
        csrsi mstatus, 8            # now it must be taken
        nop
        nop
        nop
        li    t1, 1
        bne   s11, t1, fail
        li    t1, 0x80000003
        bne   a7, t1, fail
        csrr  t1, mstatus
        andi  t1, t1, 8
        beqz  t1, fail              # MIE restored by mret

# ---- test 7: vectored mode ----
        li    gp, 7
        li    a3, 0
        la    t0, vtable
        ori   t0, t0, 1
        csrw  mtvec, t0
        li    t0, MSIP
        li    t1, 1
        sw    t1, 0(t0)
        nop
        nop
        nop
        li    t1, 3
        bne   a3, t1, fail          # entered through vtable + 12
        li    t1, 2
        bne   s11, t1, fail
        li    a3, 0
        ecall                       # exceptions still go to BASE
        bne   a3, zero, fail
        li    t1, 9
        bne   s10, t1, fail

# ---- test 8: machine timer interrupt (one shot) ----
        li    gp, 8
        li    t1, 0x80
        csrw  mie, t1               # MTIE only
        li    s9, 0                 # handler disables the timer
        li    t0, MTIME
        lw    t1, 0(t0)
        addi  t1, t1, 60
        li    t0, MTIMECMP
        sw    t1, 0(t0)
        li    t2, 1000
t8wait: li    t1, 3
        beq   s11, t1, t8done
        addi  t2, t2, -1
        bnez  t2, t8wait
        j     fail
t8done: li    t1, 0x80000007
        bne   a7, t1, fail
        li    t1, 7
        bne   a3, t1, fail          # came through vtable + 28

# ---- test 9: interrupt stress ----
        li    gp, 9
        csrci mstatus, 8            # reference run: interrupts off
        call  compute
        mv    s6, s0
        mv    s5, s11
        li    s9, 60                # re-arm every 60..91 cycles
        li    t0, MTIME
        lw    t1, 0(t0)
        addi  t1, t1, 40
        li    t0, MTIMECMP
        sw    t1, 0(t0)
        csrsi mstatus, 8            # interrupts on
        call  compute
        csrci mstatus, 8
        li    s9, 0
        li    t0, MTIMECMP
        li    t1, -1
        sw    t1, 0(t0)
        bne   s0, s6, fail          # same checksum
        sub   t1, s11, s5
        li    t2, 40
        blt   t1, t2, fail          # and really interrupted (>= 40 times)

# ---- test 10: wfi is a nop ----
        li    gp, 10
        mv    t2, s10
        wfi
        bne   s10, t2, fail

# ---- test 11: counters ----
        li    gp, 11
        csrr  t0, minstret
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        csrr  t1, minstret
        sub   t1, t1, t0
        li    t2, 9
        blt   t1, t2, fail
        li    t2, 14
        blt   t2, t1, fail
        csrr  t0, mcycle
        csrr  t1, mcycle
        beq   t0, t1, fail
        csrr  t1, instret           # read-only shadow
        beqz  t1, fail

# ---- test 12: misa / mstatus ----
        li    gp, 12
        csrr  t0, misa
        li    t1, 0x40000100
        bne   t0, t1, fail
        csrr  t0, mstatus
        li    t1, 0x1800
        and   t0, t0, t1
        bne   t0, t1, fail          # MPP = 3 (M-mode)

# ---- test 13: no wrong-path execution after mret ----
        li    gp, 13
        bnez  s8, fail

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

# ---------------------------------------------------------------------
# compute: checksum of a loop with loads, stores, load-use and branches
# out: s0. clobbers s1-s4, t0-t4
# ---------------------------------------------------------------------
compute:
        li    s3, 0x100
        li    t1, 0
czero:  slli  t2, t1, 2
        add   t2, t2, s3
        sw    zero, 0(t2)
        addi  t1, t1, 1
        li    t2, 8
        blt   t1, t2, czero
        li    s0, 0x1234
        li    s4, 0
        li    s1, 0
        li    s2, 300
cloop:  addi  s0, s0, 7
        slli  t0, s0, 3
        xor   s0, s0, t0
        andi  t1, s1, 7
        slli  t1, t1, 2
        add   t1, t1, s3
        lw    t2, 0(t1)
        add   s4, s4, t2            # load-use, accumulating (catches bug T4)
        add   t2, t2, s0
        sw    t2, 0(t1)
        srli  t3, s0, 5
        add   s0, s0, t3
        andi  t4, s1, 1
        beqz  t4, cskip
        addi  s0, s0, -3
cskip:  addi  s1, s1, 1
        blt   s1, s2, cloop
        li    t1, 0
cfold:  slli  t2, t1, 2
        add   t2, t2, s3
        lw    t3, 0(t2)
        xor   s0, s0, t3
        addi  t1, t1, 1
        li    t2, 8
        blt   t1, t2, cfold
        xor   s0, s0, s4
        ret

# ---------------------------------------------------------------------
# main trap handler (direct mode, and BASE entry of the vector table)
# ---------------------------------------------------------------------
trap:   csrr  a7, mcause
        csrr  a6, mepc
        bltz  a7, t_irq
        csrr  a5, mtval
        addi  t6, a6, 4             # skip the faulting instruction
        csrw  mepc, t6
        addi  s10, s10, 1
        mret
        addi  s8, s8, 1             # wrong path: must never run
        addi  s8, s8, 1
t_irq:  addi  s11, s11, 1
        andi  t6, a7, 15
        li    t5, 3
        beq   t6, t5, t_msi
        li    t5, 7
        beq   t6, t5, t_mti
        j     fail
t_msi:  li    t5, MSIP
        sw    zero, 0(t5)
        lw    t6, 0(t5)             # read back: the clear has landed
        mret
        addi  s8, s8, 1
t_mti:  li    t5, MTIMECMP
        beqz  s9, t_moff
        li    t6, MTIME
        lw    t6, 0(t6)
        add   t6, t6, s9
        andi  a2, s11, 31
        add   t6, t6, a2            # vary the period: hit every instruction
        sw    t6, 0(t5)
        lw    a2, 0(t5)
        mret
        addi  s8, s8, 1
t_moff: li    t6, -1
        sw    t6, 0(t5)
        lw    a2, 0(t5)
        mret
        addi  s8, s8, 1

# second handler for test 4 (csrw mepc immediately followed by mret)
trap2:  li    a4, 0x22
        csrr  t6, mepc
        addi  t6, t6, 4
        csrw  mepc, t6
        mret
        addi  s8, s8, 1

# vector table (mtvec MODE = 1)
vtable: j     trap                  # 0  exceptions
        j     fail                  # 1
        j     fail                  # 2
        j     v_msi                 # 3  MSI
        j     fail                  # 4
        j     fail                  # 5
        j     fail                  # 6
        j     v_mti                 # 7  MTI
        j     fail                  # 8
        j     fail                  # 9
        j     fail                  # 10
        j     fail                  # 11 MEI
v_msi:  li    a3, 3
        j     trap
v_mti:  li    a3, 7
        j     trap
