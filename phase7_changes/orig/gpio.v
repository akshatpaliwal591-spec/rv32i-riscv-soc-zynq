`timescale 1ns / 1ps

module gpio (
    input clk,
    input rst,

    // GPIO pins
    output reg [7:0] gpio_out,
    input  [7:0] gpio_in,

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
            gpio_out  <= 8'b0;
        end else begin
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
                
                // Write to GPIO_OUT at offset 0x00
                if (awaddr_reg[7:0] == 8'h00) begin
                    gpio_out <= s_wdata[7:0];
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
                // Decode address
                if (s_araddr[7:0] == 8'h00) begin
                    s_rdata <= {24'b0, gpio_out};
                end else if (s_araddr[7:0] == 8'h04) begin
                    s_rdata <= {24'b0, gpio_in};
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

endmodule
