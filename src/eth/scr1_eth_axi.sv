`timescale 1ns/1ps
`default_nettype none

module scr1_eth_axi #(
  parameter integer TX_FIFO_DEPTH = 4096,
  parameter integer RX_FIFO_DEPTH = 4096
)(
  input  wire        S_AXI_ACLK,
  input  wire        S_AXI_ARESETN,

  input  wire [31:0] S_AXI_AWADDR,
  input  wire [2:0]  S_AXI_AWPROT,
  input  wire        S_AXI_AWVALID,
  output wire        S_AXI_AWREADY,
  input  wire [31:0] S_AXI_WDATA,
  input  wire [3:0]  S_AXI_WSTRB,
  input  wire        S_AXI_WVALID,
  output wire        S_AXI_WREADY,
  output reg  [1:0]  S_AXI_BRESP,
  output reg         S_AXI_BVALID,
  input  wire        S_AXI_BREADY,

  input  wire [31:0] S_AXI_ARADDR,
  input  wire [2:0]  S_AXI_ARPROT,
  input  wire        S_AXI_ARVALID,
  output wire        S_AXI_ARREADY,
  output reg  [31:0] S_AXI_RDATA,
  output reg  [1:0]  S_AXI_RRESP,
  output reg         S_AXI_RVALID,
  input  wire        S_AXI_RREADY,

  input  wire        mii_rx_clk,
  input  wire [3:0]  mii_rxd,
  input  wire        mii_rx_dv,
  input  wire        mii_rx_er,
  input  wire        mii_tx_clk,
  output wire [3:0]  mii_txd,
  output wire        mii_tx_en,
  output wire        mii_tx_er,

  output wire        eth_irq_o
);

  localparam [7:0] REG_CTRL       = 8'h00;
  localparam [7:0] REG_STATUS     = 8'h04;
  localparam [7:0] REG_IRQ_STATUS = 8'h08;
  localparam [7:0] REG_IRQ_ENABLE = 8'h0C;
  localparam [7:0] REG_TX_DATA    = 8'h30;
  localparam [7:0] REG_RX_DATA    = 8'h38;
  localparam [7:0] REG_VERSION    = 8'h44;

  localparam [31:0] VERSION_VALUE = 32'h0001_0000;

  reg        aw_seen_q;
  reg        w_seen_q;
  reg [31:0] awaddr_q;
  reg [31:0] wdata_q;
  reg [3:0]  wstrb_q;

  reg        enable_q;
  reg        soft_reset_q;
  reg [7:0]  irq_status_q;
  reg [7:0]  irq_enable_q;

  reg        tx_valid_q;
  reg [7:0]  tx_data_q;
  reg        tx_last_q;
  wire       tx_axis_tready;

  reg        rx_pop_q;
  wire [7:0] rx_axis_tdata;
  wire       rx_axis_tvalid;
  wire       rx_axis_tlast;
  wire       rx_axis_tuser;
  reg        rx_valid_d_q;

  wire       tx_fifo_overflow;
  wire       tx_fifo_bad_frame;
  wire       tx_fifo_good_frame;

  wire       mac_rst = !S_AXI_ARESETN || soft_reset_q;

  wire       event_rx      = rx_axis_tvalid && !rx_valid_d_q;
  wire       event_tx_done = tx_fifo_good_frame;
  wire       event_tx_err  = tx_fifo_overflow || tx_fifo_bad_frame;

  assign S_AXI_AWREADY = S_AXI_ARESETN && !aw_seen_q && !S_AXI_BVALID;
  assign S_AXI_WREADY  = S_AXI_ARESETN && !w_seen_q  && !S_AXI_BVALID;
  assign S_AXI_ARREADY = S_AXI_ARESETN && !S_AXI_RVALID;
  assign eth_irq_o     = |(irq_status_q & irq_enable_q);

  eth_mac_mii_fifo #(
    .TARGET           ("GENERIC"),
    .AXIS_DATA_WIDTH  (8),
    .ENABLE_PADDING   (1),
    .MIN_FRAME_LENGTH (64),
    .TX_FIFO_DEPTH    (TX_FIFO_DEPTH),
    .TX_FRAME_FIFO    (1),
    .RX_FIFO_DEPTH    (RX_FIFO_DEPTH),
    .RX_FRAME_FIFO    (1)
  ) u_eth_mac (
    .rst                (mac_rst),
    .logic_clk          (S_AXI_ACLK),
    .logic_rst          (mac_rst),

    .tx_axis_tdata      (tx_data_q),
    .tx_axis_tkeep      (1'b1),
    .tx_axis_tvalid     (tx_valid_q),
    .tx_axis_tready     (tx_axis_tready),
    .tx_axis_tlast      (tx_last_q),
    .tx_axis_tuser      (1'b0),

    .rx_axis_tdata      (rx_axis_tdata),
    .rx_axis_tkeep      (),
    .rx_axis_tvalid     (rx_axis_tvalid),
    .rx_axis_tready     (rx_pop_q),
    .rx_axis_tlast      (rx_axis_tlast),
    .rx_axis_tuser      (rx_axis_tuser),

    .mii_rx_clk         (mii_rx_clk),
    .mii_rxd            (mii_rxd),
    .mii_rx_dv          (mii_rx_dv),
    .mii_rx_er          (mii_rx_er),
    .mii_tx_clk         (mii_tx_clk),
    .mii_txd            (mii_txd),
    .mii_tx_en          (mii_tx_en),
    .mii_tx_er          (mii_tx_er),

    .tx_error_underflow (),
    .tx_fifo_overflow   (tx_fifo_overflow),
    .tx_fifo_bad_frame  (tx_fifo_bad_frame),
    .tx_fifo_good_frame (tx_fifo_good_frame),
    .rx_error_bad_frame (),
    .rx_error_bad_fcs   (),
    .rx_fifo_overflow   (),
    .rx_fifo_bad_frame  (),
    .rx_fifo_good_frame (),

    .cfg_ifg            (8'd12),
    .cfg_tx_enable      (enable_q),
    .cfg_rx_enable      (enable_q)
  );

  always @(posedge S_AXI_ACLK) begin
    if (!S_AXI_ARESETN) begin
      aw_seen_q    <= 1'b0;
      w_seen_q     <= 1'b0;
      awaddr_q     <= 32'd0;
      wdata_q      <= 32'd0;
      wstrb_q      <= 4'd0;
      S_AXI_BRESP  <= 2'b00;
      S_AXI_BVALID <= 1'b0;
      S_AXI_RDATA  <= 32'd0;
      S_AXI_RRESP  <= 2'b00;
      S_AXI_RVALID <= 1'b0;
      enable_q     <= 1'b0;
      soft_reset_q <= 1'b0;
      irq_status_q <= 8'd0;
      irq_enable_q <= 8'd0;
      tx_valid_q   <= 1'b0;
      tx_data_q    <= 8'd0;
      tx_last_q    <= 1'b0;
      rx_pop_q     <= 1'b0;
      rx_valid_d_q <= 1'b0;
    end else begin
      rx_pop_q     <= 1'b0;
      soft_reset_q <= 1'b0;
      rx_valid_d_q <= rx_axis_tvalid;

      if (soft_reset_q || (tx_valid_q && tx_axis_tready)) begin
        tx_valid_q <= 1'b0;
      end

      if (S_AXI_AWVALID && S_AXI_AWREADY) begin
        aw_seen_q <= 1'b1;
        awaddr_q  <= S_AXI_AWADDR;
      end
      if (S_AXI_WVALID && S_AXI_WREADY) begin
        w_seen_q <= 1'b1;
        wdata_q  <= S_AXI_WDATA;
        wstrb_q  <= S_AXI_WSTRB;
      end

      if (!S_AXI_BVALID && aw_seen_q && w_seen_q) begin
        S_AXI_BVALID <= 1'b1;
        S_AXI_BRESP  <= 2'b00;
        case (awaddr_q[7:0])
          REG_CTRL: begin
            if (wstrb_q[0]) begin
              enable_q     <= wdata_q[0];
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
            if (wstrb_q[0] && !tx_valid_q && tx_axis_tready) begin
              tx_valid_q <= 1'b1;
              tx_data_q  <= wdata_q[7:0];
              tx_last_q  <= wstrb_q[1] ? wdata_q[8] : 1'b0;
            end else if (wstrb_q[0]) begin
              S_AXI_BRESP <= 2'b10;
            end
          end
          default: S_AXI_BRESP <= 2'b10;
        endcase
        aw_seen_q <= 1'b0;
        w_seen_q  <= 1'b0;
      end

      if (S_AXI_BVALID && S_AXI_BREADY)
        S_AXI_BVALID <= 1'b0;

      if (S_AXI_ARVALID && S_AXI_ARREADY) begin
        S_AXI_RVALID <= 1'b1;
        S_AXI_RRESP  <= 2'b00;
        case (S_AXI_ARADDR[7:0])
          REG_CTRL:       S_AXI_RDATA <= {30'd0, 1'b0, enable_q};
          REG_STATUS:     S_AXI_RDATA <= {28'd0, rx_axis_tlast, (!tx_valid_q && tx_axis_tready),
                                          rx_axis_tvalid, enable_q};
          REG_IRQ_STATUS: S_AXI_RDATA <= {24'd0, irq_status_q};
          REG_IRQ_ENABLE: S_AXI_RDATA <= {24'd0, irq_enable_q};
          REG_RX_DATA: begin
            if (rx_axis_tvalid) begin
              S_AXI_RDATA <= {22'd0, rx_axis_tuser, rx_axis_tlast, rx_axis_tdata};
              rx_pop_q    <= 1'b1;
            end else begin
              S_AXI_RDATA <= 32'd0;
              S_AXI_RRESP <= 2'b10;
            end
          end
          REG_VERSION:    S_AXI_RDATA <= VERSION_VALUE;
          default: begin
            S_AXI_RDATA <= 32'd0;
            S_AXI_RRESP <= 2'b10;
          end
        endcase
      end

      if (S_AXI_RVALID && S_AXI_RREADY)
        S_AXI_RVALID <= 1'b0;

      if (event_rx)
        irq_status_q[0] <= 1'b1;
      if (event_tx_done)
        irq_status_q[1] <= 1'b1;
      if (event_tx_err)
        irq_status_q[2] <= 1'b1;
    end
  end

  wire unused_prot = ^{S_AXI_AWPROT, S_AXI_ARPROT};

endmodule

`default_nettype wire