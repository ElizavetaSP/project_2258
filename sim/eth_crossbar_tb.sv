`timescale 1ns/1ps

module eth_crossbar_tb;
  localparam int NM = 1;
  localparam int NS = 5;

  localparam logic [31:0] ETH_BASE = 32'h4000_3000;
  localparam int FRAME_LEN = 60;

  localparam logic [NS*32-1:0] SLAVE_ADDR = {
    32'h4000_3000,
    32'hF000_0000,
    32'h4000_2000,
    32'h4000_0020,
    32'h4000_0000
  };
  localparam logic [NS*32-1:0] SLAVE_MASK = {
    32'hFFFF_FF00,
    32'hFFFF_F000,
    32'hFFFF_FF00,
    32'hFFFF_FFE0,
    32'hFFFF_FFF0
  };

  logic clk     = 1'b0;
  logic mii_clk = 1'b0;
  logic rst_n   = 1'b0;

  always #5  clk     = ~clk;
  always #20 mii_clk = ~mii_clk;

  logic [31:0] s_awaddr  = '0;
  logic [2:0]  s_awprot  = '0;
  logic        s_awvalid = 1'b0;
  wire         s_awready;
  logic [31:0] s_wdata   = '0;
  logic [3:0]  s_wstrb   = 4'hF;
  logic        s_wvalid  = 1'b0;
  wire         s_wready;
  wire  [1:0]  s_bresp;
  wire         s_bvalid;
  logic        s_bready  = 1'b0;
  logic [31:0] s_araddr  = '0;
  logic [2:0]  s_arprot  = '0;
  logic        s_arvalid = 1'b0;
  wire         s_arready;
  wire  [31:0] s_rdata;
  wire  [1:0]  s_rresp;
  wire         s_rvalid;
  logic        s_rready  = 1'b0;

  wire [NS*32-1:0] m_awaddr;
  wire [NS*3-1:0]  m_awprot;
  wire [NS-1:0]    m_awvalid;
  wire [NS-1:0]    m_awready;
  wire [NS*32-1:0] m_wdata;
  wire [NS*4-1:0]  m_wstrb;
  wire [NS-1:0]    m_wvalid;
  wire [NS-1:0]    m_wready;
  wire [NS*2-1:0]  m_bresp;
  wire [NS-1:0]    m_bvalid;
  wire [NS-1:0]    m_bready;
  wire [NS*32-1:0] m_araddr;
  wire [NS*3-1:0]  m_arprot;
  wire [NS-1:0]    m_arvalid;
  wire [NS-1:0]    m_arready;
  wire [NS*32-1:0] m_rdata;
  wire [NS*2-1:0]  m_rresp;
  wire [NS-1:0]    m_rvalid;
  wire [NS-1:0]    m_rready;

  assign m_awready[3:0]    = 4'b0;
  assign m_wready[3:0]     = 4'b0;
  assign m_bvalid[3:0]     = 4'b0;
  assign m_bresp[4*2-1:0]  = '0;
  assign m_arready[3:0]    = 4'b0;
  assign m_rvalid[3:0]     = 4'b0;
  assign m_rdata[4*32-1:0] = '0;
  assign m_rresp[4*2-1:0]  = '0;

  wire [3:0] mii_txd;
  wire       mii_tx_en;
  wire       mii_tx_er;
  wire       eth_irq_o;

  scr1_axil_crossbar #(
    .C_AXI_ADDR_WIDTH (32),
    .C_AXI_DATA_WIDTH (32),
    .NM               (NM),
    .NS               (NS),
    .SLAVE_ADDR       (SLAVE_ADDR),
    .SLAVE_MASK       (SLAVE_MASK)
  ) u_xbar (
    .S_AXI_ACLK    (clk),
    .S_AXI_ARESETN (rst_n),

    .S_AXI_AWADDR  (s_awaddr),
    .S_AXI_AWPROT  (s_awprot),
    .S_AXI_AWVALID (s_awvalid),
    .S_AXI_AWREADY (s_awready),
    .S_AXI_WDATA   (s_wdata),
    .S_AXI_WSTRB   (s_wstrb),
    .S_AXI_WVALID  (s_wvalid),
    .S_AXI_WREADY  (s_wready),
    .S_AXI_BRESP   (s_bresp),
    .S_AXI_BVALID  (s_bvalid),
    .S_AXI_BREADY  (s_bready),
    .S_AXI_ARADDR  (s_araddr),
    .S_AXI_ARPROT  (s_arprot),
    .S_AXI_ARVALID (s_arvalid),
    .S_AXI_ARREADY (s_arready),
    .S_AXI_RDATA   (s_rdata),
    .S_AXI_RRESP   (s_rresp),
    .S_AXI_RVALID  (s_rvalid),
    .S_AXI_RREADY  (s_rready),

    .M_AXI_AWADDR  (m_awaddr),
    .M_AXI_AWPROT  (m_awprot),
    .M_AXI_AWVALID (m_awvalid),
    .M_AXI_AWREADY (m_awready),
    .M_AXI_WDATA   (m_wdata),
    .M_AXI_WSTRB   (m_wstrb),
    .M_AXI_WVALID  (m_wvalid),
    .M_AXI_WREADY  (m_wready),
    .M_AXI_BRESP   (m_bresp),
    .M_AXI_BVALID  (m_bvalid),
    .M_AXI_BREADY  (m_bready),
    .M_AXI_ARADDR  (m_araddr),
    .M_AXI_ARPROT  (m_arprot),
    .M_AXI_ARVALID (m_arvalid),
    .M_AXI_ARREADY (m_arready),
    .M_AXI_RDATA   (m_rdata),
    .M_AXI_RRESP   (m_rresp),
    .M_AXI_RVALID  (m_rvalid),
    .M_AXI_RREADY  (m_rready)
  );

  scr1_eth_axi u_eth (
    .S_AXI_ACLK    (clk),
    .S_AXI_ARESETN (rst_n),

    .S_AXI_AWVALID (m_awvalid[4]),
    .S_AXI_AWREADY (m_awready[4]),
    .S_AXI_AWADDR  (m_awaddr[4*32 +: 32]),
    .S_AXI_AWPROT  (m_awprot[4*3  +: 3]),

    .S_AXI_WVALID  (m_wvalid[4]),
    .S_AXI_WREADY  (m_wready[4]),
    .S_AXI_WDATA   (m_wdata[4*32 +: 32]),
    .S_AXI_WSTRB   (m_wstrb[4*4  +: 4]),

    .S_AXI_BVALID  (m_bvalid[4]),
    .S_AXI_BREADY  (m_bready[4]),
    .S_AXI_BRESP   (m_bresp[4*2  +: 2]),

    .S_AXI_ARVALID (m_arvalid[4]),
    .S_AXI_ARREADY (m_arready[4]),
    .S_AXI_ARADDR  (m_araddr[4*32 +: 32]),
    .S_AXI_ARPROT  (m_arprot[4*3  +: 3]),

    .S_AXI_RVALID  (m_rvalid[4]),
    .S_AXI_RREADY  (m_rready[4]),
    .S_AXI_RDATA   (m_rdata[4*32 +: 32]),
    .S_AXI_RRESP   (m_rresp[4*2  +: 2]),

    .mii_rx_clk    (mii_clk),
    .mii_rxd       (mii_txd),
    .mii_rx_dv     (mii_tx_en),
    .mii_rx_er     (mii_tx_er),
    .mii_tx_clk    (mii_clk),
    .mii_txd       (mii_txd),
    .mii_tx_en     (mii_tx_en),
    .mii_tx_er     (mii_tx_er),

    .eth_irq_o     (eth_irq_o)
  );

task automatic axi_write(
    input  logic [31:0] addr,
    input  logic [31:0] data,
    output logic [1:0]  resp
  );
    logic aw_done, w_done;
    aw_done = 1'b0;
    w_done  = 1'b0;
    @(negedge clk);
    s_awaddr  = addr;
    s_awprot  = 3'b000;
    s_awvalid = 1'b1;
    s_wdata   = data;
    s_wstrb   = 4'hF;
    s_wvalid  = 1'b1;
    while (!aw_done || !w_done) begin
      if (!aw_done && s_awready) aw_done = 1'b1;
      if (!w_done  && s_wready)  w_done  = 1'b1;
      @(posedge clk);
      @(negedge clk);
      if (aw_done) s_awvalid = 1'b0;
      if (w_done)  s_wvalid  = 1'b0;
    end
    while (!s_bvalid) @(negedge clk);
    resp = s_bresp;
    s_bready = 1'b1;
    @(posedge clk);
    @(negedge clk);
    s_bready = 1'b0;
  endtask

  task automatic axi_read(
    input  logic [31:0] addr,
    output logic [31:0] data,
    output logic [1:0]  resp
  );
    @(negedge clk);
    s_araddr  = addr;
    s_arprot  = 3'b000;
    s_arvalid = 1'b1;
    while (!s_arready) @(negedge clk);
    @(posedge clk);
    @(negedge clk);
    s_arvalid = 1'b0;
    while (!s_rvalid) @(negedge clk);
    data = s_rdata;
    resp = s_rresp;
    s_rready = 1'b1;
    @(posedge clk);
    @(negedge clk);
    s_rready = 1'b0;
  endtask

  
  initial begin
    #500000;
    $fatal(1, "FAIL: simulation timeout!");
  end

  initial begin
    logic [31:0] rdata, status, word;
    logic [1:0]  resp;
    logic [7:0]  tx_frame [FRAME_LEN];
    int          i, timeout;

    for (i = 0; i < 6; i++) tx_frame[i] = 8'hFF;
    tx_frame[6]  = 8'h02; tx_frame[7]  = 8'h00; tx_frame[8]  = 8'h00;
    tx_frame[9]  = 8'h00; tx_frame[10] = 8'h00; tx_frame[11] = 8'h01;
    tx_frame[12] = 8'h88; tx_frame[13] = 8'hB5;
    for (i = 14; i < FRAME_LEN; i++) tx_frame[i] = 8'(i - 14);

    rst_n = 1'b0;
    #200;
    rst_n = 1'b1;
    #500;

    axi_read(32'h5000_0000, rdata, resp);
    if (resp !== 2'b11) $fatal(1, "FAIL: expected DECERR (11), got %b", resp);
    $display("OK: Unmapped address returned DECERR");

    axi_read(ETH_BASE + 32'h44, rdata, resp);
    if (resp !== 2'b00 || rdata !== 32'h0001_0000)
      $fatal(1, "FAIL: REG_VERSION = 0x%08h, resp=%b", rdata, resp);
    $display("OK: REG_VERSION = 0x%08h via crossbar slot [4]", rdata);

    axi_write(ETH_BASE + 32'h00, 32'h0000_0001, resp);
    if (resp !== 2'b00) $fatal(1, "FAIL: CTRL write resp=%b", resp);
    axi_write(ETH_BASE + 32'h0C, 32'h0000_0001, resp);
    if (resp !== 2'b00) $fatal(1, "FAIL: IRQ_ENABLE write resp=%b", resp);

    for (i = 0; i < FRAME_LEN; i++) begin
      do axi_read(ETH_BASE + 32'h04, status, resp); while (!status[2]);
      word = {23'd0, (i == FRAME_LEN - 1), tx_frame[i]};
      axi_write(ETH_BASE + 32'h30, word, resp);
      if (resp !== 2'b00) $fatal(1, "FAIL: TX write byte %0d resp=%b", i, resp);
    end
    $display("OK: Sent %0d-byte frame via crossbar", FRAME_LEN);

    timeout = 0;
    while (!eth_irq_o && timeout < 5000) begin
      @(posedge clk);
      timeout++;
    end
    if (!eth_irq_o) $fatal(1, "FAIL: eth_irq_o did not assert!");
    $display("OK: eth_irq_o asserted after MII loopback!");

    for (i = 0; i < FRAME_LEN; i++) begin
      do axi_read(ETH_BASE + 32'h04, status, resp); while (!status[1]);
      axi_read(ETH_BASE + 32'h38, rdata, resp);
      if (resp !== 2'b00) $fatal(1, "FAIL: RX read byte %0d resp=%b", i, resp);
      if (rdata[9]) $fatal(1, "FAIL: RX CRC error (TUSER=1) at byte %0d", i);
      if (rdata[7:0] !== tx_frame[i])
        $fatal(1, "FAIL: byte %0d mismatch: got 0x%02h, exp 0x%02h", i, rdata[7:0], tx_frame[i]);
      if (rdata[8] !== (i == FRAME_LEN - 1))
        $fatal(1, "FAIL: TLAST mismatch at byte %0d (got %b)", i, rdata[8]);
    end

    axi_write(ETH_BASE + 32'h08, 32'h0000_0007, resp);
    repeat (5) @(posedge clk);

    $display("PASS: Crossbar + scr1_eth_axi loopback OK (%0d bytes, IRQ OK, DECERR OK)!", FRAME_LEN);
    $finish;
  end
endmodule