`timescale 1ns/1ps
`default_nettype none

// USB Full-Speed packet layer for an 8-bit PHY-style byte interface.
// Packet boundaries are indicated by rx_active_i. Bytes include PID but not
// SYNC/EOP. Token CRC5 and data CRC16 are checked/generated here.
module usb_fs_packet_engine #(
  parameter integer MAX_PACKET = 64,
  parameter integer PACKET_BYTES = MAX_PACKET + 3,
  parameter integer PACKET_W = PACKET_BYTES * 8
)(
  input  wire                     clk,
  input  wire                     rst_n,

  input  wire                     rx_active_i,
  input  wire                     rx_valid_i,
  input  wire [7:0]               rx_data_i,
  output wire                     tx_valid_o,
  output wire [7:0]               tx_data_o,
  input  wire                     tx_ready_i,

  output reg                      req_valid_o,
  input  wire                     req_ready_i,
  output reg  [1:0]               req_kind_o,
  output reg  [6:0]               req_addr_o,
  output reg  [3:0]               req_ep_o,
  output reg                      req_data_toggle_o,
  output reg  [6:0]               req_length_o,
  output reg  [MAX_PACKET*8-1:0]  req_data_o,

  input  wire                     rsp_valid_i,
  output reg                      rsp_ready_o,
  input  wire [2:0]               rsp_status_i,
  input  wire                     rsp_data_toggle_i,
  input  wire [6:0]               rsp_length_i,
  input  wire [MAX_PACKET*8-1:0]  rsp_data_i
);

  localparam [1:0] REQ_SETUP = 2'd0;
  localparam [1:0] REQ_OUT   = 2'd1;
  localparam [1:0] REQ_IN    = 2'd2;

  localparam [2:0] RSP_NONE  = 3'd0;
  localparam [2:0] RSP_ACK   = 3'd1;
  localparam [2:0] RSP_DATA  = 3'd2;
  localparam [2:0] RSP_NAK   = 3'd3;
  localparam [2:0] RSP_STALL = 3'd4;

  localparam [7:0] PID_OUT   = 8'hE1;
  localparam [7:0] PID_IN    = 8'h69;
  localparam [7:0] PID_SOF   = 8'hA5;
  localparam [7:0] PID_SETUP = 8'h2D;
  localparam [7:0] PID_DATA0 = 8'hC3;
  localparam [7:0] PID_DATA1 = 8'h4B;
  localparam [7:0] PID_ACK   = 8'hD2;
  localparam [7:0] PID_NAK   = 8'h5A;
  localparam [7:0] PID_STALL = 8'h1E;

  localparam [1:0] ST_IDLE     = 2'd0;
  localparam [1:0] ST_WAIT_RSP = 2'd1;
  localparam [1:0] ST_TX       = 2'd2;

  localparam [1:0] PENDING_NONE  = 2'd0;
  localparam [1:0] PENDING_OUT   = 2'd1;
  localparam [1:0] PENDING_SETUP = 2'd2;

  reg [1:0] state_q;
  reg [1:0] pending_q;
  reg [6:0] pending_addr_q;
  reg [3:0] pending_ep_q;

  reg rx_active_q;
  reg [PACKET_W-1:0] rx_buffer_q;
  reg [6:0] rx_count_q;

  reg [PACKET_W-1:0] tx_buffer_q;
  reg [6:0] tx_length_q;
  reg [6:0] tx_index_q;

  reg [10:0] token_bits;
  reg [4:0] token_crc_rx;
  reg [15:0] data_crc_rx;
  reg [15:0] data_crc_calc;
  reg [6:0] payload_length;
  integer i;

  function pid_valid;
    input [7:0] pid;
    begin
      pid_valid = (pid[7:4] == ~pid[3:0]);
    end
  endfunction

  function [4:0] usb_crc5;
    input [10:0] value;
    reg [4:0] crc;
    reg mix;
    integer bit_index;
    begin
      crc = 5'h1F;
      for (bit_index = 0; bit_index < 11; bit_index = bit_index + 1) begin
        mix = crc[0] ^ value[bit_index];
        crc = crc >> 1;
        if (mix)
          crc = crc ^ 5'h14;
      end
      usb_crc5 = ~crc;
    end
  endfunction

  function [15:0] usb_crc16_packet;
    input [PACKET_W-1:0] packet;
    input integer start_byte;
    input integer byte_count;
    reg [15:0] crc;
    reg mix;
    integer byte_index;
    integer bit_index;
    begin
      crc = 16'hFFFF;
      for (byte_index = 0; byte_index < MAX_PACKET; byte_index = byte_index + 1) begin
        if (byte_index < byte_count) begin
          for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            mix = crc[0] ^ packet[(start_byte + byte_index)*8 + bit_index];
            crc = crc >> 1;
            if (mix)
              crc = crc ^ 16'hA001;
          end
        end
      end
      usb_crc16_packet = ~crc;
    end
  endfunction

  function [15:0] usb_crc16_payload;
    input [MAX_PACKET*8-1:0] payload;
    input integer byte_count;
    reg [15:0] crc;
    reg mix;
    integer byte_index;
    integer bit_index;
    begin
      crc = 16'hFFFF;
      for (byte_index = 0; byte_index < MAX_PACKET; byte_index = byte_index + 1) begin
        if (byte_index < byte_count) begin
          for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            mix = crc[0] ^ payload[byte_index*8 + bit_index];
            crc = crc >> 1;
            if (mix)
              crc = crc ^ 16'hA001;
          end
        end
      end
      usb_crc16_payload = ~crc;
    end
  endfunction

  assign tx_valid_o = (state_q == ST_TX);
  assign tx_data_o = tx_buffer_q[tx_index_q*8 +: 8];

  always @(posedge clk) begin
    if (!rst_n) begin
      state_q <= ST_IDLE;
      pending_q <= PENDING_NONE;
      pending_addr_q <= 7'd0;
      pending_ep_q <= 4'd0;
      rx_active_q <= 1'b0;
      rx_buffer_q <= {PACKET_W{1'b0}};
      rx_count_q <= 7'd0;
      tx_buffer_q <= {PACKET_W{1'b0}};
      tx_length_q <= 7'd0;
      tx_index_q <= 7'd0;
      req_valid_o <= 1'b0;
      req_kind_o <= REQ_SETUP;
      req_addr_o <= 7'd0;
      req_ep_o <= 4'd0;
      req_data_toggle_o <= 1'b0;
      req_length_o <= 7'd0;
      req_data_o <= {MAX_PACKET*8{1'b0}};
      rsp_ready_o <= 1'b0;
      token_bits <= 11'd0;
      token_crc_rx <= 5'd0;
      data_crc_rx <= 16'd0;
      data_crc_calc <= 16'd0;
      payload_length <= 7'd0;
    end else begin
      rx_active_q <= rx_active_i;
      rsp_ready_o <= 1'b0;

      if (!rx_active_q && rx_active_i) begin
        rx_buffer_q <= {PACKET_W{1'b0}};
        rx_count_q <= 7'd0;
        if (rx_valid_i) begin
          rx_buffer_q[7:0] <= rx_data_i;
          rx_count_q <= 7'd1;
        end
      end else if (rx_active_i && rx_valid_i && rx_count_q < PACKET_BYTES) begin
        rx_buffer_q[rx_count_q*8 +: 8] <= rx_data_i;
        rx_count_q <= rx_count_q + 1'b1;
      end

      if (req_valid_o && req_ready_i) begin
        req_valid_o <= 1'b0;
        state_q <= ST_WAIT_RSP;
      end

      if (state_q == ST_WAIT_RSP && rsp_valid_i) begin
        rsp_ready_o <= 1'b1;
        tx_buffer_q <= {PACKET_W{1'b0}};
        tx_index_q <= 7'd0;
        case (rsp_status_i)
          RSP_ACK: begin
            tx_buffer_q[7:0] <= PID_ACK;
            tx_length_q <= 7'd1;
            state_q <= ST_TX;
          end
          RSP_NAK: begin
            tx_buffer_q[7:0] <= PID_NAK;
            tx_length_q <= 7'd1;
            state_q <= ST_TX;
          end
          RSP_STALL: begin
            tx_buffer_q[7:0] <= PID_STALL;
            tx_length_q <= 7'd1;
            state_q <= ST_TX;
          end
          RSP_DATA: begin
            tx_buffer_q[7:0] <= rsp_data_toggle_i ? PID_DATA1 : PID_DATA0;
            for (i = 0; i < MAX_PACKET; i = i + 1)
              if (i < rsp_length_i)
                tx_buffer_q[(i+1)*8 +: 8] <= rsp_data_i[i*8 +: 8];
            data_crc_calc = usb_crc16_payload(rsp_data_i, rsp_length_i);
            tx_buffer_q[(rsp_length_i+1)*8 +: 8] <= data_crc_calc[7:0];
            tx_buffer_q[(rsp_length_i+2)*8 +: 8] <= data_crc_calc[15:8];
            tx_length_q <= rsp_length_i + 3;
            state_q <= ST_TX;
          end
          default: begin
            tx_length_q <= 7'd0;
            state_q <= ST_IDLE;
          end
        endcase
      end

      if (state_q == ST_TX && tx_ready_i) begin
        if (tx_index_q + 1'b1 == tx_length_q) begin
          tx_index_q <= 7'd0;
          state_q <= ST_IDLE;
        end else begin
          tx_index_q <= tx_index_q + 1'b1;
        end
      end

      if (rx_active_q && !rx_active_i && state_q == ST_IDLE && rx_count_q != 0) begin
        if (pid_valid(rx_buffer_q[7:0])) begin
          if ((rx_buffer_q[7:0] == PID_OUT || rx_buffer_q[7:0] == PID_IN ||
               rx_buffer_q[7:0] == PID_SETUP || rx_buffer_q[7:0] == PID_SOF) && rx_count_q == 3) begin
            token_bits = {rx_buffer_q[18:16], rx_buffer_q[15:8]};
            token_crc_rx = rx_buffer_q[23:19];
            if (usb_crc5(token_bits) == token_crc_rx) begin
              if (rx_buffer_q[7:0] == PID_OUT) begin
                pending_q <= PENDING_OUT;
                pending_addr_q <= token_bits[6:0];
                pending_ep_q <= token_bits[10:7];
              end else if (rx_buffer_q[7:0] == PID_SETUP) begin
                pending_q <= PENDING_SETUP;
                pending_addr_q <= token_bits[6:0];
                pending_ep_q <= token_bits[10:7];
              end else if (rx_buffer_q[7:0] == PID_IN) begin
                req_kind_o <= REQ_IN;
                req_addr_o <= token_bits[6:0];
                req_ep_o <= token_bits[10:7];
                req_data_toggle_o <= 1'b0;
                req_length_o <= 7'd0;
                req_data_o <= {MAX_PACKET*8{1'b0}};
                req_valid_o <= 1'b1;
              end
            end
          end else if ((rx_buffer_q[7:0] == PID_DATA0 || rx_buffer_q[7:0] == PID_DATA1) &&
                       rx_count_q >= 3 && pending_q != PENDING_NONE) begin
            payload_length = rx_count_q - 3;
            data_crc_rx = {rx_buffer_q[(rx_count_q-1)*8 +: 8],
                           rx_buffer_q[(rx_count_q-2)*8 +: 8]};
            data_crc_calc = usb_crc16_packet(rx_buffer_q, 1, payload_length);
            if (data_crc_calc == data_crc_rx && payload_length <= MAX_PACKET) begin
              req_kind_o <= (pending_q == PENDING_SETUP) ? REQ_SETUP : REQ_OUT;
              req_addr_o <= pending_addr_q;
              req_ep_o <= pending_ep_q;
              req_data_toggle_o <= (rx_buffer_q[7:0] == PID_DATA1);
              req_length_o <= payload_length;
              req_data_o <= {MAX_PACKET*8{1'b0}};
              for (i = 0; i < MAX_PACKET; i = i + 1)
                if (i < payload_length)
                  req_data_o[i*8 +: 8] <= rx_buffer_q[(i+1)*8 +: 8];
              req_valid_o <= 1'b1;
            end
            pending_q <= PENDING_NONE;
          end
        end
      end
    end
  end

endmodule

`default_nettype wire
