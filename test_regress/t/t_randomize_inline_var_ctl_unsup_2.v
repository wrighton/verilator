// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2024 Antmicro
// SPDX-License-Identifier: CC0-1.0

class Foo;
  int x;
  function Foo self();
    return this;
  endfunction
  function int num();
    return 1;
  endfunction
endclass

task automatic atask();
endtask

module t;
  Foo foo = new;
  initial void'(Foo'(foo).randomize(x));
  initial void'(Foo'(foo).self().randomize(x));
  initial void'(foo.num().self().randomize(x));
  initial void'(foo.nosuch().randomize(x));
  initial void'(atask().randomize(x));
endmodule
