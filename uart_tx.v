`timescale 1ns / 1ps

module uart_tx #(
    parameter CLKS_PER_BIT = 5208 // For 50MHz clock and 9600 baud. In testbench we might use a smaller value like 10.
) (
    input clk,
    input rst,

    // UART Output
    output reg tx_pin,

    // AXI-Lite Write Address Channel
    input [31:0]  s_awaddr,
    input         s_awvalid,
    output reg    s_awready,

    // AXI-Lite Write Data Channel
    input [31:0]  s_wdata,
    input [3:0]   s_wstrb,
    input         s_wvalid,
    output reg    s_wready,

    // AXI-Lite Write Response Channel
    output reg [1:0] s_bresp,
    output reg       s_bvalid,
    input            s_bready,

    // AXI-Lite Read Address Channel
    input [31:0]  s_araddr,
    input         s_arvalid,
    output reg    s_arready,

    // AXI-Lite Read Data Channel
    output reg [31:0] s_rdata,
    output reg [1:0]  s_rresp,
    output reg        s_rvalid,
    input             s_rready
);

    // UART TX State Machine
    localparam IDLE = 0, START = 1, DATA = 2, STOP = 3;
    reg [1:0] tx_state;
    reg [15:0] clk_count;
    reg [2:0] bit_idx;
    reg [7:0] tx_shift_reg;
    reg tx_busy;
    
    // Internal AXI-Lite logic
    reg [31:0] awaddr_reg;
    reg aw_en;
    reg tx_start_req;
    
    // -------------------------------------------------------------------------
    // WRITE LOGIC
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            s_awready <= 1'b0;
            s_wready  <= 1'b0;
            s_bvalid  <= 1'b0;
            s_bresp   <= 2'b00;
            aw_en     <= 1'b1;
            tx_start_req <= 1'b0;
        end else begin
            tx_start_req <= 1'b0; // Default: pulse it for 1 cycle
            
            // Address handshake
            if (~s_awready && s_awvalid && s_wvalid && aw_en) begin
                s_awready <= 1'b1;
                s_wready  <= 1'b1;
                awaddr_reg <= s_awaddr;
                aw_en <= 1'b0;
            end else begin
                s_awready <= 1'b0;
                s_wready  <= 1'b0;
            end
            
            // Write Response
            if (s_awready && s_awvalid && s_wready && s_wvalid) begin
                s_bvalid <= 1'b1;
                s_bresp  <= 2'b00;
                
                // If writing to offset 0x00 and not busy, start transmission
                if (awaddr_reg[7:0] == 8'h00 && !tx_busy) begin
                    tx_shift_reg <= s_wdata[7:0];
                    tx_start_req <= 1'b1;
                end
            end else if (s_bvalid && s_bready) begin
                s_bvalid <= 1'b0;
                aw_en <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // READ LOGIC
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            s_arready <= 1'b0;
            s_rvalid  <= 1'b0;
            s_rresp   <= 2'b00;
            s_rdata   <= 32'b0;
        end else begin
            if (~s_arready && s_arvalid && ~s_rvalid) begin
                s_arready <= 1'b1;
                // Offset 0x04 is STATUS
                if (s_araddr[7:0] == 8'h04) begin
                    s_rdata <= {31'b0, tx_busy};
                end else begin
                    s_rdata <= 32'b0;
                end
            end else begin
                s_arready <= 1'b0;
            end
            
            if (s_arready && s_arvalid && ~s_rvalid) begin
                s_rvalid <= 1'b1;
                s_rresp  <= 2'b00;
            end else if (s_rvalid && s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // UART TX PHY LOGIC
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            tx_state <= IDLE;
            tx_pin <= 1'b1; // Idle high
            tx_busy <= 1'b0;
            clk_count <= 0;
            bit_idx <= 0;
        end else begin
            case (tx_state)
                IDLE: begin
                    tx_pin <= 1'b1;
                    clk_count <= 0;
                    bit_idx <= 0;
                    if (tx_start_req) begin
                        tx_state <= START;
                        tx_busy <= 1'b1;
                    end else begin
                        tx_busy <= 1'b0;
                    end
                end
                
                START: begin
                    tx_pin <= 1'b0; // Start bit is low
                    if (clk_count < CLKS_PER_BIT - 1) begin
                        clk_count <= clk_count + 1;
                    end else begin
                        clk_count <= 0;
                        tx_state <= DATA;
                    end
                end
                
                DATA: begin
                    tx_pin <= tx_shift_reg[bit_idx];
                    if (clk_count < CLKS_PER_BIT - 1) begin
                        clk_count <= clk_count + 1;
                    end else begin
                        clk_count <= 0;
                        if (bit_idx < 7) begin
                            bit_idx <= bit_idx + 1;
                        end else begin
                            tx_state <= STOP;
                        end
                    end
                end
                
                STOP: begin
                    tx_pin <= 1'b1; // Stop bit is high
                    if (clk_count < CLKS_PER_BIT - 1) begin
                        clk_count <= clk_count + 1;
                    end else begin
                        clk_count <= 0;
                        tx_state <= IDLE;
                        tx_busy <= 1'b0;
                    end
                end
            endcase
        end
    end

endmodule
