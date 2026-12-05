// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

class Cls;
  rand int x;
  constraint c_range {x > 1 && x < 100;}
endclass

module sub;
  function automatic int plus1(int k);
    return k + 1;
  endfunction
endmodule

module t;
  sub s ();

  int base = 3;
  int calls = 0;

  function automatic int lim(int k);
    return k + base;
  endfunction

  function int getBase;
    return base;
  endfunction

  function static int count(int k);
    calls = calls + 1;
    return k;
  endfunction

  initial begin
    Cls o;
    int i;
    int seen;
    o = new;
    seen = 0;
    for (int k = 0; k < 20; ++k) begin
      i = o.randomize() with {x < lim(k);};
      `checkd(i, 1);
      if (o.x >= k + base) `stop;
      i = o.randomize() with {x == count(k) + 2;};
      `checkd(i, 1);
      `checkd(o.x, k + 2);
      i = o.randomize() with {x inside {s.plus1(k), lim(lim(k))};};
      `checkd(i, 1);
      if (o.x != k + 1 && o.x != k + 6) `stop;
    end
    `checkd(calls, 20);
    // Function result is evaluated before the solve and may be infeasible
    i = o.randomize() with {x == count(1);};
    `checkd(i, 0);
    `checkd(calls, 21);
    base = 5;
    repeat (20) begin
      i = o.randomize() with {x < getBase();};
      `checkd(i, 1);
      seen |= 1 << o.x;
      if (o.x >= 5) `stop;
    end
    `checkd(seen[4:2], 3'b111);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
