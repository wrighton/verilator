// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable written by a blocking assignment in a function that is not inlined, called by
// clocked logic, and by a nonblocking assignment in another process: the function referencing
// the module variable is reported as before
module m #(
    parameter int P = 0
) (
    input logic clk,
    input logic a,
    input logic d,
    output logic [1:0] xo,
    output logic [1:0] r
);
  logic [1:0] x = 2'b00;
  function automatic void fw(input logic v);
    /*verilator no_inline_task*/
    x[0] = v;
  endfunction
  if (P == 0) begin : g_func
    always @(posedge clk) begin
      fw(a);
      r = x;
    end
  end
  else begin : g_direct
    always @(posedge clk) begin
      x[0] = a;
      r = x;
    end
  end
  always @(posedge clk) x[0] <= d;
  always @(posedge clk) x[1] <= a ^ d;
  assign xo = x;
endmodule
module t;
  logic clk = 1'b0;
  logic a = 1'b0;
  logic d = 1'b0;
  logic [1:0] x0, x1, r0, r1;
  m #(
      .P(0)
  ) m0 (
      .clk(clk),
      .a(a),
      .d(d),
      .xo(x0),
      .r(r0)
  );
  task automatic step(logic na, logic nd, logic [1:0] exp_r, logic [1:0] exp_x);
    a = na;
    d = nd;
    #1;
    clk = 1'b1;
    #1;
    if (r0 !== exp_r) $fatal(1, "m0 r: got %b, expected %b", r0, exp_r);
    if (x0 !== exp_x) $fatal(1, "m0 x: got %b, expected %b", x0, exp_x);
    clk = 1'b0;
    #1;
  endtask
  initial begin
    // r = {old x[1], a}; then the NBAs give x = {a ^ d, d}
    step(1'b1, 1'b0, 2'b01, 2'b10);
    step(1'b0, 1'b1, 2'b10, 2'b11);
    step(1'b1, 1'b1, 2'b11, 2'b01);
    step(1'b0, 1'b0, 2'b00, 2'b00);
    $info("PASSED");
    $finish;
  end
endmodule
