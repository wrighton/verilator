// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A method overriding a nonvirtual one, with an abstract class between them implementing an
// interface class whose method of the name is virtual, so the method is virtual

interface class I;
  pure virtual function int f();
endclass

class C0;
  function int f();
    return 0;
  endfunction
endclass

virtual class C1 extends C0 implements I;
endclass

class C2 extends C1;
  function int f();
    return 2;
  endfunction
endclass

module t;
  C2 c2;
  C1 c1;
  I i;
  initial begin
    c2 = new;
    c1 = c2;
    i = c2;
    void'(c1.f());
    void'(i.f());
  end
endmodule
