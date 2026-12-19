// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of an interface net through the port of a module, one instance of which is
// bound to an interface instance inside another instance, so not found, with another driver of
// that interface instance from the top module: each driver keeps its own value
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  tri0 w;
endinterface

module A (
    ifc p,
    input logic e
);
  assign p.w = e ? 1'b1 : 1'bz;
endmodule

module W;
  ifc u5 ();
endmodule

module t;
  logic e1 = 0, e2 = 0, f = 0;
  ifc u1 ();
  W w ();
  A a1 (
      u1,
      e1
  );
  A a2 (
      w.u5,
      e2
  );
  assign w.u5.w = f ? 1'b1 : 1'bz;
  initial begin
    #1;
    `checkh(u1.w, 1'b0);
    `checkh(w.u5.w, 1'b0);
    e2 = 1;
    #1;
    `checkh(u1.w, 1'b0);
    `checkh(w.u5.w, 1'b1);
    e2 = 0;
    f = 1;
    #1;
    `checkh(u1.w, 1'b0);
    `checkh(w.u5.w, 1'b1);
    e1 = 1;
    f = 0;
    #1;
    `checkh(u1.w, 1'b1);
    `checkh(w.u5.w, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
