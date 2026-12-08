// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk
);
  int cyc = 0;
  int v;
  int n;
  bit [1:0] mw;
  wire a = cyc == 2;
  wire b = cyc % 3 == 0;

  always @(posedge clk) cyc <= cyc + 1;

  // A match item may assign only a local variable (IEEE 1800-2023 16.6)
  cover property (@(posedge clk) a ##1 (b [-> 1], v = cyc) [* 2]);
  cover property (@(posedge clk) (b, v++));
  cover property (@(posedge clk) (b [-> 1], v = cyc)) n++;

  // Reported for the variable, not for the index temporary of an impure index
  function automatic bit pick_idx(const ref int x);
    return x[0];
  endfunction
  cover property (@(posedge clk) (a, mw[pick_idx(cyc)] += 1'b1));

  sequence s_items;
    int lv;
    (b,
    lv = cyc
    ,
    v = lv
    );
  endsequence
  cover property (@(posedge clk) s_items ##1 b);
endmodule
