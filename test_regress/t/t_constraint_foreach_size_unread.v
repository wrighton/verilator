// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The items of a foreach over a queue the solve sizes hold once for each element it is given,
// whatever they read (IEEE 1800-2023 18.5.8.1)
class Unread;
  rand bit [7:0] q[$];
  rand bit [7:0] w;
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {foreach (q[i]) w == 5;}
endclass

class IndexOnly;
  rand bit [7:0] q[$];
  rand int v;
  constraint c_size {q.size() inside {[0 : 3]};}
  constraint c_each {
    v inside {[0 : 9]};
    foreach (q[i]) v > i;
  }
endclass

module t;
  initial begin
    automatic Unread u = new;
    automatic IndexOnly x = new;
    automatic int unheld = 0;
    for (int i = 0; i < 200; ++i) begin
      `checkd(u.randomize(), 1);
      if (u.q.size() != 0) `checkd(u.w, 5)
      else if (u.w != 5)++unheld;
      `checkd(x.randomize(), 1);
      if (x.q.size() != 0) `checkd(x.v >= x.q.size(), 1'b1)
    end
    // With no element, the items hold for none, so do not hold the values
    `checkd(unheld > 0, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
