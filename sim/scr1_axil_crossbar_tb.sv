`timescale 1ns/1ps
`default_nettype none

module scr1_axil_crossbar_tb #(
  parameter bit USB_INTEGRATION = 0,
  parameter bit OVERLAPPING_MAP = 0
);
  localparam [127:0] BASE = 128'hF000_0000_4000_2000_4000_0020_4000_0000;
  localparam [127:0] MASK = 128'hFFFF_F000_FFFF_FF00_FFFF_FFE0_FFFF_FFF0;
  localparam [127:0] DUT_BASE = OVERLAPPING_MAP ? {BASE[127:64], {2{BASE[31:0]}}} : BASE;
  logic clk = 0;
  logic rst_n = 0;
  always #5 clk = ~clk;

  logic [63:0] awaddr = 0, araddr = 0, wdata = 0;
  logic [5:0] awprot = 0, arprot = 0;
  logic [7:0] wstrb = 0;
  logic [1:0] awvalid = 0, wvalid = 0, arvalid = 0, bready = 0, rready = 0;
  wire [1:0] awready, wready, arready, bvalid, rvalid;
  wire [3:0] bresp, rresp;
  wire [63:0] rdata;

  wire [127:0] m_awaddr, m_araddr, m_wdata, m_rdata;
  wire [11:0] m_awprot, m_arprot;
  wire [15:0] m_wstrb;
  wire [7:0] m_bresp, m_rresp;
  wire [3:0] m_awvalid, m_awready, m_wvalid, m_wready, m_bvalid, m_bready;
  wire [3:0] m_arvalid, m_arready, m_rvalid, m_rready;

  logic [3:0] allow_aw = '1, allow_w = '1, allow_ar = '1;
  logic vary_ready = 0;
  logic [31:0] lfsr = 32'h63b4_d017;
  int checks = 0, writes = 0, reads = 0;
  int targets_aw [4], targets_w [4], targets_ar [4];
  int targets_b [4], targets_r [4];

  always @(posedge clk)
    if (rst_n) lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};

  scr1_axil_crossbar #(.SLAVE_ADDR(DUT_BASE), .SLAVE_MASK(MASK)) dut (
    .S_AXI_ACLK(clk), .S_AXI_ARESETN(rst_n),
    .S_AXI_AWADDR(awaddr), .S_AXI_AWPROT(awprot), .S_AXI_AWVALID(awvalid), .S_AXI_AWREADY(awready),
    .S_AXI_WDATA(wdata), .S_AXI_WSTRB(wstrb), .S_AXI_WVALID(wvalid), .S_AXI_WREADY(wready),
    .S_AXI_BRESP(bresp), .S_AXI_BVALID(bvalid), .S_AXI_BREADY(bready),
    .S_AXI_ARADDR(araddr), .S_AXI_ARPROT(arprot), .S_AXI_ARVALID(arvalid), .S_AXI_ARREADY(arready),
    .S_AXI_RDATA(rdata), .S_AXI_RRESP(rresp), .S_AXI_RVALID(rvalid), .S_AXI_RREADY(rready),
    .M_AXI_AWADDR(m_awaddr), .M_AXI_AWPROT(m_awprot), .M_AXI_AWVALID(m_awvalid), .M_AXI_AWREADY(m_awready),
    .M_AXI_WDATA(m_wdata), .M_AXI_WSTRB(m_wstrb), .M_AXI_WVALID(m_wvalid), .M_AXI_WREADY(m_wready),
    .M_AXI_BRESP(m_bresp), .M_AXI_BVALID(m_bvalid), .M_AXI_BREADY(m_bready),
    .M_AXI_ARADDR(m_araddr), .M_AXI_ARPROT(m_arprot), .M_AXI_ARVALID(m_arvalid), .M_AXI_ARREADY(m_arready),
    .M_AXI_RDATA(m_rdata), .M_AXI_RRESP(m_rresp), .M_AXI_RVALID(m_rvalid), .M_AXI_RREADY(m_rready)
  );

  task automatic check(input logic condition, input string what);
    if (condition !== 1'b1) $fatal(1, "%s at %0t", what, $time);
    checks++;
  endtask

  // Target responses encode the read address, protection and target number.
  function automatic logic [31:0] read_value(
      input int target, input logic [31:0] address, input logic [2:0] prot);
    return 32'h51de_cafe ^ address ^ (32'(prot) << 19) ^ (32'(target) << 24);
  endfunction

  for (genvar t = 0; t < 4; t++) begin : g_model
    initial begin
      targets_aw[t] = 0;
      targets_w[t] = 0;
      targets_ar[t] = 0;
      targets_b[t] = 0;
      targets_r[t] = 0;
    end
    always @(posedge clk) if (rst_n) begin
      if (m_awvalid[t] && m_awready[t]) targets_aw[t]++;
      if (m_wvalid[t] && m_wready[t]) targets_w[t]++;
      if (m_arvalid[t] && m_arready[t]) targets_ar[t]++;
      if (m_bvalid[t] && m_bready[t]) targets_b[t]++;
      if (m_rvalid[t] && m_rready[t]) targets_r[t]++;
    end

    if (USB_INTEGRATION && t == 2) begin : g_usb
      scr1_usb_fs_axi usb (
        .S_AXI_ACLK(clk), .S_AXI_ARESETN(rst_n),
        .S_AXI_AWADDR(m_awaddr[t*32 +: 32]), .S_AXI_AWPROT(m_awprot[t*3 +: 3]),
        .S_AXI_AWVALID(m_awvalid[t]), .S_AXI_AWREADY(m_awready[t]),
        .S_AXI_WDATA(m_wdata[t*32 +: 32]), .S_AXI_WSTRB(m_wstrb[t*4 +: 4]),
        .S_AXI_WVALID(m_wvalid[t]), .S_AXI_WREADY(m_wready[t]),
        .S_AXI_BRESP(m_bresp[t*2 +: 2]), .S_AXI_BVALID(m_bvalid[t]), .S_AXI_BREADY(m_bready[t]),
        .S_AXI_ARADDR(m_araddr[t*32 +: 32]), .S_AXI_ARPROT(m_arprot[t*3 +: 3]),
        .S_AXI_ARVALID(m_arvalid[t]), .S_AXI_ARREADY(m_arready[t]),
        .S_AXI_RDATA(m_rdata[t*32 +: 32]), .S_AXI_RRESP(m_rresp[t*2 +: 2]),
        .S_AXI_RVALID(m_rvalid[t]), .S_AXI_RREADY(m_rready[t]),
        .usb_bus_reset_i(1'b0), .usb_rx_active_i(1'b0), .usb_rx_valid_i(1'b0),
        .usb_rx_data_i(8'b0), .usb_tx_valid_o(), .usb_tx_data_o(),
        .usb_tx_ready_i(1'b1), .usb_irq_o()
      );
    end else begin : g_synthetic
      logic have_aw, have_w, write_reply, read_reply;
      logic [31:0] saved_read_data;
      logic [1:0] saved_read_status, saved_write_status;
      assign m_awready[t] = rst_n && allow_aw[t] && !have_aw &&
                            !write_reply && (!vary_ready || lfsr[t]);
      assign m_wready[t] = rst_n && allow_w[t] && !have_w &&
                           !write_reply && (!vary_ready || lfsr[t+4]);
      assign m_arready[t] = rst_n && allow_ar[t] && !read_reply &&
                            (!vary_ready || lfsr[t+8]);
      assign m_bvalid[t] = write_reply;
      assign m_bresp[t*2 +: 2] = saved_write_status;
      assign m_rvalid[t] = read_reply;
      assign m_rresp[t*2 +: 2] = saved_read_status;
      assign m_rdata[t*32 +: 32] = saved_read_data;

      always @(posedge clk) begin
        if (!rst_n) begin
          have_aw <= 0;
          have_w <= 0;
          write_reply <= 0;
          read_reply <= 0;
        end else begin
          if (m_awvalid[t] && m_awready[t]) have_aw <= 1;
          if (m_wvalid[t] && m_wready[t]) begin
            have_w <= 1;
            saved_write_status <= m_wdata[t*32+31] ? 2'b10 : 2'b00;
          end
          if (have_aw && have_w && (!vary_ready || lfsr[t+12])) begin
            have_aw <= 0;
            have_w <= 0;
            write_reply <= 1;
          end
          if (m_bvalid[t] && m_bready[t]) write_reply <= 0;
          if (m_arvalid[t] && m_arready[t]) begin
            read_reply <= 1;
            saved_read_data <= read_value(t, m_araddr[t*32 +: 32], m_arprot[t*3 +: 3]);
            saved_read_status <= m_arprot[t*3+2] ? 2'b10 : 2'b00;
          end
          if (m_rvalid[t] && m_rready[t]) read_reply <= 0;
        end
      end
    end

    axil_stall_monitor #(.WIDTH(35)) aw_hold
      (clk, rst_n, m_awvalid[t], m_awready[t], {m_awaddr[t*32 +: 32], m_awprot[t*3 +: 3]});
    axil_stall_monitor #(.WIDTH(36)) w_hold
      (clk, rst_n, m_wvalid[t], m_wready[t], {m_wdata[t*32 +: 32], m_wstrb[t*4 +: 4]});
    axil_stall_monitor #(.WIDTH(35)) ar_hold
      (clk, rst_n, m_arvalid[t], m_arready[t], {m_araddr[t*32 +: 32], m_arprot[t*3 +: 3]});
  end

  for (genvar i = 0; i < 2; i++) begin : g_monitor
    axil_stall_monitor #(.WIDTH(2)) b_hold
      (clk, rst_n, bvalid[i], bready[i], bresp[i*2 +: 2]);
    axil_stall_monitor #(.WIDTH(34)) r_hold
      (clk, rst_n, rvalid[i], rready[i], {rdata[i*32 +: 32], rresp[i*2 +: 2]});
  end

  task automatic send_aw(input int i, input logic [31:0] address, input logic [2:0] prot,
                         input int delay_cycles);
    repeat (delay_cycles) @(negedge clk);
    @(negedge clk);
    awaddr[i*32 +: 32] = address;
    awprot[i*3 +: 3] = prot;
    awvalid[i] = 1;
    do @(posedge clk); while (!awready[i]);
    @(negedge clk);
    awvalid[i] = 0;
    awaddr[i*32 +: 32] = 'x;
    awprot[i*3 +: 3] = 'x;
  endtask

  task automatic send_w(input int i, input logic [31:0] value, input logic [3:0] strb,
                        input int delay_cycles);
    repeat (delay_cycles) @(negedge clk);
    @(negedge clk);
    wdata[i*32 +: 32] = value;
    wstrb[i*4 +: 4] = strb;
    wvalid[i] = 1;
    do @(posedge clk); while (!wready[i]);
    @(negedge clk);
    wvalid[i] = 0;
    wdata[i*32 +: 32] = 'x;
    wstrb[i*4 +: 4] = 'x;
  endtask

  task automatic send_ar(input int i, input logic [31:0] address, input logic [2:0] prot);
    @(negedge clk);
    araddr[i*32 +: 32] = address;
    arprot[i*3 +: 3] = prot;
    arvalid[i] = 1;
    do @(posedge clk); while (!arready[i]);
    @(negedge clk);
    arvalid[i] = 0;
    araddr[i*32 +: 32] = 'x;
    arprot[i*3 +: 3] = 'x;
  endtask

  task automatic watch_write(input int t, input logic [31:0] address,
      input logic [2:0] prot, input logic [31:0] value, input logic [3:0] strb);
    bit seen_aw, seen_w;
    seen_aw = 0;
    seen_w = 0;
    while (!seen_aw || !seen_w) begin
      @(posedge clk);
      if (m_awvalid[t] && m_awready[t]) begin
        check(!seen_aw && m_awaddr[t*32 +: 32] == address &&
              m_awprot[t*3 +: 3] == prot, $sformatf("target %0d write address/protection", t));
        seen_aw = 1;
      end
      if (m_wvalid[t] && m_wready[t]) begin
        check(!seen_w && m_wdata[t*32 +: 32] == value &&
              m_wstrb[t*4 +: 4] == strb, $sformatf("target %0d write data/strobes", t));
        seen_w = 1;
      end
    end
  endtask

  task automatic finish_b(input int i, input logic [1:0] expected, input int hold_cycles);
    do @(negedge clk); while (!bvalid[i]);
    repeat (hold_cycles) @(negedge clk);
    check(bvalid[i] && bresp[i*2 +: 2] == expected, $sformatf("initiator %0d BRESP", i));
    check(!awready[i] && !wready[i], "second write admitted while response pending");
    bready[i] = 1;
    @(negedge clk);
    bready[i] = 0;
    check(!bvalid[i], "write response duplicated");
    writes++;
  endtask

  task automatic finish_r(input int i, input logic [31:0] expected,
                          input logic [1:0] status, input int hold_cycles);
    do @(negedge clk); while (!rvalid[i]);
    repeat (hold_cycles) @(negedge clk);
    check(rvalid[i] && rresp[i*2 +: 2] == status &&
          rdata[i*32 +: 32] == expected, $sformatf("initiator %0d RDATA/RRESP", i));
    check(!arready[i], "second read admitted while response pending");
    rready[i] = 1;
    @(negedge clk);
    rready[i] = 0;
    check(!rvalid[i], "read response duplicated");
    reads++;
  endtask

  task automatic write_reg(input int i, input int t, input logic [31:0] address,
      input logic [31:0] value, input logic [3:0] strb, input logic [2:0] prot,
      input int aw_delay, input int w_delay, input int hold_cycles, input logic [1:0] status);
    fork
      send_aw(i, address, prot, aw_delay);
      send_w(i, value, strb, w_delay);
      if (t >= 0) watch_write(t, address, prot, value, strb);
      finish_b(i, status, hold_cycles);
    join
  endtask

  task automatic read_reg(input int i, input int t, input logic [31:0] address,
      input logic [2:0] prot, input int hold_cycles, input logic [31:0] expected,
      input logic [1:0] status);
    fork
      send_ar(i, address, prot);
      if (t >= 0) begin
        do @(posedge clk); while (!(m_arvalid[t] && m_arready[t]));
        check(m_araddr[t*32 +: 32] == address && m_arprot[t*3 +: 3] == prot,
              $sformatf("target %0d read address/protection", t));
      end
      finish_r(i, expected, status, hold_cycles);
    join
  endtask

  task automatic model_read(input int i, input int t, input logic [31:0] address,
                            input logic [2:0] prot, input int hold_cycles);
    read_reg(i, t, address, prot, hold_cycles, read_value(t, address, prot),
             prot[2] ? 2'b10 : 2'b00);
  endtask

  // Compare downstream handshake totals with the number of completed requests.
  task automatic check_totals(input int expected_writes, input int expected_reads);
    int total_aw, total_w, total_ar, total_b, total_r;
    total_aw = 0; total_w = 0; total_ar = 0; total_b = 0; total_r = 0;
    for (int t = 0; t < 4; t++) begin
      total_aw += targets_aw[t]; total_w += targets_w[t]; total_ar += targets_ar[t];
      total_b += targets_b[t]; total_r += targets_r[t];
    end
    check(total_aw == expected_writes && total_w == expected_writes &&
          total_b == expected_writes && total_ar == expected_reads &&
          total_r == expected_reads, "missing or extra target handshake");
  endtask

  task automatic contest(input int first);
    // Both requests target USB and are accepted by the crossbar in the same cycle.
    fork
      send_aw(0, 32'h4000_2000, 3'd1, 0);
      send_aw(1, 32'h4000_2004, 3'd2, 0);
      send_w(0, 32'h1234_5678, 4'h5, 0);
      send_w(1, 32'h8765_4321, 4'ha, 0);
      send_ar(0, 32'h4000_2008, 3'd1);
      send_ar(1, 32'h4000_200c, 3'd2);
      begin
        if (first == 0) begin
          watch_write(2, 32'h4000_2000, 3'd1, 32'h1234_5678, 4'h5);
          finish_b(0, 2'b00, 5);
          watch_write(2, 32'h4000_2004, 3'd2, 32'h8765_4321, 4'ha);
          finish_b(1, 2'b10, 0);
        end else begin
          watch_write(2, 32'h4000_2004, 3'd2, 32'h8765_4321, 4'ha);
          finish_b(1, 2'b10, 5);
          watch_write(2, 32'h4000_2000, 3'd1, 32'h1234_5678, 4'h5);
          finish_b(0, 2'b00, 0);
        end
      end
      begin
        for (int n = 0; n < 2; n++) begin
          int owner;
          logic [31:0] address;
          logic [2:0] prot;
          owner = (n == 0) ? first : 1-first;
          address = 32'h4000_2008 + 4*owner;
          prot = 3'(owner + 1);
          do @(posedge clk); while (!(m_arvalid[2] && m_arready[2]));
          check(m_araddr[64 +: 32] == address, "read round-robin order");
          finish_r(owner, read_value(2, address, prot), 2'b00, 5);
        end
      end
    join
  endtask

  initial begin : run
    int before_writes, before_reads;
    logic [31:0] address;
    repeat (3) @(negedge clk);
    rst_n = 1;

    if (USB_INTEGRATION) begin
      read_reg(1, 2, 32'h4000_2044, 0, 5, 32'h0001_0000, 2'b00);
      write_reg(1, 2, 32'h4000_2000, 32'h1, 4'h1, 0, 4, 0, 3, 2'b00);
      read_reg(1, 2, 32'h4000_2004, 0, 0, 32'h21, 2'b00);
      write_reg(1, 2, 32'h4000_2030, 32'h5a, 4'h1, 0, 0, 4, 0, 2'b00);
      read_reg(1, 2, 32'h4000_2034, 0, 0, 32'd1, 2'b00);
      write_reg(1, 2, 32'h4000_2000, 32'h3, 4'h1, 0, 0, 0, 0, 2'b00);
      read_reg(1, 2, 32'h4000_2034, 0, 0, 32'd0, 2'b00);
      read_reg(1, 2, 32'h4000_2038, 0, 3, 32'd0, 2'b10);
      read_reg(1, -1, 32'h4000_2100, 0, 3, 32'd0, 2'b11);
      check_totals(3, 5);
    end else begin
      // All eight routes, including the last byte in each decoded range.
      for (int i = 0; i < 2; i++) begin
        for (int t = 0; t < 4; t++) begin
          address = BASE[t*32 +: 32] | ~MASK[t*32 +: 32];
          write_reg(i, t, address, 32'h0123_5678 + 4*i + t, 4'(t+i),
                    3'(t+2*i), 3*i, 3*(1-i), 4, 2'b00);
          model_read(i, t, address, 3'(t+2*i), 4);
        end
      end
      before_writes = writes;
      before_reads = reads;
      fork
        write_reg(0, -1, 32'h4000_0010, 32'ha5, 4'hf, 0, 0, 6, 8, 2'b11);
        write_reg(1, -1, 32'h4000_2100, 32'h5a, 4'hf, 0, 6, 0, 8, 2'b11);
        read_reg(0, -1, 32'hf000_1000, 0, 7, 0, 2'b11);
        read_reg(1, -1, 32'h4000_0040, 0, 7, 0, 2'b11);
      join
      check_totals(before_writes, before_reads);

      // Block one target and require another to finish before unblocking it.
      allow_aw[2] = 0;
      allow_ar[2] = 0;
      fork
        write_reg(0, 2, 32'h4000_2000, 32'h1122_3344, 4'h7, 3'd5, 0, 0, 0, 2'b00);
        model_read(0, 2, 32'h4000_2044, 3'd5, 3);
        begin
          write_reg(1, 1, 32'h4000_0024, 32'h9045_6789, 4'h9, 3'd4, 0, 0, 1, 2'b10);
          model_read(1, 1, 32'h4000_0028, 3'd4, 1);
          check(m_awvalid[2] && m_arvalid[2] && !bvalid[0] && !rvalid[0], "independent targets");
          allow_aw[2] = 1;
          allow_ar[2] = 1;
        end
      join
      allow_w[2] = 0;
      fork
        write_reg(0, 2, 32'h4000_2000, 32'h1234_5678, 4'hf, 0, 0, 0, 2, 2'b00);
        begin
          repeat (9) @(negedge clk);
          check(m_wvalid[2] && !m_awvalid[2] && !bvalid[0], "write data stalled after address");
          allow_w[2] = 1;
        end
      join
      model_read(0, 2, 32'h4000_2000, 0, 0);
      contest(1);
      write_reg(1, 2, 32'h4000_2000, 0, 4'hf, 0, 0, 0, 0, 2'b00);
      model_read(1, 2, 32'h4000_2000, 0, 0);
      contest(0);

      // Reproducible traffic, with delays on all three request channels
      // and both upstream response channels. Contention order is checked above.
      vary_ready = 1;
      for (int n = 0; n < 64; n++) begin
        int t0, t1;
        logic [31:0] a0, a1;
        t0 = n % 4;
        t1 = (t0 + 1 + (n % 3)) % 4;
        a0 = BASE[t0*32 +: 32] + 4;
        a1 = BASE[t1*32 +: 32] + 8;
        fork
          write_reg(0, t0, a0, 32'h1020_0000 + n, 4'(n), 3'(n), n%5, n%3, n%7, 2'b00);
          write_reg(1, t1, a1, 32'h9060_0000 + n, 4'(~n), 3'(n+2), n%3, n%7, n%5, 2'b10);
          model_read(0, t1, a1, 3'(n+1), n%9);
          model_read(1, t0, a0, 3'(n+3), n%4);
        join
      end
      vary_ready = 0;
      check_totals(writes-2, reads-2);

      // Reset with a buffered B response, a stalled downstream read and a
      // write consisting only of its data beat on the other initiator.
      allow_ar[1] = 0;
      fork
        send_aw(0, 32'h4000_2000, 0, 0);
        send_w(0, 32'h1122_3344, 4'hf, 0);
        send_w(1, 32'h789a_bcde, 4'hf, 0);
        send_ar(1, 32'h4000_0020, 0);
      join
      wait (bvalid[0] && m_arvalid[1]);
      @(negedge clk);
      rst_n = 0;
      repeat (3) @(negedge clk);
      check({bvalid, rvalid, m_awvalid, m_wvalid, m_arvalid} == '0, "valid during reset");
      allow_ar[1] = 1;
      rst_n = 1;
      repeat (4) @(negedge clk);
      check({awready, wready, arready} == '1 &&
            {bvalid, rvalid, m_awvalid, m_wvalid, m_arvalid} == '0, "stale transaction after reset");
      write_reg(1, 0, 32'h4000_0000, 32'hfedc_ba98, 4'hf, 0, 0, 3, 0, 2'b10);
      model_read(1, 1, 32'h4000_0020, 0, 0);
    end
    if (USB_INTEGRATION)
      $display("PASS: crossbar with USB, %0d checks, %0d writes, %0d reads", checks, writes, reads);
    else
      $display("PASS: crossbar with target models, %0d checks, %0d writes, %0d reads", checks, writes, reads);
    $finish;
  end

  initial begin
    #200000;
    $fatal(1, "Crossbar test timed out");
  end
endmodule

module axil_stall_monitor #(parameter int WIDTH = 1) (
  input wire clk, rst_n, valid, ready,
  input wire [WIDTH-1:0] payload
);
  logic stalled;
  logic [WIDTH-1:0] saved_payload;
  always @(posedge clk) begin
    if (!rst_n) begin
      stalled <= 0;
    end else begin
      if (stalled && ((valid !== 1'b1) || (payload !== saved_payload)))
        $fatal(1, "%m changed VALID or payload while stalled");
      stalled <= valid && !ready;
      saved_payload <= payload;
    end
  end
endmodule

`default_nettype wire
