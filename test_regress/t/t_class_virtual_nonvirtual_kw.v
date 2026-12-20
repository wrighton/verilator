// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Methods overriding, without the virtual keyword, a method that overrides a virtual one, from
// two classes extending the same class, so both are virtual (IEEE 1800-2023 8.20)

class A;
  virtual function int f();
    return 1;
  endfunction
endclass

class B extends A;
  function int f();
    return 2;
  endfunction
endclass

class C extends B;
  function int f();
    return 3;
  endfunction
endclass

class D extends B;
  function int f();
    return 4;
  endfunction
endclass

module t;
  initial begin
    A a;
    B b;
    C c;
    D d;
    c = new;
    d = new;
    a = c;
    if (a.f() != 3) $stop;
    a = d;
    if (a.f() != 4) $stop;
    b = c;
    if (b.f() != 3) $stop;
    b = d;
    if (b.f() != 4) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
