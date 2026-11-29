// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Foo;
  rand int x;
endclass

typedef Foo foo_arr_t[2];

class Holder;
  foo_arr_t a;
  function foo_arr_t all();
    return a;
  endfunction
  function Foo pick(int n);
    return a[n];
  endfunction
  function Foo first();
    return a[0];
  endfunction
  function int own();
    return randomize(a[1].x);
  endfunction
endclass

module t;
  Foo foo = new;
  Holder h = new;
  int i;
  initial begin
    // Not an object a method returns
    i = Foo'(foo).randomize();
    i = h.all()[1].randomize();
    // A member of another object
    i = h.pick(0).randomize(h.pick(1).x);
    i = h.pick(0).randomize(h.first().x);
  end
endmodule
