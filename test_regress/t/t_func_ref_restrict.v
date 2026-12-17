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
  int a;
  int count;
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
    task instTask(const ref int r, input int k, output int o);
      int a;
      if (k != 0) begin
        a = r;
        P::x = 13;
        o = a * 100 + r;
        #1;
        if (k == 5) $stop;
        if (k == 6) $stop;
      end
    endtask
    // Never called with the variable it writes, so it may still assume no aliasing
    static function int noAlias(const ref int r, input int n);
      int s;
      s = 0;
      for (int i = 0; i < n; ++i) begin
        s += r;
        ++count;
      end
      return s;
    endfunction
  endclass
  initial begin
    C c;
    int s;
    P::x = 3;
    s = C::pkgVar(P::x);
    `checkd(s, 311);
    i1 = 2;
    ua = '{0, 0, 5, 0};
    s = C::moduleElem(ua);
    `checkd(s, 507);
    c = new;
    P::x = 3;
    c.instTask(P::x, 1, s);
    `checkd(s, 313);
    a = 2;
    s = C::noAlias(a, 5);
    `checkd(s, 10);
    `checkd(count, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
