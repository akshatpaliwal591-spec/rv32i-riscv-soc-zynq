`timescale 1ns / 1ps

module axi_lite_sram (
    input clk,
    input rst,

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

    // 1 KB RAM (256 x 32-bit words)
    reg [31:0] ram [0:255];
    
    // Internal registers
    reg [31:0] awaddr_reg;
    reg aw_en;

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
        end else begin
            // Address handshake
            if (~s_awready && s_awvalid && s_wvalid && aw_en) begin
                s_awready <= 1'b1;
                s_wready  <= 1'b1;
                awaddr_reg <= s_awaddr;
                aw_en <= 1'b0; // block further writes until response
            end else begin
                s_awready <= 1'b0;
                s_wready  <= 1'b0;
            end
            
            // Write Response
            if (s_awready && s_awvalid && s_wready && s_wvalid) begin
                s_bvalid <= 1'b1;
                s_bresp  <= 2'b00; // OKAY
                
                // Perform actual memory write (word aligned)
                // Perform actual memory write with byte-enables from wstrb
                if (s_wstrb[0]) ram[awaddr_reg[9:2]][7:0]   <= s_wdata[7:0];
                if (s_wstrb[1]) ram[awaddr_reg[9:2]][15:8]  <= s_wdata[15:8];
                if (s_wstrb[2]) ram[awaddr_reg[9:2]][23:16] <= s_wdata[23:16];
                if (s_wstrb[3]) ram[awaddr_reg[9:2]][31:24] <= s_wdata[31:24];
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
            // Address handshake
            if (~s_arready && s_arvalid && ~s_rvalid) begin
                s_arready <= 1'b1;
                // Read from RAM
                s_rdata <= ram[s_araddr[9:2]];
            end else begin
                s_arready <= 1'b0;
            end
            
            // Read Data Response
            if (s_arready && s_arvalid && ~s_rvalid) begin
                s_rvalid <= 1'b1;
                s_rresp  <= 2'b00; // OKAY
            end else if (s_rvalid && s_rready) begin
                s_rvalid <= 1'b0;
            end
        end
    end

endmodule
