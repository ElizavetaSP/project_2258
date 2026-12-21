`timescale 1ns/1ps
`default_nettype none

// One pending read and one pending write per initiator. Each target has
// independent read and write arbitration and keeps its owner through the response.
module scr1_axil_crossbar #(
  parameter int C_AXI_ADDR_WIDTH = 32,
  parameter int C_AXI_DATA_WIDTH = 32,
  parameter int NM = 2,
  parameter int NS = 4,
  parameter logic [NS*C_AXI_ADDR_WIDTH-1:0] SLAVE_ADDR =
      128'hF000_0000_4000_2000_4000_0020_4000_0000,
  parameter logic [NS*C_AXI_ADDR_WIDTH-1:0] SLAVE_MASK =
      128'hFFFF_F000_FFFF_FF00_FFFF_FFE0_FFFF_FFF0
) (
  input  wire S_AXI_ACLK,
  input  wire S_AXI_ARESETN,

  input  wire [NM*C_AXI_ADDR_WIDTH-1:0]   S_AXI_AWADDR,
  input  wire [NM*3-1:0]                 S_AXI_AWPROT,
  input  wire [NM-1:0]                   S_AXI_AWVALID,
  output wire [NM-1:0]                   S_AXI_AWREADY,
  input  wire [NM*C_AXI_DATA_WIDTH-1:0]   S_AXI_WDATA,
  input  wire [NM*C_AXI_DATA_WIDTH/8-1:0] S_AXI_WSTRB,
  input  wire [NM-1:0]                   S_AXI_WVALID,
  output wire [NM-1:0]                   S_AXI_WREADY,
  output wire [NM*2-1:0]                 S_AXI_BRESP,
  output wire [NM-1:0]                   S_AXI_BVALID,
  input  wire [NM-1:0]                   S_AXI_BREADY,
  input  wire [NM*C_AXI_ADDR_WIDTH-1:0]   S_AXI_ARADDR,
  input  wire [NM*3-1:0]                 S_AXI_ARPROT,
  input  wire [NM-1:0]                   S_AXI_ARVALID,
  output wire [NM-1:0]                   S_AXI_ARREADY,
  output wire [NM*C_AXI_DATA_WIDTH-1:0]   S_AXI_RDATA,
  output wire [NM*2-1:0]                 S_AXI_RRESP,
  output wire [NM-1:0]                   S_AXI_RVALID,
  input  wire [NM-1:0]                   S_AXI_RREADY,

  output wire [NS*C_AXI_ADDR_WIDTH-1:0]   M_AXI_AWADDR,
  output wire [NS*3-1:0]                 M_AXI_AWPROT,
  output wire [NS-1:0]                   M_AXI_AWVALID,
  input  wire [NS-1:0]                   M_AXI_AWREADY,
  output wire [NS*C_AXI_DATA_WIDTH-1:0]   M_AXI_WDATA,
  output wire [NS*C_AXI_DATA_WIDTH/8-1:0] M_AXI_WSTRB,
  output wire [NS-1:0]                   M_AXI_WVALID,
  input  wire [NS-1:0]                   M_AXI_WREADY,
  input  wire [NS*2-1:0]                 M_AXI_BRESP,
  input  wire [NS-1:0]                   M_AXI_BVALID,
  output wire [NS-1:0]                   M_AXI_BREADY,
  output wire [NS*C_AXI_ADDR_WIDTH-1:0]   M_AXI_ARADDR,
  output wire [NS*3-1:0]                 M_AXI_ARPROT,
  output wire [NS-1:0]                   M_AXI_ARVALID,
  input  wire [NS-1:0]                   M_AXI_ARREADY,
  input  wire [NS*C_AXI_DATA_WIDTH-1:0]   M_AXI_RDATA,
  input  wire [NS*2-1:0]                 M_AXI_RRESP,
  input  wire [NS-1:0]                   M_AXI_RVALID,
  output wire [NS-1:0]                   M_AXI_RREADY
);
  localparam int AW = C_AXI_ADDR_WIDTH;
  localparam int DW = C_AXI_DATA_WIDTH;
  localparam int SW = DW / 8;
  localparam int IW = (NM > 1) ? $clog2(NM) : 1;
  localparam int TW = (NS > 1) ? $clog2(NS) : 1;
  localparam logic [1:0] DECERR = 2'b11;

  function automatic logic [TW:0] decode(input logic [AW-1:0] address);
    logic found, overlap;
    logic [TW-1:0] target;
    found = 1'b0;
    overlap = 1'b0;
    target = '0;
    for (int t = 0; t < NS; t++) begin
      if (((address ^ SLAVE_ADDR[t*AW +: AW]) & SLAVE_MASK[t*AW +: AW]) == '0) begin
        overlap = overlap | found;
        found = 1'b1;
        target = TW'(t);
      end
    end
    return {found && !overlap, target};
  endfunction

  // The result contains a valid bit and the first requesting initiator at or
  // after 'first', wrapping once at the end of the vector.
  function automatic logic [IW:0] choose(
      input logic [NM-1:0] requests, input logic [IW-1:0] first);
    logic [IW:0] before_first, from_first;
    before_first = '0;
    from_first = '0;
    for (int i = NM-1; i >= 0; i--) begin
      if (requests[i]) begin
        before_first = {1'b1, IW'(i)};
        if (i >= int'(first)) from_first = {1'b1, IW'(i)};
      end
    end
    return from_first[IW] ? from_first : before_first;
  endfunction

  function automatic logic [IW-1:0] next_initiator(input logic [IW-1:0] owner);
    return owner == IW'(NM-1) ? '0 : owner + 1'b1;
  endfunction

  logic [NM-1:0] aw_pending, w_pending, ar_pending;
  logic [NM-1:0] aw_mapped, ar_mapped, b_pending, r_pending;
  logic [TW-1:0] aw_target [NM], ar_target [NM];
  logic [AW-1:0] aw_addr [NM], ar_addr [NM];
  logic [2:0] aw_prot [NM], ar_prot [NM];
  logic [DW-1:0] w_data [NM], r_data [NM];
  logic [SW-1:0] w_strb [NM];
  logic [1:0] b_resp [NM], r_resp [NM];

  logic [NS-1:0] write_busy, read_busy, aw_sent, w_sent, ar_sent;
  logic [IW-1:0] write_owner [NS], read_owner [NS];

  for (genvar i = 0; i < NM; i++) begin : g_initiator
    wire [TW-1:0] wt = aw_target[i];
    wire [TW-1:0] rt = ar_target[i];
    wire write_response = aw_mapped[i] && write_busy[wt] &&
                          write_owner[wt] == IW'(i) &&
                          M_AXI_BVALID[wt] && M_AXI_BREADY[wt];
    wire read_response = ar_mapped[i] && read_busy[rt] &&
                         read_owner[rt] == IW'(i) &&
                         M_AXI_RVALID[rt] && M_AXI_RREADY[rt];

    assign S_AXI_AWREADY[i] = S_AXI_ARESETN && !aw_pending[i];
    assign S_AXI_WREADY[i]  = S_AXI_ARESETN && !w_pending[i];
    assign S_AXI_ARREADY[i] = S_AXI_ARESETN && !ar_pending[i];
    assign S_AXI_BVALID[i]  = S_AXI_ARESETN && b_pending[i];
    assign S_AXI_RVALID[i]  = S_AXI_ARESETN && r_pending[i];
    assign S_AXI_BRESP[i*2 +: 2]   = b_resp[i];
    assign S_AXI_RRESP[i*2 +: 2]   = r_resp[i];
    assign S_AXI_RDATA[i*DW +: DW] = r_data[i];

    always_ff @(posedge S_AXI_ACLK) begin
      if (!S_AXI_ARESETN) begin
        aw_pending[i] <= 1'b0;
        w_pending[i]  <= 1'b0;
        ar_pending[i] <= 1'b0;
        b_pending[i]  <= 1'b0;
        r_pending[i]  <= 1'b0;
        aw_mapped[i] <= 1'b0;
        ar_mapped[i] <= 1'b0;
        aw_target[i] <= '0;
        ar_target[i] <= '0;
        aw_addr[i] <= '0;
        ar_addr[i] <= '0;
        aw_prot[i] <= '0;
        ar_prot[i] <= '0;
        w_data[i] <= '0;
        w_strb[i] <= '0;
        b_resp[i] <= '0;
        r_resp[i] <= '0;
        r_data[i] <= '0;
      end else begin
        if (S_AXI_AWVALID[i] && S_AXI_AWREADY[i]) begin
          aw_pending[i] <= 1'b1;
          aw_addr[i] <= S_AXI_AWADDR[i*AW +: AW];
          aw_prot[i] <= S_AXI_AWPROT[i*3 +: 3];
          {aw_mapped[i], aw_target[i]} <= decode(S_AXI_AWADDR[i*AW +: AW]);
        end
        if (S_AXI_WVALID[i] && S_AXI_WREADY[i]) begin
          w_pending[i] <= 1'b1;
          w_data[i] <= S_AXI_WDATA[i*DW +: DW];
          w_strb[i] <= S_AXI_WSTRB[i*SW +: SW];
        end
        if (S_AXI_ARVALID[i] && S_AXI_ARREADY[i]) begin
          ar_pending[i] <= 1'b1;
          ar_addr[i] <= S_AXI_ARADDR[i*AW +: AW];
          ar_prot[i] <= S_AXI_ARPROT[i*3 +: 3];
          {ar_mapped[i], ar_target[i]} <= decode(S_AXI_ARADDR[i*AW +: AW]);
        end

        if (S_AXI_BVALID[i] && S_AXI_BREADY[i]) begin
          b_pending[i] <= 1'b0;
          aw_pending[i] <= 1'b0;
          w_pending[i] <= 1'b0;
        end else if (aw_pending[i] && w_pending[i] && !b_pending[i]) begin
          if (!aw_mapped[i] || write_response) begin
            b_pending[i] <= 1'b1;
            b_resp[i] <= aw_mapped[i] ? M_AXI_BRESP[wt*2 +: 2] : DECERR;
          end
        end
        if (S_AXI_RVALID[i] && S_AXI_RREADY[i]) begin
          r_pending[i] <= 1'b0;
          ar_pending[i] <= 1'b0;
        end else if (ar_pending[i] && !r_pending[i]) begin
          if (!ar_mapped[i] || read_response) begin
            r_pending[i] <= 1'b1;
            r_resp[i] <= ar_mapped[i] ? M_AXI_RRESP[rt*2 +: 2] : DECERR;
            r_data[i] <= ar_mapped[i] ? M_AXI_RDATA[rt*DW +: DW] : '0;
          end
        end
      end
    end
  end

  for (genvar t = 0; t < NS; t++) begin : g_target
    wire [NM-1:0] write_requests, read_requests;
    logic [IW-1:0] write_first, read_first;
    wire [IW:0] write_grant = choose(write_requests, write_first);
    wire [IW:0] read_grant = choose(read_requests, read_first);
    wire [IW-1:0] wo = write_owner[t];
    wire [IW-1:0] ro = read_owner[t];
    wire writing = S_AXI_ARESETN && write_busy[t];
    wire reading = S_AXI_ARESETN && read_busy[t];

    for (genvar i = 0; i < NM; i++) begin : g_request
      assign write_requests[i] = aw_pending[i] && w_pending[i] &&
                                 aw_mapped[i] && aw_target[i] == TW'(t);
      assign read_requests[i] = ar_pending[i] && ar_mapped[i] &&
                                ar_target[i] == TW'(t);
    end

    assign M_AXI_AWADDR[t*AW +: AW] = aw_addr[wo];
    assign M_AXI_AWPROT[t*3 +: 3]   = aw_prot[wo];
    assign M_AXI_AWVALID[t]         = writing && !aw_sent[t];
    assign M_AXI_WDATA[t*DW +: DW]  = w_data[wo];
    assign M_AXI_WSTRB[t*SW +: SW]  = w_strb[wo];
    assign M_AXI_WVALID[t]          = writing && !w_sent[t];
    assign M_AXI_BREADY[t]          = writing && aw_sent[t] && w_sent[t] && !b_pending[wo];
    assign M_AXI_ARADDR[t*AW +: AW] = ar_addr[ro];
    assign M_AXI_ARPROT[t*3 +: 3]   = ar_prot[ro];
    assign M_AXI_ARVALID[t]         = reading && !ar_sent[t];
    assign M_AXI_RREADY[t]          = reading && ar_sent[t] && !r_pending[ro];

    always_ff @(posedge S_AXI_ACLK) begin
      if (!S_AXI_ARESETN) begin
        write_busy[t] <= 1'b0;
        read_busy[t] <= 1'b0;
        aw_sent[t] <= 1'b0;
        w_sent[t] <= 1'b0;
        ar_sent[t] <= 1'b0;
        write_owner[t] <= '0;
        read_owner[t] <= '0;
        write_first <= '0;
        read_first <= '0;
      end else begin
        if (!write_busy[t]) begin
          if (write_grant[IW]) begin
            write_busy[t] <= 1'b1;
            write_owner[t] <= write_grant[IW-1:0];
            aw_sent[t] <= 1'b0;
            w_sent[t] <= 1'b0;
          end
        end else begin
          if (M_AXI_AWVALID[t] && M_AXI_AWREADY[t]) aw_sent[t] <= 1'b1;
          if (M_AXI_WVALID[t] && M_AXI_WREADY[t]) w_sent[t] <= 1'b1;
          if (S_AXI_BVALID[wo] && S_AXI_BREADY[wo]) begin
            write_busy[t] <= 1'b0;
            write_first <= next_initiator(wo);
          end
        end

        if (!read_busy[t]) begin
          if (read_grant[IW]) begin
            read_busy[t] <= 1'b1;
            read_owner[t] <= read_grant[IW-1:0];
            ar_sent[t] <= 1'b0;
          end
        end else begin
          if (M_AXI_ARVALID[t] && M_AXI_ARREADY[t]) ar_sent[t] <= 1'b1;
          if (S_AXI_RVALID[ro] && S_AXI_RREADY[ro]) begin
            read_busy[t] <= 1'b0;
            read_first <= next_initiator(ro);
          end
        end
      end
    end
  end

`ifndef SYNTHESIS
  initial begin
    if (NM < 1 || NS < 1 || AW < 1 || (DW != 32 && DW != 64))
      $fatal(1, "Invalid AXI-Lite crossbar dimensions");
    for (int a = 0; a < NS; a++) begin
      for (int b = a + 1; b < NS; b++) begin
        if (((SLAVE_ADDR[a*AW +: AW] ^ SLAVE_ADDR[b*AW +: AW]) &
              SLAVE_MASK[a*AW +: AW] & SLAVE_MASK[b*AW +: AW]) == '0)
          $fatal(1, "AXI-Lite address regions %0d and %0d overlap", a, b);
      end
    end
  end
`endif
endmodule

`default_nettype wire
