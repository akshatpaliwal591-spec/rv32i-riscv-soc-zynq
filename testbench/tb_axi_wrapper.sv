// =============================================================
// tb_axi_wrapper.sv  –  Phase 6: testbench for riscv_soc_axi
// =============================================================
// Plays the role of the Zynq PS (Cortex-A53) on the S_AXI port and
// runs exactly the sequence the Vitis bare-metal app runs on the
// board:
//   1. read ID, check reset values
//   2. HOLD=1, write a program into IMEM over AXI, HOLD=0
//   3. poll STATUS.DONE, read TOHOST / GPIO / CYCLES / PC
//   4. reload a different program without any re-synthesis
//
// Programs (one 32-bit word per line):
//   programs/selftest/selftest.hex   (self-checking, 12 tests)
//   instruction.hex                  (phase-5 regression program)
// =============================================================

`timescale 1ns / 1ps

module tb_axi_wrapper;

    // ---------------- clock / reset ----------------
    reg clk;
    reg aresetn;
    initial clk = 0;
    always #5 clk = ~clk;              // 100 MHz, like pl_clk0

    // ---------------- AXI4-Lite master signals ----------------
    reg  [15:0] awaddr;  reg awvalid;  wire awready;
    reg  [31:0] wdata;   reg [3:0] wstrb;  reg wvalid;  wire wready;
    wire [1:0]  bresp;   wire bvalid;  reg bready;
    reg  [15:0] araddr;  reg arvalid;  wire arready;
    wire [31:0] rdata;   wire [1:0] rresp;  wire rvalid;  reg rready;

    wire        uart_tx;
    wire [7:0]  gpio_out;
    reg  [7:0]  gpio_in;
    wire        done_irq;
    wire        spi_mosi, scl_o_t, sda_o_t;      // Phase 7 pins (pulled-up I2C)

    riscv_soc_axi #(
        .UART_CLKS_PER_BIT(10)         // fast UART for simulation
    ) dut (
        .aclk(clk), .aresetn(aresetn),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'b000), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arprot(3'b000), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
        .uart_tx(uart_tx), .uart_rx(uart_tx),          // Phase 7: UART loopback
        .gpio_out(gpio_out), .gpio_in(gpio_in),
        .pwm_out(),
        .spi_sck(), .spi_mosi(spi_mosi), .spi_miso(spi_mosi), .spi_cs_n(),
        .i2c_scl_i(scl_o_t ? 1'b1 : 1'b0), .i2c_scl_o(), .i2c_scl_t(scl_o_t),
        .i2c_sda_i(sda_o_t ? 1'b1 : 1'b0), .i2c_sda_o(), .i2c_sda_t(sda_o_t),
        .done_irq(done_irq)
    );

    initial begin
        $dumpfile("axi_wrapper_sim.vcd");
        $dumpvars(0, tb_axi_wrapper);
    end

    // ---------------- register map ----------------
    localparam [15:0] CTRL   = 16'h0000;
    localparam [15:0] STATUS = 16'h0004;
    localparam [15:0] PC     = 16'h0008;
    localparam [15:0] CYCLES = 16'h000C;
    localparam [15:0] GPIO   = 16'h0010;
    localparam [15:0] TOHOST = 16'h0014;
    localparam [15:0] ID     = 16'h0018;
    localparam [15:0] IMEM   = 16'h8000;   // Phase 8: 16 KB window (0x1000 = legacy 4 KB)

    // ---------------- check helper ----------------
    integer pass_count, fail_count;

    task check;
        input [31:0] actual;
        input [31:0] expected;
        input [8*48:1] name;
        begin
            if (actual === expected) begin
                $display("  [PASS] %0s : 0x%08h", name, actual);
                pass_count = pass_count + 1;
            end else begin
                $display("  [FAIL] %0s : expected 0x%08h, got 0x%08h", name, expected, actual);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // ---------------- AXI4-Lite master tasks ----------------
    // Signals are driven on the falling edge, sampled on the rising edge.
    integer guard;

    task axi_write;
        input [15:0] a;
        input [31:0] d;
        begin
            @(negedge clk);
            awaddr = a; wdata = d; wstrb = 4'hF;
            awvalid = 1'b1; wvalid = 1'b1; bready = 1'b1;
            guard = 0;
            @(posedge clk);
            while (!(awready && wready) && guard < 100) begin @(posedge clk); guard = guard + 1; end
            @(negedge clk);
            awvalid = 1'b0; wvalid = 1'b0;
            @(posedge clk);
            while (!bvalid && guard < 100) begin @(posedge clk); guard = guard + 1; end
            @(negedge clk);
            bready = 1'b0;
            if (guard >= 100) begin
                $display("  [FAIL] AXI write to 0x%04h timed out", a);
                fail_count = fail_count + 1;
            end
        end
    endtask

    task axi_read;
        input  [15:0] a;
        output [31:0] d;
        begin
            @(negedge clk);
            araddr = a; arvalid = 1'b1; rready = 1'b1;
            guard = 0;
            @(posedge clk);
            while (!arready && guard < 100) begin @(posedge clk); guard = guard + 1; end
            @(negedge clk);
            arvalid = 1'b0;
            @(posedge clk);
            while (!rvalid && guard < 100) begin @(posedge clk); guard = guard + 1; end
            d = rdata;
            @(negedge clk);
            rready = 1'b0;
            if (guard >= 100) begin
                $display("  [FAIL] AXI read from 0x%04h timed out", a);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // ---------------- program loading (what the A53 does) ----------------
    reg [31:0] prog [0:1023];
    integer    n_words, i;

    task load_program_file;
        input [8*64:1] fname;
        begin
            for (i = 0; i < 1024; i = i + 1) prog[i] = 32'hxxxxxxxx;
            $readmemh(fname, prog);
            n_words = 0;
            while (n_words < 1024 && prog[n_words] !== 32'hxxxxxxxx) n_words = n_words + 1;
        end
    endtask

    task load_and_run;
        begin
            axi_write(CTRL, 32'd1);                         // HOLD
            for (i = 0; i < n_words; i = i + 1)
                axi_write(IMEM + 4*i, prog[i]);
            axi_write(CTRL, 32'd0);                         // RUN
        end
    endtask

    reg [31:0] v, v2;
    integer    polls;

    task wait_done;
        begin
            polls = 0;
            v = 0;
            while (!v[1] && polls < 2000) begin
                axi_read(STATUS, v);
                polls = polls + 1;
            end
            if (!v[1]) begin
                $display("  [FAIL] timeout: DONE never set (PC = 0x%08h)", dut.dbg_pc);
                fail_count = fail_count + 1;
            end
        end
    endtask

    // ---------------- test sequence ----------------
    initial begin
        pass_count = 0; fail_count = 0;
        awaddr = 0; awvalid = 0; wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
        araddr = 0; arvalid = 0; rready = 0;
        gpio_in = 8'h5A;

        aresetn = 1'b0;
        repeat (5) @(posedge clk);
        @(negedge clk) aresetn = 1'b1;

        $display("\n========================================");
        $display("  riscv_soc_axi  -  AXI wrapper testbench");
        $display("========================================");

        // ---- 1. identification and reset state ----
        $display("\n--- 1. ID / reset state ---");
        axi_read(ID, v);       check(v, 32'h52563332, "ID register = 'RV32'");
        axi_read(CTRL, v);     check(v, 32'd1,        "CTRL.HOLD = 1 after reset");
        axi_read(STATUS, v);   check(v, 32'd0,        "STATUS = 0 (held, not done)");
        axi_read(16'h0100, v); check(v, 32'hDEADBEEF, "unmapped register reads 0xDEADBEEF");
        axi_write(STATUS, 32'hFFFFFFFF);
        axi_read(CTRL, v);     check(v, 32'd1,        "write to read-only reg ignored");

        // ---- 1b. Phase 8: both IMEM windows (CPU held, HOLD = 1) ----
        $display("\n--- 1b. IMEM windows ---");
        axi_write(16'h1000 + 4*5, 32'h1111_2222);         // legacy window, word 5
        axi_write(16'h8000 + 4*4095, 32'h3333_4444);      // new window, last word
        axi_write(16'h8000 + 4*1024, 32'h5555_6666);      // first word beyond 4 KB
        @(posedge clk);
        check(dut.soc.cpu.imu.mem[5],    32'h1111_2222, "0x1000 window writes IMEM word 5");
        check(dut.soc.cpu.imu.mem[4095], 32'h3333_4444, "0x8000 window writes IMEM word 4095");
        check(dut.soc.cpu.imu.mem[1024], 32'h5555_6666, "0x8000 window reaches past 4 KB");

        // ---- 2. self-checking program, expected PASS ----
        $display("\n--- 2. selftest.hex (gpio_in = 0x5A, expect PASS) ---");
        load_program_file("programs/selftest/selftest.hex");
        $display("  [INFO] loading %0d words over AXI", n_words);
        load_and_run;
        axi_read(STATUS, v);   check(v & 32'h1, 32'd1, "STATUS.RUNNING after HOLD=0");
        wait_done;
        axi_read(TOHOST, v);   check(v, 32'd1,        "TOHOST = 1 (all 12 tests pass)");
        axi_read(GPIO, v);     check(v, 32'h3C,       "GPIO_OUT = 0x3C (pass pattern)");
        check({31'd0, done_irq}, 32'd1,               "done_irq asserted");
        axi_read(CYCLES, v);
        repeat (20) @(posedge clk);
        axi_read(CYCLES, v2);
        check(v2, v,                                  "CYCLES frozen after DONE");
        $display("  [INFO] program took %0d cycles", v);
        axi_read(PC, v);
        $display("  [INFO] DBG_PC = 0x%08h (parked in pass_loop)", v);

        // ---- 3. same program, wrong gpio_in -> must report FAIL at test 10 ----
        $display("\n--- 3. selftest.hex (gpio_in = 0x00, expect FAIL at test 10) ---");
        gpio_in = 8'h00;
        axi_write(CTRL, 32'd1);
        axi_read(STATUS, v);   check(v, 32'd0,        "HOLD clears DONE/RUNNING");
        axi_write(CTRL, 32'd0);                     // IMEM still holds selftest
        wait_done;
        axi_read(TOHOST, v);   check(v, (32'd10 << 1) | 32'd1, "TOHOST = (10<<1)|1 (fail detected)");
        axi_read(GPIO, v);     check(v, 32'hFF,       "GPIO_OUT = 0xFF (fail pattern)");
        gpio_in = 8'h5A;

        // ---- 4. reload a different program (no re-synthesis) ----
        $display("\n--- 4. reload instruction.hex (phase-5 program) ---");
        load_program_file("instruction.hex");
        $display("  [INFO] loading %0d words over AXI", n_words);
        load_and_run;
        wait_done;
        axi_read(TOHOST, v);   check(v, 32'd1,        "TOHOST = 1");
        axi_read(GPIO, v);     check(v, 32'd5,        "GPIO_OUT = 5");
        check(dut.soc.cpu.rfu.reg_mem[7], 32'd20,     "x7 = 20 (load-use path)");
        check(dut.soc.cpu.csr.mscratch_reg, 32'hAB,   "mscratch = 0xAB");

        // ---- summary ----
        $display("\n========================================");
        $display("  Results: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count == 0)
            $display("  *** ALL WRAPPER TESTS PASSED ***");
        else
            $display("  *** %0d WRAPPER TEST(S) FAILED ***", fail_count);
        $display("========================================\n");
        $finish;
    end

    // global watchdog
    initial begin
        #5_000_000;
        $display("  [FAIL] global watchdog expired");
        $finish;
    end

endmodule
