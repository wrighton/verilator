// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Counting the matches of a cover sequence, or the passes of a cover property, does not run its
// sequence match items again (IEEE 1800-2023 16.10): the subroutine of the last match item runs
// once per match, with the value the first one assigned to the local variable one tick before
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  int x = 0;
  int good = 0;
  int bad = 0;
  int covers = 0;
  int prop_good = 0;
  int prop_bad = 0;
  int prop_covers = 0;

  function automatic void fin(int v, int want);
    if (v == want) ++good;
    else ++bad;
  endfunction
  function automatic void prop_fin(int v, int want);
    if (v == want) ++prop_good;
    else ++prop_bad;
  endfunction

  sequence s_cap;
    int v;
    (1, v = x) ##1 (1, fin(v, x - 10));
  endsequence
  cover sequence (@(posedge clk) s_cap) covers++;
  sequence s_prop_cap;
    int v;
    (1, v = x) ##1 (1, prop_fin(v, x - 10));
  endsequence
  cover property (@(posedge clk) s_prop_cap) prop_covers++;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    x <= x + 10;
  end
  always @(negedge clk) begin
    if (cyc == 20) begin
      `checkd(bad, 0);
      `checkd(good, 19);
      `checkd(covers, 19);
      `checkd(prop_bad, 0);
      `checkd(prop_good, 19);
      `checkd(prop_covers, 19);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
