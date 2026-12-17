// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Statements reading through an argument passed by reference and writing the variable it refers
// to under its own name keep their order when conditionals are merged (IEEE 1800-2023 13.5.2)
module t;
  int ua[4];
  int g;
  int i0;
  int i1;
  int obs;
  int obs2;
  bit c;
  class C;
    // Guarded reads of an element, either side of a store to the array under its own name
    static function void elem(ref int a1[4]);
      obs = a1[i1];
      ua[i0] = 7;
      obs = a1[i1];
    endfunction
    // Conditional reads either side of a store to the variable under its own name
    static function void cond(const ref int a);
      if (c) obs = a;
      g = 7;
      if (c) obs2 = a;
    endfunction
    // A store through the argument, then a read of the element it refers to
    static function void store(ref int a);
      ua[i1] = 3;
      a = 5;
      obs = ua[i1];
    endfunction
    // The same in a method of an object
    function void elemMethod(const ref int a1[4]);
      obs = a1[i1];
      ua[i0] = 9;
      obs2 = a1[i1];
    endfunction
  endclass
  initial begin
    C o;
    i0 = 2;
    i1 = 2;
    c = 1'b1;
    ua = '{0, 0, 0, 0};
    C::elem(ua);
    `checkd(obs, 7);
    g = 3;
    C::cond(g);
    `checkd(obs, 3);
    `checkd(obs2, 7);
    ua = '{0, 0, 0, 0};
    C::store(ua[2]);
    `checkd(obs, 5);
    o = new;
    ua = '{0, 0, 4, 0};
    o.elemMethod(ua);
    `checkd(obs, 4);
    `checkd(obs2, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
