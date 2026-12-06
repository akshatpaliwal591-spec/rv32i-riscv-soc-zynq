`timescale 1ns / 1ps

// =============================================================
// csr_file.v  –  Machine-mode CSR file (Phase 7)
// =============================================================
// Phase 7 changes (see phase7_changes/DESIGN.md):
//   * Standard interrupt sources: MSIP(3) / MTIP(7) / MEIP(11) come from
//     the CLINT and PLIC. The custom mtimecmp CSR 0x321 is removed.
//   * mip mirrors the interrupt lines; mie has MSIE/MTIE/MEIE.
//   * mtvec MODE: 0 = direct, 1 = vectored (BASE + 4*cause for IRQs).
//   * mtval, misa, minstret(h), read-only cycle/instret shadows, ID CSRs.
//   * A CSR write and a trap in the same cycle both take effect (the
//     pipeline guarantees they never touch the same instruction).
//
//   0x300 mstatus  MIE(3) MPIE(7), MPP(12:11) reads 3 (M-mode only)
//   0x301 misa     RV32I (read-only)
//   0x304 mie      0x305 mtvec   0x340 mscratch  0x341 mepc
//   0x342 mcause   0x343 mtval   0x344 mip (read-only)
//   0xB00/0xB80 mcycle(h)   0xB02/0xB82 minstret(h)
//   0xC00/0xC80 cycle(h)    0xC02/0xC82 instret(h)  (read-only)
//   0xF11-0xF14 mvendorid, marchid, mimpid, mhartid = 0
// =============================================================

module csr_file (
    input         clk,
    input         rst,

    // read port (ID stage, combinational)
    input  [11:0] csr_raddr,
    output reg [31:0] csr_rdata,

    // write port (WB stage)
    input  [11:0] csr_waddr,
    input  [31:0] csr_wdata,
    input         csr_en,

    // trap entry (EX stage)
    input         trap_en,
    input  [31:0] trap_epc,
    input  [31:0] trap_cause,
    input  [31:0] trap_val,

    // MRET (EX stage)
    input         mret_en,

    // retired-instruction pulse (WB stage)
    input         instret_inc,

    // interrupt lines
    input         irq_msip,
    input         irq_mtip,
    input         irq_meip,

    // to the trap logic
    output        mstatus_mie,
    output [31:0] irq_pending,     // mip & mie
    output [31:0] mtvec_out,
    output [31:0] mepc_out
);

    reg        mie_bit, mpie_bit;           // mstatus.MIE / MPIE
    reg [31:0] mie_reg;
    reg [31:0] mtvec_reg;
    reg [31:0] mscratch_reg;
    reg [31:0] mepc_reg;
    reg [31:0] mcause_reg;
    reg [31:0] mtval_reg;
    reg [63:0] mcycle;
    reg [63:0] minstret;

    wire [31:0] mstatus_val = {19'b0, 2'b11, 3'b0, mpie_bit, 3'b0, mie_bit, 3'b0};
    wire [31:0] mip_val     = {20'b0, irq_meip, 3'b0, irq_mtip, 3'b0, irq_msip, 3'b0};

    assign mstatus_mie = mie_bit;
    assign irq_pending = mip_val & mie_reg;
    assign mtvec_out   = mtvec_reg;
    assign mepc_out    = mepc_reg;

    // ---------------- read ----------------
    always @(*) begin
        case (csr_raddr)
            12'h300: csr_rdata = mstatus_val;
            12'h301: csr_rdata = 32'h4000_0100;          // MXL=1 (32-bit), I
            12'h304: csr_rdata = mie_reg;
            12'h305: csr_rdata = mtvec_reg;
            12'h340: csr_rdata = mscratch_reg;
            12'h341: csr_rdata = mepc_reg;
            12'h342: csr_rdata = mcause_reg;
            12'h343: csr_rdata = mtval_reg;
            12'h344: csr_rdata = mip_val;
            12'hB00, 12'hC00: csr_rdata = mcycle[31:0];
            12'hB80, 12'hC80: csr_rdata = mcycle[63:32];
            12'hB02, 12'hC02: csr_rdata = minstret[31:0];
            12'hB82, 12'hC82: csr_rdata = minstret[63:32];
            default: csr_rdata = 32'd0;                  // incl. mvendorid..mhartid
        endcase
    end

    wire wr = csr_en;

    // ---------------- counters ----------------
    always @(posedge clk) begin
        if (rst) begin
            mcycle   <= 64'd0;
            minstret <= 64'd0;
        end else begin
            if (wr && csr_waddr == 12'hB00)      mcycle <= {mcycle[63:32], csr_wdata};
            else if (wr && csr_waddr == 12'hB80) mcycle <= {csr_wdata, mcycle[31:0]};
            else                                 mcycle <= mcycle + 1'b1;

            if (wr && csr_waddr == 12'hB02)      minstret <= {minstret[63:32], csr_wdata};
            else if (wr && csr_waddr == 12'hB82) minstret <= {csr_wdata, minstret[31:0]};
            else if (instret_inc)                minstret <= minstret + 1'b1;
        end
    end

    // ---------------- machine registers ----------------
    always @(posedge clk) begin
        if (rst) begin
            mie_bit      <= 1'b0;
            mpie_bit     <= 1'b0;
            mie_reg      <= 32'd0;
            mtvec_reg    <= 32'd0;
            mscratch_reg <= 32'd0;
            mepc_reg     <= 32'd0;
            mcause_reg   <= 32'd0;
            mtval_reg    <= 32'd0;
        end else begin
            // instruction write (older than anything in EX)
            if (wr) begin
                case (csr_waddr)
                    12'h300: begin mie_bit <= csr_wdata[3]; mpie_bit <= csr_wdata[7]; end
                    12'h304: mie_reg      <= csr_wdata & 32'h0000_0888;
                    12'h305: mtvec_reg    <= {csr_wdata[31:2], 1'b0, csr_wdata[0]};
                    12'h340: mscratch_reg <= csr_wdata;
                    12'h341: mepc_reg     <= {csr_wdata[31:2], 2'b00};
                    12'h342: mcause_reg   <= csr_wdata;
                    12'h343: mtval_reg    <= csr_wdata;
                    default: ;
                endcase
            end
            // trap / mret (younger instruction in EX) – applied last
            if (trap_en) begin
                mpie_bit   <= mie_bit;
                mie_bit    <= 1'b0;
                mepc_reg   <= trap_epc;
                mcause_reg <= trap_cause;
                mtval_reg  <= trap_val;
            end else if (mret_en) begin
                mie_bit  <= mpie_bit;
                mpie_bit <= 1'b1;
            end
        end
    end

endmodule
