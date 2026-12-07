`timescale 1ns / 1ps

// =============================================================
// tb_soc.sv  –  Phase 7 SoC testbench (interrupts + peripherals)
// =============================================================
// Runs ONE self-checking program, chosen with a plusarg:
//     vvp simv_soc +prog=programs/phase7/irq_test.hex [+pwm] [+spi] [+i2c]
//                  [+timeout=N]
// The program is written into IMEM through the load port while the
// CPU is held in reset (the same path the Zynq PS uses).
//
// Pass/fail comes from the program itself (riscv-tests protocol):
//     TOHOST = 1             -> PASS
//     TOHOST = (N << 1) | 1  -> FAIL in test N
//
// Board-level wiring modelled here:
//   * UART tx -> rx loopback          * SPI mosi -> miso loopback
//   * gpio_out -> gpio_in loopback    * ext_irq = gpio_out[7]
//   * I2C bus with pull-ups + a slave model (address 0x50, 256-byte
//     register file, auto-increment, clock stretching after each ACK)
//   * +pwm: after PASS, measure the duty cycle of the 4 PWM outputs
//   * +spi: check the bytes an independent SPI monitor saw on the wire
//   * +i2c: check the I2C slave model's memory
// =============================================================

module tb_soc;

    reg clk = 0, reset = 1;
    always #5 clk = ~clk;                       // 100 MHz

    // ---------------- DUT pins ----------------
    wire        uart_tx;
    // Phase 8: RX is the TX loopback, or the UART feeder with +uart_in=
    reg         use_uart_in = 0, uart_rx_drv = 1;
    wire        uart_rx = use_uart_in ? uart_rx_drv : uart_tx;
    wire [7:0]  gpio_out;
    wire [3:0]  pwm_out;
    wire        spi_sck, spi_mosi, spi_cs_n;
    wire        scl_oe, sda_oe;
    wire [31:0] dbg_pc, tohost;
    wire        tohost_valid;

    reg         imem_we = 0;
    reg  [11:0] imem_waddr = 0;
    reg  [31:0] imem_wdata = 0;

    // open-drain I2C bus: low if anyone pulls low
    wire s_scl_low, s_sda_low;
    wire scl_bus = ~(scl_oe | s_scl_low);
    wire sda_bus = ~(sda_oe | s_sda_low);

    top_soc #(
        .UART_CLKS_PER_BIT(16),
        .IMEM_INIT_FILE(""),
        .CLINT_TICK_DIV(1)
    ) dut (
        .clk(clk), .reset(reset),
        .uart_tx_pin(uart_tx), .uart_rx_pin(uart_rx),
        .gpio_out(gpio_out), .gpio_in(gpio_out),
        .pwm_out(pwm_out),
        .spi_sck(spi_sck), .spi_mosi(spi_mosi), .spi_miso(spi_mosi), .spi_cs_n(spi_cs_n),
        .i2c_scl_i(scl_bus), .i2c_scl_oe(scl_oe),
        .i2c_sda_i(sda_bus), .i2c_sda_oe(sda_oe),
        .ext_irq(gpio_out[7]),
        .imem_we(imem_we), .imem_waddr(imem_waddr), .imem_wdata(imem_wdata),
        .dbg_pc(dbg_pc), .tohost(tohost), .tohost_valid(tohost_valid)
    );

    i2c_slave_model #(.ADDR(7'h50), .STRETCH_NS(400)) eeprom (
        .scl(scl_bus), .sda(sda_bus),
        .scl_low(s_scl_low), .sda_low(s_sda_low)
    );

    // ---------------- statistics ----------------
    integer n_traps = 0, n_irqs = 0, n_mrets = 0;
    always @(posedge clk) if (!reset) begin
        if (dut.cpu.trap_flush) begin
            n_traps = n_traps + 1;
            if (dut.cpu.irq_take) n_irqs = n_irqs + 1;
        end
        if (dut.cpu.mret_flush) n_mrets = n_mrets + 1;
    end

    // ---------------- SPI monitor (independent of the loopback) ----------
    // Samples MOSI on the correct edge for the current mode, so a master
    // that samples/drives on the wrong edge is caught even in loopback.
    reg [7:0] spi_sr;
    integer   spi_bits = 0, spi_nbytes = 0;
    reg [7:0] spi_log [0:63];
    reg       sck_q = 0;
    always @(posedge clk) begin
        sck_q <= spi_sck;
        if (spi_cs_n) spi_bits = 0;
        else if (spi_sck !== sck_q) begin
            // leading edge = SCK leaves its idle level (CPOL)
            if ((spi_sck != dut.spi.cpol) == (dut.spi.cpha == 1'b0)) begin
                spi_sr   = {spi_sr[6:0], spi_mosi};
                spi_bits = spi_bits + 1;
                if (spi_bits == 8) begin
                    spi_log[spi_nbytes] = spi_sr;
                    spi_nbytes = spi_nbytes + 1;
                    spi_bits = 0;
                end
            end
        end
    end

    // ---------------- Phase 8: UART console monitor ----------------
    // Decodes the serial TX line (8N1, LSB first) and prints every
    // character, so printf() output of C programs shows up in the log.
    // Uses the live BAUD register, so it follows programs that change it.
    integer uart_nchars = 0;
    reg     uart_bol    = 1;                // at beginning of a line
    initial begin : uart_console
        integer k, cpb;
        reg [7:0] ch;
        forever begin
            @(negedge uart_tx);             // start bit
            cpb = dut.uart.baud;
            repeat (cpb + cpb / 2) @(posedge clk);   // middle of bit 0
            for (k = 0; k < 8; k = k + 1) begin
                ch[k] = uart_tx;
                repeat (cpb) @(posedge clk);
            end
            uart_nchars = uart_nchars + 1;
            if (ch != 8'h0D && !$test$plusargs("noconsole")) begin
                if (uart_bol) $write("  UART> ");
                $write("%c", ch);
                uart_bol = (ch == 8'h0A);
            end
            if (ch == 8'h0A) uart_nl = uart_nl + 1;
        end
    end

    // ---------------- Phase 8: UART feeder (bootloader tests) ----------
    //   +uart_in=<file>  one hex byte per line (tools/uart_boot.py --hex)
    //   +uart_gap=N      extra idle clocks between bytes (default 0)
    // Starts sending after the program printed its first line (the
    // bootloader's banner), back to back at the live BAUD setting.
    integer uart_nl = 0;
    reg [8:0] uin [0:16383];
    initial begin : uart_feeder
        reg [8*256-1:0] uin_name;
        integer j, b, cpb, gap;
        if ($value$plusargs("uart_in=%s", uin_name)) begin
            use_uart_in = 1;
            for (j = 0; j < 16384; j = j + 1) uin[j] = 9'h100;   // end marker
            $readmemh(uin_name, uin);
            if (!$value$plusargs("uart_gap=%d", gap)) gap = 0;
            wait (uart_nl > 0);
            for (j = 0; uin[j] != 9'h100; j = j + 1) begin
                cpb = dut.uart.baud;
                uart_rx_drv = 0;                                   // start bit
                repeat (cpb) @(posedge clk);
                for (b = 0; b < 8; b = b + 1) begin
                    uart_rx_drv = uin[j][b];
                    repeat (cpb) @(posedge clk);
                end
                uart_rx_drv = 1;                                   // stop bit
                repeat (cpb + gap) @(posedge clk);
            end
            $display("  [INFO] UART feeder: sent %0d bytes", j);
        end
    end

    // ---------------- program loading ----------------
    reg [31:0] prog [0:4095];
    reg [8*200-1:0] fname;
    integer i, timeout, cycles, fails;
    integer hi [0:3];

    task check(input cond, input [8*64-1:0] what);
        begin
            if (cond) $display("  [PASS] %0s", what);
            else begin $display("  [FAIL] %0s", what); fails = fails + 1; end
        end
    endtask

    initial begin
        fails = 0;
        if (!$value$plusargs("prog=%s", fname)) begin
            $display("usage: vvp simv_soc +prog=<file.hex> [+pwm] [+timeout=N]");
            $finish;
        end
        if (!$value$plusargs("timeout=%d", timeout)) timeout = 400000;

        for (i = 0; i < 4096; i = i + 1) prog[i] = 32'h0000_0013;   // NOP
        $readmemh(fname, prog);

        $display("\n========================================");
        $display("  tb_soc: %0s", fname);
        $display("========================================");

        // load IMEM while the CPU is in reset
        repeat (2) @(negedge clk);
        for (i = 0; i < 4096; i = i + 1) begin
            imem_we = 1; imem_waddr = i; imem_wdata = prog[i];
            @(negedge clk);
        end
        imem_we = 0;
        repeat (2) @(negedge clk);
        reset = 0;

        // run until the program reports
        cycles = 0;
        while (!tohost_valid && cycles < timeout) begin
            @(posedge clk);
            cycles = cycles + 1;
        end
        @(negedge clk);
        if (!uart_bol) begin $write("\n"); uart_bol = 1; end

        if (!tohost_valid && cycles >= timeout) begin
            $display("  [FAIL] timeout after %0d cycles, PC = 0x%08h", cycles, dbg_pc);
            fails = fails + 1;
        end else begin
            $display("  [INFO] finished in %0d cycles: %0d traps (%0d interrupts), %0d mret",
                     cycles, n_traps, n_irqs, n_mrets);
            $display("  [INFO] minstret = %0d", dut.cpu.csr.minstret[31:0]);
            if (tohost == 32'd1)
                $display("  [PASS] program reports PASS (TOHOST = 1)");
            else begin
                $display("  [FAIL] program reports FAIL in test %0d (TOHOST = 0x%08h)",
                         tohost >> 1, tohost);
                fails = fails + 1;
            end
        end

        // optional PWM duty measurement over 10 periods of 100 cycles
        if ($test$plusargs("pwm") && fails == 0) begin
            for (i = 0; i < 4; i = i + 1) hi[i] = 0;
            @(posedge clk);
            while (dut.pwm_inst.cnt != 0) @(posedge clk);
            repeat (2) @(posedge clk);                    // output is registered
            for (i = 0; i < 1000; i = i + 1) begin
                @(posedge clk);
                if (pwm_out[0]) hi[0] = hi[0] + 1;
                if (pwm_out[1]) hi[1] = hi[1] + 1;
                if (pwm_out[2]) hi[2] = hi[2] + 1;
                if (pwm_out[3]) hi[3] = hi[3] + 1;
            end
            $display("  [INFO] PWM high cycles / 1000: %0d %0d %0d %0d", hi[0], hi[1], hi[2], hi[3]);
            check(hi[0] == 250, "PWM ch0 duty = 25 %");
            check(hi[1] == 500, "PWM ch1 duty = 50 %");
            check(hi[2] == 750, "PWM ch2 duty = 75 %");
            check(hi[3] == 0,   "PWM ch3 disabled -> 0 %");
        end

        // optional SPI wire-level check: 0xA5, 0x3C per mode, modes 0..3
        if ($test$plusargs("spi")) begin
            $display("  [INFO] SPI monitor saw %0d bytes", spi_nbytes);
            check(spi_nbytes == 8, "SPI monitor: 8 bytes on the wire");
            for (i = 0; i < 8; i = i + 1)
                if (spi_log[i] !== ((i % 2) ? 8'h3C : 8'hA5)) begin
                    $display("  [FAIL] SPI byte %0d = 0x%02h (mode %0d)", i, spi_log[i], i/2);
                    fails = fails + 1;
                end
        end

        // optional I2C check: the slave's memory holds what the program wrote
        if ($test$plusargs("i2c")) begin
            check(eeprom.mem[3] == 8'h99, "I2C slave reg 0x03 = 0x99");
            check(eeprom.mem[4] == 8'h66, "I2C slave reg 0x04 = 0x66");
        end

        // debug: +dump_imem=<file> writes the final IMEM contents
        if ($value$plusargs("dump_imem=%s", fname))
            $writememh(fname, dut.cpu.imu.mem);

        if (fails == 0) $display("  RESULT: PASS");
        else            $display("  RESULT: FAIL (%0d)", fails);
        $display("========================================\n");
        $finish;
    end

endmodule


// =============================================================
// Behavioural I2C slave: 7-bit address ADDR, 256-byte register
// file. Write: [addr+W] [pointer] [data]... (auto-increment)
// Read:    [addr+R] -> data at pointer, auto-increment, until NACK.
// Holds SCL low for STRETCH_NS after every ACK it sends (clock
// stretching), so the master's wait logic is exercised.
// =============================================================
module i2c_slave_model #(
    parameter [6:0] ADDR       = 7'h50,
    parameter       STRETCH_NS = 0
)(
    input      scl,
    input      sda,
    output reg scl_low,
    output reg sda_low
);
    localparam IDLE = 0, ADR = 1, WR = 2, RD = 3, WAIT = 4;
    reg [2:0] st;
    reg [3:0] bitc;
    reg [7:0] sr;
    reg       ack_phase, rw, ptr_set, master_ack, stretch_req;
    reg [7:0] ptr;
    reg [7:0] mem [0:255];
    integer   k;

    initial begin
        st = IDLE; bitc = 0; sr = 0; ack_phase = 0; rw = 0; ptr_set = 0;
        ptr = 0; scl_low = 0; sda_low = 0; master_ack = 0; stretch_req = 0;
        for (k = 0; k < 256; k = k + 1) mem[k] = k;
    end

    // START / repeated START: SDA falls while SCL is high
    always @(negedge sda) if (scl === 1'b1) begin
        st = ADR; bitc = 0; ack_phase = 0; sda_low = 0;
    end
    // STOP: SDA rises while SCL is high
    always @(posedge sda) if (scl === 1'b1) begin
        st = IDLE; sda_low = 0; ack_phase = 0;
    end

    always @(posedge scl) begin
        if ((st == ADR || st == WR) && !ack_phase && bitc < 8) begin
            sr   = {sr[6:0], sda};
            bitc = bitc + 1;
        end
        if (st == RD && bitc == 9) master_ack = ~sda;
    end

    always @(negedge scl) begin
        if (st == ADR || st == WR) begin
            if (ack_phase) begin                       // end of the ACK bit
                ack_phase = 0;
                sda_low   = 0;
                bitc      = 0;
                if (STRETCH_NS > 0) stretch_req = 1;
                if (st == ADR && rw) begin             // start sending data
                    st = RD;
                    sr = mem[ptr]; ptr = ptr + 1;
                    sda_low = ~sr[7]; bitc = 1;
                end else if (st == ADR) begin
                    st = WR; ptr_set = 0;
                end
            end else if (bitc == 8) begin              // byte received: ACK?
                if (st == ADR) begin
                    if (sr[7:1] == ADDR) begin
                        rw = sr[0]; sda_low = 1; ack_phase = 1;
                    end else begin
                        st = WAIT;                     // not us: no ACK
                    end
                end else begin
                    if (!ptr_set) begin ptr = sr; ptr_set = 1; end
                    else begin mem[ptr] = sr; ptr = ptr + 1; end
                    sda_low = 1; ack_phase = 1;
                end
            end
        end else if (st == RD) begin
            if (bitc < 8) begin
                sda_low = ~sr[7 - bitc]; bitc = bitc + 1;
            end else if (bitc == 8) begin
                sda_low = 0; bitc = 9;                 // release for master ACK
            end else begin
                if (master_ack) begin
                    sr = mem[ptr]; ptr = ptr + 1;
                    sda_low = ~sr[7]; bitc = 1;
                end else begin
                    st = WAIT; sda_low = 0;
                end
            end
        end
    end

    always @(posedge stretch_req) begin
        scl_low = 1;
        #(STRETCH_NS);
        scl_low = 0;
        stretch_req = 0;
    end
endmodule
