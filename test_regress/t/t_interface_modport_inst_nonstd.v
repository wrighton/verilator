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
endmodule
