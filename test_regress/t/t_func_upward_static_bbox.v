// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// With unsupported constructs black boxed, an upward name through a function of the module
// instantiating it reads and writes a variable of its own

module sub;
  int r;
  initial begin
    #1;
    r = f.x;
    f.x = 9;
    `checkd(r, 0);
    `checkd(f.x, 9);
  end
endmodule

module t;
  sub u ();
  function int f();
    static int x = 3;
    return x;
  endfunction
  initial begin
    #2;
    `checkd(f.x, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
