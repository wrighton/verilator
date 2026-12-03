// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module leaf;
  logic v;
  task automatic poke();
  endtask
endmodule

module sink (
    input int a
);
endmodule

module dut #(
    parameter int CFG = 0
);
  int seen;
  if (CFG == 1) begin : g1
    leaf u_leaf ();
    // Bad: built, but the names do not exist
    initial begin
      nosuch.u_leaf.v = 1;
      seen = nosuch.u_leaf.v;
      nosuch.u_leaf.poke();
      seen = u_leaf.nosuchvar;
      u_leaf.nosuchtask();
    end
    sink u_sink (.a(nosuch.p));
  end
  // Bad: built once
  for (genvar i = 0; i < CFG; ++i) begin : g_loop
    initial nosuch_loop.x = 1;
  end
endmodule

module t;
  dut #(.CFG(0)) u_cfg0 ();
  dut #(.CFG(1)) u_cfg1 ();
endmodule
