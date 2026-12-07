`timescale 1ns / 1ps

// =============================================================
// instruction_memory  –  loadable IMEM with a data-side port
// =============================================================
// Phase 6: word-wide LUTRAM, asynchronous fetch read (1-cycle IF),
//          synchronous write port for program loading by the PS.
// Phase 8: second asynchronous read port + write path for the data
//          bus (imem_bridge at 0x0800_0000). C code reads .rodata and
//          the .data load image from here, and a bootloader can write
//          new code. Default size 16 KB (AW = 12).
//
// Only one write port: the PS loader (we/waddr) has priority over the
// data-side write (d_we/d_addr). Byte merging for sub-word stores is
// done by imem_bridge (read-modify-write), so the RAM itself only needs
// full-word writes, which every FPGA LUTRAM supports.
// =============================================================

module instruction_memory #(
    parameter AW        = 12,                 // 2^12 words = 16 KB
    parameter INIT_FILE = "instruction.hex"
)(
    input             clk,
    input  [31:0]     pc,
    output [31:0]     instruction_code,

    // Write port (program loading by the PS)
    input             we,
    input  [AW-1:0]   waddr,                  // WORD address
    input  [31:0]     wdata,

    // Data-side port (from imem_bridge)
    input  [AW-1:0]   d_addr,                 // WORD address
    output [31:0]     d_rdata,
    input             d_we,
    input  [31:0]     d_wdata
);

    (* ram_style = "distributed" *) reg [31:0] mem [0:(1<<AW)-1];

    integer i;
    initial begin
        for (i = 0; i < (1<<AW); i = i + 1)
            mem[i] = 32'h0000_0013;           // NOP (addi x0,x0,0)
        if (INIT_FILE != "")
            $readmemh(INIT_FILE, mem);
    end

    always @(posedge clk) begin
        if (we)
            mem[waddr] <= wdata;
        else if (d_we)
            mem[d_addr] <= d_wdata;
    end

    // PC is a byte address; drop the 2 LSBs (instructions are word aligned).
    // Upper PC bits are ignored, so IMEM is visible at 0x0 and 0x0800_0000.
    assign instruction_code = mem[pc[AW+1:2]];
    assign d_rdata          = mem[d_addr];

endmodule
