// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The parameter port default of a nested class template names a class scope that an enclosing
// class's base declares as the same class, while the template's body declares a member of that
// name, with and without 'extends'

class Holder;
  class Item #(
      int N = 1
  );
    localparam int W = N + 200;
    bit [W-1:0] v;
  endclass
endclass

typedef Holder scope_pkg;

class Base #(
    type T = int
);
  typedef Holder scope_pkg;
endclass

class Empty #(
    type T = int
);
endclass

class Outer extends Base #(int);
  class WithExtends #(
      type T = scope_pkg::Item#(3)
  ) extends Empty #(int);
    int scope_pkg;
    T item;
    function int width();
      item = new;
      return $bits(item.v);
    endfunction
  endclass
  class NoExtends #(
      type T = scope_pkg::Item#(4)
  );
    int scope_pkg;
    T item;
    function int width();
      item = new;
      return $bits(item.v);
    endfunction
  endclass
  WithExtends #() with_extends;
  NoExtends #() no_extends;
  function int withWidth();
    with_extends = new;
    return with_extends.width();
  endfunction
  function int noWidth();
    no_extends = new;
    return no_extends.width();
  endfunction
endclass

module t;
  initial begin
    automatic Outer o = new;
    `checkd(o.withWidth(), 203);
    `checkd(o.noWidth(), 204);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
