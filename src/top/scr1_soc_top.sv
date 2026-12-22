//------------------------------------------------------------------------------
// scr1_soc_top.sv
//
// SoC wrapper around scr1_top_axi:
//  - takes SCR1 AXI4 (imem + dmem) master ports
//  - converts each to AXI4-Lite
//  - feeds scr1_axil_crossbar (NM=2)
//  - connects UART, GPIO, USB CDC and simulation I/O AXI-Lite slaves
//
// Notes:
// 1) To actually *boot*, you still need an instruction memory source.
//    The simplest is enabling SCR1_TCM_EN so code lives in TCM.
// 2) Add WB2AXIP/wbuart dependencies (skidbuffer, addrdecode, rxuart, txuart, ufifo, ...)
//------------------------------------------------------------------------------

`timescale 1ns/1ps
`default_nettype none

`include "scr1_arch_description.svh"
`include "scr1_memif.svh"
`ifdef SCR1_IPIC_EN
`include "scr1_ipic.svh"
`endif

//------------------------------------------------------------------------------
// Simple AXI4 (subset used by SCR1) -> AXI4-Lite adapter
// Assumes single-beat transactions (AWLEN/ARLEN == 0), which is true for SCR1.
//------------------------------------------------------------------------------
module scr1_axi4_to_axilite #(
  parameter int ADDR_W = 32,
  parameter int DATA_W = 32,
  parameter int ID_W   = 4
)(
  input  logic clk,
  input  logic rst_n,

  // AXI4 from SCR1 (master side)
  input  logic [ID_W-1:0]     s_awid,
  input  logic [ADDR_W-1:0]   s_awaddr,
  input  logic [7:0]          s_awlen,
  input  logic [2:0]          s_awsize,
  input  logic [1:0]          s_awburst,
  input  logic                s_awlock,
  input  logic [3:0]          s_awcache,
  input  logic [2:0]          s_awprot,
  input  logic [3:0]          s_awregion,
  input  logic [3:0]          s_awuser,
  input  logic [3:0]          s_awqos,
  input  logic                s_awvalid,
  output logic                s_awready,

  input  logic [DATA_W-1:0]   s_wdata,
  input  logic [DATA_W/8-1:0] s_wstrb,
  input  logic                s_wlast,
  input  logic [3:0]          s_wuser,
  input  logic                s_wvalid,
  output logic                s_wready,

  output logic [ID_W-1:0]     s_bid,
  output logic [1:0]          s_bresp,
  output logic                s_bvalid,
  output logic [3:0]          s_buser,
  input  logic                s_bready,

  input  logic [ID_W-1:0]     s_arid,
  input  logic [ADDR_W-1:0]   s_araddr,
  input  logic [7:0]          s_arlen,
  input  logic [2:0]          s_arsize,
  input  logic [1:0]          s_arburst,
  input  logic                s_arlock,
  input  logic [3:0]          s_arcache,
  input  logic [2:0]          s_arprot,
  input  logic [3:0]          s_arregion,
  input  logic [3:0]          s_aruser,
  input  logic [3:0]          s_arqos,
  input  logic                s_arvalid,
  output logic                s_arready,

  output logic [ID_W-1:0]     s_rid,
  output logic [DATA_W-1:0]   s_rdata,
  output logic [1:0]          s_rresp,
  output logic                s_rlast,
  output logic [3:0]          s_ruser,
  output logic                s_rvalid,
  input  logic                s_rready,

  // AXI4-Lite to xbar (master side)
  output logic                m_awvalid,
  input  logic                m_awready,
  output logic [ADDR_W-1:0]   m_awaddr,
  output logic [2:0]          m_awprot,

  output logic                m_wvalid,
  input  logic                m_wready,
  output logic [DATA_W-1:0]   m_wdata,
  output logic [DATA_W/8-1:0] m_wstrb,

  input  logic                m_bvalid,
  output logic                m_bready,
  input  logic [1:0]          m_bresp,

  output logic                m_arvalid,
  input  logic                m_arready,
  output logic [ADDR_W-1:0]   m_araddr,
  output logic [2:0]          m_arprot,

  input  logic                m_rvalid,
  output logic                m_rready,
  input  logic [DATA_W-1:0]   m_rdata,
  input  logic [1:0]          m_rresp
);

`ifndef SYNTHESIS
  // Helpful sanity checks in simulation
  always_ff @(posedge clk) begin
    if (rst_n) begin
      if (s_awvalid && s_awready) begin
        if (s_awlen != 8'd0) $error("SCR1 AXI->AXIL: AWLEN != 0 (burst not supported)");
      end
      if (s_arvalid && s_arready) begin
        if (s_arlen != 8'd0) $error("SCR1 AXI->AXIL: ARLEN != 0 (burst not supported)");
      end
      if (s_wvalid && s_wready) begin
        if (!s_wlast) $error("SCR1 AXI->AXIL: WLAST != 1 (only single beat supported)");
      end
    end
  end
`endif

  // Write address
  assign m_awvalid = s_awvalid;
  assign m_awaddr  = s_awaddr;
  assign m_awprot  = s_awprot;
  assign s_awready = m_awready;

  // Write data
  assign m_wvalid = s_wvalid;
  assign m_wdata  = s_wdata;
  assign m_wstrb  = s_wstrb;
  assign s_wready = m_wready;

  // Write response
  assign s_bvalid = m_bvalid;
  assign s_bresp  = m_bresp;
  assign m_bready = s_bready;

  assign s_bid    = '0;
  assign s_buser  = '0;

  // Read address
  assign m_arvalid = s_arvalid;
  assign m_araddr  = s_araddr;
  assign m_arprot  = s_arprot;
  assign s_arready = m_arready;

  // Read data
  assign s_rvalid = m_rvalid;
  assign s_rdata  = m_rdata;
  assign s_rresp  = m_rresp;
  assign m_rready = s_rready;

  assign s_rid    = '0;
  assign s_rlast  = 1'b1;
  assign s_ruser  = '0;

endmodule

//------------------------------------------------------------------------------
// AXI-Lite "simulation IO" slave
//   0xF0000000 : print char (write lowest byte)
//   0xF0000100 : irq lines (write/read, [15:0])
//   0xF0000200 : soft irq  (write/read, bit0)
//------------------------------------------------------------------------------
module scr1_axil_simio #(
  parameter logic [31:0] BASE_ADDR = 32'hF000_0000
)(
  input  logic        S_AXI_ACLK,
  input  logic        S_AXI_ARESETN,

  input  logic        S_AXI_AWVALID,
  output logic        S_AXI_AWREADY,
  input  logic [31:0] S_AXI_AWADDR,
  input  logic [2:0]  S_AXI_AWPROT,

  input  logic        S_AXI_WVALID,
  output logic        S_AXI_WREADY,
  input  logic [31:0] S_AXI_WDATA,
  input  logic [3:0]  S_AXI_WSTRB,

  output logic        S_AXI_BVALID,
  input  logic        S_AXI_BREADY,
  output logic [1:0]  S_AXI_BRESP,

  input  logic        S_AXI_ARVALID,
  output logic        S_AXI_ARREADY,
  input  logic [31:0] S_AXI_ARADDR,
  input  logic [2:0]  S_AXI_ARPROT,

  output logic        S_AXI_RVALID,
  input  logic        S_AXI_RREADY,
  output logic [31:0] S_AXI_RDATA,
  output logic [1:0]  S_AXI_RRESP,

  output logic [15:0] sim_irq_lines,
  output logic        sim_soft_irq
);

  logic        aw_seen, w_seen;
  logic [31:0] awaddr_q;
  logic [31:0] wdata_q;

  assign S_AXI_AWREADY = S_AXI_ARESETN && !aw_seen && !S_AXI_BVALID;
  assign S_AXI_WREADY  = S_AXI_ARESETN && !w_seen  && !S_AXI_BVALID;
  assign S_AXI_ARREADY = S_AXI_ARESETN && !S_AXI_RVALID;

  always_ff @(posedge S_AXI_ACLK) begin
    if (!S_AXI_ARESETN) begin
      aw_seen      <= 1'b0;
      w_seen       <= 1'b0;
      awaddr_q     <= '0;
      wdata_q      <= '0;

      S_AXI_BVALID <= 1'b0;
      S_AXI_BRESP  <= 2'b00;

      S_AXI_RVALID <= 1'b0;
      S_AXI_RRESP  <= 2'b00;
      S_AXI_RDATA  <= '0;

      sim_irq_lines<= 16'b0;
      sim_soft_irq <= 1'b0;
    end else begin
      // capture write address/data
      if (S_AXI_AWVALID && S_AXI_AWREADY) begin
        aw_seen  <= 1'b1;
        awaddr_q <= S_AXI_AWADDR;
      end
      if (S_AXI_WVALID && S_AXI_WREADY) begin
        w_seen  <= 1'b1;
        wdata_q <= S_AXI_WDATA;
      end

      // complete write when both seen
      if (!S_AXI_BVALID && aw_seen && w_seen) begin
        unique case (awaddr_q - BASE_ADDR)
          32'h0000_0000: begin
`ifndef SYNTHESIS
            $write("%c", wdata_q[7:0]);
`endif
          end
          32'h0000_0100: sim_irq_lines <= wdata_q[15:0];
          32'h0000_0200: sim_soft_irq  <= wdata_q[0];
          default: begin end
        endcase

        S_AXI_BVALID <= 1'b1;
        S_AXI_BRESP  <= 2'b00; // OKAY
        aw_seen      <= 1'b0;
        w_seen       <= 1'b0;
      end

      if (S_AXI_BVALID && S_AXI_BREADY) begin
        S_AXI_BVALID <= 1'b0;
      end

      // read channel
      if (S_AXI_ARVALID && S_AXI_ARREADY) begin
        unique case (S_AXI_ARADDR - BASE_ADDR)
          32'h0000_0100: S_AXI_RDATA <= {16'b0, sim_irq_lines};
          32'h0000_0200: S_AXI_RDATA <= {31'b0, sim_soft_irq};
          default:       S_AXI_RDATA <= 32'b0;
        endcase
        S_AXI_RRESP  <= 2'b00;
        S_AXI_RVALID <= 1'b1;
      end

      if (S_AXI_RVALID && S_AXI_RREADY) begin
        S_AXI_RVALID <= 1'b0;
      end
    end
  end

endmodule

//------------------------------------------------------------------------------
// SCR1 SoC top
//------------------------------------------------------------------------------
module scr1_soc_top #(
  // UART: default is for ~100MHz in Dan's core (adjust to your clock/baud)
  parameter logic [30:0] UART_INITIAL_SETUP = 31'd25,

  // GPIO width
  parameter int unsigned GPIO_NOUT = 30,
  parameter int unsigned GPIO_NIN  = 5,

  // Address map (AXI-Lite slaves behind the xbar)
  parameter logic [31:0] UART_BASE = 32'h4000_0000,
  parameter logic [31:0] UART_MASK = 32'hFFFF_FFF0, // 16 bytes
  parameter logic [31:0] GPIO_BASE = 32'h4000_0020,
  parameter logic [31:0] GPIO_MASK = 32'hFFFF_FFE0, // 32 bytes
  parameter logic [31:0] USB_BASE  = 32'h4000_2000,
  parameter logic [31:0] USB_MASK  = 32'hFFFF_FF00,  // 256 bytes
  parameter logic [31:0] ETH_BASE  = 32'h4000_3000,
  parameter logic [31:0] ETH_MASK  = 32'hFFFF_FF00  // 256 bytes
)(
  // Control (same as scr1_top_axi)
  input   logic                                   pwrup_rst_n,
  input   logic                                   rst_n,
  input   logic                                   cpu_rst_n,
  input   logic                                   test_mode,
  input   logic                                   test_rst_n,
  input   logic                                   clk,
  input   logic                                   rtc_clk,

`ifdef SCR1_DBG_EN
  output  logic                                   sys_rst_n_o,
  output  logic                                   sys_rdc_qlfy_o,
`endif

  // Fuses
  input   logic [`SCR1_XLEN-1:0]                  fuse_mhartid,
`ifdef SCR1_DBG_EN
  input   logic [31:0]                            fuse_idcode,
`endif

  // IRQ in + (optional) exported internal IRQs
`ifdef SCR1_IPIC_EN
  input   logic [SCR1_IRQ_LINES_NUM-1:0]          irq_lines,
`else
  input   logic                                   ext_irq,
`endif
  input   logic                                   soft_irq,

  output  logic                                   uart_irq_o,
  output  logic                                   gpio_irq_o,
  output  logic                                   usb_irq_o,
  output  logic                                   eth_irq_o,

`ifdef SCR1_DBG_EN
  // JTAG
  input   logic                                   trst_n,
  input   logic                                   tck,
  input   logic                                   tms,
  input   logic                                   tdi,
  output  logic                                   tdo,
  output  logic                                   tdo_en,
`endif

  // UART pins
  input   logic                                   uart_rx,
  output  logic                                   uart_tx,
  input   logic                                   uart_cts_n,
  output  logic                                   uart_rts_n,

  // GPIO pins
  input   logic [GPIO_NIN-1:0]                    gpio_i,
  output  logic [GPIO_NOUT-1:0]                   gpio_o,

  // Byte-level USB packet interface used by a PHY or simulation host model
  input   logic                                   usb_bus_reset_i,
  input   logic                                   usb_rx_active_i,
  input   logic                                   usb_rx_valid_i,
  input   logic [7:0]                             usb_rx_data_i,
  output  logic                                   usb_tx_valid_o,
  output  logic [7:0]                             usb_tx_data_o,
  input   logic                                   usb_tx_ready_i,
  
  // Ethernet pins (100 Mbps)
  input   logic                                   mii_rx_clk,
  input   logic [3:0]                             mii_rxd,
  input   logic                                   mii_rx_dv,
  input   logic                                   mii_rx_er,
  input   logic                                   mii_tx_clk,
  output  logic [3:0]                             mii_txd,
  output  logic                                   mii_tx_en,
  output  logic                                   mii_tx_er
);

  //--------------------------------------------------------------------------
  // Local reset for AXI-Lite fabric (xbar + peripherals)
  //--------------------------------------------------------------------------
  logic axil_resetn;
  assign axil_resetn = pwrup_rst_n & rst_n;

  //--------------------------------------------------------------------------
  // Wires: SCR1 <-> AXI adapters
  //--------------------------------------------------------------------------
  // IMEM AXI4 (from scr1_top_axi ports)
  logic [3:0]   cpu_imem_awid;
  logic [31:0]  cpu_imem_awaddr;
  logic [7:0]   cpu_imem_awlen;
  logic [2:0]   cpu_imem_awsize;
  logic [1:0]   cpu_imem_awburst;
  logic         cpu_imem_awlock;
  logic [3:0]   cpu_imem_awcache;
  logic [2:0]   cpu_imem_awprot;
  logic [3:0]   cpu_imem_awregion;
  logic [3:0]   cpu_imem_awuser;
  logic [3:0]   cpu_imem_awqos;
  logic         cpu_imem_awvalid;
  logic         cpu_imem_awready;

  logic [31:0]  cpu_imem_wdata;
  logic [3:0]   cpu_imem_wstrb;
  logic         cpu_imem_wlast;
  logic [3:0]   cpu_imem_wuser;
  logic         cpu_imem_wvalid;
  logic         cpu_imem_wready;

  logic [3:0]   cpu_imem_bid;
  logic [1:0]   cpu_imem_bresp;
  logic         cpu_imem_bvalid;
  logic [3:0]   cpu_imem_buser;
  logic         cpu_imem_bready;

  logic [3:0]   cpu_imem_arid;
  logic [31:0]  cpu_imem_araddr;
  logic [7:0]   cpu_imem_arlen;
  logic [2:0]   cpu_imem_arsize;
  logic [1:0]   cpu_imem_arburst;
  logic         cpu_imem_arlock;
  logic [3:0]   cpu_imem_arcache;
  logic [2:0]   cpu_imem_arprot;
  logic [3:0]   cpu_imem_arregion;
  logic [3:0]   cpu_imem_aruser;
  logic [3:0]   cpu_imem_arqos;
  logic         cpu_imem_arvalid;
  logic         cpu_imem_arready;

  logic [3:0]   cpu_imem_rid;
  logic [31:0]  cpu_imem_rdata;
  logic [1:0]   cpu_imem_rresp;
  logic         cpu_imem_rlast;
  logic [3:0]   cpu_imem_ruser;
  logic         cpu_imem_rvalid;
  logic         cpu_imem_rready;

  // DMEM AXI4
  logic [3:0]   cpu_dmem_awid;
  logic [31:0]  cpu_dmem_awaddr;
  logic [7:0]   cpu_dmem_awlen;
  logic [2:0]   cpu_dmem_awsize;
  logic [1:0]   cpu_dmem_awburst;
  logic         cpu_dmem_awlock;
  logic [3:0]   cpu_dmem_awcache;
  logic [2:0]   cpu_dmem_awprot;
  logic [3:0]   cpu_dmem_awregion;
  logic [3:0]   cpu_dmem_awuser;
  logic [3:0]   cpu_dmem_awqos;
  logic         cpu_dmem_awvalid;
  logic         cpu_dmem_awready;

  logic [31:0]  cpu_dmem_wdata;
  logic [3:0]   cpu_dmem_wstrb;
  logic         cpu_dmem_wlast;
  logic [3:0]   cpu_dmem_wuser;
  logic         cpu_dmem_wvalid;
  logic         cpu_dmem_wready;

  logic [3:0]   cpu_dmem_bid;
  logic [1:0]   cpu_dmem_bresp;
  logic         cpu_dmem_bvalid;
  logic [3:0]   cpu_dmem_buser;
  logic         cpu_dmem_bready;

  logic [3:0]   cpu_dmem_arid;
  logic [31:0]  cpu_dmem_araddr;
  logic [7:0]   cpu_dmem_arlen;
  logic [2:0]   cpu_dmem_arsize;
  logic [1:0]   cpu_dmem_arburst;
  logic         cpu_dmem_arlock;
  logic [3:0]   cpu_dmem_arcache;
  logic [2:0]   cpu_dmem_arprot;
  logic [3:0]   cpu_dmem_arregion;
  logic [3:0]   cpu_dmem_aruser;
  logic [3:0]   cpu_dmem_arqos;
  logic         cpu_dmem_arvalid;
  logic         cpu_dmem_arready;

  logic [3:0]   cpu_dmem_rid;
  logic [31:0]  cpu_dmem_rdata;
  logic [1:0]   cpu_dmem_rresp;
  logic         cpu_dmem_rlast;
  logic [3:0]   cpu_dmem_ruser;
  logic         cpu_dmem_rvalid;
  logic         cpu_dmem_rready;

  //--------------------------------------------------------------------------
  // Instantiate SCR1 top (unchanged)
  //--------------------------------------------------------------------------
`ifdef SCR1_IPIC_EN
  logic [SCR1_IRQ_LINES_NUM-1:0] irq_lines_cpu;
`else
  logic ext_irq_cpu;
`endif
  
  logic        soft_irq_cpu;
  scr1_top_axi u_cpu (
    // Control
    .pwrup_rst_n(pwrup_rst_n),
    .rst_n      (rst_n),
    .cpu_rst_n  (cpu_rst_n),
    .test_mode  (test_mode),
    .test_rst_n (test_rst_n),
    .clk        (clk),
    .rtc_clk    (rtc_clk),

`ifdef SCR1_DBG_EN
    .sys_rst_n_o   (sys_rst_n_o),
    .sys_rdc_qlfy_o(sys_rdc_qlfy_o),
`endif

    // Fuses
    .fuse_mhartid(fuse_mhartid),
`ifdef SCR1_DBG_EN
    .fuse_idcode (fuse_idcode),
`endif

    // IRQ
`ifdef SCR1_IPIC_EN
    .irq_lines(irq_lines_cpu),
`else
    .ext_irq  (ext_irq_cpu),
`endif
    .soft_irq (soft_irq_cpu),

`ifdef SCR1_DBG_EN
    // JTAG
    .trst_n(trst_n),
    .tck   (tck),
    .tms   (tms),
    .tdi   (tdi),
    .tdo   (tdo),
    .tdo_en(tdo_en),
`endif

    // IMEM AXI
    .io_axi_imem_awid    (cpu_imem_awid),
    .io_axi_imem_awaddr  (cpu_imem_awaddr),
    .io_axi_imem_awlen   (cpu_imem_awlen),
    .io_axi_imem_awsize  (cpu_imem_awsize),
    .io_axi_imem_awburst (cpu_imem_awburst),
    .io_axi_imem_awlock  (cpu_imem_awlock),
    .io_axi_imem_awcache (cpu_imem_awcache),
    .io_axi_imem_awprot  (cpu_imem_awprot),
    .io_axi_imem_awregion(cpu_imem_awregion),
    .io_axi_imem_awuser  (cpu_imem_awuser),
    .io_axi_imem_awqos   (cpu_imem_awqos),
    .io_axi_imem_awvalid (cpu_imem_awvalid),
    .io_axi_imem_awready (cpu_imem_awready),
    .io_axi_imem_wdata   (cpu_imem_wdata),
    .io_axi_imem_wstrb   (cpu_imem_wstrb),
    .io_axi_imem_wlast   (cpu_imem_wlast),
    .io_axi_imem_wuser   (cpu_imem_wuser),
    .io_axi_imem_wvalid  (cpu_imem_wvalid),
    .io_axi_imem_wready  (cpu_imem_wready),
    .io_axi_imem_bid     (cpu_imem_bid),
    .io_axi_imem_bresp   (cpu_imem_bresp),
    .io_axi_imem_bvalid  (cpu_imem_bvalid),
    .io_axi_imem_buser   (cpu_imem_buser),
    .io_axi_imem_bready  (cpu_imem_bready),
    .io_axi_imem_arid    (cpu_imem_arid),
    .io_axi_imem_araddr  (cpu_imem_araddr),
    .io_axi_imem_arlen   (cpu_imem_arlen),
    .io_axi_imem_arsize  (cpu_imem_arsize),
    .io_axi_imem_arburst (cpu_imem_arburst),
    .io_axi_imem_arlock  (cpu_imem_arlock),
    .io_axi_imem_arcache (cpu_imem_arcache),
    .io_axi_imem_arprot  (cpu_imem_arprot),
    .io_axi_imem_arregion(cpu_imem_arregion),
    .io_axi_imem_aruser  (cpu_imem_aruser),
    .io_axi_imem_arqos   (cpu_imem_arqos),
    .io_axi_imem_arvalid (cpu_imem_arvalid),
    .io_axi_imem_arready (cpu_imem_arready),
    .io_axi_imem_rid     (cpu_imem_rid),
    .io_axi_imem_rdata   (cpu_imem_rdata),
    .io_axi_imem_rresp   (cpu_imem_rresp),
    .io_axi_imem_rlast   (cpu_imem_rlast),
    .io_axi_imem_ruser   (cpu_imem_ruser),
    .io_axi_imem_rvalid  (cpu_imem_rvalid),
    .io_axi_imem_rready  (cpu_imem_rready),

    // DMEM AXI
    .io_axi_dmem_awid    (cpu_dmem_awid),
    .io_axi_dmem_awaddr  (cpu_dmem_awaddr),
    .io_axi_dmem_awlen   (cpu_dmem_awlen),
    .io_axi_dmem_awsize  (cpu_dmem_awsize),
    .io_axi_dmem_awburst (cpu_dmem_awburst),
    .io_axi_dmem_awlock  (cpu_dmem_awlock),
    .io_axi_dmem_awcache (cpu_dmem_awcache),
    .io_axi_dmem_awprot  (cpu_dmem_awprot),
    .io_axi_dmem_awregion(cpu_dmem_awregion),
    .io_axi_dmem_awuser  (cpu_dmem_awuser),
    .io_axi_dmem_awqos   (cpu_dmem_awqos),
    .io_axi_dmem_awvalid (cpu_dmem_awvalid),
    .io_axi_dmem_awready (cpu_dmem_awready),
    .io_axi_dmem_wdata   (cpu_dmem_wdata),
    .io_axi_dmem_wstrb   (cpu_dmem_wstrb),
    .io_axi_dmem_wlast   (cpu_dmem_wlast),
    .io_axi_dmem_wuser   (cpu_dmem_wuser),
    .io_axi_dmem_wvalid  (cpu_dmem_wvalid),
    .io_axi_dmem_wready  (cpu_dmem_wready),
    .io_axi_dmem_bid     (cpu_dmem_bid),
    .io_axi_dmem_bresp   (cpu_dmem_bresp),
    .io_axi_dmem_bvalid  (cpu_dmem_bvalid),
    .io_axi_dmem_buser   (cpu_dmem_buser),
    .io_axi_dmem_bready  (cpu_dmem_bready),
    .io_axi_dmem_arid    (cpu_dmem_arid),
    .io_axi_dmem_araddr  (cpu_dmem_araddr),
    .io_axi_dmem_arlen   (cpu_dmem_arlen),
    .io_axi_dmem_arsize  (cpu_dmem_arsize),
    .io_axi_dmem_arburst (cpu_dmem_arburst),
    .io_axi_dmem_arlock  (cpu_dmem_arlock),
    .io_axi_dmem_arcache (cpu_dmem_arcache),
    .io_axi_dmem_arprot  (cpu_dmem_arprot),
    .io_axi_dmem_arregion(cpu_dmem_arregion),
    .io_axi_dmem_aruser  (cpu_dmem_aruser),
    .io_axi_dmem_arqos   (cpu_dmem_arqos),
    .io_axi_dmem_arvalid (cpu_dmem_arvalid),
    .io_axi_dmem_arready (cpu_dmem_arready),
    .io_axi_dmem_rid     (cpu_dmem_rid),
    .io_axi_dmem_rdata   (cpu_dmem_rdata),
    .io_axi_dmem_rresp   (cpu_dmem_rresp),
    .io_axi_dmem_rlast   (cpu_dmem_rlast),
    .io_axi_dmem_ruser   (cpu_dmem_ruser),
    .io_axi_dmem_rvalid  (cpu_dmem_rvalid),
    .io_axi_dmem_rready  (cpu_dmem_rready)
  );

  //--------------------------------------------------------------------------
  // Peripherals interrupts
  //--------------------------------------------------------------------------
  logic uart_rx_int, uart_tx_int, uart_rxfifo_int, uart_txfifo_int;
  logic uart_irq, gpio_irq, usb_irq, eth_irq;

  // Simulation IO IRQ sources (for sc_printf / sim control)
  logic [15:0] sim_irq_lines;
  logic        sim_soft_irq;

  assign soft_irq_cpu = soft_irq | sim_soft_irq;

  assign uart_irq   = uart_rx_int | uart_tx_int | uart_rxfifo_int | uart_txfifo_int;
  assign uart_irq_o = uart_irq;

  assign gpio_irq_o = gpio_irq;
  assign usb_irq_o  = usb_irq;
  assign eth_irq_o  = eth_irq;

  // Feed SCR1 interrupt input(s)
`ifdef SCR1_IPIC_EN
  // OR internal IRQs + sim IRQs into the first lines and pass the rest through.
  // Single driver to avoid MULTIDRIVEN.
  always_comb begin
    irq_lines_cpu = irq_lines;

    // OR sim_irq_lines[15:0] into available IRQ lines safely
    for (int i = 0; i < SCR1_IRQ_LINES_NUM; i++) begin
      if (i < 16) irq_lines_cpu[i] = irq_lines_cpu[i] | sim_irq_lines[i];
    end

    if (SCR1_IRQ_LINES_NUM >= 1) irq_lines_cpu[0] = irq_lines[0] | sim_irq_lines[0] | uart_irq;
    if (SCR1_IRQ_LINES_NUM >= 2) irq_lines_cpu[1] = irq_lines[1] | sim_irq_lines[1] | gpio_irq;
    if (SCR1_IRQ_LINES_NUM >= 3) irq_lines_cpu[2] = irq_lines[2] | sim_irq_lines[2] | usb_irq;
    if (SCR1_IRQ_LINES_NUM >= 4) irq_lines_cpu[3] = irq_lines[3] | sim_irq_lines[3] | eth_irq;
  end
`else
  // Single external IRQ pin + internal IRQs + sim IRQ (bit0)
  assign ext_irq_cpu = ext_irq | sim_irq_lines[0] | uart_irq | gpio_irq | usb_irq | eth_irq;
`endif

  //--------------------------------------------------------------------------
  // AXI4->AXI-Lite adapters (IMEM + DMEM)
  //--------------------------------------------------------------------------
  // AXI-Lite from IMEM adapter
  logic        im_awvalid, im_awready;
  logic [31:0] im_awaddr;
  logic [2:0]  im_awprot;
  logic        im_wvalid,  im_wready;
  logic [31:0] im_wdata;
  logic [3:0]  im_wstrb;
  logic        im_bvalid,  im_bready;
  logic [1:0]  im_bresp;
  logic        im_arvalid, im_arready;
  logic [31:0] im_araddr;
  logic [2:0]  im_arprot;
  logic        im_rvalid,  im_rready;
  logic [31:0] im_rdata;
  logic [1:0]  im_rresp;

  // AXI-Lite from DMEM adapter
  logic        dm_awvalid, dm_awready;
  logic [31:0] dm_awaddr;
  logic [2:0]  dm_awprot;
  logic        dm_wvalid,  dm_wready;
  logic [31:0] dm_wdata;
  logic [3:0]  dm_wstrb;
  logic        dm_bvalid,  dm_bready;
  logic [1:0]  dm_bresp;
  logic        dm_arvalid, dm_arready;
  logic [31:0] dm_araddr;
  logic [2:0]  dm_arprot;
  logic        dm_rvalid,  dm_rready;
  logic [31:0] dm_rdata;
  logic [1:0]  dm_rresp;

  scr1_axi4_to_axilite #(.ADDR_W(32), .DATA_W(32), .ID_W(4)) u_imem_a2l (
    .clk(clk), .rst_n(axil_resetn),

    .s_awid(cpu_imem_awid), .s_awaddr(cpu_imem_awaddr), .s_awlen(cpu_imem_awlen),
    .s_awsize(cpu_imem_awsize), .s_awburst(cpu_imem_awburst), .s_awlock(cpu_imem_awlock),
    .s_awcache(cpu_imem_awcache), .s_awprot(cpu_imem_awprot), .s_awregion(cpu_imem_awregion),
    .s_awuser(cpu_imem_awuser), .s_awqos(cpu_imem_awqos),
    .s_awvalid(cpu_imem_awvalid), .s_awready(cpu_imem_awready),

    .s_wdata(cpu_imem_wdata), .s_wstrb(cpu_imem_wstrb), .s_wlast(cpu_imem_wlast),
    .s_wuser(cpu_imem_wuser), .s_wvalid(cpu_imem_wvalid), .s_wready(cpu_imem_wready),

    .s_bid(cpu_imem_bid), .s_bresp(cpu_imem_bresp), .s_bvalid(cpu_imem_bvalid),
    .s_buser(cpu_imem_buser), .s_bready(cpu_imem_bready),

    .s_arid(cpu_imem_arid), .s_araddr(cpu_imem_araddr), .s_arlen(cpu_imem_arlen),
    .s_arsize(cpu_imem_arsize), .s_arburst(cpu_imem_arburst), .s_arlock(cpu_imem_arlock),
    .s_arcache(cpu_imem_arcache), .s_arprot(cpu_imem_arprot), .s_arregion(cpu_imem_arregion),
    .s_aruser(cpu_imem_aruser), .s_arqos(cpu_imem_arqos),
    .s_arvalid(cpu_imem_arvalid), .s_arready(cpu_imem_arready),

    .s_rid(cpu_imem_rid), .s_rdata(cpu_imem_rdata), .s_rresp(cpu_imem_rresp),
    .s_rlast(cpu_imem_rlast), .s_ruser(cpu_imem_ruser),
    .s_rvalid(cpu_imem_rvalid), .s_rready(cpu_imem_rready),

    .m_awvalid(im_awvalid), .m_awready(im_awready), .m_awaddr(im_awaddr), .m_awprot(im_awprot),
    .m_wvalid(im_wvalid),   .m_wready(im_wready),   .m_wdata(im_wdata),   .m_wstrb(im_wstrb),
    .m_bvalid(im_bvalid),   .m_bready(im_bready),   .m_bresp(im_bresp),
    .m_arvalid(im_arvalid), .m_arready(im_arready), .m_araddr(im_araddr), .m_arprot(im_arprot),
    .m_rvalid(im_rvalid),   .m_rready(im_rready),   .m_rdata(im_rdata),   .m_rresp(im_rresp)
  );

  scr1_axi4_to_axilite #(.ADDR_W(32), .DATA_W(32), .ID_W(4)) u_dmem_a2l (
    .clk(clk), .rst_n(axil_resetn),

    .s_awid(cpu_dmem_awid), .s_awaddr(cpu_dmem_awaddr), .s_awlen(cpu_dmem_awlen),
    .s_awsize(cpu_dmem_awsize), .s_awburst(cpu_dmem_awburst), .s_awlock(cpu_dmem_awlock),
    .s_awcache(cpu_dmem_awcache), .s_awprot(cpu_dmem_awprot), .s_awregion(cpu_dmem_awregion),
    .s_awuser(cpu_dmem_awuser), .s_awqos(cpu_dmem_awqos),
    .s_awvalid(cpu_dmem_awvalid), .s_awready(cpu_dmem_awready),

    .s_wdata(cpu_dmem_wdata), .s_wstrb(cpu_dmem_wstrb), .s_wlast(cpu_dmem_wlast),
    .s_wuser(cpu_dmem_wuser), .s_wvalid(cpu_dmem_wvalid), .s_wready(cpu_dmem_wready),

    .s_bid(cpu_dmem_bid), .s_bresp(cpu_dmem_bresp), .s_bvalid(cpu_dmem_bvalid),
    .s_buser(cpu_dmem_buser), .s_bready(cpu_dmem_bready),

    .s_arid(cpu_dmem_arid), .s_araddr(cpu_dmem_araddr), .s_arlen(cpu_dmem_arlen),
    .s_arsize(cpu_dmem_arsize), .s_arburst(cpu_dmem_arburst), .s_arlock(cpu_dmem_arlock),
    .s_arcache(cpu_dmem_arcache), .s_arprot(cpu_dmem_arprot), .s_arregion(cpu_dmem_arregion),
    .s_aruser(cpu_dmem_aruser), .s_arqos(cpu_dmem_arqos),
    .s_arvalid(cpu_dmem_arvalid), .s_arready(cpu_dmem_arready),

    .s_rid(cpu_dmem_rid), .s_rdata(cpu_dmem_rdata), .s_rresp(cpu_dmem_rresp),
    .s_rlast(cpu_dmem_rlast), .s_ruser(cpu_dmem_ruser),
    .s_rvalid(cpu_dmem_rvalid), .s_rready(cpu_dmem_rready),

    .m_awvalid(dm_awvalid), .m_awready(dm_awready), .m_awaddr(dm_awaddr), .m_awprot(dm_awprot),
    .m_wvalid(dm_wvalid),   .m_wready(dm_wready),   .m_wdata(dm_wdata),   .m_wstrb(dm_wstrb),
    .m_bvalid(dm_bvalid),   .m_bready(dm_bready),   .m_bresp(dm_bresp),
    .m_arvalid(dm_arvalid), .m_arready(dm_arready), .m_araddr(dm_araddr), .m_arprot(dm_arprot),
    .m_rvalid(dm_rvalid),   .m_rready(dm_rready),   .m_rdata(dm_rdata),   .m_rresp(dm_rresp)
  );

  //--------------------------------------------------------------------------
  // AXI-Lite crossbar: 2 masters -> 5 slaves
  //--------------------------------------------------------------------------
  localparam int NM = 2;
  localparam int NS = 5;

  logic [NM-1:0]    S_AWVALID, S_AWREADY, S_WVALID, S_WREADY, S_BVALID, S_BREADY;
  logic [NM-1:0]    S_ARVALID, S_ARREADY, S_RVALID, S_RREADY;
  logic [NM*32-1:0] S_AWADDR,  S_WDATA,   S_ARADDR, S_RDATA;
  logic [NM*4-1:0]  S_WSTRB;
  logic [NM*3-1:0]  S_AWPROT,  S_ARPROT;
  logic [NM*2-1:0]  S_BRESP,   S_RRESP;

  // Master 0 = IMEM, Master 1 = DMEM
  assign S_AWVALID[0]          = im_awvalid;
  assign im_awready            = S_AWREADY[0];
  assign S_AWADDR [0*32 +: 32] = im_awaddr;
  assign S_AWPROT [0*3  +: 3 ] = im_awprot;

  assign S_WVALID [0]          = im_wvalid;
  assign im_wready             = S_WREADY[0];
  assign S_WDATA  [0*32 +: 32] = im_wdata;
  assign S_WSTRB  [0*4  +: 4 ] = im_wstrb;

  assign im_bvalid             = S_BVALID[0];
  assign S_BREADY[0]           = im_bready;
  assign im_bresp              = S_BRESP[0*2 +: 2];

  assign S_ARVALID[0]          = im_arvalid;
  assign im_arready            = S_ARREADY[0];
  assign S_ARADDR [0*32 +: 32] = im_araddr;
  assign S_ARPROT [0*3  +: 3 ] = im_arprot;

  assign im_rvalid             = S_RVALID[0];
  assign S_RREADY[0]           = im_rready;
  assign im_rdata              = S_RDATA[0*32 +: 32];
  assign im_rresp              = S_RRESP[0*2 +: 2];

  assign S_AWVALID[1]          = dm_awvalid;
  assign dm_awready            = S_AWREADY[1];
  assign S_AWADDR [1*32 +: 32] = dm_awaddr;
  assign S_AWPROT [1*3  +: 3 ] = dm_awprot;

  assign S_WVALID [1]          = dm_wvalid;
  assign dm_wready             = S_WREADY[1];
  assign S_WDATA  [1*32 +: 32] = dm_wdata;
  assign S_WSTRB  [1*4  +: 4 ] = dm_wstrb;

  assign dm_bvalid             = S_BVALID[1];
  assign S_BREADY[1]           = dm_bready;
  assign dm_bresp              = S_BRESP[1*2 +: 2];

  assign S_ARVALID[1]          = dm_arvalid;
  assign dm_arready            = S_ARREADY[1];
  assign S_ARADDR [1*32 +: 32] = dm_araddr;
  assign S_ARPROT [1*3  +: 3 ] = dm_arprot;

  assign dm_rvalid             = S_RVALID[1];
  assign S_RREADY[1]           = dm_rready;
  assign dm_rdata              = S_RDATA[1*32 +: 32];
  assign dm_rresp              = S_RRESP[1*2 +: 2];

  // Xbar -> slaves vectors
  logic [NS*32-1:0] M_AWADDR, M_WDATA, M_ARADDR, M_RDATA;
  logic [NS*4-1:0]  M_WSTRB;
  logic [NS*3-1:0]  M_AWPROT, M_ARPROT;
  logic [NS-1:0]    M_AWVALID, M_AWREADY, M_WVALID, M_WREADY, M_BVALID, M_BREADY;
  logic [NS-1:0]    M_ARVALID, M_ARREADY, M_RVALID, M_RREADY;
  logic [NS*2-1:0]  M_BRESP, M_RRESP;

  localparam logic [31:0] SIM_BASE = 32'hF000_0000;
  localparam logic [31:0] SIM_MASK = 32'hFFFF_F000;

  localparam logic [NS*32-1:0] SLAVE_ADDR = { ETH_BASE, SIM_BASE, USB_BASE, GPIO_BASE, UART_BASE };
  localparam logic [NS*32-1:0] SLAVE_MASK = { ETH_MASK, SIM_MASK, USB_MASK, GPIO_MASK, UART_MASK };

  scr1_axil_crossbar #(
    .C_AXI_DATA_WIDTH(32),
    .C_AXI_ADDR_WIDTH(32),
    .NM(NM),
    .NS(NS),
    .SLAVE_ADDR(SLAVE_ADDR),
    .SLAVE_MASK(SLAVE_MASK)
  ) u_xbar (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),

    .S_AXI_AWVALID(S_AWVALID),
    .S_AXI_AWREADY(S_AWREADY),
    .S_AXI_AWADDR (S_AWADDR),
    .S_AXI_AWPROT (S_AWPROT),

    .S_AXI_WVALID (S_WVALID),
    .S_AXI_WREADY (S_WREADY),
    .S_AXI_WDATA  (S_WDATA),
    .S_AXI_WSTRB  (S_WSTRB),

    .S_AXI_BVALID (S_BVALID),
    .S_AXI_BREADY (S_BREADY),
    .S_AXI_BRESP  (S_BRESP),

    .S_AXI_ARVALID(S_ARVALID),
    .S_AXI_ARREADY(S_ARREADY),
    .S_AXI_ARADDR (S_ARADDR),
    .S_AXI_ARPROT (S_ARPROT),

    .S_AXI_RVALID (S_RVALID),
    .S_AXI_RREADY (S_RREADY),
    .S_AXI_RDATA  (S_RDATA),
    .S_AXI_RRESP  (S_RRESP),

    .M_AXI_AWADDR (M_AWADDR),
    .M_AXI_AWPROT (M_AWPROT),
    .M_AXI_AWVALID(M_AWVALID),
    .M_AXI_AWREADY(M_AWREADY),

    .M_AXI_WDATA  (M_WDATA),
    .M_AXI_WSTRB  (M_WSTRB),
    .M_AXI_WVALID (M_WVALID),
    .M_AXI_WREADY (M_WREADY),

    .M_AXI_BRESP  (M_BRESP),
    .M_AXI_BVALID (M_BVALID),
    .M_AXI_BREADY (M_BREADY),

    .M_AXI_ARADDR (M_ARADDR),
    .M_AXI_ARPROT (M_ARPROT),
    .M_AXI_ARVALID(M_ARVALID),
    .M_AXI_ARREADY(M_ARREADY),

    .M_AXI_RDATA  (M_RDATA),
    .M_AXI_RRESP  (M_RRESP),
    .M_AXI_RVALID (M_RVALID),
    .M_AXI_RREADY (M_RREADY)
  );

  //--------------------------------------------------------------------------
  // Slave 0: AXI-Lite UART @ UART_BASE
  //--------------------------------------------------------------------------
  axiluart #(
    .INITIAL_SETUP(UART_INITIAL_SETUP),
    .C_AXI_ADDR_WIDTH(4),
    .HARDWARE_FLOW_CONTROL_PRESENT(1'b0) // ignore CTS/RTS if you want
  ) u_uart (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),

    .S_AXI_AWVALID(M_AWVALID[0]),
    .S_AXI_AWREADY(M_AWREADY[0]),
    .S_AXI_AWADDR (M_AWADDR[0*32 +: 4]),
    .S_AXI_AWPROT (M_AWPROT[0*3  +: 3]),

    .S_AXI_WVALID (M_WVALID[0]),
    .S_AXI_WREADY (M_WREADY[0]),
    .S_AXI_WDATA  (M_WDATA[0*32 +: 32]),
    .S_AXI_WSTRB  (M_WSTRB[0*4  +: 4]),

    .S_AXI_BVALID (M_BVALID[0]),
    .S_AXI_BREADY (M_BREADY[0]),
    .S_AXI_BRESP  (M_BRESP[0*2  +: 2]),

    .S_AXI_ARVALID(M_ARVALID[0]),
    .S_AXI_ARREADY(M_ARREADY[0]),
    .S_AXI_ARADDR (M_ARADDR[0*32 +: 4]),
    .S_AXI_ARPROT (M_ARPROT[0*3  +: 3]),

    .S_AXI_RVALID (M_RVALID[0]),
    .S_AXI_RREADY (M_RREADY[0]),
    .S_AXI_RDATA  (M_RDATA[0*32 +: 32]),
    .S_AXI_RRESP  (M_RRESP[0*2  +: 2]),

    .i_uart_rx(uart_rx),
    .o_uart_tx(uart_tx),
    .i_cts_n  (uart_cts_n),
    .o_rts_n  (uart_rts_n),

    .o_uart_rx_int     (uart_rx_int),
    .o_uart_tx_int     (uart_tx_int),
    .o_uart_rxfifo_int (uart_rxfifo_int),
    .o_uart_txfifo_int (uart_txfifo_int)
  );

  //--------------------------------------------------------------------------
  // Slave 1: AXI-Lite GPIO @ GPIO_BASE
  //--------------------------------------------------------------------------
  axilgpio #(
    .C_AXI_ADDR_WIDTH(5),
    .NOUT(GPIO_NOUT),
    .NIN (GPIO_NIN)
  ) u_gpio (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),

    .S_AXI_AWVALID(M_AWVALID[1]),
    .S_AXI_AWREADY(M_AWREADY[1]),
    .S_AXI_AWADDR (M_AWADDR[1*32 +: 5]),
    .S_AXI_AWPROT (M_AWPROT[1*3  +: 3]),

    .S_AXI_WVALID (M_WVALID[1]),
    .S_AXI_WREADY (M_WREADY[1]),
    .S_AXI_WDATA  (M_WDATA[1*32 +: 32]),
    .S_AXI_WSTRB  (M_WSTRB[1*4  +: 4]),

    .S_AXI_BVALID (M_BVALID[1]),
    .S_AXI_BREADY (M_BREADY[1]),
    .S_AXI_BRESP  (M_BRESP[1*2  +: 2]),

    .S_AXI_ARVALID(M_ARVALID[1]),
    .S_AXI_ARREADY(M_ARREADY[1]),
    .S_AXI_ARADDR (M_ARADDR[1*32 +: 5]),
    .S_AXI_ARPROT (M_ARPROT[1*3  +: 3]),

    .S_AXI_RVALID (M_RVALID[1]),
    .S_AXI_RREADY (M_RREADY[1]),
    .S_AXI_RDATA  (M_RDATA[1*32 +: 32]),
    .S_AXI_RRESP  (M_RRESP[1*2  +: 2]),

    .o_gpio(gpio_o),
    .i_gpio(gpio_i),
    .o_int (gpio_irq)
  );

  //--------------------------------------------------------------------------
  // Slave 2: USB CDC ACM controller @ USB_BASE
  //--------------------------------------------------------------------------
  scr1_usb_fs_axi #(
    .FIFO_DEPTH(128),
    .MAX_PACKET(64)
  ) u_usb (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),
    .S_AXI_AWADDR (M_AWADDR[2*32 +: 32]),
    .S_AXI_AWPROT (M_AWPROT[2*3 +: 3]),
    .S_AXI_AWVALID(M_AWVALID[2]),
    .S_AXI_AWREADY(M_AWREADY[2]),
    .S_AXI_WDATA  (M_WDATA[2*32 +: 32]),
    .S_AXI_WSTRB  (M_WSTRB[2*4 +: 4]),
    .S_AXI_WVALID (M_WVALID[2]),
    .S_AXI_WREADY (M_WREADY[2]),
    .S_AXI_BRESP  (M_BRESP[2*2 +: 2]),
    .S_AXI_BVALID (M_BVALID[2]),
    .S_AXI_BREADY (M_BREADY[2]),
    .S_AXI_ARADDR (M_ARADDR[2*32 +: 32]),
    .S_AXI_ARPROT (M_ARPROT[2*3 +: 3]),
    .S_AXI_ARVALID(M_ARVALID[2]),
    .S_AXI_ARREADY(M_ARREADY[2]),
    .S_AXI_RDATA  (M_RDATA[2*32 +: 32]),
    .S_AXI_RRESP  (M_RRESP[2*2 +: 2]),
    .S_AXI_RVALID (M_RVALID[2]),
    .S_AXI_RREADY (M_RREADY[2]),
    .usb_bus_reset_i(usb_bus_reset_i),
    .usb_rx_active_i(usb_rx_active_i),
    .usb_rx_valid_i(usb_rx_valid_i),
    .usb_rx_data_i(usb_rx_data_i),
    .usb_tx_valid_o(usb_tx_valid_o),
    .usb_tx_data_o(usb_tx_data_o),
    .usb_tx_ready_i(usb_tx_ready_i),
    .usb_irq_o(usb_irq)
  );

  //--------------------------------------------------------------------------
  // Slave 3: Simulation IO @ 0xF000_0000 (sc_printf, IRQ control)
  //--------------------------------------------------------------------------
  scr1_axil_simio #(
    .BASE_ADDR(SIM_BASE)
  ) u_simio (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),

    .S_AXI_AWVALID(M_AWVALID[3]),
    .S_AXI_AWREADY(M_AWREADY[3]),
    .S_AXI_AWADDR (M_AWADDR[3*32 +: 32]),
    .S_AXI_AWPROT (M_AWPROT[3*3  +: 3]),

    .S_AXI_WVALID (M_WVALID[3]),
    .S_AXI_WREADY (M_WREADY[3]),
    .S_AXI_WDATA  (M_WDATA[3*32 +: 32]),
    .S_AXI_WSTRB  (M_WSTRB[3*4  +: 4]),

    .S_AXI_BVALID (M_BVALID[3]),
    .S_AXI_BREADY (M_BREADY[3]),
    .S_AXI_BRESP  (M_BRESP[3*2  +: 2]),

    .S_AXI_ARVALID(M_ARVALID[3]),
    .S_AXI_ARREADY(M_ARREADY[3]),
    .S_AXI_ARADDR (M_ARADDR[3*32 +: 32]),
    .S_AXI_ARPROT (M_ARPROT[3*3  +: 3]),

    .S_AXI_RVALID (M_RVALID[3]),
    .S_AXI_RREADY (M_RREADY[3]),
    .S_AXI_RDATA  (M_RDATA[3*32 +: 32]),
    .S_AXI_RRESP  (M_RRESP[3*2  +: 2]),

    .sim_irq_lines(sim_irq_lines),
    .sim_soft_irq (sim_soft_irq)
  );

  //--------------------------------------------------------------------------
  // Slave 4: Ethernet MAC 100 Mbps (MII) @ ETH_BASE
  //--------------------------------------------------------------------------
  scr1_eth_axi #(
    .TX_FIFO_DEPTH(4096),
    .RX_FIFO_DEPTH(4096)
  ) u_eth (
    .S_AXI_ACLK   (clk),
    .S_AXI_ARESETN(axil_resetn),
    .S_AXI_AWADDR (M_AWADDR[4*32 +: 32]),
    .S_AXI_AWPROT (M_AWPROT[4*3  +: 3]),
    .S_AXI_AWVALID(M_AWVALID[4]),
    .S_AXI_AWREADY(M_AWREADY[4]),
    .S_AXI_WDATA  (M_WDATA[4*32 +: 32]),
    .S_AXI_WSTRB  (M_WSTRB[4*4  +: 4]),
    .S_AXI_WVALID (M_WVALID[4]),
    .S_AXI_WREADY (M_WREADY[4]),
    .S_AXI_BRESP  (M_BRESP[4*2  +: 2]),
    .S_AXI_BVALID (M_BVALID[4]),
    .S_AXI_BREADY (M_BREADY[4]),
    .S_AXI_ARADDR (M_ARADDR[4*32 +: 32]),
    .S_AXI_ARPROT (M_ARPROT[4*3  +: 3]),
    .S_AXI_ARVALID(M_ARVALID[4]),
    .S_AXI_ARREADY(M_ARREADY[4]),
    .S_AXI_RDATA  (M_RDATA[4*32 +: 32]),
    .S_AXI_RRESP  (M_RRESP[4*2  +: 2]),
    .S_AXI_RVALID (M_RVALID[4]),
    .S_AXI_RREADY (M_RREADY[4]),
    .mii_rx_clk   (mii_rx_clk),
    .mii_rxd      (mii_rxd),
    .mii_rx_dv    (mii_rx_dv),
    .mii_rx_er    (mii_rx_er),
    .mii_tx_clk   (mii_tx_clk),
    .mii_txd      (mii_txd),
    .mii_tx_en    (mii_tx_en),
    .mii_tx_er    (mii_tx_er),
    .eth_irq_o    (eth_irq)
  );

endmodule

`default_nettype wire
