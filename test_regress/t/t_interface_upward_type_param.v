// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

interface Ifc;
  int v;
endinterface

interface Box #(type T = logic);
  T x;
endinterface

// ifc is found upward, in the module instantiating Leaf, so Leaf is specialized per context;
// it passes its own typedef to the interface it instantiates
interface Leaf #(parameter int W = 2);
  typedef logic [W-1:0] T;
  Box #(.T(T)) box ();
  assign ifc.v = $bits(box.x);
endinterface

module Foo;
  Ifc ifc ();
  Leaf #(.W(3)) leaf ();
endmodule

module Bar;
  Ifc ifc ();
  Leaf #(.W(3)) leaf ();
endmodule

module Baz;
  Ifc ifc ();
  Leaf #(.W(5)) leaf ();
endmodule

module t;
  Foo foo ();
  Bar bar ();
  Baz baz ();
  initial begin
    #1;
    `checkd(foo.ifc.v, 3);
    `checkd(bar.ifc.v, 3);
    `checkd(baz.ifc.v, 5);
    `checkd($bits(foo.leaf.box.x), 3);
    `checkd($bits(baz.leaf.box.x), 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
