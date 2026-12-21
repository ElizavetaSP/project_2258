`timescale 1ns/1ps
`default_nettype none

module scr1_usb_cdc_axi #(
  parameter integer FIFO_DEPTH = 128,
  parameter integer MAX_PACKET = 64,
  parameter integer FIFO_COUNT_W = $clog2(FIFO_DEPTH + 1)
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
  output reg  [1:0]                   S_AXI_BRESP,
  output reg                          S_AXI_BVALID,
  input  wire                         S_AXI_BREADY,

  input  wire [31:0]                  S_AXI_ARADDR,
  input  wire [2:0]                   S_AXI_ARPROT,
  input  wire                         S_AXI_ARVALID,
  output wire                         S_AXI_ARREADY,
  output reg  [31:0]                  S_AXI_RDATA,
  output reg  [1:0]                   S_AXI_RRESP,
  output reg                          S_AXI_RVALID,
  input  wire                         S_AXI_RREADY,

  input  wire                         usb_bus_reset_i,
  input  wire                         host_req_valid_i,
  output wire                         host_req_ready_o,
  input  wire [1:0]                   host_req_kind_i,
  input  wire [6:0]                   host_req_addr_i,
  input  wire [3:0]                   host_req_ep_i,
  input  wire                         host_req_data_toggle_i,
  input  wire [6:0]                   host_req_length_i,
  input  wire [MAX_PACKET*8-1:0]      host_req_data_i,
  output wire                         dev_rsp_valid_o,
  input  wire                         dev_rsp_ready_i,
  output wire [2:0]                   dev_rsp_status_o,
  output wire                         dev_rsp_data_toggle_o,
  output wire [6:0]                   dev_rsp_length_o,
  output wire [MAX_PACKET*8-1:0]      dev_rsp_data_o,

  output wire                         usb_irq_o
);

  localparam [7:0] REG_CTRL          = 8'h00;
  localparam [7:0] REG_STATUS        = 8'h04;
  localparam [7:0] REG_IRQ_STATUS    = 8'h08;
  localparam [7:0] REG_IRQ_ENABLE    = 8'h0C;
  localparam [7:0] REG_ADDRESS_CFG   = 8'h10;
  localparam [7:0] REG_LINE_RATE     = 8'h18;
  localparam [7:0] REG_LINE_FORMAT   = 8'h1C;
  localparam [7:0] REG_FIFO_LEVEL    = 8'h20;
  localparam [7:0] REG_TX_DATA       = 8'h30;
  localparam [7:0] REG_TX_LEVEL      = 8'h34;
  localparam [7:0] REG_RX_DATA       = 8'h38;
  localparam [7:0] REG_RX_LEVEL      = 8'h3C;
  localparam [7:0] REG_CDC_CONTROL   = 8'h40;
  localparam [7:0] REG_VERSION       = 8'h44;

  localparam [31:0] VERSION_VALUE = 32'h0001_0000;

  reg aw_seen_q;
  reg w_seen_q;
  reg [31:0] awaddr_q;
  reg [31:0] wdata_q;
  reg [3:0] wstrb_q;

  reg enable_q;
  reg soft_reset_q;
  reg [7:0] irq_status_q;
  reg [7:0] irq_enable_q;

  reg tx_push_q;
  reg [7:0] tx_push_data_q;
  reg rx_pop_q;

  wire [7:0] tx_pop_data;
  wire tx_empty;
  wire tx_full;
  wire [FIFO_COUNT_W-1:0] tx_count;
  wire tx_pop;

  wire [7:0] rx_pop_data;
  wire rx_empty;
  wire rx_full;
  wire [FIFO_COUNT_W-1:0] rx_count;
  wire rx_push;
  wire [7:0] rx_push_data;

  wire [6:0] device_address;
  wire configured;
  wire [31:0] line_coding_rate;
  wire [23:0] line_coding_format;
  wire [1:0] control_line_state;

  wire event_reset;
  wire event_configured;
  wire event_setup;
  wire event_rx;
  wire event_tx_empty;

  wire fifo_clear = soft_reset_q || usb_bus_reset_i;

  assign S_AXI_AWREADY = S_AXI_ARESETN && !aw_seen_q && !S_AXI_BVALID;
  assign S_AXI_WREADY  = S_AXI_ARESETN && !w_seen_q  && !S_AXI_BVALID;
  assign S_AXI_ARREADY = S_AXI_ARESETN && !S_AXI_RVALID;
  assign usb_irq_o = |(irq_status_q & irq_enable_q);

  usb_sync_fifo #(
    .DEPTH(FIFO_DEPTH),
    .WIDTH(8)
  ) u_tx_fifo (
    .clk(S_AXI_ACLK),
    .rst_n(S_AXI_ARESETN),
    .clear_i(fifo_clear),
    .push_i(tx_push_q),
    .push_data_i(tx_push_data_q),
    .pop_i(tx_pop),
    .pop_data_o(tx_pop_data),
    .empty_o(tx_empty),
    .full_o(tx_full),
    .count_o(tx_count)
  );

  usb_sync_fifo #(
    .DEPTH(FIFO_DEPTH),
    .WIDTH(8)
  ) u_rx_fifo (
    .clk(S_AXI_ACLK),
    .rst_n(S_AXI_ARESETN),
    .clear_i(fifo_clear),
    .push_i(rx_push),
    .push_data_i(rx_push_data),
    .pop_i(rx_pop_q),
    .pop_data_o(rx_pop_data),
    .empty_o(rx_empty),
    .full_o(rx_full),
    .count_o(rx_count)
  );

  usb_cdc_device #(
    .MAX_PACKET(MAX_PACKET),
    .FIFO_DEPTH(FIFO_DEPTH)
  ) u_usb_device (
    .clk(S_AXI_ACLK),
    .rst_n(S_AXI_ARESETN),
    .enable_i(enable_q),
    .usb_bus_reset_i(usb_bus_reset_i || soft_reset_q),
    .host_req_valid_i(host_req_valid_i),
    .host_req_ready_o(host_req_ready_o),
    .host_req_kind_i(host_req_kind_i),
    .host_req_addr_i(host_req_addr_i),
    .host_req_ep_i(host_req_ep_i),
    .host_req_data_toggle_i(host_req_data_toggle_i),
    .host_req_length_i(host_req_length_i),
    .host_req_data_i(host_req_data_i),
    .dev_rsp_valid_o(dev_rsp_valid_o),
    .dev_rsp_ready_i(dev_rsp_ready_i),
    .dev_rsp_status_o(dev_rsp_status_o),
    .dev_rsp_data_toggle_o(dev_rsp_data_toggle_o),
    .dev_rsp_length_o(dev_rsp_length_o),
    .dev_rsp_data_o(dev_rsp_data_o),
    .tx_fifo_data_i(tx_pop_data),
    .tx_fifo_empty_i(tx_empty),
    .tx_fifo_count_i(tx_count),
    .tx_fifo_pop_o(tx_pop),
    .rx_fifo_data_o(rx_push_data),
    .rx_fifo_push_o(rx_push),
    .rx_fifo_full_i(rx_full),
    .rx_fifo_count_i(rx_count),
    .device_address_o(device_address),
    .configured_o(configured),
    .line_coding_rate_o(line_coding_rate),
    .line_coding_format_o(line_coding_format),
    .control_line_state_o(control_line_state),
    .event_reset_o(event_reset),
    .event_configured_o(event_configured),
    .event_setup_o(event_setup),
    .event_rx_o(event_rx),
    .event_tx_empty_o(event_tx_empty)
  );

  always @(posedge S_AXI_ACLK) begin
    if (!S_AXI_ARESETN) begin
      aw_seen_q <= 1'b0;
      w_seen_q <= 1'b0;
      awaddr_q <= 32'd0;
      wdata_q <= 32'd0;
      wstrb_q <= 4'd0;
      S_AXI_BRESP <= 2'b00;
      S_AXI_BVALID <= 1'b0;
      S_AXI_RDATA <= 32'd0;
      S_AXI_RRESP <= 2'b00;
      S_AXI_RVALID <= 1'b0;
      enable_q <= 1'b0;
      soft_reset_q <= 1'b0;
      irq_status_q <= 8'd0;
      irq_enable_q <= 8'd0;
      tx_push_q <= 1'b0;
      tx_push_data_q <= 8'd0;
      rx_pop_q <= 1'b0;
    end else begin
      tx_push_q <= 1'b0;
      rx_pop_q <= 1'b0;
      soft_reset_q <= 1'b0;

      if (S_AXI_AWVALID && S_AXI_AWREADY) begin
        aw_seen_q <= 1'b1;
        awaddr_q <= S_AXI_AWADDR;
      end
      if (S_AXI_WVALID && S_AXI_WREADY) begin
        w_seen_q <= 1'b1;
        wdata_q <= S_AXI_WDATA;
        wstrb_q <= S_AXI_WSTRB;
      end

      if (!S_AXI_BVALID && aw_seen_q && w_seen_q) begin
        S_AXI_BVALID <= 1'b1;
        S_AXI_BRESP <= 2'b00;
        case (awaddr_q[7:0])
          REG_CTRL: begin
            if (wstrb_q[0]) begin
              enable_q <= wdata_q[0];
              soft_reset_q <= wdata_q[1];
            end
          end
          REG_IRQ_STATUS: begin
            if (wstrb_q[0])
              irq_status_q <= irq_status_q & ~wdata_q[7:0];
          end
          REG_IRQ_ENABLE: begin
            if (wstrb_q[0])
              irq_enable_q <= wdata_q[7:0];
          end
          REG_TX_DATA: begin
            if (wstrb_q[0] && !tx_full) begin
              tx_push_q <= 1'b1;
              tx_push_data_q <= wdata_q[7:0];
            end else if (wstrb_q[0] && tx_full) begin
              S_AXI_BRESP <= 2'b10;
            end
          end
          default: S_AXI_BRESP <= 2'b10;
        endcase
        aw_seen_q <= 1'b0;
        w_seen_q <= 1'b0;
      end

      if (S_AXI_BVALID && S_AXI_BREADY)
        S_AXI_BVALID <= 1'b0;

      if (S_AXI_ARVALID && S_AXI_ARREADY) begin
        S_AXI_RVALID <= 1'b1;
        S_AXI_RRESP <= 2'b00;
        case (S_AXI_ARADDR[7:0])
          REG_CTRL: S_AXI_RDATA <= {30'd0, 1'b0, enable_q};
          REG_STATUS: S_AXI_RDATA <= {
            25'd0, dev_rsp_valid_o, tx_empty, tx_full, !rx_empty,
            (device_address != 0), configured, enable_q};
          REG_IRQ_STATUS: S_AXI_RDATA <= {24'd0, irq_status_q};
          REG_IRQ_ENABLE: S_AXI_RDATA <= {24'd0, irq_enable_q};
          REG_ADDRESS_CFG: S_AXI_RDATA <= {23'd0, configured, 1'b0, device_address};
          REG_LINE_RATE: S_AXI_RDATA <= line_coding_rate;
          REG_LINE_FORMAT: S_AXI_RDATA <= {8'd0, line_coding_format};
          REG_FIFO_LEVEL: S_AXI_RDATA <= {{(16-FIFO_COUNT_W){1'b0}}, tx_count,
                                          {(16-FIFO_COUNT_W){1'b0}}, rx_count};
          REG_TX_LEVEL: S_AXI_RDATA <= {{(32-FIFO_COUNT_W){1'b0}}, tx_count};
          REG_RX_DATA: begin
            if (!rx_empty) begin
              S_AXI_RDATA <= {24'd0, rx_pop_data};
              rx_pop_q <= 1'b1;
            end else begin
              S_AXI_RDATA <= 32'd0;
              S_AXI_RRESP <= 2'b10;
            end
          end
          REG_RX_LEVEL: S_AXI_RDATA <= {{(32-FIFO_COUNT_W){1'b0}}, rx_count};
          REG_CDC_CONTROL: S_AXI_RDATA <= {30'd0, control_line_state};
          REG_VERSION: S_AXI_RDATA <= VERSION_VALUE;
          default: begin
            S_AXI_RDATA <= 32'd0;
            S_AXI_RRESP <= 2'b10;
          end
        endcase
      end

      if (S_AXI_RVALID && S_AXI_RREADY)
        S_AXI_RVALID <= 1'b0;

      if (event_reset)
        irq_status_q[2] <= 1'b1;
      if (event_configured)
        irq_status_q[3] <= 1'b1;
      if (event_setup)
        irq_status_q[4] <= 1'b1;
      if (event_rx)
        irq_status_q[0] <= 1'b1;
      if (event_tx_empty)
        irq_status_q[1] <= 1'b1;
    end
  end

  wire unused_prot = ^{S_AXI_AWPROT, S_AXI_ARPROT};

endmodule

`default_nettype wire
