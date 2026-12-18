// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, an open input port that only a hierarchical reference
// drives, whose instance does not know whether it is driven

interface port_if (
    inout wire [3:0] p
);
endinterface

module fed (
    input wire [3:0] a
);
endmodule

module t;
  logic on = 1;
  wire [3:0] n;
  port_if i (.p(n));
  assign n = on ? 4'h5 : 4'bz;
  initial force i.p = 4'hc;

  fed u_connected (.a(n));
  fed u_open (.a());
  assign u_open.a = on ? 4'h6 : 4'bz;

  initial begin
    #1;
    if (u_open.a !== 4'h6) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
