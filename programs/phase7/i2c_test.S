# =====================================================================
# i2c_test.S - Phase 7: I2C master against the testbench slave model
# Slave: address 0x50, 256-byte register file (reg k = k at reset),
# auto-increment pointer, stretches SCL after every ACK (+i2c checks
# the slave memory from the testbench).
#  1  write 0x99, 0x66 to regs 3, 4   (START addr+W, ptr, data, data STOP)
#  2  read them back with a repeated START, ACK then NACK
#  3  read reg 0x10 (reset content 0x10)
#  4  wrong address 0x51 -> RX_NACK
#  5  DONE flag (W1C) and IRQ line -> PLIC source 5
# CMD bits: 1 START, 2 STOP, 4 WRITE, 8 READ, 16 NACK
# =====================================================================
        .equ TOHOST,    0x00030000
        .equ I2C,       0x00070000
        .equ PLIC_PEND, 0x0C001000

        li    s0, I2C
        li    t1, 4
        sw    t1, 0(s0)             # CLKDIV: quarter period = 5 clocks

# ---- test 1: write two registers ----
        li    gp, 1
        li    a0, 0xA0              # 0x50 << 1 | W
        li    a1, 5                 # START | WRITE
        call  i2c
        bnez  a2, fail              # slave ACKed
        li    a0, 0x03
        li    a1, 4
        call  i2c
        bnez  a2, fail
        li    a0, 0x99
        li    a1, 4
        call  i2c
        bnez  a2, fail
        li    a0, 0x66
        li    a1, 6                 # WRITE | STOP
        call  i2c
        bnez  a2, fail

# ---- test 2: read back with repeated start ----
        li    gp, 2
        li    a0, 0xA0
        li    a1, 5
        call  i2c
        li    a0, 0x03
        li    a1, 4
        call  i2c
        li    a0, 0xA1              # repeated START, addr + R
        li    a1, 5
        call  i2c
        bnez  a2, fail
        li    a1, 8                 # READ, ACK
        call  i2c
        li    t2, 0x99
        bne   a3, t2, fail
        li    a1, 26                # READ | NACK | STOP
        call  i2c
        li    t2, 0x66
        bne   a3, t2, fail

# ---- test 3: reset content ----
        li    gp, 3
        li    a0, 0xA0
        li    a1, 5
        call  i2c
        li    a0, 0x10
        li    a1, 4
        call  i2c
        li    a0, 0xA1
        li    a1, 5
        call  i2c
        li    a1, 26
        call  i2c
        li    t2, 0x10
        bne   a3, t2, fail

# ---- test 4: nobody at 0x51 ----
        li    gp, 4
        li    a0, 0xA2
        li    a1, 7                 # START | WRITE | STOP
        call  i2c
        beqz  a2, fail              # NACK expected

# ---- test 5: DONE / irq ----
        li    gp, 5
        lw    t1, 16(s0)
        andi  t1, t1, 4
        beqz  t1, fail
        li    t1, 1
        sw    t1, 20(s0)            # IE
        nop
        li    t0, PLIC_PEND
        lw    t1, 0(t0)
        andi  t1, t1, 32
        beqz  t1, fail
        li    t1, 4
        sw    t1, 16(s0)            # W1C DONE
        lw    t1, 16(s0)
        andi  t1, t1, 4
        bnez  t1, fail
        sw    zero, 20(s0)

pass:   li    t0, TOHOST
        li    t1, 1
        sw    t1, 0(t0)
pass_l: j     pass_l

fail:   slli  t1, gp, 1
        ori   t1, t1, 1
        li    t0, TOHOST
        sw    t1, 0(t0)
fail_l: j     fail_l

# run one command: a0 = TX byte, a1 = CMD
# returns a2 = RX_NACK, a3 = RXDATA
i2c:    sw    a0, 4(s0)
        sw    a1, 8(s0)
        li    t0, 20000
iw:     lw    t1, 16(s0)
        andi  t2, t1, 1
        beqz  t2, idone
        addi  t0, t0, -1
        bnez  t0, iw
        j     fail
idone:  srli  a2, t1, 1
        andi  a2, a2, 1
        lw    a3, 12(s0)
        ret
