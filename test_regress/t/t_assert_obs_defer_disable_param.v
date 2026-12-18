// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A disable from another module of the block of one specialization of a module drops the
// deferred assertion reports pending there only (IEEE 1800-2023 16.4.4)

module sub #(
    parameter int P = 0
);
  int n = 0;
  function automatic void r();
    ++n;
  endfunction
  logic x = 1'b1;
  always @(x) begin : victim
    assert #0 (x)
    else r();
  end
endmodule

module t;
  logic k = 1'b0;
  sub #(1) u_a ();
  sub #(2) u_b ();
  sub #(2) u_c ();
  always @(k) if (k) disable u_a.victim;
  initial begin
    #1 u_a.x = 1'b0;
    u_b.x = 1'b0;
    u_c.x = 1'b0;
    k <= 1'b1;
    #1;
    if (u_a.n != 0 || u_b.n != 1 || u_c.n != 1) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
