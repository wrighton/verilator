// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int a;
  int b;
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
endmodule
