`timescale 1ns/1ps
`default_nettype none

// USB 2.0 Full-Speed CDC ACM device controller above the packet/PHY layer.
// The host interface represents complete USB transactions. A future packet
// engine can translate PID/token/data/CRC traffic to this interface.
module usb_cdc_device #(
  parameter integer MAX_PACKET = 64,
  parameter integer FIFO_DEPTH = 128,
  parameter integer FIFO_COUNT_W = $clog2(FIFO_DEPTH + 1)
)(
  input  wire                         clk,
  input  wire                         rst_n,
  input  wire                         enable_i,
  input  wire                         usb_bus_reset_i,

  input  wire                         host_req_valid_i,
  output wire                         host_req_ready_o,
  input  wire [1:0]                   host_req_kind_i,
  input  wire [6:0]                   host_req_addr_i,
  input  wire [3:0]                   host_req_ep_i,
  input  wire                         host_req_data_toggle_i,
  input  wire [6:0]                   host_req_length_i,
  input  wire [MAX_PACKET*8-1:0]      host_req_data_i,

  output reg                          dev_rsp_valid_o,
  input  wire                         dev_rsp_ready_i,
  output reg  [2:0]                   dev_rsp_status_o,
  output reg                          dev_rsp_data_toggle_o,
  output reg  [6:0]                   dev_rsp_length_o,
  output reg  [MAX_PACKET*8-1:0]      dev_rsp_data_o,

  input  wire [7:0]                   tx_fifo_data_i,
  input  wire                         tx_fifo_empty_i,
  input  wire [FIFO_COUNT_W-1:0]      tx_fifo_count_i,
  output wire                         tx_fifo_pop_o,

  output wire [7:0]                   rx_fifo_data_o,
  output wire                         rx_fifo_push_o,
  input  wire                         rx_fifo_full_i,
  input  wire [FIFO_COUNT_W-1:0]      rx_fifo_count_i,

  output reg  [6:0]                   device_address_o,
  output reg                          configured_o,
  output reg  [31:0]                  line_coding_rate_o,
  output reg  [23:0]                  line_coding_format_o,
  output reg  [1:0]                   control_line_state_o,

  output reg                          event_reset_o,
  output reg                          event_configured_o,
  output reg                          event_setup_o,
  output reg                          event_rx_o,
  output reg                          event_tx_empty_o
);

  localparam [1:0] REQ_SETUP = 2'd0;
  localparam [1:0] REQ_OUT   = 2'd1;
  localparam [1:0] REQ_IN    = 2'd2;

  localparam [2:0] RSP_NONE  = 3'd0;
  localparam [2:0] RSP_ACK   = 3'd1;
  localparam [2:0] RSP_DATA  = 3'd2;
  localparam [2:0] RSP_NAK   = 3'd3;
  localparam [2:0] RSP_STALL = 3'd4;

  localparam [2:0] CTRL_IDLE       = 3'd0;
  localparam [2:0] CTRL_DATA_IN    = 3'd1;
  localparam [2:0] CTRL_DATA_OUT   = 3'd2;
  localparam [2:0] CTRL_STATUS_IN  = 3'd3;
  localparam [2:0] CTRL_STATUS_OUT = 3'd4;
  localparam [2:0] CTRL_STALL      = 3'd5;

  localparam [1:0] SRC_DESCRIPTOR = 2'd0;
  localparam [1:0] SRC_CONFIG      = 2'd1;
  localparam [1:0] SRC_LINE_CODING = 2'd2;

  localparam [1:0] APPLY_NONE    = 2'd0;
  localparam [1:0] APPLY_ADDRESS = 2'd1;
  localparam [1:0] APPLY_CONFIG  = 2'd2;

  localparam [1:0] STATE_IDLE    = 2'd0;
  localparam [1:0] STATE_PUSH_RX = 2'd1;
  localparam [1:0] STATE_READ_TX = 2'd2;

  reg [1:0] state_q;
  reg [2:0] ctrl_state_q;
  reg [1:0] ctrl_source_q;
  reg [7:0] ctrl_desc_type_q;
  reg [7:0] ctrl_desc_index_q;
  reg [15:0] ctrl_offset_q;
  reg [15:0] ctrl_remaining_q;
  reg ctrl_in_toggle_q;

  reg [1:0] pending_action_q;
  reg [1:0] apply_after_rsp_q;
  reg [6:0] pending_address_q;
  reg pending_configuration_q;

  reg ep1_in_toggle_q;
  reg ep1_out_toggle_q;

  reg [MAX_PACKET*8-1:0] transfer_data_q;
  reg [6:0] transfer_length_q;
  reg [6:0] transfer_index_q;

  wire address_match = (host_req_addr_i == device_address_o);
  wire [FIFO_COUNT_W:0] rx_free = FIFO_DEPTH - rx_fifo_count_i;

  integer i;

  function [15:0] descriptor_length;
    input [7:0] descriptor_type;
    input [7:0] descriptor_index;
    begin
      case (descriptor_type)
        8'h01: descriptor_length = 16'd18;
        8'h02: descriptor_length = 16'd67;
        8'h03: begin
          case (descriptor_index)
            8'd0: descriptor_length = 16'd4;
            8'd1: descriptor_length = 16'd18;
            8'd2: descriptor_length = 16'd26;
            8'd3: descriptor_length = 16'd16;
            default: descriptor_length = 16'd0;
          endcase
        end
        default: descriptor_length = 16'd0;
      endcase
    end
  endfunction

  function [7:0] descriptor_byte;
    input [7:0] descriptor_type;
    input [7:0] descriptor_index;
    input integer offset;
    begin
      descriptor_byte = 8'h00;
      case (descriptor_type)
        8'h01: begin
          case (offset)
             0: descriptor_byte = 8'd18;
             1: descriptor_byte = 8'h01;
             2: descriptor_byte = 8'h00;
             3: descriptor_byte = 8'h02;
             4: descriptor_byte = 8'h02;
             5: descriptor_byte = 8'h00;
             6: descriptor_byte = 8'h00;
             7: descriptor_byte = 8'd64;
             8: descriptor_byte = 8'h09;
             9: descriptor_byte = 8'h12;
            10: descriptor_byte = 8'h01;
            11: descriptor_byte = 8'h00;
            12: descriptor_byte = 8'h00;
            13: descriptor_byte = 8'h01;
            14: descriptor_byte = 8'h01;
            15: descriptor_byte = 8'h02;
            16: descriptor_byte = 8'h03;
            17: descriptor_byte = 8'h01;
            default: descriptor_byte = 8'h00;
          endcase
        end
        8'h02: begin
          case (offset)
             0: descriptor_byte = 8'd9;   1: descriptor_byte = 8'h02;
             2: descriptor_byte = 8'd67;  3: descriptor_byte = 8'd0;
             4: descriptor_byte = 8'd2;   5: descriptor_byte = 8'd1;
             6: descriptor_byte = 8'd0;   7: descriptor_byte = 8'h80;
             8: descriptor_byte = 8'd50;
             9: descriptor_byte = 8'd9;  10: descriptor_byte = 8'h04;
            11: descriptor_byte = 8'd0;  12: descriptor_byte = 8'd0;
            13: descriptor_byte = 8'd1;  14: descriptor_byte = 8'h02;
            15: descriptor_byte = 8'h02; 16: descriptor_byte = 8'h01;
            17: descriptor_byte = 8'd0;
            18: descriptor_byte = 8'd5;  19: descriptor_byte = 8'h24;
            20: descriptor_byte = 8'h00; 21: descriptor_byte = 8'h10;
            22: descriptor_byte = 8'h01;
            23: descriptor_byte = 8'd5;  24: descriptor_byte = 8'h24;
            25: descriptor_byte = 8'h01; 26: descriptor_byte = 8'h00;
            27: descriptor_byte = 8'h01;
            28: descriptor_byte = 8'd4;  29: descriptor_byte = 8'h24;
            30: descriptor_byte = 8'h02; 31: descriptor_byte = 8'h02;
            32: descriptor_byte = 8'd5;  33: descriptor_byte = 8'h24;
            34: descriptor_byte = 8'h06; 35: descriptor_byte = 8'h00;
            36: descriptor_byte = 8'h01;
            37: descriptor_byte = 8'd7;  38: descriptor_byte = 8'h05;
            39: descriptor_byte = 8'h82; 40: descriptor_byte = 8'h03;
            41: descriptor_byte = 8'd8;  42: descriptor_byte = 8'd0;
            43: descriptor_byte = 8'd16;
            44: descriptor_byte = 8'd9;  45: descriptor_byte = 8'h04;
            46: descriptor_byte = 8'd1;  47: descriptor_byte = 8'd0;
            48: descriptor_byte = 8'd2;  49: descriptor_byte = 8'h0A;
            50: descriptor_byte = 8'h00; 51: descriptor_byte = 8'h00;
            52: descriptor_byte = 8'd0;
            53: descriptor_byte = 8'd7;  54: descriptor_byte = 8'h05;
            55: descriptor_byte = 8'h01; 56: descriptor_byte = 8'h02;
            57: descriptor_byte = 8'd64; 58: descriptor_byte = 8'd0;
            59: descriptor_byte = 8'd0;
            60: descriptor_byte = 8'd7;  61: descriptor_byte = 8'h05;
            62: descriptor_byte = 8'h81; 63: descriptor_byte = 8'h02;
            64: descriptor_byte = 8'd64; 65: descriptor_byte = 8'd0;
            66: descriptor_byte = 8'd0;
            default: descriptor_byte = 8'h00;
          endcase
        end
        8'h03: begin
          case (descriptor_index)
            8'd0: begin
              case (offset)
                0: descriptor_byte = 8'd4;
                1: descriptor_byte = 8'h03;
                2: descriptor_byte = 8'h09;
                3: descriptor_byte = 8'h04;
                default: descriptor_byte = 8'h00;
              endcase
            end
            8'd1: begin
              case (offset)
                0: descriptor_byte = 8'd18; 1: descriptor_byte = 8'h03;
                2: descriptor_byte = "S";  3: descriptor_byte = 8'h00;
                4: descriptor_byte = "C";  5: descriptor_byte = 8'h00;
                6: descriptor_byte = "R";  7: descriptor_byte = 8'h00;
                8: descriptor_byte = "1";  9: descriptor_byte = 8'h00;
               10: descriptor_byte = " "; 11: descriptor_byte = 8'h00;
               12: descriptor_byte = "L"; 13: descriptor_byte = 8'h00;
               14: descriptor_byte = "a"; 15: descriptor_byte = 8'h00;
               16: descriptor_byte = "b"; 17: descriptor_byte = 8'h00;
                default: descriptor_byte = 8'h00;
              endcase
            end
            8'd2: begin
              case (offset)
                0: descriptor_byte = 8'd26; 1: descriptor_byte = 8'h03;
                2: descriptor_byte = "S";  3: descriptor_byte = 8'h00;
                4: descriptor_byte = "C";  5: descriptor_byte = 8'h00;
                6: descriptor_byte = "R";  7: descriptor_byte = 8'h00;
                8: descriptor_byte = "1";  9: descriptor_byte = 8'h00;
               10: descriptor_byte = " "; 11: descriptor_byte = 8'h00;
               12: descriptor_byte = "U"; 13: descriptor_byte = 8'h00;
               14: descriptor_byte = "S"; 15: descriptor_byte = 8'h00;
               16: descriptor_byte = "B"; 17: descriptor_byte = 8'h00;
               18: descriptor_byte = " "; 19: descriptor_byte = 8'h00;
               20: descriptor_byte = "C"; 21: descriptor_byte = 8'h00;
               22: descriptor_byte = "D"; 23: descriptor_byte = 8'h00;
               24: descriptor_byte = "C"; 25: descriptor_byte = 8'h00;
                default: descriptor_byte = 8'h00;
              endcase
            end
            8'd3: begin
              case (offset)
                0: descriptor_byte = 8'd16; 1: descriptor_byte = 8'h03;
                2: descriptor_byte = "S";  3: descriptor_byte = 8'h00;
                4: descriptor_byte = "I";  5: descriptor_byte = 8'h00;
                6: descriptor_byte = "M";  7: descriptor_byte = 8'h00;
                8: descriptor_byte = "0";  9: descriptor_byte = 8'h00;
               10: descriptor_byte = "0"; 11: descriptor_byte = 8'h00;
               12: descriptor_byte = "0"; 13: descriptor_byte = 8'h00;
               14: descriptor_byte = "1"; 15: descriptor_byte = 8'h00;
                default: descriptor_byte = 8'h00;
              endcase
            end
            default: descriptor_byte = 8'h00;
          endcase
        end
        default: descriptor_byte = 8'h00;
      endcase
    end
  endfunction

  function [7:0] control_payload_byte;
    input [1:0] source;
    input [7:0] descriptor_type;
    input [7:0] descriptor_index;
    input integer offset;
    begin
      case (source)
        SRC_DESCRIPTOR: control_payload_byte = descriptor_byte(descriptor_type, descriptor_index, offset);
        SRC_CONFIG: control_payload_byte = (offset == 0) ? {7'd0, configured_o} : 8'h00;
        SRC_LINE_CODING: begin
          case (offset)
            0: control_payload_byte = line_coding_rate_o[7:0];
            1: control_payload_byte = line_coding_rate_o[15:8];
            2: control_payload_byte = line_coding_rate_o[23:16];
            3: control_payload_byte = line_coding_rate_o[31:24];
            4: control_payload_byte = line_coding_format_o[7:0];
            5: control_payload_byte = line_coding_format_o[15:8];
            6: control_payload_byte = line_coding_format_o[23:16];
            default: control_payload_byte = 8'h00;
          endcase
        end
        default: control_payload_byte = 8'h00;
      endcase
    end
  endfunction

  function [6:0] packet_length;
    input [15:0] remaining;
    begin
      packet_length = (remaining > MAX_PACKET) ? MAX_PACKET[6:0] : remaining[6:0];
    end
  endfunction

  assign host_req_ready_o = (state_q == STATE_IDLE) && !dev_rsp_valid_o;
  assign tx_fifo_pop_o = (state_q == STATE_READ_TX) && !tx_fifo_empty_i;
  assign rx_fifo_push_o = (state_q == STATE_PUSH_RX) && !rx_fifo_full_i;
  assign rx_fifo_data_o = transfer_data_q[transfer_index_q*8 +: 8];

  always @(posedge clk) begin
    if (!rst_n) begin
      state_q <= STATE_IDLE;
      ctrl_state_q <= CTRL_IDLE;
      ctrl_source_q <= SRC_DESCRIPTOR;
      ctrl_desc_type_q <= 8'h00;
      ctrl_desc_index_q <= 8'h00;
      ctrl_offset_q <= 16'd0;
      ctrl_remaining_q <= 16'd0;
      ctrl_in_toggle_q <= 1'b1;
      pending_action_q <= APPLY_NONE;
      apply_after_rsp_q <= APPLY_NONE;
      pending_address_q <= 7'd0;
      pending_configuration_q <= 1'b0;
      ep1_in_toggle_q <= 1'b0;
      ep1_out_toggle_q <= 1'b0;
      transfer_data_q <= {MAX_PACKET*8{1'b0}};
      transfer_length_q <= 7'd0;
      transfer_index_q <= 7'd0;
      dev_rsp_valid_o <= 1'b0;
      dev_rsp_status_o <= RSP_NONE;
      dev_rsp_data_toggle_o <= 1'b0;
      dev_rsp_length_o <= 7'd0;
      dev_rsp_data_o <= {MAX_PACKET*8{1'b0}};
      device_address_o <= 7'd0;
      configured_o <= 1'b0;
      line_coding_rate_o <= 32'd115200;
      line_coding_format_o <= {8'd8, 8'd0, 8'd0};
      control_line_state_o <= 2'b00;
      event_reset_o <= 1'b0;
      event_configured_o <= 1'b0;
      event_setup_o <= 1'b0;
      event_rx_o <= 1'b0;
      event_tx_empty_o <= 1'b0;
    end else begin
      event_reset_o <= 1'b0;
      event_configured_o <= 1'b0;
      event_setup_o <= 1'b0;
      event_rx_o <= 1'b0;
      event_tx_empty_o <= 1'b0;

      if (dev_rsp_valid_o && dev_rsp_ready_i) begin
        dev_rsp_valid_o <= 1'b0;
        if (apply_after_rsp_q == APPLY_ADDRESS)
          device_address_o <= pending_address_q;
        else if (apply_after_rsp_q == APPLY_CONFIG) begin
          configured_o <= pending_configuration_q;
          event_configured_o <= pending_configuration_q;
          ep1_in_toggle_q <= 1'b0;
          ep1_out_toggle_q <= 1'b0;
        end
        apply_after_rsp_q <= APPLY_NONE;
      end

      if (usb_bus_reset_i) begin
        state_q <= STATE_IDLE;
        ctrl_state_q <= CTRL_IDLE;
        pending_action_q <= APPLY_NONE;
        apply_after_rsp_q <= APPLY_NONE;
        device_address_o <= 7'd0;
        configured_o <= 1'b0;
        ep1_in_toggle_q <= 1'b0;
        ep1_out_toggle_q <= 1'b0;
        dev_rsp_valid_o <= 1'b0;
        event_reset_o <= 1'b1;
      end else if (state_q == STATE_PUSH_RX) begin
        if (!rx_fifo_full_i) begin
          if (transfer_index_q + 1'b1 == transfer_length_q) begin
            state_q <= STATE_IDLE;
            dev_rsp_valid_o <= 1'b1;
            dev_rsp_status_o <= RSP_ACK;
            dev_rsp_length_o <= 7'd0;
            dev_rsp_data_toggle_o <= 1'b0;
            ep1_out_toggle_q <= ~ep1_out_toggle_q;
            event_rx_o <= 1'b1;
          end else begin
            transfer_index_q <= transfer_index_q + 1'b1;
          end
        end
      end else if (state_q == STATE_READ_TX) begin
        if (!tx_fifo_empty_i) begin
          dev_rsp_data_o[transfer_index_q*8 +: 8] <= tx_fifo_data_i;
          if (transfer_index_q + 1'b1 == transfer_length_q) begin
            state_q <= STATE_IDLE;
            dev_rsp_valid_o <= 1'b1;
            dev_rsp_status_o <= RSP_DATA;
            dev_rsp_length_o <= transfer_length_q;
            dev_rsp_data_toggle_o <= ep1_in_toggle_q;
            ep1_in_toggle_q <= ~ep1_in_toggle_q;
            if (tx_fifo_count_i == 1)
              event_tx_empty_o <= 1'b1;
          end else begin
            transfer_index_q <= transfer_index_q + 1'b1;
          end
        end
      end else if (host_req_valid_i && host_req_ready_o) begin
        dev_rsp_data_o <= {MAX_PACKET*8{1'b0}};
        dev_rsp_length_o <= 7'd0;
        dev_rsp_data_toggle_o <= 1'b0;
        dev_rsp_status_o <= RSP_NONE;
        dev_rsp_valid_o <= 1'b1;

        if (!enable_i || !address_match) begin
          dev_rsp_status_o <= RSP_NONE;
        end else if (host_req_kind_i == REQ_SETUP && host_req_ep_i == 0 && host_req_length_i == 8) begin
          event_setup_o <= 1'b1;
          dev_rsp_status_o <= RSP_ACK;
          ctrl_offset_q <= 16'd0;
          ctrl_in_toggle_q <= 1'b1;
          pending_action_q <= APPLY_NONE;

          if (host_req_data_i[15:8] == 8'h06 && host_req_data_i[7:0] == 8'h80 &&
              descriptor_length(host_req_data_i[31:24], host_req_data_i[23:16]) != 0) begin
            ctrl_state_q <= CTRL_DATA_IN;
            ctrl_source_q <= SRC_DESCRIPTOR;
            ctrl_desc_type_q <= host_req_data_i[31:24];
            ctrl_desc_index_q <= host_req_data_i[23:16];
            if (host_req_data_i[63:48] < descriptor_length(host_req_data_i[31:24], host_req_data_i[23:16]))
              ctrl_remaining_q <= host_req_data_i[63:48];
            else
              ctrl_remaining_q <= descriptor_length(host_req_data_i[31:24], host_req_data_i[23:16]);
          end else if (host_req_data_i[15:8] == 8'h05 && host_req_data_i[7:0] == 8'h00 &&
                       host_req_data_i[63:48] == 0) begin
            ctrl_state_q <= CTRL_STATUS_IN;
            pending_action_q <= APPLY_ADDRESS;
            pending_address_q <= host_req_data_i[22:16];
          end else if (host_req_data_i[15:8] == 8'h09 && host_req_data_i[7:0] == 8'h00 &&
                       host_req_data_i[63:48] == 0) begin
            ctrl_state_q <= CTRL_STATUS_IN;
            pending_action_q <= APPLY_CONFIG;
            pending_configuration_q <= (host_req_data_i[23:16] != 0);
          end else if (host_req_data_i[15:8] == 8'h08 && host_req_data_i[7:0] == 8'h80 &&
                       host_req_data_i[63:48] >= 1) begin
            ctrl_state_q <= CTRL_DATA_IN;
            ctrl_source_q <= SRC_CONFIG;
            ctrl_remaining_q <= 16'd1;
          end else if (host_req_data_i[15:8] == 8'h20 && host_req_data_i[7:0] == 8'h21 &&
                       host_req_data_i[63:48] == 7) begin
            ctrl_state_q <= CTRL_DATA_OUT;
          end else if (host_req_data_i[15:8] == 8'h21 && host_req_data_i[7:0] == 8'hA1 &&
                       host_req_data_i[63:48] >= 7) begin
            ctrl_state_q <= CTRL_DATA_IN;
            ctrl_source_q <= SRC_LINE_CODING;
            ctrl_remaining_q <= 16'd7;
          end else if (host_req_data_i[15:8] == 8'h22 && host_req_data_i[7:0] == 8'h21 &&
                       host_req_data_i[63:48] == 0) begin
            ctrl_state_q <= CTRL_STATUS_IN;
            control_line_state_o <= host_req_data_i[17:16];
          end else begin
            ctrl_state_q <= CTRL_STALL;
          end
        end else if (host_req_kind_i == REQ_IN) begin
          if (host_req_ep_i == 0) begin
            case (ctrl_state_q)
              CTRL_DATA_IN: begin
                dev_rsp_status_o <= RSP_DATA;
                dev_rsp_data_toggle_o <= ctrl_in_toggle_q;
                dev_rsp_length_o <= packet_length(ctrl_remaining_q);
                for (i = 0; i < MAX_PACKET; i = i + 1)
                  if (i < packet_length(ctrl_remaining_q))
                    dev_rsp_data_o[i*8 +: 8] <= control_payload_byte(
                      ctrl_source_q, ctrl_desc_type_q, ctrl_desc_index_q, ctrl_offset_q + i);
                ctrl_in_toggle_q <= ~ctrl_in_toggle_q;
                if (ctrl_remaining_q <= MAX_PACKET) begin
                  ctrl_remaining_q <= 16'd0;
                  ctrl_state_q <= CTRL_STATUS_OUT;
                end else begin
                  ctrl_remaining_q <= ctrl_remaining_q - MAX_PACKET;
                  ctrl_offset_q <= ctrl_offset_q + MAX_PACKET;
                end
              end
              CTRL_STATUS_IN: begin
                dev_rsp_status_o <= RSP_DATA;
                dev_rsp_data_toggle_o <= 1'b1;
                dev_rsp_length_o <= 7'd0;
                apply_after_rsp_q <= pending_action_q;
                pending_action_q <= APPLY_NONE;
                ctrl_state_q <= CTRL_IDLE;
              end
              CTRL_STALL: dev_rsp_status_o <= RSP_STALL;
              default: dev_rsp_status_o <= RSP_NAK;
            endcase
          end else if (host_req_ep_i == 1) begin
            if (!configured_o)
              dev_rsp_status_o <= RSP_NAK;
            else if (tx_fifo_empty_i)
              dev_rsp_status_o <= RSP_NAK;
            else begin
              dev_rsp_valid_o <= 1'b0;
              transfer_length_q <= (tx_fifo_count_i > MAX_PACKET) ? MAX_PACKET[6:0] : tx_fifo_count_i[6:0];
              transfer_index_q <= 7'd0;
              state_q <= STATE_READ_TX;
            end
          end else begin
            dev_rsp_status_o <= RSP_NAK;
          end
        end else if (host_req_kind_i == REQ_OUT) begin
          if (host_req_ep_i == 0) begin
            if (ctrl_state_q == CTRL_DATA_OUT && host_req_length_i == 7) begin
              dev_rsp_status_o <= RSP_ACK;
              if (host_req_data_toggle_i == 1'b1) begin
                line_coding_rate_o <= host_req_data_i[31:0];
                line_coding_format_o <= {host_req_data_i[55:48], host_req_data_i[47:40], host_req_data_i[39:32]};
                ctrl_state_q <= CTRL_STATUS_IN;
              end
            end else if (ctrl_state_q == CTRL_STATUS_OUT && host_req_length_i == 0) begin
              dev_rsp_status_o <= RSP_ACK;
              ctrl_state_q <= CTRL_IDLE;
            end else if (ctrl_state_q == CTRL_STALL) begin
              dev_rsp_status_o <= RSP_STALL;
            end else begin
              dev_rsp_status_o <= RSP_NAK;
            end
          end else if (host_req_ep_i == 1) begin
            if (!configured_o) begin
              dev_rsp_status_o <= RSP_NAK;
            end else if (host_req_data_toggle_i != ep1_out_toggle_q) begin
              dev_rsp_status_o <= RSP_ACK;
            end else if (host_req_length_i == 0) begin
              dev_rsp_status_o <= RSP_ACK;
              ep1_out_toggle_q <= ~ep1_out_toggle_q;
            end else if (host_req_length_i <= MAX_PACKET && host_req_length_i <= rx_free) begin
              dev_rsp_valid_o <= 1'b0;
              transfer_data_q <= host_req_data_i;
              transfer_length_q <= host_req_length_i;
              transfer_index_q <= 7'd0;
              state_q <= STATE_PUSH_RX;
            end else begin
              dev_rsp_status_o <= RSP_NAK;
            end
          end else begin
            dev_rsp_status_o <= RSP_STALL;
          end
        end else begin
          dev_rsp_status_o <= RSP_STALL;
        end
      end
    end
  end

endmodule

`default_nettype wire
