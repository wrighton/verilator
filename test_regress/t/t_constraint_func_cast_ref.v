// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A cast of a random variable connected to a const ref argument of a function in a constraint,
// a non-standard extension (IEEE 1800-2023 13.5.2); the constraint still depends on the variable.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class C;
  rand int x;
  rand int y;
  function int f(const ref int a);
    return a;
  endfunction
  constraint c {
    x inside {[1 : 9]};
    y == f(int'(x));
  }
endclass

module t;
  initial begin
    C c;
    int ok;
    c = new;
    repeat (8) begin
      ok = c.randomize();
      `checkd(ok, 1);
      `checkd(c.y, c.x);
    end
    repeat (8) begin
      ok = c.randomize() with {y == f(int'(x));};
      `checkd(ok, 1);
      `checkd(c.y, c.x);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
