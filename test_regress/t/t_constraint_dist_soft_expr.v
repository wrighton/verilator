// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Rows from Kristof Marien's t_constraint_dist_stats / t_constraint_dist_indep: a soft dist, here of
// an expression, which the solver path lowers, keeps its weights, and is dropped whole when it
// conflicts or is disabled
class SoftDist;
  rand bit [7:0] x, offset;
  int unsigned weight = 40;
  constraint c {
    offset == 0;
    soft (x + offset) dist {8'd3 := weight, 8'd9 := 1};
  }
endclass

class SoftDropped;
  rand bit [2:0] offset, dropped, retained;
  constraint c {
    offset == 0;
    dropped == 5;
    soft (dropped + offset) dist {3'd3 := 1};
    soft (retained + offset) dist {3'd5 := 1};
  }
endclass

module t;
  initial begin
    automatic SoftDist sd = new;
    automatic SoftDropped dr = new;
    automatic int favored = 0;
    automatic int ok;
    sd.srandom(143);
    repeat (64) begin
      ok = sd.randomize();
      `checkd(ok, 1);
      `checkd((sd.x inside {8'd3, 8'd9}), 1'b1);
      favored += int'(sd.x == 8'd3);
    end
    // 40:1 weights, 62.4 of 64 expected
    `checkd(favored >= 56, 1'b1);
    ok = sd.randomize() with {x == 7;};
    `checkd(ok, 1);
    `checkd(sd.x, 7);
    ok = sd.randomize() with {disable soft x; x == 8;};
    `checkd(ok, 1);
    `checkd(sd.x, 8);
    for (int call = 0; call < 2; ++call) begin
      if (call == 0) ok = dr.randomize();
      else ok = dr.randomize() with {disable soft dropped;};
      `checkd(ok, 1);
      `checkd(dr.dropped, 3'd5);
      `checkd(dr.retained, 3'd5);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
