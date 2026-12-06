`timescale 1ns / 1ps

// =============================================================
// spi_master.v  –  Phase 7: SPI master, 8-bit transfers, modes 0-3
// =============================================================
//  0x00 DATA    W: start a transfer with this byte (ignored if BUSY)
//               R: last received byte
//  0x04 STATUS  [0] BUSY  [1] DONE (W1C, set at end of each transfer)
//  0x08 CTRL    [0] CPOL  [1] CPHA  [2] IE (irq on DONE)
//  0x0C CLKDIV  SCK half-period = (CLKDIV+1) clocks
//  0x10 CS      [0] cs_n pin value (reset 1 = deselected)
//  MSB first. irq = IE & DONE.
// =============================================================

module spi_master (
    input         clk,
    input         rst,
    output reg    sck,
    output reg    mosi,
    input         miso,
    output reg    cs_n,
    output        irq,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    wire        wr_en;  wire [7:0] wr_addr; wire [31:0] wr_data; wire [3:0] wr_strb;
    wire        rd_en;  wire [7:0] rd_addr; reg  [31:0] rd_data;

    axil_regif #(.AW(8)) regif (
        .clk(clk), .rst(rst),
        .s_awaddr(s_awaddr), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wvalid(s_wvalid), .s_wready(s_wready),
        .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_araddr(s_araddr), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rvalid(s_rvalid), .s_rready(s_rready),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data), .wr_strb(wr_strb),
        .rd_en(rd_en), .rd_addr(rd_addr), .rd_data(rd_data)
    );

    reg        cpol, cpha, ie, busy, done;
    reg [15:0] clkdiv, hcnt;
    reg [3:0]  edge_n;          // 0..15: even = leading edge, odd = trailing
    reg [7:0]  tx_sr, rx_sr, rx_data;

    reg [1:0]  miso_s;          // synchronise MISO
    always @(posedge clk) miso_s <= {miso_s[0], miso};
    wire miso_in = miso_s[1];

    always @(*) begin
        case (rd_addr)
            8'h00: rd_data = {24'b0, rx_data};
            8'h04: rd_data = {30'b0, done, busy};
            8'h08: rd_data = {29'b0, ie, cpha, cpol};
            8'h0C: rd_data = {16'b0, clkdiv};
            8'h10: rd_data = {31'b0, cs_n};
            default: rd_data = 32'b0;
        endcase
    end

    assign irq = ie & done;

    wire start = wr_en && (wr_addr == 8'h00) && !busy;

    always @(posedge clk) begin
        if (rst) begin
            cpol <= 1'b0; cpha <= 1'b0; ie <= 1'b0; busy <= 1'b0; done <= 1'b0;
            clkdiv <= 16'd3; hcnt <= 16'd0; edge_n <= 4'd0;
            tx_sr <= 8'h00; rx_sr <= 8'h00; rx_data <= 8'h00;
            sck <= 1'b0; mosi <= 1'b0; cs_n <= 1'b1;
        end else begin
            if (!busy) sck <= cpol;

            if (start) begin
                busy   <= 1'b1;
                hcnt   <= 16'd0;
                edge_n <= 4'd0;
                tx_sr  <= wr_data[7:0];
                if (!cpha) mosi <= wr_data[7];       // mode 0/2: data valid before 1st edge
            end else if (busy) begin
                if (hcnt == clkdiv) begin
                    hcnt <= 16'd0;
                    sck  <= ~sck;
                    edge_n <= edge_n + 1'b1;
                    if (!edge_n[0]) begin            // ---- leading edge ----
                        if (!cpha) rx_sr <= {rx_sr[6:0], miso_in};
                        else begin mosi <= tx_sr[7]; tx_sr <= {tx_sr[6:0], 1'b0}; end
                    end else begin                   // ---- trailing edge ----
                        if (!cpha) begin
                            tx_sr <= {tx_sr[6:0], 1'b0};
                            if (edge_n != 4'd15) mosi <= tx_sr[6];
                        end else rx_sr <= {rx_sr[6:0], miso_in};
                        if (edge_n == 4'd15) begin
                            busy    <= 1'b0;
                            done    <= 1'b1;
                            rx_data <= cpha ? {rx_sr[6:0], miso_in} : rx_sr;
                        end
                    end
                end else begin
                    hcnt <= hcnt + 1'b1;
                end
            end

            if (wr_en) begin
                case (wr_addr)
                    8'h04: if (wr_data[1]) done <= 1'b0;
                    8'h08: if (!busy) begin cpol <= wr_data[0]; cpha <= wr_data[1]; ie <= wr_data[2]; end
                           else ie <= wr_data[2];
                    8'h0C: clkdiv <= wr_data[15:0];
                    8'h10: cs_n   <= wr_data[0];
                    default: ;
                endcase
            end
        end
    end

endmodule
