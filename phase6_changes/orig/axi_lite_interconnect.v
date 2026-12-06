`timescale 1ns / 1ps

module axi_lite_interconnect (
    input clk,
    input rst,

    // Master port (from CPU AXI Master)
    input [31:0] s_awaddr,
    input        s_awvalid,
    output       s_awready,
    input [31:0] s_wdata,
    input [3:0]  s_wstrb,
    input        s_wvalid,
    output       s_wready,
    output [1:0] s_bresp,
    output       s_bvalid,
    input        s_bready,
    input [31:0] s_araddr,
    input        s_arvalid,
    output       s_arready,
    output [31:0] s_rdata,
    output [1:0] s_rresp,
    output       s_rvalid,
    input        s_rready,

    // Slave port 0 (SRAM 0x0001xxxx)
    output [31:0] m0_awaddr, output m0_awvalid, input m0_awready,
    output [31:0] m0_wdata, output [3:0] m0_wstrb, output m0_wvalid, input m0_wready,
    input [1:0] m0_bresp, input m0_bvalid, output m0_bready,
    output [31:0] m0_araddr, output m0_arvalid, input m0_arready,
    input [31:0] m0_rdata, input [1:0] m0_rresp, input m0_rvalid, output m0_rready,

    // Slave port 1 (UART 0x0002xxxx)
    output [31:0] m1_awaddr, output m1_awvalid, input m1_awready,
    output [31:0] m1_wdata, output [3:0] m1_wstrb, output m1_wvalid, input m1_wready,
    input [1:0] m1_bresp, input m1_bvalid, output m1_bready,
    output [31:0] m1_araddr, output m1_arvalid, input m1_arready,
    input [31:0] m1_rdata, input [1:0] m1_rresp, input m1_rvalid, output m1_rready,

    // Slave port 2 (GPIO 0x0003xxxx)
    output [31:0] m2_awaddr, output m2_awvalid, input m2_awready,
    output [31:0] m2_wdata, output [3:0] m2_wstrb, output m2_wvalid, input m2_wready,
    input [1:0] m2_bresp, input m2_bvalid, output m2_bready,
    output [31:0] m2_araddr, output m2_arvalid, input m2_arready,
    input [31:0] m2_rdata, input [1:0] m2_rresp, input m2_rvalid, output m2_rready
);

    // Address decoding functions
    // Slave 0 (SRAM): 0x0000_0000 - 0x0000_FFFF
    wire sel_m0_w = (s_awaddr[31:16] == 16'h0000);
    wire sel_m1_w = (s_awaddr[31:16] == 16'h0001); // UART
    wire sel_m2_w = (s_awaddr[31:16] == 16'h0002); // GPIO
    
    wire sel_m0_r = (s_araddr[31:16] == 16'h0000);
    wire sel_m1_r = (s_araddr[31:16] == 16'h0001); // UART
    wire sel_m2_r = (s_araddr[31:16] == 16'h0002); // GPIO

    // For write data, we must remember which slave we are talking to,
    // but in our simple master, W and AW are sent simultaneously.
    // So we can use s_awaddr for W routing as well, provided the master holds awaddr.
    wire sel_w_0 = sel_m0_w;
    wire sel_w_1 = sel_m1_w;
    wire sel_w_2 = sel_m2_w;

    // Routing Write Address
    assign m0_awaddr = s_awaddr;
    assign m1_awaddr = s_awaddr;
    assign m2_awaddr = s_awaddr;
    
    assign m0_awvalid = s_awvalid & sel_m0_w;
    assign m1_awvalid = s_awvalid & sel_m1_w;
    assign m2_awvalid = s_awvalid & sel_m2_w;
    
    assign s_awready = (sel_m0_w & m0_awready) | 
                       (sel_m1_w & m1_awready) | 
                       (sel_m2_w & m2_awready);

    // Routing Write Data
    assign m0_wdata = s_wdata;
    assign m1_wdata = s_wdata;
    assign m2_wdata = s_wdata;
    
    assign m0_wstrb = s_wstrb;
    assign m1_wstrb = s_wstrb;
    assign m2_wstrb = s_wstrb;
    
    assign m0_wvalid = s_wvalid & sel_w_0;
    assign m1_wvalid = s_wvalid & sel_w_1;
    assign m2_wvalid = s_wvalid & sel_w_2;
    
    assign s_wready = (sel_w_0 & m0_wready) | 
                      (sel_w_1 & m1_wready) | 
                      (sel_w_2 & m2_wready);

    // Routing Write Response
    // For simplicity, we OR the bvalids. We assume only one slave responds at a time.
    assign s_bvalid = m0_bvalid | m1_bvalid | m2_bvalid;
    assign s_bresp  = (m0_bvalid) ? m0_bresp : 
                      (m1_bvalid) ? m1_bresp : 
                      (m2_bvalid) ? m2_bresp : 2'b00;
                      
    assign m0_bready = s_bready & m0_bvalid;
    assign m1_bready = s_bready & m1_bvalid;
    assign m2_bready = s_bready & m2_bvalid;

    // Routing Read Address
    assign m0_araddr = s_araddr;
    assign m1_araddr = s_araddr;
    assign m2_araddr = s_araddr;
    
    assign m0_arvalid = s_arvalid & sel_m0_r;
    assign m1_arvalid = s_arvalid & sel_m1_r;
    assign m2_arvalid = s_arvalid & sel_m2_r;
    
    assign s_arready = (sel_m0_r & m0_arready) | 
                       (sel_m1_r & m1_arready) | 
                       (sel_m2_r & m2_arready);

    // Routing Read Data
    assign s_rvalid = m0_rvalid | m1_rvalid | m2_rvalid;
    assign s_rdata  = (m0_rvalid) ? m0_rdata : 
                      (m1_rvalid) ? m1_rdata : 
                      (m2_rvalid) ? m2_rdata : 32'b0;
    assign s_rresp  = (m0_rvalid) ? m0_rresp : 
                      (m1_rvalid) ? m1_rresp : 
                      (m2_rvalid) ? m2_rresp : 2'b00;
                      
    assign m0_rready = s_rready & m0_rvalid;
    assign m1_rready = s_rready & m1_rvalid;
    assign m2_rready = s_rready & m2_rvalid;

endmodule
