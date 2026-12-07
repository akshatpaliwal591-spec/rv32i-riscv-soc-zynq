`timescale 1ns / 1ps

// =============================================================
// uart.v  –  Phase 7: UART with TX + RX, 16-byte FIFOs, IRQ
//            (replaces uart_tx.v; TX register offsets unchanged)
// =============================================================
//  0x00 DATA    W: push byte into TX FIFO (dropped if full)
//               R: pop RX FIFO. [7:0] byte, [31] = 1 if RX was EMPTY
//  0x04 STATUS  [0] TX_BUSY  (TX FIFO not empty or shifting)
//               [1] TX_FULL  [2] RX_VALID (RX FIFO not empty)
//               [3] RX_FULL  [4] RX_OVERRUN (W1C) [5] FRAME_ERR (W1C)
//  0x08 IE      [0] RX_VALID irq  [1] TX_EMPTY irq (FIFO empty & idle)
//  0x0C BAUD    clocks per bit (reset = CLKS_PER_BIT)
//  irq = (IE[0] & RX_VALID) | (IE[1] & !TX_BUSY)
// 8N1 frames, LSB first. rx_pin is synchronised (2 flops).
// =============================================================

module uart #(
    parameter CLKS_PER_BIT = 868,
    parameter DEPTH_LOG2   = 4
)(
    input         clk,
    input         rst,
    output reg    tx_pin,
    input         rx_pin,
    output        irq,

    input  [31:0] s_awaddr,  input s_awvalid, output s_awready,
    input  [31:0] s_wdata,   input [3:0] s_wstrb, input s_wvalid, output s_wready,
    output [1:0]  s_bresp,   output s_bvalid, input s_bready,
    input  [31:0] s_araddr,  input s_arvalid, output s_arready,
    output [31:0] s_rdata,   output [1:0] s_rresp, output s_rvalid, input s_rready
);
    localparam DEPTH = 1 << DEPTH_LOG2;

    // ---------------- register interface ----------------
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

    reg [15:0] baud;
    reg [1:0]  ie;
    reg        overrun, frame_err;

    // ---------------- FIFOs ----------------
    reg [7:0]           txf [0:DEPTH-1];
    reg [DEPTH_LOG2:0]  txf_wp, txf_rp;
    reg [7:0]           rxf [0:DEPTH-1];
    reg [DEPTH_LOG2:0]  rxf_wp, rxf_rp;

    wire txf_empty = (txf_wp == txf_rp);
    wire txf_full  = (txf_wp[DEPTH_LOG2] != txf_rp[DEPTH_LOG2]) &&
                     (txf_wp[DEPTH_LOG2-1:0] == txf_rp[DEPTH_LOG2-1:0]);
    wire rxf_empty = (rxf_wp == rxf_rp);
    wire rxf_full  = (rxf_wp[DEPTH_LOG2] != rxf_rp[DEPTH_LOG2]) &&
                     (rxf_wp[DEPTH_LOG2-1:0] == rxf_rp[DEPTH_LOG2-1:0]);

    // ---------------- TX engine ----------------
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    reg [1:0]  tx_state;
    reg [15:0] tx_cnt;
    reg [2:0]  tx_bit;
    reg [7:0]  tx_shift_reg;          // last byte sent (name kept for tb_top)
    wire       tx_busy = (tx_state != IDLE) | !txf_empty;
    wire       tx_pop  = (tx_state == IDLE) & !txf_empty;

    // ---------------- RX engine ----------------
    reg [1:0]  rx_sync;
    wire       rx = rx_sync[1];
    reg [1:0]  rx_state;
    reg [15:0] rx_cnt;
    reg [2:0]  rx_bit;
    reg [7:0]  rx_sr;
    reg        rx_push;

    wire rx_pop = rd_en && (rd_addr == 8'h00) && !rxf_empty;

    // ---------------- read mux ----------------
    always @(*) begin
        case (rd_addr)
            // Phase 8: empty -> exactly 0x8000_0000. The FIFO slot under
            // the read pointer is stale (or X in simulation) when empty;
            // returning it made a C "bltz" see X and accept a fake byte.
            8'h00: rd_data = {rxf_empty, 23'b0,
                              rxf_empty ? 8'h00 : rxf[rxf_rp[DEPTH_LOG2-1:0]]};
            8'h04: rd_data = {26'b0, frame_err, overrun, rxf_full, !rxf_empty, txf_full, tx_busy};
            8'h08: rd_data = {30'b0, ie};
            8'h0C: rd_data = {16'b0, baud};
            default: rd_data = 32'b0;
        endcase
    end

    assign irq = (ie[0] & !rxf_empty) | (ie[1] & !tx_busy);

    // ---------------- registers + FIFO pointers ----------------
    always @(posedge clk) begin
        if (rst) begin
            baud      <= CLKS_PER_BIT;
            ie        <= 2'b00;
            overrun   <= 1'b0;
            frame_err <= 1'b0;
            txf_wp    <= 0; txf_rp <= 0;
            rxf_wp    <= 0; rxf_rp <= 0;
        end else begin
            if (wr_en) begin
                case (wr_addr)
                    8'h00: if (!txf_full) begin
                               txf[txf_wp[DEPTH_LOG2-1:0]] <= wr_data[7:0];
                               txf_wp <= txf_wp + 1'b1;
                           end
                    8'h04: begin
                               if (wr_data[4]) overrun   <= 1'b0;
                               if (wr_data[5]) frame_err <= 1'b0;
                           end
                    8'h08: ie   <= wr_data[1:0];
                    8'h0C: baud <= wr_data[15:0];
                    default: ;
                endcase
            end
            if (tx_pop) txf_rp <= txf_rp + 1'b1;
            if (rx_pop) rxf_rp <= rxf_rp + 1'b1;
            if (rx_push) begin
                if (rxf_full) overrun <= 1'b1;
                else begin
                    rxf[rxf_wp[DEPTH_LOG2-1:0]] <= rx_sr;
                    rxf_wp <= rxf_wp + 1'b1;
                end
            end
            if (rx_state == STOP && rx_cnt == baud - 1 && !rx) frame_err <= 1'b1;
        end
    end

    // ---------------- TX state machine ----------------
    always @(posedge clk) begin
        if (rst) begin
            tx_state     <= IDLE;
            tx_pin       <= 1'b1;
            tx_cnt       <= 0;
            tx_bit       <= 0;
            tx_shift_reg <= 8'h00;
        end else begin
            case (tx_state)
                IDLE: begin
                    tx_pin <= 1'b1;
                    tx_cnt <= 0;
                    tx_bit <= 0;
                    if (tx_pop) begin
                        tx_shift_reg <= txf[txf_rp[DEPTH_LOG2-1:0]];
                        tx_state     <= START;
                    end
                end
                START: begin
                    tx_pin <= 1'b0;
                    if (tx_cnt == baud - 1) begin tx_cnt <= 0; tx_state <= DATA; end
                    else tx_cnt <= tx_cnt + 1'b1;
                end
                DATA: begin
                    tx_pin <= tx_shift_reg[tx_bit];
                    if (tx_cnt == baud - 1) begin
                        tx_cnt <= 0;
                        if (tx_bit == 3'd7) tx_state <= STOP;
                        else tx_bit <= tx_bit + 1'b1;
                    end else tx_cnt <= tx_cnt + 1'b1;
                end
                STOP: begin
                    tx_pin <= 1'b1;
                    if (tx_cnt == baud - 1) begin tx_cnt <= 0; tx_state <= IDLE; end
                    else tx_cnt <= tx_cnt + 1'b1;
                end
            endcase
        end
    end

    // ---------------- RX state machine ----------------
    always @(posedge clk) begin
        if (rst) begin
            rx_sync  <= 2'b11;
            rx_state <= IDLE;
            rx_cnt   <= 0;
            rx_bit   <= 0;
            rx_sr    <= 8'h00;
            rx_push  <= 1'b0;
        end else begin
            rx_sync <= {rx_sync[0], rx_pin};
            rx_push <= 1'b0;
            case (rx_state)
                IDLE: begin
                    rx_cnt <= 0;
                    rx_bit <= 0;
                    if (!rx) rx_state <= START;
                end
                START: begin                       // re-check in the middle of the start bit
                    if (rx_cnt == (baud >> 1) - 1) begin
                        rx_cnt   <= 0;
                        rx_state <= rx ? IDLE : DATA;
                    end else rx_cnt <= rx_cnt + 1'b1;
                end
                DATA: begin
                    if (rx_cnt == baud - 1) begin
                        rx_cnt <= 0;
                        rx_sr  <= {rx, rx_sr[7:1]};
                        if (rx_bit == 3'd7) rx_state <= STOP;
                        else rx_bit <= rx_bit + 1'b1;
                    end else rx_cnt <= rx_cnt + 1'b1;
                end
                STOP: begin
                    if (rx_cnt == baud - 1) begin
                        rx_cnt   <= 0;
                        rx_state <= IDLE;
                        if (rx) rx_push <= 1'b1;
                    end else rx_cnt <= rx_cnt + 1'b1;
                end
            endcase
        end
    end

endmodule
