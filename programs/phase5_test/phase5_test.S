# =====================================================================
# phase5_test.S - program run by testbench/tb_top.sv (19 checks)
# Same instructions as the original hand-encoded instruction.hex
# (PC 0x00-0x50). Phase 6 adds a TOHOST write before the halt loop so
# the riscv_soc_axi wrapper / Zynq PS can see that the program ended.
# Build:  python tools/rvasm.py programs/phase5_test/phase5_test.S instruction.hex
# =====================================================================
        addi  x1, x0, 5          # x1 = 5
        addi  x2, x0, 10         # x2 = 10
        add   x3, x1, x2         # x3 = 15   (EX->EX forwarding)
        sub   x4, x2, x1         # x4 = 5    (EX->EX forwarding)
        addi  x5, x0, 0          # x5 = 0    (SRAM base)
        sw    x3, 0(x5)          # mem[0] = 15
        lw    x6, 0(x5)          # x6 = 15   (load-use stall)
        add   x7, x6, x1         # x7 = 20
        addi  x8, x0, -1         # x8 = 0xFFFFFFFF
        add   x9, x8, x1         # x9 = 4
        lui   x10, 0x10          # x10 = 0x00010000 (UART)
        sw    x3, 0(x10)         # UART TX_DATA = 15
        lui   x11, 0x20          # x11 = 0x00020000 (GPIO)
        sw    x1, 0(x11)         # GPIO_OUT = 5
        lw    x12, 4(x11)        # x12 = GPIO_IN (0xA5)
# ---- Phase 5: Zicsr ----
        addi  x20, x0, 0xAB      # scratch value 171
        csrrw x21, mscratch, x20 # x21 = 0, mscratch = 0xAB
        csrrs x22, mhartid, x0   # x22 = 0
        lui   x23, 0x100         # x23 = 0x00100000
        csrrw x0, mtvec, x23     # mtvec = 0x00100000
        csrrs x24, mcycle, x0    # x24 = cycle count
# ---- Phase 6: report completion to the mailbox (0x0003_0000) ----
        lui   x25, 0x30          # x25 = 0x00030000
        addi  x26, x0, 1         # 1 = PASS/finished
        sw    x26, 0(x25)        # TOHOST = 1
halt:   jal   x0, halt           # infinite loop
