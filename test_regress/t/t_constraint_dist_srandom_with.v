// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects seeded alike draw the same values of a dist in a with clause, whatever other random
// calls come between (IEEE 1800-2023 18.14)

class WithDist;
  rand bit [14:0] x;
  rand bit [6:0] y;
  constraint c_y {y dist {[3 : 9] := 1, 7'h40 :/ 2};}
endclass

class WithArgs;
  bit [9:0] n;
  bit [6:0] m;
endclass

module t;
  initial begin
    automatic WithDist d1 = new, d2 = new;
    automatic WithArgs a1 = new, a2 = new;
    int ok1, ok2;
    d1.srandom(4);
    d2.srandom(4);
    a1.srandom(15);
    a2.srandom(15);
    repeat (20) begin
      ok1 = d1.randomize() with {x dist {0 := 1, [1 : 900] :/ 3, 901 := 1};};
      void'($urandom);
      ok2 = d2.randomize() with {x dist {0 := 1, [1 : 900] :/ 3, 901 := 1};};
      `checkd(ok1, 1);
      `checkd(ok2, 1);
      `checkd(d1.x, d2.x);
      `checkd(d1.y, d2.y);
      ok1 = a1.randomize(n, m) with {
        m dist {[3 : 9] := 1, 7'h40 :/ 2};
        n dist {0 := 1, [1 : 1000] :/ 3, 1001 := 1};
      };
      void'($urandom);
      ok2 = a2.randomize(n, m) with {
        m dist {[3 : 9] := 1, 7'h40 :/ 2};
        n dist {0 := 1, [1 : 1000] :/ 3, 1001 := 1};
      };
      `checkd(ok1, 1);
      `checkd(ok2, 1);
      `checkd(a1.n, a2.n);
      `checkd(a1.m, a2.m);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
