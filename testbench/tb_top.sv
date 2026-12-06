// =============================================================
// tb_pipeline.sv  –  Self-Checking Testbench (Phase 5)
// =============================================================
// PURPOSE:
//   Instead of the engineer manually reading GTKWave waveforms,
//   this testbench automatically:
//     1. Loads instruction.hex into instruction memory.
//     2. Runs the processor for enough cycles.
//     3. Reads the register file of the DUT directly.
//     4. Compares values against golden (expected) results.
//     5. Prints PASS or FAIL per test case.
//
// WHY THIS MATTERS (Interview talking point):
//   This is called a "self-checking" or "assertion-based" testbench.
//   In industry, this is the standard approach for regression testing.
//   Every time you change the RTL, you re-run the testbench and
//   immediately know if something broke — no manual waveform checking.
//
// HOW TO USE:
//   The testbench reads the hand-assembled instruction.hex.
//   The program loads known values into specific registers, and
//   we check those registers at end-of-simulation.
//
//   To use with GCC output: run programs/compile.bat first,
//   which regenerates instruction.hex from your C program.
// =============================================================

`timescale 1ns / 1ps

module tb_top;

    // -------------------------------------------------------
    // Clock and Reset
    // -------------------------------------------------------
    reg clk;
    reg reset;

    // 50 MHz clock: period = 20 ns, toggle every 10 ns
    initial clk = 0;
    always #10 clk = ~clk;

    // -------------------------------------------------------
    // Instantiate Device Under Test
    // -------------------------------------------------------
    wire uart_tx_pin;
    wire [7:0] gpio_out;
    reg  [7:0] gpio_in = 8'hA5;

    wire [31:0] dbg_pc;
    wire [31:0] tohost;
    wire        tohost_valid;

    // Phase 6: fast UART for simulation, program preloaded from file,
    //          IMEM load port unused (tied off)
    top_soc #(
        .UART_CLKS_PER_BIT(10),
        .IMEM_INIT_FILE("instruction.hex")
    ) dut (
        .clk(clk),
        .reset(reset),
        .uart_tx_pin(uart_tx_pin),
        .gpio_out(gpio_out),
        .gpio_in(gpio_in),
        // Phase 7 pins: idle levels (interrupt/peripheral tests are in tb_soc.sv)
        .uart_rx_pin(1'b1),
        .pwm_out(),
        .spi_sck(), .spi_mosi(), .spi_miso(1'b0), .spi_cs_n(),
        .i2c_scl_i(1'b1), .i2c_scl_oe(), .i2c_sda_i(1'b1), .i2c_sda_oe(),
        .ext_irq(1'b0),
        .imem_we(1'b0),
        .imem_waddr(10'd0),
        .imem_wdata(32'd0),
        .dbg_pc(dbg_pc),
        .tohost(tohost),
        .tohost_valid(tohost_valid)
    );

    // -------------------------------------------------------
    // Waveform Dump
    // -------------------------------------------------------
    initial begin
        $dumpfile("processor_sim.vcd");
        $dumpvars(0, tb_top);
    end

    // -------------------------------------------------------
    // Test Infrastructure
    // -------------------------------------------------------
    integer pass_count;
    integer fail_count;

    task check;
        input [31:0] actual;
        input [31:0] expected;
        input [8*32:1] test_name;
        begin
            if (actual === expected) begin
                $display("  [PASS] %0s: got 0x%08h", test_name, actual);
                pass_count = pass_count + 1;
            end else begin
                $display("  [FAIL] %0s: expected 0x%08h, got 0x%08h", test_name, expected, actual);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // -------------------------------------------------------
    // Hand-Assembled Program (instruction.hex format):
    //   This is what runs in the processor.
    //   The hex file encodes the following RV32I instructions:
    //
    //   PC  | Instruction           | Assembly
    //   ----+-----------------------+-----------------------
    //   0   | addi x1,  x0,  5     | x1  = 5
    //   4   | addi x2,  x0,  10    | x2  = 10
    //   8   | add  x3,  x1,  x2    | x3  = 15  (EX→EX forward)
    //   12  | sub  x4,  x2,  x1    | x4  = 5   (EX→EX forward)
    //   16  | addi x5,  x0,  0     | x5  = 0   (base address)
    //   20  | sw   x3,  0(x5)      | mem[0] = 15 (store)
    //   24  | lw   x6,  0(x5)      | x6  = 15  (load → hazard stall)
    //   28  | add  x7,  x6,  x1    | x7  = 20  (after load-use stall)
    //   32  | addi x8,  x0,  -1    | x8  = -1  (sign extension test)
    //   36  | add  x9,  x8,  x1    | x9  = 4   (uses forwarded neg val)
    //   40  | lui  x10, 1          | x10 = 0x00001000 (UART base)
    //   44  | sw   x3,  0(x10)     | TX_DATA = 15
    //   48  | lui  x11, 2          | x11 = 0x00002000 (GPIO base)
    //   52  | sw   x1,  0(x11)     | GPIO_OUT = 5
    //   56  | lw   x12, 4(x11)     | x12 = GPIO_IN (0xA5)
    //
    //   Expected register values at end:
    //     x1=5, x2=10, x3=15, x4=5, x5=0, x6=15, x7=20, x8=-1 (0xFFFFFFFF), x9=4, x10=0x1000, x11=0x2000, x12=0xA5
    // -------------------------------------------------------

    // -------------------------------------------------------
    // IMPORTANT: The instruction.hex file is loaded by the
    // instruction_memory module using $readmemh at $initial.
    // Here we just wait long enough for the program to finish.
    //
    // Cycle budget calculation:
    //   10 instructions × (1 cycle/instr + pipeline depth=5) = ~50 cycles
    //   Load-use stall = 1 extra cycle per LW-use pair
    //   Branch flush = 2 extra cycles per taken branch
    //   We use 200 cycles for safety.
    // -------------------------------------------------------

    integer cycle_count;

    initial begin
        // Initialize counters
        pass_count = 0;
        fail_count = 0;
        cycle_count = 0;

        // -------------------------------------------------------
        // Apply Reset for 3 cycles
        // REASON: The pipeline registers all have reset values of 0.
        //         The PC starts at 0. We hold reset for a few cycles
        //         to flush any garbage and then let the CPU run.
        // -------------------------------------------------------
        reset = 1'b1;
        repeat(3) @(posedge clk);
        @(negedge clk);     // release on falling edge for clean setup
        reset = 1'b0;

        $display("\n========================================");
        $display("  RISC-V Pipeline Self-Checking Testbench");
        $display("  Phase 3-6 – Zicsr + SoC + FPGA-ready IMEM");
        $display("========================================\n");
        $display("[INFO] Reset de-asserted. Running program...");

        // -------------------------------------------------------
        // Run for 500 cycles – enough for CSR instructions in Phase 5
        // -------------------------------------------------------
        repeat(500) @(posedge clk);

        // -------------------------------------------------------
        // CHECK RESULTS
        // We access the register file directly through the DUT
        // hierarchy. This is a common verification technique.
        // -------------------------------------------------------
        $display("\n--- Register File Check Results ---");

        check(dut.cpu.rfu.reg_mem[1],  32'd5,          "x1  = 5          (addi x1,x0,5)    ");
        check(dut.cpu.rfu.reg_mem[2],  32'd10,         "x2  = 10         (addi x2,x0,10)   ");
        check(dut.cpu.rfu.reg_mem[3],  32'd15,         "x3  = 15         (add  x3,x1,x2)   ");
        check(dut.cpu.rfu.reg_mem[4],  32'd5,          "x4  = 5          (sub  x4,x2,x1)   ");
        check(dut.cpu.rfu.reg_mem[5],  32'd0,          "x5  = 0          (addi x5,x0,0)    ");
        check(dut.cpu.rfu.reg_mem[6],  32'd15,         "x6  = 15         (lw   x6,0(x5))   ");
        check(dut.cpu.rfu.reg_mem[7],  32'd20,         "x7  = 20         (add  x7,x6,x1)   ");
        check(dut.cpu.rfu.reg_mem[8],  32'hFFFFFFFF,   "x8  = -1         (addi x8,x0,-1)   ");
        check(dut.cpu.rfu.reg_mem[9],  32'd4,          "x9  = 4          (add  x9,x8,x1)   ");
        check(dut.cpu.rfu.reg_mem[10], 32'h10000,      "x10 = 0x10000    (lui  x10,0x10)   ");
        check(dut.cpu.rfu.reg_mem[11], 32'h20000,      "x11 = 0x20000    (lui  x11,0x20)   ");
        check(dut.cpu.rfu.reg_mem[12], 32'h00A5,       "x12 = 0x00A5     (lw   x12,4(x11)) ");

        $display("\n--- AXI Peripheral State Check Results ---");
        check({24'b0, dut.uart.tx_shift_reg}, 32'd15,  "UART TX_DATA     (sw   x3,0(x10))  ");
        check({24'b0, gpio_out},              32'd5,   "GPIO_OUT pin     (sw   x1,0(x11))  ");

        // -------------------------------------------------------
        // Phase 5: CSR File Verification
        // -------------------------------------------------------
        $display("\n--- CSR File Check Results (Phase 5) ---");

        // x21 = old mscratch (= 0 before any write)
        check(dut.cpu.rfu.reg_mem[21], 32'd0,         "x21 = 0         (old mscratch before csrrw)");

        // x22 = mhartid (hardwired to 0)
        check(dut.cpu.rfu.reg_mem[22], 32'd0,         "x22 = 0         (mhartid, hardwired)        ");

        // mscratch CSR should now hold 0xAB (171)
        check(dut.cpu.csr.mscratch_reg, 32'h000000AB, "mscratch = 0xAB (csrrw wrote 0xAB)         ");

        // mtvec CSR should be 0x00100000 (set via csrrw x0, mtvec, x23)
        check(dut.cpu.csr.mtvec_reg,  32'h00100000,   "mtvec = 0x100000 (csrrw set trap vector)   ");

        // x24 = mcycle snapshot – must be non-zero (counter always running)
        if (dut.cpu.rfu.reg_mem[24] !== 32'd0) begin
            $display("  [PASS] x24 = %0d (mcycle running)", dut.cpu.rfu.reg_mem[24]);
            pass_count = pass_count + 1;
        end else begin
            $display("  [FAIL] x24 = 0 – mcycle counter not incrementing!");
            fail_count = fail_count + 1;
        end

        // -------------------------------------------------------
        // Phase 6: Mailbox / TOHOST (program-completion protocol)
        // -------------------------------------------------------
        $display("\n--- Mailbox Check Results (Phase 6) ---");
        check(tohost, 32'd1,                          "TOHOST = 1      (sw x26,0(x25) @0x30000)    ");
        // The halt loop (jal at 0x60) keeps fetching 0x60..0x68 before each flush
        if (dbg_pc >= 32'h60 && dbg_pc <= 32'h68) begin
            $display("  [PASS] DBG_PC = 0x%08h (inside halt loop 0x60-0x68)", dbg_pc);
            pass_count = pass_count + 1;
        end else begin
            $display("  [FAIL] DBG_PC = 0x%08h, expected inside halt loop 0x60-0x68", dbg_pc);
            fail_count = fail_count + 1;
        end

        // -------------------------------------------------------
        // Summary
        // -------------------------------------------------------
        $display("\n========================================");
        $display("  Results: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count == 0)
            $display("  *** ALL TESTS PASSED – PIPELINE IS CORRECT ***");
        else
            $display("  *** %0d TEST(S) FAILED – CHECK WAVEFORM ***", fail_count);
        $display("========================================\n");

        $finish;
    end

endmodule
