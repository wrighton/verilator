// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods calling each other, one through a handle, the first of them reached by a call from
// another method
class C;
  C other;
  function int entry(int x);
    return first(x);
  endfunction
  function int first(int x);
    if (x <= 0) return 0;
    return second(x) + 1;
  endfunction
  function int second(int x);
    return other.third(x);
  endfunction
  function int third(int x);
    return first(x - 1);
  endfunction
endclass

module t;
  initial begin
    automatic C c = new;
    c.other = c;
    `checkd(c.entry(4), 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
