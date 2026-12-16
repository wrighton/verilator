// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int a;
  int b;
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
  modport mp(input a);
  modport mp2(input b);
endinterface

// A modport only the connection of a generic port names, where another or none is expected
module GenericVif (
    interface p
);
  virtual ifc v;
  virtual ifc.mp2 v2;
  initial begin
    v = p;
    v2 = p;
  end
endmodule

// An input port written, and items the modport does not list read, written and called
module GenericItems (
    interface p
);
  int y;
  initial begin
    p.a = 3;
    p.b = 4;
    y = p.b + p.f() + p.g.gv + p.cb.a;
  end
endmodule

module GenericLeaf (
    ifc.mp2 r
);
endmodule

module GenericFwd (
    interface q
);
  GenericLeaf u (.r(q));
endmodule

module t;
  ifc i ();
  GenericVif uv (.p(i.mp));
  GenericFwd uf (.q(i.mp));
  GenericItems ui (.p(i.mp));
  initial ui.p.b = 5;
endmodule
