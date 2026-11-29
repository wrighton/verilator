// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Concurrent assertions that hold by their parameters or ports leave no action to run in the
// Reactive region, as an assertion of the same instance failing does

module fifo #(
    parameter int FLOP_BASED = 1
) (
    input logic clk,
    input logic en,
    input logic [3:0] a,
    output int fails
);
  // Holds for FLOP_BASED == 1, or en low
  assert property (@(posedge clk) ~en | (FLOP_BASED == 1))
  else $error("Feature not implemented yet");
  // Holds for any a
  // verilator lint_off UNSIGNED
  assert property (@(posedge clk) en |-> (a >= 4'b0))
  else $error("Overflow");
  // verilator lint_on UNSIGNED
  // Fails when a is 5
  assert property (@(posedge clk) a != 4'd5)
  else ++fails;
endmodule

module t (
    input clk
);
  int cyc = 0;
  logic [3:0] a = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= a + 4'd1;
  end

  int fails0, fails1;
  fifo #(.FLOP_BASED(1)) u0 (
      .clk(clk),
      .en(1'b1),
      .a(a),
      .fails(fails0)
  );
  fifo #(.FLOP_BASED(0)) u1 (
      .clk(clk),
      .en(1'b0),
      .a(a),
      .fails(fails1)
  );

  always @(negedge clk) begin
    if (cyc == 40) begin
      // a is 5 on 3 of the 40 ticks
      `checkd(fails0, 3);
      `checkd(fails1, 3);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
