// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A read through an argument passed by reference, before and after a write to the variable it
// refers to under its own name, reads the value written (IEEE 1800-2023 13.5.2)
package P;
  int x;
endpackage

module t;
  int ua[4];
  int i1;
  class C;
    static function int pkgVar(const ref int r);
      int a;
      int b;
      a = r;
      P::x = 11;
      b = r;
      pkgVar = a * 100 + b;
    endfunction
    static function int moduleElem(ref int a1[4]);
      int a;
      int b;
      a = a1[i1];
      ua[i1] = 7;
      b = a1[i1];
      moduleElem = a * 100 + b;
    endfunction
    static task pkgTask(const ref int r, output int o);
      int a;
      int b;
      a = r;
      P::x = 13;
      b = r;
      #1;
      o = a * 100 + b;
    endtask
  endclass
  initial begin
    int s;
    P::x = 3;
    `checkd(C::pkgVar(P::x), 311);
    i1 = 2;
    ua = '{0, 0, 5, 0};
    `checkd(C::moduleElem(ua), 507);
    P::x = 3;
    C::pkgTask(P::x, s);
    `checkd(s, 313);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
