// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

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
    `checkd(u_a.n, 0);
    `checkd(u_b.n, 1);
    `checkd(u_c.n, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
