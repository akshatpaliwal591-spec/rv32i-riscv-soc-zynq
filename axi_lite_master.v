`timescale 1ns / 1ps

module axi_lite_master (
    input clk,
    input rst,

    // CPU interface
    input [31:0] mem_addr,
    input [31:0] mem_wr_data,
    input        mem_sw,
    input        mem_lb,
    input  [3:0] mem_wstrb,        // 4-bit write strobe from CPU
    output [31:0] mem_rd_data,
    output        mem_stall,

    // AXI-Lite Write Address Channel
    output reg [31:0] awaddr,
    output reg        awvalid,
    input             awready,

    // AXI-Lite Write Data Channel
    output reg [31:0] wdata,
    output reg [3:0]  wstrb,
    output reg        wvalid,
    input             wready,

    // AXI-Lite Write Response Channel
    input [1:0]       bresp,
    input             bvalid,
    output reg        bready,

    // AXI-Lite Read Address Channel
    output reg [31:0] araddr,
    output reg        arvalid,
    input             arready,

    // AXI-Lite Read Data Channel
    input [31:0]      rdata,
    input [1:0]       rresp,
    input             rvalid,
    output reg        rready
);

    localparam IDLE       = 3'd0;
    localparam WR_ADDR_DATA = 3'd1;
    localparam WR_RESP    = 3'd2;
    localparam RD_ADDR    = 3'd3;
    localparam RD_DATA    = 3'd4;
    localparam DONE       = 3'd5;

    reg [2:0] state, next_state;
    
    // Internal flags to track if AW and W are accepted independently
    reg aw_done;
    reg w_done;
    
    // Latch read data
    reg [31:0] latched_rdata;
    assign mem_rd_data = (state == DONE) ? latched_rdata : 32'b0;
    
    // mem_stall logic: stall if there's a memory request and we are not DONE
    assign mem_stall = (mem_sw || mem_lb) && (state != DONE);

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;
            aw_done <= 0;
            w_done <= 0;
            latched_rdata <= 32'b0;
        end else begin
            state <= next_state;
            
            // Track AW and W handshakes
            if (state == WR_ADDR_DATA) begin
                if (awvalid && awready) aw_done <= 1;
                if (wvalid && wready) w_done <= 1;
            end else if (state == IDLE) begin
                aw_done <= 0;
                w_done <= 0;
            end
            
            // Latch read data when rvalid
            if (state == RD_DATA && rvalid && rready) begin
                latched_rdata <= rdata;
            end
        end
    end

    always @(*) begin
        next_state = state;
        
        // Defaults
        awvalid = 0;
        wvalid = 0;
        bready = 0;
        arvalid = 0;
        rready = 0;
        
        awaddr = mem_addr;
        wdata = mem_wr_data;
        wstrb = mem_wstrb;
        araddr = mem_addr;
        
        case (state)
            IDLE: begin
                if (mem_sw) next_state = WR_ADDR_DATA;
                else if (mem_lb) next_state = RD_ADDR;
            end
            
            WR_ADDR_DATA: begin
                awvalid = !aw_done;
                wvalid = !w_done;
                if ((aw_done || awready) && (w_done || wready)) begin
                    next_state = WR_RESP;
                end
            end
            
            WR_RESP: begin
                bready = 1;
                if (bvalid) begin
                    next_state = DONE;
                end
            end
            
            RD_ADDR: begin
                arvalid = 1;
                if (arready) begin
                    next_state = RD_DATA;
                end
            end
            
            RD_DATA: begin
                rready = 1;
                if (rvalid) begin
                    next_state = DONE;
                end
            end
            
            DONE: begin
                // The CPU will latch the read data on the upcoming clock edge.
                // We unconditionally go to IDLE to be ready for the next instruction.
                next_state = IDLE;
            end
        endcase
    end

endmodule
