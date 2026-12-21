`timescale 1ns/1ps
`default_nettype none

module usb_cdc_axi_tb;

  localparam [1:0] REQ_SETUP = 2'd0;
  localparam [1:0] REQ_OUT   = 2'd1;
  localparam [1:0] REQ_IN    = 2'd2;

  localparam [2:0] RSP_NONE  = 3'd0;
  localparam [2:0] RSP_ACK   = 3'd1;
  localparam [2:0] RSP_DATA  = 3'd2;
  localparam [2:0] RSP_NAK   = 3'd3;
  localparam [2:0] RSP_STALL = 3'd4;

  reg clk = 1'b0;
  always #5 clk = ~clk;

  reg rst_n = 1'b0;

  reg [31:0] awaddr;
  reg [2:0] awprot;
  reg awvalid;
  wire awready;
  reg [31:0] wdata;
  reg [3:0] wstrb;
  reg wvalid;
  wire wready;
  wire [1:0] bresp;
  wire bvalid;
  reg bready;
  reg [31:0] araddr;
  reg [2:0] arprot;
  reg arvalid;
  wire arready;
  wire [31:0] rdata;
  wire [1:0] rresp;
  wire rvalid;
  reg rready;

  reg usb_bus_reset;
  reg host_req_valid;
  wire host_req_ready;
  reg [1:0] host_req_kind;
  reg [6:0] host_req_addr;
  reg [3:0] host_req_ep;
  reg host_req_toggle;
  reg [6:0] host_req_length;
  reg [511:0] host_req_data;
  wire dev_rsp_valid;
  reg dev_rsp_ready;
  wire [2:0] dev_rsp_status;
  wire dev_rsp_toggle;
  wire [6:0] dev_rsp_length;
  wire [511:0] dev_rsp_data;
  wire usb_irq;

  reg [2:0] rsp_status;
  reg rsp_toggle;
  reg [6:0] rsp_length;
  reg [511:0] rsp_data;
  reg [31:0] rd;
  reg [1:0] resp;
  reg [511:0] pkt;

  integer tests = 0;

  scr1_usb_cdc_axi #(
    .FIFO_DEPTH(128),
    .MAX_PACKET(64)
  ) dut (
    .S_AXI_ACLK(clk),
    .S_AXI_ARESETN(rst_n),
    .S_AXI_AWADDR(awaddr),
    .S_AXI_AWPROT(awprot),
    .S_AXI_AWVALID(awvalid),
    .S_AXI_AWREADY(awready),
    .S_AXI_WDATA(wdata),
    .S_AXI_WSTRB(wstrb),
    .S_AXI_WVALID(wvalid),
    .S_AXI_WREADY(wready),
    .S_AXI_BRESP(bresp),
    .S_AXI_BVALID(bvalid),
    .S_AXI_BREADY(bready),
    .S_AXI_ARADDR(araddr),
    .S_AXI_ARPROT(arprot),
    .S_AXI_ARVALID(arvalid),
    .S_AXI_ARREADY(arready),
    .S_AXI_RDATA(rdata),
    .S_AXI_RRESP(rresp),
    .S_AXI_RVALID(rvalid),
    .S_AXI_RREADY(rready),
    .usb_bus_reset_i(usb_bus_reset),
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
    .usb_irq_o(usb_irq)
  );

  task check;
    input condition;
    input [8*100-1:0] message;
    begin
      tests = tests + 1;
      if (!condition) begin
        $display("FAIL: %0s", message);
        $fatal(1);
      end
    end
  endtask

  task axi_write;
    input [31:0] addr;
    input [31:0] data;
    input [3:0] strb;
    output [1:0] response;
    begin
      @(negedge clk);
      awaddr = addr;
      awvalid = 1'b1;
      while (!awready) @(negedge clk);
      @(negedge clk);
      awvalid = 1'b0;

      wdata = data;
      wstrb = strb;
      wvalid = 1'b1;
      while (!wready) @(negedge clk);
      @(negedge clk);
      wvalid = 1'b0;

      while (!bvalid) @(negedge clk);
      response = bresp;
      bready = 1'b1;
      @(negedge clk);
      bready = 1'b0;
    end
  endtask

  task axi_read;
    input [31:0] addr;
    output [31:0] data;
    output [1:0] response;
    begin
      @(negedge clk);
      araddr = addr;
      arvalid = 1'b1;
      while (!arready) @(negedge clk);
      @(negedge clk);
      arvalid = 1'b0;

      while (!rvalid) @(negedge clk);
      data = rdata;
      response = rresp;
      rready = 1'b1;
      @(negedge clk);
      rready = 1'b0;
    end
  endtask

  task axi_write_data_first;
    input [31:0] addr;
    input [31:0] data;
    input [3:0] strb;
    output [1:0] response;
    begin
      @(negedge clk);
      wdata = data;
      wstrb = strb;
      wvalid = 1'b1;
      while (!wready) @(negedge clk);
      @(negedge clk);
      wvalid = 1'b0;

      awaddr = addr;
      awvalid = 1'b1;
      while (!awready) @(negedge clk);
      @(negedge clk);
      awvalid = 1'b0;

      while (!bvalid) @(negedge clk);
      response = bresp;
      bready = 1'b1;
      @(negedge clk);
      bready = 1'b0;
    end
  endtask

  task host_transaction;
    input [1:0] kind;
    input [6:0] addr;
    input [3:0] ep;
    input toggle_bit;
    input [6:0] length;
    input [511:0] data;
    output [2:0] status;
    output response_toggle;
    output [6:0] response_length;
    output [511:0] response_data;
    begin
      @(negedge clk);
      host_req_kind = kind;
      host_req_addr = addr;
      host_req_ep = ep;
      host_req_toggle = toggle_bit;
      host_req_length = length;
      host_req_data = data;
      host_req_valid = 1'b1;
      while (!host_req_ready) @(negedge clk);
      @(negedge clk);
      host_req_valid = 1'b0;

      while (!dev_rsp_valid) @(negedge clk);
      status = dev_rsp_status;
      response_toggle = dev_rsp_toggle;
      response_length = dev_rsp_length;
      response_data = dev_rsp_data;
      dev_rsp_ready = 1'b1;
      @(negedge clk);
      dev_rsp_ready = 1'b0;
    end
  endtask

  task setup_request;
    input [6:0] addr;
    input [7:0] bm_request_type;
    input [7:0] request;
    input [15:0] value;
    input [15:0] index;
    input [15:0] length;
    begin
      pkt = 512'd0;
      pkt[63:0] = {length, index, value, request, bm_request_type};
      host_transaction(REQ_SETUP, addr, 4'd0, 1'b0, 7'd8, pkt,
                       rsp_status, rsp_toggle, rsp_length, rsp_data);
      check(rsp_status == RSP_ACK, "SETUP transaction must be acknowledged");
    end
  endtask

  initial begin
    awaddr = 0; awprot = 0; awvalid = 0;
    wdata = 0; wstrb = 0; wvalid = 0; bready = 0;
    araddr = 0; arprot = 0; arvalid = 0; rready = 0;
    usb_bus_reset = 0;
    host_req_valid = 0; host_req_kind = 0; host_req_addr = 0;
    host_req_ep = 0; host_req_toggle = 0; host_req_length = 0;
    host_req_data = 0; dev_rsp_ready = 0;

    repeat (5) @(posedge clk);
    rst_n = 1'b1;
    repeat (2) @(posedge clk);

    axi_read(32'h44, rd, resp);
    check(resp == 2'b00 && rd == 32'h0001_0000, "version register");

    axi_write_data_first(32'h0C, 32'h0000_001F, 4'hF, resp);
    check(resp == 2'b00, "independent AXI write channels with data first");
    axi_write(32'h00, 32'h0000_0001, 4'hF, resp);
    check(resp == 2'b00, "controller enable write");

    @(negedge clk); usb_bus_reset = 1'b1;
    @(negedge clk); usb_bus_reset = 1'b0;
    repeat (2) @(posedge clk);
    axi_read(32'h08, rd, resp);
    check(rd[2] == 1'b1 && usb_irq, "USB reset interrupt");

    setup_request(7'd0, 8'h80, 8'h06, 16'h0100, 16'h0000, 16'd18);
    host_transaction(REQ_IN, 7'd0, 4'd0, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 18 && rsp_toggle == 1'b1,
          "device descriptor response");
    check(rsp_data[7:0] == 18 && rsp_data[15:8] == 8'h01 &&
          rsp_data[71:64] == 8'h09 && rsp_data[79:72] == 8'h12,
          "device descriptor contents and VID");
    host_transaction(REQ_OUT, 7'd0, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "descriptor status stage");

    setup_request(7'd0, 8'h00, 8'h05, 16'h0005, 16'h0000, 16'd0);
    host_transaction(REQ_IN, 7'd0, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 0, "SET_ADDRESS status stage");
    axi_read(32'h10, rd, resp);
    check(rd[6:0] == 7'd5, "device address applied after status stage");

    setup_request(7'd5, 8'h80, 8'h06, 16'h0200, 16'h0000, 16'd255);
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 64 && rsp_toggle == 1'b1,
          "first configuration descriptor packet");
    check(rsp_data[7:0] == 9 && rsp_data[15:8] == 8'h02 && rsp_data[23:16] == 67,
          "configuration descriptor header");
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 3 && rsp_toggle == 1'b0,
          "second configuration descriptor packet");
    check(rsp_data[7:0] == 64 && rsp_data[15:8] == 0 && rsp_data[23:16] == 0,
          "configuration descriptor tail");
    host_transaction(REQ_OUT, 7'd5, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "configuration descriptor status stage");

    setup_request(7'd5, 8'h00, 8'h09, 16'h0001, 16'h0000, 16'd0);
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 0, "SET_CONFIGURATION status stage");
    axi_read(32'h10, rd, resp);
    check(rd[8] == 1'b1 && rd[6:0] == 7'd5, "configured state");

    setup_request(7'd5, 8'h21, 8'h20, 16'h0000, 16'h0000, 16'd7);
    pkt = 512'd0;
    pkt[55:0] = 56'h08_00_00_00_01_C2_00;
    host_transaction(REQ_OUT, 7'd5, 4'd0, 1'b1, 7'd7, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "SET_LINE_CODING data stage");
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 0, "SET_LINE_CODING status stage");
    axi_read(32'h18, rd, resp);
    check(rd == 32'd115200, "line rate register");
    axi_read(32'h1C, rd, resp);
    check(rd[23:0] == 24'h08_00_00, "line format register");

    setup_request(7'd5, 8'hA1, 8'h21, 16'h0000, 16'h0000, 16'd7);
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 7, "GET_LINE_CODING data stage");
    check(rsp_data[55:0] == 56'h08_00_00_00_01_C2_00, "GET_LINE_CODING payload");
    host_transaction(REQ_OUT, 7'd5, 4'd0, 1'b1, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "GET_LINE_CODING status stage");

    axi_write(32'h30, 32'h48, 4'h1, resp);
    axi_write(32'h30, 32'h45, 4'h1, resp);
    axi_write(32'h30, 32'h4C, 4'h1, resp);
    axi_write(32'h30, 32'h4C, 4'h1, resp);
    axi_write(32'h30, 32'h4F, 4'h1, resp);
    axi_read(32'h34, rd, resp);
    check(rd == 5, "TX FIFO level before USB IN");
    host_transaction(REQ_IN, 7'd5, 4'd1, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_DATA && rsp_length == 5 && rsp_toggle == 1'b0,
          "EP1 IN packet");
    check(rsp_data[39:0] == 40'h4F_4C_4C_45_48, "EP1 IN payload HELLO");
    axi_read(32'h34, rd, resp);
    check(rd == 0, "TX FIFO empty after USB IN");

    pkt = 512'd0;
    pkt[23:0] = 24'h42_53_55;
    host_transaction(REQ_OUT, 7'd5, 4'd1, 1'b0, 7'd3, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "EP1 OUT packet");
    axi_read(32'h3C, rd, resp);
    check(rd == 3, "RX FIFO level after USB OUT");
    axi_read(32'h38, rd, resp); check(rd[7:0] == "U", "RX byte U");
    axi_read(32'h38, rd, resp); check(rd[7:0] == "S", "RX byte S");
    axi_read(32'h38, rd, resp); check(rd[7:0] == "B", "RX byte B");

    host_transaction(REQ_OUT, 7'd5, 4'd1, 1'b0, 7'd3, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "duplicate OUT packet acknowledged");
    axi_read(32'h3C, rd, resp);
    check(rd == 0, "duplicate OUT packet not stored twice");

    pkt = {64{8'hA5}};
    host_transaction(REQ_OUT, 7'd5, 4'd1, 1'b1, 7'd64, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "first packet fills half of RX FIFO");
    host_transaction(REQ_OUT, 7'd5, 4'd1, 1'b0, 7'd64, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_ACK, "second packet fills RX FIFO");
    host_transaction(REQ_OUT, 7'd5, 4'd1, 1'b1, 7'd1, pkt,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_NAK, "full RX FIFO applies USB backpressure");
    axi_read(32'h3C, rd, resp);
    check(rd == 128, "RX FIFO full level");

    setup_request(7'd5, 8'hC0, 8'h7F, 16'h0000, 16'h0000, 16'd1);
    host_transaction(REQ_IN, 7'd5, 4'd0, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_STALL, "unsupported request stalls EP0");

    host_transaction(REQ_IN, 7'd4, 4'd1, 1'b0, 7'd0, 512'd0,
                     rsp_status, rsp_toggle, rsp_length, rsp_data);
    check(rsp_status == RSP_NONE, "wrong USB address is ignored");

    axi_read(32'h08, rd, resp);
    check(rd[4:0] == 5'b1_1111, "all expected interrupt causes latched");
    axi_write(32'h08, 32'h0000_001F, 4'h1, resp);
    axi_read(32'h08, rd, resp);
    check(rd[4:0] == 0 && !usb_irq, "interrupt causes cleared by write-one-to-clear");

    axi_write(32'h00, 32'h0000_0003, 4'h1, resp);
    repeat (3) @(posedge clk);
    axi_read(32'h10, rd, resp);
    check(rd[8:0] == 0, "software reset clears USB address and configuration");
    axi_read(32'h20, rd, resp);
    check(rd == 0, "software reset clears both FIFOs");

    $display("PASS: %0d checks completed", tests);
    $finish;
  end

  initial begin
    #200000;
    $fatal(1, "simulation timeout");
  end

endmodule

`default_nettype wire
