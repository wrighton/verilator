// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Interface classes extending each other, implemented by a class whose method overrides one of a
// class it extends

typedef interface class IB;

interface class IA extends IB;
  pure virtual function int f();
endclass

interface class IB extends IA;
  pure virtual function int f();
endclass

class C0;
  virtual function int f();
    return 0;
  endfunction
endclass

class C1 extends C0 implements IA;
  virtual function int f();
    return 1;
  endfunction
endclass

module t;
  C1 c = new;
endmodule
