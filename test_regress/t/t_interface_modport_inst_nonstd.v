// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class C;
  int v;
endclass

interface ifc;
  int a;
  int b;
  C obj;
  function automatic int f();
    return b;
  endfunction
  logic clk;
  if (1) begin : g
    int gv;
  end
  clocking cb @(posedge clk);
    input a;
  endclocking
  modport mp(input a, input obj);
  modport mp2(input b);
endinterface

// A modport only the connection of a port names, where another or none is expected
module TypedVif (
    ifc p
);
  virtual ifc v;
  virtual ifc.mp2 v2;
  initial begin
    v = p;
    v2 = p;
  end
endmodule

// An input port written, and items the modport does not list read, written and called
module TypedItems (
    ifc p
);
  int y;
  initial begin
    p.a = 3;
    p.obj = null;
    p.b = 4;
    y = p.b + p.f() + p.g.gv + p.cb.a;
  end
endmodule

module TypedLeaf (
    ifc.mp2 r
);
endmodule

module TypedFwd (
    ifc q
);
  TypedLeaf u (.r(q));
endmodule

module t;
  ifc i ();
  TypedVif uv (.p(i.mp));
  TypedFwd uf (.q(i.mp));
  TypedItems ui (.p(i.mp));
  initial ui.p.b = 5;
endmodule
