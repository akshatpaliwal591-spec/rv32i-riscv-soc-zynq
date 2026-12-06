`timescale 1ns / 1ps

// =============================================================
// instruction_memory  –  Phase 6: FPGA-ready, loadable IMEM
// =============================================================
// * Word-wide (32-bit) array -> maps to LUTRAM in Vivado.
// * Asynchronous read: instruction available in the same cycle
//   as the PC, so the 1-cycle IF stage is unchanged.
// * Synchronous write port: lets the Zynq PS (through the
//   riscv_soc_axi wrapper) load a program at run time, so a new
//   test program no longer needs a re-synthesis.
// * INIT_FILE: one 32-bit hex word per line ($readmemh). Use ""
//   on hardware when the program is loaded over AXI.
// =============================================================

module instruction_memory #(
    parameter AW        = 10,                 // 2^10 words = 4 KB
    parameter INIT_FILE = "instruction.hex"
)(
    input             clk,
    input  [31:0]     pc,
    output [31:0]     instruction_code,

    // Write port (program loading)
    input             we,
    input  [AW-1:0]   waddr,                  // WORD address
    input  [31:0]     wdata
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
    end

    // PC is a byte address; drop the 2 LSBs (instructions are word aligned)
    assign instruction_code = mem[pc[AW+1:2]];

endmodule
