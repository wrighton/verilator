// DESCRIPTION: Verilator: Random array sizes without an upper bound do not get large
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

class Unbounded;
  rand bit r;
  rand int a[];
  constraint c {r -> a.size() > 2;}
endclass

class Bounded;
  rand bit r;
  rand int a[];
  constraint c {r -> a.size() > 2; a.size() < 3000;}
endclass

module t;

  initial begin
    automatic Unbounded u = new;
    automatic Bounded b = new;
    automatic int ok;
    automatic int upper = 0;

    // A size without an upper bound is not drawn from all 31 bits
    repeat (200) begin
      u.a = new[4];
      ok = u.randomize();
      `checkd(ok, 1);
      if (u.r) `check_range(u.a.size(), 3, 1024);
    end

    // A size with an upper bound is drawn from all it may have
    repeat (60) begin
      b.a = new[4];
      ok = b.randomize() with {r == 1;};
      `checkd(ok, 1);
      `check_range(b.a.size(), 3, 2999);
      if (b.a.size() >= 1500) upper++;
    end
    `check_range(upper, 12, 48);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
