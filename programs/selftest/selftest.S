# =====================================================================
# selftest.S - self-checking RV32I program for the FPGA / IP flow
# ---------------------------------------------------------------------
# Result protocol (riscv-tests style) via the mailbox at 0x0003_0000:
#     TOHOST = 1              -> all tests passed
#     TOHOST = (N << 1) | 1   -> test N failed   (N is in gp / x3)
# The Zynq PS (or tb_axi_wrapper.sv) loads this program over AXI,
# releases HOLD and polls STATUS.DONE, then reads TOHOST.
# Expects gpio_in = 0x5A (testbench drives it; on the board tie it to
# a Constant IP with value 0x5A, or delete test 13).
#
# Build:  python tools/rvasm.py programs/selftest/selftest.S programs/selftest/selftest.hex
# =====================================================================

# ---- test 1: add / sub ----
        li    gp, 1
        li    t0, 100
        li    t1, -30
        add   t2, t0, t1          # 70
        li    t3, 70
        bne   t2, t3, fail
        sub   t2, t1, t0          # -130
        li    t3, -130
        bne   t2, t3, fail

# ---- test 2: shifts ----
        li    gp, 2
        li    t0, -16             # 0xFFFFFFF0
        slli  t1, t0, 4
        li    t3, -256
        bne   t1, t3, fail
        srli  t1, t0, 28          # 0xF
        li    t3, 15
        bne   t1, t3, fail
        srai  t1, t0, 2           # -4
        li    t3, -4
        bne   t1, t3, fail
        li    t4, 3
        sll   t1, t3, t4          # -32
        li    t5, -32
        bne   t1, t5, fail
        srl   t1, t0, t4          # 0x1FFFFFFE
        li    t5, 0x1FFFFFFE
        bne   t1, t5, fail
        sra   t1, t0, t4          # -2
        li    t5, -2
        bne   t1, t5, fail

# ---- test 3: compares ----
        li    gp, 3
        li    t0, -1
        li    t1, 1
        slt   t2, t0, t1          # 1 (signed)
        li    t3, 1
        bne   t2, t3, fail
        sltu  t2, t0, t1          # 0 (unsigned: 0xFFFFFFFF > 1)
        bne   t2, zero, fail
        slti  t2, t0, 0           # 1
        bne   t2, t3, fail
        sltiu t2, t1, 2           # 1
        bne   t2, t3, fail

# ---- test 4: logic ----
        li    gp, 4
        li    t0, 0x0F0F
        li    t1, 0x00FF
        xor   t2, t0, t1
        li    t3, 0x0FF0
        bne   t2, t3, fail
        or    t2, t0, t1
        li    t3, 0x0FFF
        bne   t2, t3, fail
        and   t2, t0, t1
        li    t3, 0x000F
        bne   t2, t3, fail
        xori  t2, t0, -1          # ~0x0F0F
        li    t3, 0xFFFFF0F0
        bne   t2, t3, fail
        ori   t2, t0, 0x70
        li    t3, 0x0F7F
        bne   t2, t3, fail
        andi  t2, t0, 0x7F0
        li    t3, 0x0700
        bne   t2, t3, fail

# ---- test 5: lui / auipc ----
        li    gp, 5
        lui   t0, 0x12345
        li    t1, 0x12345000
        bne   t0, t1, fail
here:   auipc t2, 0               # t2 = address of 'here'
        li    t3, here
        bne   t2, t3, fail

# ---- test 6: forwarding chain (EX->EX, MEM->EX) ----
        li    gp, 6
        li    t0, 1
        add   t0, t0, t0          # 2
        add   t0, t0, t0          # 4
        add   t0, t0, t0          # 8
        addi  t1, t0, 0
        add   t1, t1, t0          # 16
        li    t3, 16
        bne   t1, t3, fail

# ---- test 7: SRAM store / load + load-use hazard ----
        li    gp, 7
        li    s0, 0x100           # SRAM offset 0x100
        li    t0, 0x13579BDF
        sw    t0, 0(s0)
        li    t1, 0x2468ACE0
        sw    t1, 4(s0)
        lw    t2, 0(s0)
        bne   t2, t0, fail        # load-use
        lw    t2, 4(s0)
        addi  t2, t2, 1           # load-use into ALU
        li    t3, 0x2468ACE1
        bne   t2, t3, fail

# ---- test 8: branches ----
        li    gp, 8
        li    t0, -5
        li    t1, 3
        beq   t0, t1, fail
        bge   t0, t1, fail
        bltu  t0, t1, fail        # 0xFFFFFFFB > 3 unsigned
        blt   t1, t0, fail
        bgeu  t1, t0, fail
        blt   t0, t1, br1
        j     fail
br1:    bgeu  t0, t1, br2
        j     fail
br2:    bne   t0, t1, br3
        j     fail
br3:    bltu  t1, t0, br4
        j     fail
br4:

# ---- test 9: jal / jalr ----
        li    gp, 9
        li    s1, 0
        jal   ra, sub1
        li    t3, 7
        bne   s1, t3, fail
        j     after_sub
sub1:   li    s1, 7
        jalr  x0, 0(ra)           # return
        j     fail                # must be skipped
after_sub:

# ---- test 10: GPIO out + in ----
        li    gp, 10
        lui   s2, 0x20            # GPIO base 0x00020000
        li    t0, 0xC3
        sw    t0, 0(s2)
        lw    t1, 0(s2)           # read back GPIO_OUT
        bne   t1, t0, fail
        lw    t1, 4(s2)           # GPIO_IN
        li    t3, 0x5A
        bne   t1, t3, fail

# ---- test 11: unmapped address -> default slave, no hang ----
        li    gp, 11
        lui   t0, 0x1000          # 0x01000000 is not mapped (Phase 7: 0x0005_0000 is now PWM)
        sw    t1, 0(t0)           # must complete (DECERR ignored)
        lw    t2, 0(t0)
        li    t3, 0xDEADBEEF
        bne   t2, t3, fail

# ---- test 12: CSR read/write ----
        li    gp, 12
        li    t0, 0x5A5A
        csrrw t1, mscratch, t0
        csrrs t2, mscratch, zero
        bne   t2, t0, fail
        csrrwi zero, mscratch, 9
        csrr  t2, mscratch
        li    t3, 9
        bne   t2, t3, fail

# ---- all passed ----
pass:   lui   t0, 0x20
        li    t1, 0x3C
        sw    t1, 0(t0)           # GPIO_OUT = 0x3C (visible "pass" pattern)
        lui   t0, 0x30            # mailbox
        li    t1, 1
        sw    t1, 0(t0)           # TOHOST = 1
pass_loop:
        j     pass_loop

fail:   lui   t0, 0x20
        li    t1, 0xFF
        sw    t1, 0(t0)           # GPIO_OUT = 0xFF (visible "fail" pattern)
        slli  t1, gp, 1
        ori   t1, t1, 1           # (N << 1) | 1
        lui   t0, 0x30
        sw    t1, 0(t0)           # TOHOST
fail_loop:
        j     fail_loop
