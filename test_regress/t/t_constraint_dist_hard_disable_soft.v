// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Rows from Kristof Marien's t_constraint_dist_stats: a hard dist, here of an expression per
// element, which the solver path lowers, keeps its weights under a disable soft that names it
class HardForeach;
  rand bit [127:0] values;
  rand bit offset;
  constraint c {
    offset == 0;
    foreach (values[i]) (values[i] ^ offset) dist {1'b1 := 32'd9, 1'b0 := 32'd1};
  }
endclass

module t;
  initial begin
    for (int mode = 0; mode < 2; ++mode) begin
      automatic HardForeach obj = new;
      automatic int heavy = 0;
      automatic int ok;
      obj.srandom(780);
      repeat (6) begin
        if (mode == 0) ok = obj.randomize();
        else ok = obj.randomize() with {disable soft values;};
        `checkd(ok, 1);
        `checkd(obj.offset, 1'b0);
        heavy += $countones(obj.values);
      end
      // 9:1 weights, 691 of 768 expected
      `checkd((heavy inside {[640:747]}), 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
