`timescale 1ns/1ps
`default_nettype none

module usb_fs_packet_tb #(parameter bit VIA_CROSSBAR = 0);
  localparam [7:0] PID_OUT   = 8'hE1;
  localparam [7:0] PID_IN    = 8'h69;
  localparam [7:0] PID_SETUP = 8'h2D;
  localparam [7:0] PID_DATA0 = 8'hC3;
  localparam [7:0] PID_DATA1 = 8'h4B;
  localparam [7:0] PID_ACK   = 8'hD2;

  reg clk = 0;
  always #5 clk = ~clk;
  reg rst_n = 0;

  reg [31:0] awaddr = 0;
  reg [2:0] awprot = 0;
  reg awvalid = 0;
  wire awready;
  reg [31:0] wdata = 0;
  reg [3:0] wstrb = 0;
  reg wvalid = 0;
  wire wready;
  wire [1:0] bresp;
  wire bvalid;
  reg bready = 0;
  reg [31:0] araddr = 0;
  reg [2:0] arprot = 0;
  reg arvalid = 0;
  wire arready;
  wire [31:0] rdata;
  wire [1:0] rresp;
  wire rvalid;
  reg rready = 0;

  reg usb_bus_reset = 0;
  reg rx_active = 0;
  reg rx_valid = 0;
  reg [7:0] rx_data = 0;
  wire tx_valid;
  wire [7:0] tx_data;
  reg tx_ready = 1;
  wire usb_irq;

  reg [535:0] packet;
  reg [511:0] payload_data;
  reg [535:0] response_packet;
  integer response_length;
  reg [31:0] rd;
  reg [1:0] resp;
  integer checks = 0;

  wire [31:0] usb_awaddr, usb_wdata, usb_araddr, usb_rdata;
  wire [2:0] usb_awprot, usb_arprot;
  wire [3:0] usb_wstrb;
  wire [1:0] usb_bresp, usb_rresp;
  wire usb_awvalid, usb_awready, usb_wvalid, usb_wready;
  wire usb_bvalid, usb_bready, usb_arvalid, usb_arready, usb_rvalid, usb_rready;

  if (VIA_CROSSBAR) begin : g_bus
    // Initiator 1 is the SCR1 data port. Target 2 is the real USB core.
    wire [127:0] target_awaddr, target_wdata, target_araddr;
    wire [11:0] target_awprot, target_arprot;
    wire [15:0] target_wstrb;
    wire [3:0] target_awvalid, target_wvalid, target_bready;
    wire [3:0] target_arvalid, target_rready;
    wire [1:0] init_awready, init_wready, init_bvalid, init_arready, init_rvalid;
    wire [3:0] init_bresp, init_rresp;
    wire [63:0] init_rdata;
    scr1_axil_crossbar crossbar (
      .S_AXI_ACLK(clk), .S_AXI_ARESETN(rst_n),
      .S_AXI_AWADDR({(32'h4000_2000 + awaddr), 32'b0}), .S_AXI_AWPROT({awprot, 3'b0}),
      .S_AXI_AWVALID({awvalid, 1'b0}), .S_AXI_AWREADY(init_awready),
      .S_AXI_WDATA({wdata, 32'b0}), .S_AXI_WSTRB({wstrb, 4'b0}),
      .S_AXI_WVALID({wvalid, 1'b0}), .S_AXI_WREADY(init_wready),
      .S_AXI_BRESP(init_bresp), .S_AXI_BVALID(init_bvalid), .S_AXI_BREADY({bready, 1'b0}),
      .S_AXI_ARADDR({(32'h4000_2000 + araddr), 32'b0}), .S_AXI_ARPROT({arprot, 3'b0}),
      .S_AXI_ARVALID({arvalid, 1'b0}), .S_AXI_ARREADY(init_arready),
      .S_AXI_RDATA(init_rdata), .S_AXI_RRESP(init_rresp),
      .S_AXI_RVALID(init_rvalid), .S_AXI_RREADY({rready, 1'b0}),
      .M_AXI_AWADDR(target_awaddr), .M_AXI_AWPROT(target_awprot),
      .M_AXI_AWVALID(target_awvalid), .M_AXI_AWREADY({1'b0, usb_awready, 2'b0}),
      .M_AXI_WDATA(target_wdata), .M_AXI_WSTRB(target_wstrb),
      .M_AXI_WVALID(target_wvalid), .M_AXI_WREADY({1'b0, usb_wready, 2'b0}),
      .M_AXI_BRESP({2'b0, usb_bresp, 4'b0}), .M_AXI_BVALID({1'b0, usb_bvalid, 2'b0}),
      .M_AXI_BREADY(target_bready),
      .M_AXI_ARADDR(target_araddr), .M_AXI_ARPROT(target_arprot),
      .M_AXI_ARVALID(target_arvalid), .M_AXI_ARREADY({1'b0, usb_arready, 2'b0}),
      .M_AXI_RDATA({32'b0, usb_rdata, 64'b0}), .M_AXI_RRESP({2'b0, usb_rresp, 4'b0}),
      .M_AXI_RVALID({1'b0, usb_rvalid, 2'b0}), .M_AXI_RREADY(target_rready)
    );
    assign {awready, wready, bvalid, arready, rvalid} =
      {init_awready[1], init_wready[1], init_bvalid[1], init_arready[1], init_rvalid[1]};
    assign {bresp, rresp, rdata} = {init_bresp[3:2], init_rresp[3:2], init_rdata[63:32]};
    assign {usb_awaddr, usb_awprot, usb_awvalid} = {target_awaddr[95:64], target_awprot[8:6], target_awvalid[2]};
    assign {usb_wdata, usb_wstrb, usb_wvalid} = {target_wdata[95:64], target_wstrb[11:8], target_wvalid[2]};
    assign {usb_araddr, usb_arprot, usb_arvalid} = {target_araddr[95:64], target_arprot[8:6], target_arvalid[2]};
    assign {usb_bready, usb_rready} = {target_bready[2], target_rready[2]};
  end else begin : g_direct
    assign {awready, wready, bvalid, arready, rvalid} =
      {usb_awready, usb_wready, usb_bvalid, usb_arready, usb_rvalid};
    assign {bresp, rresp, rdata} = {usb_bresp, usb_rresp, usb_rdata};
    assign {usb_awaddr, usb_awprot, usb_awvalid} = {awaddr, awprot, awvalid};
    assign {usb_wdata, usb_wstrb, usb_wvalid} = {wdata, wstrb, wvalid};
    assign {usb_araddr, usb_arprot, usb_arvalid} = {araddr, arprot, arvalid};
    assign {usb_bready, usb_rready} = {bready, rready};
  end

  scr1_usb_fs_axi dut (
    .S_AXI_ACLK(clk), .S_AXI_ARESETN(rst_n),
    .S_AXI_AWADDR(usb_awaddr), .S_AXI_AWPROT(usb_awprot),
    .S_AXI_AWVALID(usb_awvalid), .S_AXI_AWREADY(usb_awready),
    .S_AXI_WDATA(usb_wdata), .S_AXI_WSTRB(usb_wstrb),
    .S_AXI_WVALID(usb_wvalid), .S_AXI_WREADY(usb_wready),
    .S_AXI_BRESP(usb_bresp), .S_AXI_BVALID(usb_bvalid), .S_AXI_BREADY(usb_bready),
    .S_AXI_ARADDR(usb_araddr), .S_AXI_ARPROT(usb_arprot),
    .S_AXI_ARVALID(usb_arvalid), .S_AXI_ARREADY(usb_arready),
    .S_AXI_RDATA(usb_rdata), .S_AXI_RRESP(usb_rresp),
    .S_AXI_RVALID(usb_rvalid), .S_AXI_RREADY(usb_rready),
    .usb_bus_reset_i(usb_bus_reset),
    .usb_rx_active_i(rx_active), .usb_rx_valid_i(rx_valid), .usb_rx_data_i(rx_data),
    .usb_tx_valid_o(tx_valid), .usb_tx_data_o(tx_data), .usb_tx_ready_i(tx_ready),
    .usb_irq_o(usb_irq)
  );

  function [4:0] crc5;
    input [10:0] value;
    reg [4:0] crc;
    reg mix;
    integer i;
    begin
      crc = 5'h1F;
      for (i = 0; i < 11; i = i + 1) begin
        mix = crc[0] ^ value[i];
        crc = crc >> 1;
        if (mix) crc = crc ^ 5'h14;
      end
      crc5 = ~crc;
    end
  endfunction

  function [15:0] crc16;
    input [511:0] payload;
    input integer length;
    reg [15:0] crc;
    reg mix;
    integer b;
    integer i;
    begin
      crc = 16'hFFFF;
      for (b = 0; b < 64; b = b + 1) begin
        if (b < length) begin
          for (i = 0; i < 8; i = i + 1) begin
            mix = crc[0] ^ payload[b*8+i];
            crc = crc >> 1;
            if (mix) crc = crc ^ 16'hA001;
          end
        end
      end
      crc16 = ~crc;
    end
  endfunction

  task check;
    input condition;
    input [8*100-1:0] message;
    begin
      checks = checks + 1;
      if (!condition) begin
        $display("FAIL: %0s", message);
        $fatal(1);
      end
    end
  endtask

  task axi_write;
    input [31:0] addr;
    input [31:0] data;
    begin
      @(negedge clk); awaddr = addr; awvalid = 1;
      while (!awready) @(negedge clk);
      @(negedge clk); awvalid = 0; wdata = data; wstrb = 4'hF; wvalid = 1;
      while (!wready) @(negedge clk);
      @(negedge clk); wvalid = 0;
      while (!bvalid) @(negedge clk);
      check(bresp == 0, "AXI write response");
      bready = 1;
      @(negedge clk); bready = 0;
    end
  endtask

  task axi_read;
    input [31:0] addr;
    output [31:0] data;
    begin
      @(negedge clk); araddr = addr; arvalid = 1;
      while (!arready) @(negedge clk);
      @(negedge clk); arvalid = 0;
      while (!rvalid) @(negedge clk);
      data = rdata;
      check(rresp == 0, "AXI read response");
      rready = 1;
      @(negedge clk); rready = 0;
    end
  endtask

  task send_packet;
    input [535:0] bytes;
    input integer length;
    integer i;
    begin
      @(negedge clk); rx_active = 1; rx_valid = 0;
      @(negedge clk);
      for (i = 0; i < length; i = i + 1) begin
        rx_valid = 1;
        rx_data = bytes[i*8 +: 8];
        @(negedge clk);
      end
      rx_valid = 0;
      rx_active = 0;
      @(negedge clk);
    end
  endtask

  task send_token;
    input [7:0] pid;
    input [6:0] addr;
    input [3:0] ep;
    reg [10:0] token;
    reg [4:0] token_crc;
    begin
      token = {ep, addr};
      token_crc = crc5(token);
      packet = 0;
      packet[7:0] = pid;
      packet[15:8] = token[7:0];
      packet[23:16] = {token_crc, token[10:8]};
      send_packet(packet, 3);
    end
  endtask

  task send_data;
    input [7:0] pid;
    input [511:0] payload;
    input integer length;
    input corrupt_crc;
    reg [15:0] value;
    integer i;
    begin
      value = crc16(payload, length);
      if (corrupt_crc) value = value ^ 16'h0001;
      packet = 0;
      packet[7:0] = pid;
      for (i = 0; i < length; i = i + 1)
        packet[(i+1)*8 +: 8] = payload[i*8 +: 8];
      packet[(length+1)*8 +: 8] = value[7:0];
      packet[(length+2)*8 +: 8] = value[15:8];
      send_packet(packet, length + 3);
    end
  endtask

  task receive_packet;
    output [535:0] bytes;
    output integer length;
    integer guard;
    begin
      bytes = 0;
      length = 0;
      guard = 0;
      while (!tx_valid && guard < 500) begin
        @(negedge clk);
        guard = guard + 1;
      end
      check(tx_valid, "device response timeout");
      while (tx_valid) begin
        bytes[length*8 +: 8] = tx_data;
        length = length + 1;
        @(negedge clk);
      end
    end
  endtask

  task expect_no_response;
    integer i;
    begin
      for (i = 0; i < 30; i = i + 1) begin
        @(negedge clk);
        if (tx_valid) begin
          $display("FAIL: unexpected device response");
          $fatal(1);
        end
      end
      checks = checks + 1;
    end
  endtask

  task control_setup;
    input [6:0] addr;
    input [63:0] setup_data;
    reg [511:0] payload;
    begin
      payload = 0;
      payload[63:0] = setup_data;
      send_token(PID_SETUP, addr, 0);
      send_data(PID_DATA0, payload, 8, 0);
      receive_packet(response_packet, response_length);
      check(response_length == 1 && response_packet[7:0] == PID_ACK, "SETUP ACK packet");
    end
  endtask

  initial begin
    repeat (5) @(posedge clk);
    rst_n = 1;
    repeat (2) @(posedge clk);
    axi_write(32'h00, 32'h1);

    @(negedge clk); usb_bus_reset = 1;
    repeat (3) @(negedge clk);
    usb_bus_reset = 0;
    repeat (3) @(posedge clk);

    control_setup(0, {16'd18,16'd0,16'h0100,8'h06,8'h80});
    send_token(PID_IN, 0, 0);
    receive_packet(response_packet, response_length);
    check(response_length == 21 && response_packet[7:0] == PID_DATA1,
          "device descriptor DATA1 packet length");
    check(response_packet[15:8] == 18 && response_packet[23:16] == 8'h01,
          "device descriptor payload over packet layer");
    rd = crc16(response_packet[8 +: 512], 18);
    check(response_packet[159:152] == rd[7:0] && response_packet[167:160] == rd[15:8],
          "device descriptor CRC16");
    packet = 0; packet[7:0] = PID_ACK; send_packet(packet, 1);
    send_token(PID_OUT, 0, 0);
    send_data(PID_DATA1, 0, 0, 0);
    receive_packet(response_packet, response_length);
    check(response_length == 1 && response_packet[7:0] == PID_ACK, "control status OUT ACK");

    control_setup(0, {16'd0,16'd0,16'h0005,8'h05,8'h00});
    send_token(PID_IN, 0, 0);
    receive_packet(response_packet, response_length);
    check(response_length == 3 && response_packet[7:0] == PID_DATA1,
          "SET_ADDRESS zero length status packet");
    axi_read(32'h10, rd);
    check(rd[6:0] == 5, "packet layer SET_ADDRESS applied");

    control_setup(5, {16'd0,16'd0,16'h0001,8'h09,8'h00});
    send_token(PID_IN, 5, 0);
    receive_packet(response_packet, response_length);
    check(response_length == 3 && response_packet[7:0] == PID_DATA1,
          "SET_CONFIGURATION status packet");
    axi_read(32'h10, rd);
    check(rd[8] == 1, "packet layer configured device");

    axi_write(32'h30, "H");
    axi_write(32'h30, "E");
    axi_write(32'h30, "L");
    axi_write(32'h30, "L");
    axi_write(32'h30, "O");
    send_token(PID_IN, 5, 1);
    receive_packet(response_packet, response_length);
    check(response_length == 8 && response_packet[7:0] == PID_DATA0,
          "bulk IN DATA0 packet length");
    check(response_packet[47:8] == 40'h4F_4C_4C_45_48, "bulk IN HELLO payload");
    rd = crc16(response_packet[8 +: 512], 5);
    check(response_packet[55:48] == rd[7:0] && response_packet[63:56] == rd[15:8],
          "bulk IN CRC16");

    payload_data = 0;
    payload_data[23:0] = 24'h42_53_55;
    send_token(PID_OUT, 5, 1);
    send_data(PID_DATA0, payload_data, 3, 0);
    receive_packet(response_packet, response_length);
    check(response_length == 1 && response_packet[7:0] == PID_ACK, "bulk OUT ACK");
    axi_read(32'h3C, rd);
    check(rd == 3, "bulk OUT RX level through packet layer");
    axi_read(32'h38, rd); check(rd[7:0] == "U", "packet RX U");
    axi_read(32'h38, rd); check(rd[7:0] == "S", "packet RX S");
    axi_read(32'h38, rd); check(rd[7:0] == "B", "packet RX B");

    payload_data = 0; payload_data[7:0] = "X";
    send_token(PID_OUT, 5, 1);
    send_data(PID_DATA1, payload_data, 1, 1);
    expect_no_response();
    axi_read(32'h3C, rd);
    check(rd == 0, "bad CRC16 packet discarded");

    packet = 0;
    packet[7:0] = PID_IN;
    packet[15:8] = 8'h05;
    packet[23:16] = 8'h00;
    send_packet(packet, 3);
    expect_no_response();

    send_token(PID_IN, 4, 1);
    expect_no_response();

    if (VIA_CROSSBAR)
      $display("PASS: %0d USB packet-level checks through crossbar", checks);
    else
      $display("PASS: %0d packet-level checks completed", checks);
    $finish;
  end

  initial begin
    #500000;
    $fatal(1, "packet-level simulation timeout");
  end
endmodule

`default_nettype wire
