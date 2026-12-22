// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Unsatisfied constraints of a class with a solve...before are reported as without it

class Unsat;
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint c_ten {a + b == 10;}
  constraint c_eleven {a + b == 11;}
  constraint c_order {solve a before b;}
endclass

class Sat;
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint c_ten {a + b == 10;}
  constraint c_order {solve a before b;}
endclass

class Holder;
  rand Unsat h;
  function new;
    h = new;
  endfunction
endclass

module t;
  initial begin
    automatic Unsat u = new;
    automatic Sat s = new;
    automatic Holder o = new;
    int ok;
    repeat (2) begin
      ok = u.randomize();
      `checkd(ok, 0);
    end
    repeat (5) begin
      ok = s.randomize();
      `checkd(ok, 1);
      `checkd(s.a + s.b, 10);
    end
    ok = s.randomize() with {a + b == 3;};
    `checkd(ok, 0);
    ok = o.randomize();
    `checkd(ok, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
