// DESCRIPTION: Verilator: Writes of input-only modport members by new and by a clocking block
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Obj;
endclass

interface ifc;
  logic signal;
  Obj h;
  modport master(input signal, input h);
endinterface

module sub (
    input logic clk,
    ifc.master m
);
  initial m.h = new;  // <--- Error: input-only

  // A clocking block output whose target is an input-only modport member
  clocking cb @(posedge clk);
    output w = m.signal;  // <--- Error: input-only
  endclocking
endmodule

module t (
    input logic clk
);
  ifc i ();
  sub u_sub (
      .clk(clk),
      .m(i)
  );
endmodule
