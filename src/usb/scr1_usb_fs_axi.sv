`timescale 1ns/1ps
`default_nettype none

// Complete simulation wrapper: AXI-Lite register block plus USB packet layer.
// The external byte interface is suitable for a UTMI-style PHY model.
module scr1_usb_fs_axi #(
  parameter integer FIFO_DEPTH = 128,
  parameter integer MAX_PACKET = 64
)(
  input  wire                         S_AXI_ACLK,
  input  wire                         S_AXI_ARESETN,
  input  wire [31:0]                  S_AXI_AWADDR,
  input  wire [2:0]                   S_AXI_AWPROT,
  input  wire                         S_AXI_AWVALID,
  output wire                         S_AXI_AWREADY,
  input  wire [31:0]                  S_AXI_WDATA,
  input  wire [3:0]                   S_AXI_WSTRB,
  input  wire                         S_AXI_WVALID,
  output wire                         S_AXI_WREADY,
  output wire [1:0]                   S_AXI_BRESP,
  output wire                         S_AXI_BVALID,
  input  wire                         S_AXI_BREADY,
  input  wire [31:0]                  S_AXI_ARADDR,
  input  wire [2:0]                   S_AXI_ARPROT,
  input  wire                         S_AXI_ARVALID,
  output wire                         S_AXI_ARREADY,
  output wire [31:0]                  S_AXI_RDATA,
  output wire [1:0]                   S_AXI_RRESP,
  output wire                         S_AXI_RVALID,
  input  wire                         S_AXI_RREADY,

  input  wire                         usb_bus_reset_i,
  input  wire                         usb_rx_active_i,
  input  wire                         usb_rx_valid_i,
  input  wire [7:0]                   usb_rx_data_i,
  output wire                         usb_tx_valid_o,
  output wire [7:0]                   usb_tx_data_o,
  input  wire                         usb_tx_ready_i,
  output wire                         usb_irq_o
);

  wire host_req_valid;
  wire host_req_ready;
  wire [1:0] host_req_kind;
  wire [6:0] host_req_addr;
  wire [3:0] host_req_ep;
  wire host_req_toggle;
  wire [6:0] host_req_length;
  wire [MAX_PACKET*8-1:0] host_req_data;

  wire dev_rsp_valid;
  wire dev_rsp_ready;
  wire [2:0] dev_rsp_status;
  wire dev_rsp_toggle;
  wire [6:0] dev_rsp_length;
  wire [MAX_PACKET*8-1:0] dev_rsp_data;

  usb_fs_packet_engine #(
    .MAX_PACKET(MAX_PACKET)
  ) u_packet_engine (
    .clk(S_AXI_ACLK),
    .rst_n(S_AXI_ARESETN && !usb_bus_reset_i),
    .rx_active_i(usb_rx_active_i),
    .rx_valid_i(usb_rx_valid_i),
    .rx_data_i(usb_rx_data_i),
    .tx_valid_o(usb_tx_valid_o),
    .tx_data_o(usb_tx_data_o),
    .tx_ready_i(usb_tx_ready_i),
    .req_valid_o(host_req_valid),
    .req_ready_i(host_req_ready),
    .req_kind_o(host_req_kind),
    .req_addr_o(host_req_addr),
    .req_ep_o(host_req_ep),
    .req_data_toggle_o(host_req_toggle),
    .req_length_o(host_req_length),
    .req_data_o(host_req_data),
    .rsp_valid_i(dev_rsp_valid),
    .rsp_ready_o(dev_rsp_ready),
    .rsp_status_i(dev_rsp_status),
    .rsp_data_toggle_i(dev_rsp_toggle),
    .rsp_length_i(dev_rsp_length),
    .rsp_data_i(dev_rsp_data)
  );

  scr1_usb_cdc_axi #(
    .FIFO_DEPTH(FIFO_DEPTH),
    .MAX_PACKET(MAX_PACKET)
  ) u_registers (
    .S_AXI_ACLK(S_AXI_ACLK),
    .S_AXI_ARESETN(S_AXI_ARESETN),
    .S_AXI_AWADDR(S_AXI_AWADDR),
    .S_AXI_AWPROT(S_AXI_AWPROT),
    .S_AXI_AWVALID(S_AXI_AWVALID),
    .S_AXI_AWREADY(S_AXI_AWREADY),
    .S_AXI_WDATA(S_AXI_WDATA),
    .S_AXI_WSTRB(S_AXI_WSTRB),
    .S_AXI_WVALID(S_AXI_WVALID),
    .S_AXI_WREADY(S_AXI_WREADY),
    .S_AXI_BRESP(S_AXI_BRESP),
    .S_AXI_BVALID(S_AXI_BVALID),
    .S_AXI_BREADY(S_AXI_BREADY),
    .S_AXI_ARADDR(S_AXI_ARADDR),
    .S_AXI_ARPROT(S_AXI_ARPROT),
    .S_AXI_ARVALID(S_AXI_ARVALID),
    .S_AXI_ARREADY(S_AXI_ARREADY),
    .S_AXI_RDATA(S_AXI_RDATA),
    .S_AXI_RRESP(S_AXI_RRESP),
    .S_AXI_RVALID(S_AXI_RVALID),
    .S_AXI_RREADY(S_AXI_RREADY),
    .usb_bus_reset_i(usb_bus_reset_i),
    .host_req_valid_i(host_req_valid),
    .host_req_ready_o(host_req_ready),
    .host_req_kind_i(host_req_kind),
    .host_req_addr_i(host_req_addr),
    .host_req_ep_i(host_req_ep),
    .host_req_data_toggle_i(host_req_toggle),
    .host_req_length_i(host_req_length),
    .host_req_data_i(host_req_data),
    .dev_rsp_valid_o(dev_rsp_valid),
    .dev_rsp_ready_i(dev_rsp_ready),
    .dev_rsp_status_o(dev_rsp_status),
    .dev_rsp_data_toggle_o(dev_rsp_toggle),
    .dev_rsp_length_o(dev_rsp_length),
    .dev_rsp_data_o(dev_rsp_data),
    .usb_irq_o(usb_irq_o)
  );

endmodule

`default_nettype wire
