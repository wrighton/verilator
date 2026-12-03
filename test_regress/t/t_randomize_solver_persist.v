// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Calls whose constraints are mostly the same, as with a solver keeping them across calls

class Pkt;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [3:0] k;
  int lim = 200;  // State read by the constraints, changing between calls
  constraint c_ab {
    a < b;
    b < 8'(lim);
  }
  constraint c_k {k inside {[2 : 9]};}
  constraint c_soft {soft a == 8'd3;}
  constraint c_order {solve k before a;}
endclass

// A cycle of randc values that ends and starts again
class Cyc;
  randc bit [2:0] r;
  rand bit [4:0] x;
  constraint c_x {x > 5'(r);}
endclass

// Soft constraints, some of which conflict
class Softs;
  rand bit [5:0] v[6];
  constraint c_lo {foreach (v[i]) v[i] < 6'd40;}
  constraint c_s {
    soft v[0] == 6'd50;  // Dropped: conflicts with c_lo
    soft v[1] == 6'd7;
    soft v[2] == v[1] + 6'd1;
    soft v[3] == 6'd45;  // Dropped
    soft v[4] == v[2];
    soft v[5] != v[4];
  }
endclass

module t;
  initial begin
    automatic Pkt p = new;
    automatic Cyc c = new;
    automatic Softs s = new;
    automatic int hash = 0;
    int randomize_result;
    int seen;
    for (int i = 0; i < 60; ++i) begin
      // A new object every few calls, and changing state
      if (i % 7 == 0) p = new;
      p.lim = 100 + i;
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.a < p.b && p.b < 8'(p.lim), 1);
      `checkd(p.k inside {[2 : 9]}, 1);
      `checkd(p.a, 3);
      hash = hash * 31 + int'(p.b) + 7 * int'(p.k);
    end
    for (int cycle = 0; cycle < 3; ++cycle) begin
      seen = 0;
      repeat (8) begin
        randomize_result = c.randomize();
      `checkd(randomize_result, 1);
        `checkd(c.x > 5'(c.r), 1);
        seen |= 1 << c.r;
        hash = hash * 31 + int'(c.r);
      end
      `checkd(seen, 255);
    end
    repeat (10) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      foreach (s.v[i]) `checkd(s.v[i] < 40, 1);
      `checkd(s.v[1], 7);
      `checkd(s.v[2], 8);
      `checkd(s.v[4], 8);
      `checkd(s.v[5] != 8, 1);
      hash = hash * 31 + int'(s.v[0]) + int'(s.v[3]);
    end
    $display("HASH %0d", hash);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
