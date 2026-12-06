`timescale 1ns / 1ps

// =============================================================
// i2c_master.v  –  Phase 7: byte-level I2C master (open drain)
// =============================================================
//  0x00 CLKDIV  quarter SCL period = (CLKDIV+1) clocks
//               100 kHz @ 100 MHz -> CLKDIV = 249
//  0x04 TXDATA  byte to send (address+R/W or data)
//  0x08 CMD     W: [0] START  [1] STOP  [2] WRITE  [3] READ  [4] NACK
//               Runs START -> (WRITE TXDATA | READ byte) -> STOP,
//               each step only if its bit is set. NACK: after READ,
//               the master answers NACK (last byte) instead of ACK.
//               Ignored while BUSY.
//  0x0C RXDATA  last byte read
//  0x10 STATUS  [0] BUSY  [1] RX_NACK (slave did not ACK the last
//               WRITE)  [2] DONE (W1C)
//  0x14 CTRL    [0] IE (irq on DONE)
//  Pins: *_oe = 1 pulls the line low; *_oe = 0 releases it (pull-up).
//  Clock stretching: the master waits while SCL is held low.
// =============================================================

module i2c_master (
    input         clk,
    input         rst,
    input         scl_i,
    output reg    scl_oe,
    input         sda_i,
    output reg    sda_oe,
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

    // synchronise the bus inputs
    reg [1:0] scl_s, sda_s;
    always @(posedge clk) begin
        scl_s <= {scl_s[0], scl_i};
        sda_s <= {sda_s[0], sda_i};
    end
    wire scl = scl_s[1];
    wire sda = sda_s[1];

    reg [15:0] clkdiv, qcnt;
    reg [7:0]  txdata, rxdata, sr;
    reg        ie, busy, done, rx_nack;
    reg        c_stop, c_wr, c_rd, c_nack;

    localparam S_IDLE = 2'd0, S_START = 2'd1, S_BITS = 2'd2, S_STOP = 2'd3;
    reg [1:0] state;
    reg [1:0] phase;
    reg [3:0] bitn;           // 0..7 data, 8 = ACK bit

    always @(*) begin
        case (rd_addr)
            8'h00: rd_data = {16'b0, clkdiv};
            8'h04: rd_data = {24'b0, txdata};
            8'h0C: rd_data = {24'b0, rxdata};
            8'h10: rd_data = {29'b0, done, rx_nack, busy};
            8'h14: rd_data = {31'b0, ie};
            default: rd_data = 32'b0;
        endcase
    end

    assign irq = ie & done;

    wire tick = (qcnt == clkdiv);

    // value the master puts on SDA for the current bit (1 = release)
    wire bit_out = (bitn == 4'd8) ? (c_wr ? 1'b1 : c_nack)
                                  : (c_wr ? sr[7] : 1'b1);

    always @(posedge clk) begin
        if (rst) begin
            clkdiv <= 16'd249; qcnt <= 16'd0;
            txdata <= 8'h00; rxdata <= 8'h00; sr <= 8'h00;
            ie <= 1'b0; busy <= 1'b0; done <= 1'b0; rx_nack <= 1'b0;
            c_stop <= 1'b0; c_wr <= 1'b0; c_rd <= 1'b0; c_nack <= 1'b0;
            state <= S_IDLE; phase <= 2'd0; bitn <= 4'd0;
            scl_oe <= 1'b0; sda_oe <= 1'b0;
        end else begin
            // ---------------- registers ----------------
            if (wr_en) begin
                case (wr_addr)
                    8'h00: clkdiv <= wr_data[15:0];
                    8'h04: txdata <= wr_data[7:0];
                    8'h08: if (!busy && (wr_data[3:0] != 4'b0)) begin
                               busy   <= 1'b1;
                               c_stop <= wr_data[1];
                               c_wr   <= wr_data[2];
                               c_rd   <= wr_data[3] & ~wr_data[2];
                               c_nack <= wr_data[4];
                               sr     <= txdata;
                               bitn   <= 4'd0;
                               phase  <= 2'd0;
                               qcnt   <= 16'd0;
                               state  <= wr_data[0] ? S_START :
                                         (wr_data[2] | wr_data[3]) ? S_BITS : S_STOP;
                           end
                    8'h10: if (wr_data[2]) done <= 1'b0;
                    8'h14: ie <= wr_data[0];
                    default: ;
                endcase
            end

            // ---------------- bus sequencer ----------------
            if (state != S_IDLE) begin
                if (!tick) qcnt <= qcnt + 1'b1;
                else begin
                    qcnt <= 16'd0;
                    case (state)
                        // release SDA, release SCL, (wait SCL high), SDA low, SCL low
                        S_START: case (phase)
                            2'd0: begin sda_oe <= 1'b0; phase <= 2'd1; end
                            2'd1: begin scl_oe <= 1'b0; phase <= 2'd2; end
                            2'd2: if (scl) begin sda_oe <= 1'b1; phase <= 2'd3; end
                            2'd3: begin
                                      scl_oe <= 1'b1; phase <= 2'd0;
                                      state  <= (c_wr | c_rd) ? S_BITS : (c_stop ? S_STOP : S_IDLE);
                                      if (!(c_wr | c_rd | c_stop)) begin busy <= 1'b0; done <= 1'b1; end
                                  end
                        endcase
                        // SCL low + set SDA, release SCL, (wait SCL high) sample, SCL low
                        S_BITS: case (phase)
                            2'd0: begin scl_oe <= 1'b1; sda_oe <= ~bit_out; phase <= 2'd1; end
                            2'd1: begin scl_oe <= 1'b0; phase <= 2'd2; end
                            2'd2: if (scl) begin
                                      if (bitn == 4'd8) begin
                                          if (c_wr) rx_nack <= sda;
                                      end else begin
                                          sr <= {sr[6:0], sda};
                                      end
                                      phase <= 2'd3;
                                  end
                            2'd3: begin
                                      scl_oe <= 1'b1; phase <= 2'd0;
                                      if (bitn == 4'd8) begin
                                          bitn <= 4'd0;
                                          if (c_rd) rxdata <= sr;
                                          state <= c_stop ? S_STOP : S_IDLE;
                                          if (!c_stop) begin busy <= 1'b0; done <= 1'b1; end
                                      end else begin
                                          bitn <= bitn + 1'b1;
                                      end
                                  end
                        endcase
                        // SCL low + SDA low, release SCL, (wait SCL high), release SDA
                        S_STOP: case (phase)
                            2'd0: begin scl_oe <= 1'b1; sda_oe <= 1'b1; phase <= 2'd1; end
                            2'd1: begin scl_oe <= 1'b0; phase <= 2'd2; end
                            2'd2: if (scl) phase <= 2'd3;
                            2'd3: begin
                                      sda_oe <= 1'b0; phase <= 2'd0; state <= S_IDLE;
                                      busy <= 1'b0; done <= 1'b1;
                                  end
                        endcase
                        default: state <= S_IDLE;
                    endcase
                end
            end
        end
    end

endmodule
