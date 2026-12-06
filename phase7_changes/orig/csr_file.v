`timescale 1ns / 1ps

// =============================================================
// csr_file.v  –  Machine-Mode CSR Register File (Phase 5)
// =============================================================
// PURPOSE:
//   Implements the RISC-V M-mode minimum CSR set required for
//   exception and interrupt handling (Zicsr extension).
//
// CSR ADDRESS MAP (subset implemented):
//   0x300  mstatus   – Machine Status (global interrupt enable)
//   0x304  mie       – Machine Interrupt Enable (per-source)
//   0x305  mtvec     – Trap Vector Base Address
//   0x340  mscratch  – Scratch Register for trap handlers
//   0x341  mepc      – Machine Exception Program Counter
//   0x342  mcause    – Machine Cause Register
//   0x344  mip       – Machine Interrupt Pending (read-only view)
//   0xB00  mcycle    – Cycle counter low 32 bits
//   0xB80  mcycleh   – Cycle counter high 32 bits
//   0xF14  mhartid   – Hardware Thread ID (hardwired to 0)
//   0x321  mtimecmp  – Timer compare threshold (custom extension)
//
// OPERATION CODES (csr_op):
//   2'b00  NOP   – no write
//   2'b01  WRITE – CSR  = src
//   2'b10  SET   – CSR |= src
//   2'b11  CLEAR – CSR &= ~src
//
// INTERVIEW POINT:
//   "CSRs use atomic read-modify-write: the OLD value is returned
//    to rd in the same cycle that the NEW value is written. This
//    prevents any race condition when swapping context in a trap
//    handler (e.g., mscratch swap pattern)."
// =============================================================

module csr_file (
    input         clk,
    input         rst,

    // ─── CSR READ port (combinational, driven by ID stage) ────
    input  [11:0] csr_raddr,       // read address  (instruction_ID[31:20])
    output reg [31:0] csr_rdata,   // old value returned to ID stage

    // ─── CSR WRITE port (driven by WB stage) ───────────────
    input  [11:0] csr_waddr,       // write address (csr_addr_WB)
    input  [31:0] csr_wdata,       // computed new value
    input         csr_en,          // 1 = valid CSR write this cycle

    // ─── Trap injection port (driven by pipeline trap FSM) ────
    input         trap_en,         // Pulse: save PC/cause, jump to mtvec
    input  [31:0] trap_epc,        // PC of trapping instruction
    input  [31:0] trap_cause,      // mcause value (interrupt bit + cause code)

    // ─── MRET port ─────────────────────────────────────────────
    input         mret_en,         // Pulse: restore MIE from MPIE, return to mepc
    output [31:0] mepc_out,        // mepc register for MRET PC redirect

    // ─── Interrupt outputs ──────────────────────────────────────
    output        timer_irq,       // mcycle >= mtimecmp AND enabled
    output        mstatus_mie,     // current value of mstatus.MIE (bit 3)
    output        mie_mtie,        // current value of mie.MTIE (bit 7)

    // ─── External IRQ input (from top_soc) ─────────────────────
    input         ext_irq,         // future: MEIP from PLIC (not used in Phase 5)
    
    // ─── Dedicated register outputs for trap redirect ───────────
    output [31:0] mtvec_out        // direct mtvec output for trap PC redirect
);

    // ─────────────────────────────────────────────────────────────
    // CSR Storage Registers
    // ─────────────────────────────────────────────────────────────
    reg [31:0] mstatus_reg;    // [3]=MIE, [7]=MPIE
    reg [31:0] mie_reg;        // [7]=MTIE (Machine Timer Interrupt Enable)
    reg [31:0] mtvec_reg;      // trap vector base
    reg [31:0] mscratch_reg;   // scratch for handlers
    reg [31:0] mepc_reg;       // exception return address
    reg [31:0] mcause_reg;     // cause code
    reg [31:0] mtimecmp_reg;   // timer compare (custom CSR 0x321)
    reg [31:0] mcycle_reg;     // cycle counter low word
    reg [31:0] mcycleh_reg;    // cycle counter high word

    // mhartid is hardwired to 0 (single-hart processor)
    // mip is synthesised from pending interrupt flags (read-only)

    // ─────────────────────────────────────────────────────────────
    // Free-Running Cycle Counter (mcycle / mcycleh)
    // ─────────────────────────────────────────────────────────────
    // Phase 6: mcycle/mcycleh are now written ONLY in this block. Before,
    // the CSR write port below also assigned them, i.e. two always blocks
    // drove the same register (multi-driven net -> Vivado synthesis error).
    wire csr_write_ok = csr_en && !trap_en && !mret_en;

    always @(posedge clk) begin
        if (rst) begin
            mcycle_reg  <= 32'd0;
            mcycleh_reg <= 32'd0;
        end else if (csr_write_ok && csr_waddr == 12'hB00) begin
            mcycle_reg  <= csr_wdata;                 // software write of mcycle
        end else if (csr_write_ok && csr_waddr == 12'hB80) begin
            mcycleh_reg <= csr_wdata;                 // software write of mcycleh
            mcycle_reg  <= mcycle_reg + 1;
        end else begin
            // 64-bit ripple increment
            if (mcycle_reg == 32'hFFFFFFFF)
                mcycleh_reg <= mcycleh_reg + 1;
            mcycle_reg <= mcycle_reg + 1;
        end
    end

    // ─────────────────────────────────────────────────────────────
    // Timer IRQ: fires when mcycle >= mtimecmp and timer IE is set
    // ─────────────────────────────────────────────────────────────
    assign timer_irq    = (mcycle_reg >= mtimecmp_reg) && (mtimecmp_reg != 32'd0)
                          && mie_reg[7] && mstatus_reg[3];
    assign mstatus_mie  = mstatus_reg[3];
    assign mie_mtie     = mie_reg[7];
    assign mepc_out     = mepc_reg;
    assign mtvec_out    = mtvec_reg;

    // ─────────────────────────────────────────────────────────────
    // Combinational Read Port  (used in ID stage to get old value)
    // ─────────────────────────────────────────────────────────────
    // mip is a read-only synthesised register showing pending IRQs
    wire [31:0] mip_val = {24'b0, timer_irq, 3'b0, ext_irq, 3'b0};

    always @(*) begin
        case (csr_raddr)
            12'h300: csr_rdata = mstatus_reg;
            12'h304: csr_rdata = mie_reg;
            12'h305: csr_rdata = mtvec_reg;
            12'h340: csr_rdata = mscratch_reg;
            12'h341: csr_rdata = mepc_reg;
            12'h342: csr_rdata = mcause_reg;
            12'h344: csr_rdata = mip_val;
            12'hB00: csr_rdata = mcycle_reg;
            12'hB80: csr_rdata = mcycleh_reg;
            12'hF14: csr_rdata = 32'd0;         // mhartid hardwired to 0
            12'h321: csr_rdata = mtimecmp_reg;
            default: csr_rdata = 32'd0;
        endcase
    end

    // ─────────────────────────────────────────────────────────────
    // Synchronous Write Port + Trap/MRET Injection
    // Priority: trap_en > mret_en > csr_en (instruction write)
    // ─────────────────────────────────────────────────────────────
    always @(posedge clk) begin
        if (rst) begin
            mstatus_reg  <= 32'd0;
            mie_reg      <= 32'd0;
            mtvec_reg    <= 32'd0;
            mscratch_reg <= 32'd0;
            mepc_reg     <= 32'd0;
            mcause_reg   <= 32'd0;
            mtimecmp_reg <= 32'd0;
        end else if (trap_en) begin
            // ── Hardware trap: save context, disable interrupts ──
            // Save current MIE → MPIE, clear MIE (atomically)
            mstatus_reg <= {mstatus_reg[31:8], mstatus_reg[3], 3'b0, 1'b0, mstatus_reg[2:0]};
            mepc_reg    <= trap_epc;
            mcause_reg  <= trap_cause;
            // mtvec is not changed by the trap itself
        end else if (mret_en) begin
            // ── MRET: restore MIE from MPIE, set MPIE=1 ──
            mstatus_reg <= {mstatus_reg[31:8], 1'b1, mstatus_reg[6:4], mstatus_reg[7], mstatus_reg[2:0]};
        end else if (csr_en) begin
            // ── Normal CSR instruction write ──
            case (csr_waddr)
                12'h300: mstatus_reg  <= csr_wdata;
                12'h304: mie_reg      <= csr_wdata;
                12'h305: mtvec_reg    <= csr_wdata;
                12'h340: mscratch_reg <= csr_wdata;
                12'h341: mepc_reg     <= csr_wdata;
                12'h342: mcause_reg   <= csr_wdata;
                // 0x344 mip is read-only, writes are ignored
                // 0xB00/0xB80 mcycle/mcycleh: written in the counter block above
                12'h321: mtimecmp_reg <= csr_wdata;
                // mhartid (0xF14) is read-only, writes ignored
                default: ; // ignore writes to unimplemented CSRs
            endcase
        end
    end

endmodule
