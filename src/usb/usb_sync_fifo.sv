`timescale 1ns/1ps
`default_nettype none

module usb_sync_fifo #(
  parameter integer DEPTH = 128,
  parameter integer WIDTH = 8,
  parameter integer COUNT_W = $clog2(DEPTH + 1),
  parameter integer PTR_W = $clog2(DEPTH)
)(
  input  wire                 clk,
  input  wire                 rst_n,
  input  wire                 clear_i,
  input  wire                 push_i,
  input  wire [WIDTH-1:0]     push_data_i,
  input  wire                 pop_i,
  output wire [WIDTH-1:0]     pop_data_o,
  output wire                 empty_o,
  output wire                 full_o,
  output wire [COUNT_W-1:0]   count_o
);

  reg [WIDTH-1:0] mem [0:DEPTH-1];
  reg [PTR_W-1:0] wr_ptr_q;
  reg [PTR_W-1:0] rd_ptr_q;
  reg [COUNT_W-1:0] count_q;

  wire do_push = push_i && !full_o;
  wire do_pop  = pop_i  && !empty_o;

  assign pop_data_o = mem[rd_ptr_q];
  assign empty_o = (count_q == 0);
  assign full_o  = (count_q == DEPTH);
  assign count_o = count_q;

  always @(posedge clk) begin
    if (!rst_n || clear_i) begin
      wr_ptr_q <= {PTR_W{1'b0}};
      rd_ptr_q <= {PTR_W{1'b0}};
      count_q  <= {COUNT_W{1'b0}};
    end else begin
      if (do_push) begin
        mem[wr_ptr_q] <= push_data_i;
        if (wr_ptr_q == DEPTH-1)
          wr_ptr_q <= {PTR_W{1'b0}};
        else
          wr_ptr_q <= wr_ptr_q + 1'b1;
      end

      if (do_pop) begin
        if (rd_ptr_q == DEPTH-1)
          rd_ptr_q <= {PTR_W{1'b0}};
        else
          rd_ptr_q <= rd_ptr_q + 1'b1;
      end

      case ({do_push, do_pop})
        2'b10: count_q <= count_q + 1'b1;
        2'b01: count_q <= count_q - 1'b1;
        default: count_q <= count_q;
      endcase
    end
  end

endmodule

`default_nettype wire
