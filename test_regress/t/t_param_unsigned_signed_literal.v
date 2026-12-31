// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unsigned parameter given a signed literal with its top bit set is not negative

module sub #(
    parameter bit [7:0] P = 8'shd4,
    parameter logic [3:0] Q = 4'sh9
);
  localparam bit [7:0] L = 8'shd4;
  logic [P:0] sized;
  logic [255:0] wide;
  logic [15:0] vec;
  logic [1:0][15:0] packed2;
  int zero = 0;
  bit done = 1'b0;
  initial begin
    sized = '0;
    wide = '0;
    vec = '0;
    packed2 = '0;
    sized[P] = 1'b1;
    `checkd($countones(sized), 1);
    `checkd(sized[P], 1'b1);
    wide[P] = 1'b1;
    wide[L-:4] = 4'hf;
    `checkd(wide[212], 1'b1);
    `checkd(wide[209], 1'b1);
    `checkd($countones(wide), 4);
    vec[Q] = 1'b1;
    `checkd(vec, 16'h0200);
    packed2[1][Q] = 1'b1;
    packed2[zero][Q+:2] = 2'b11;
    `checkd(packed2, 32'h0200_0600);
    `checkd(packed2[zero][Q], 1'b1);
    `checkd(P > 100, 1'b1);
    done = 1'b1;
  end
endmodule

module t (
    input clk
);
  sub u ();
  sub #(.P(8'shd4), .Q(4'sh9)) given ();
  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 2) begin
      `checkd($left(u.sized), 212);
      `checkd(u.done, 1'b1);
      `checkd(given.done, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
