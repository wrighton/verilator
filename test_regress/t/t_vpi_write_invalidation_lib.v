// DESCRIPTION: Verilator: Readers of public read-write variables in hierarchical blocks under
// -fvpi-write-invalidation give the same results as without the option (the test drivers compare
// both runs with one golden file), including in a block reusing the results of its combinational
// update
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    input clk,
    input int a,
    output int o1,
    output int o2,
    output int o3,
    output int o4
);
  lib_a u_a (
      .clk,
      .a,
      .o1,
      .o2,
      .o3
  );
  lib_b u_b (
      .a,
      .o4
  );
endmodule

// A block whose outputs depend on its inputs, its clock and its variables alone
module lib_a (
    input clk,
    input int a,
    output int o1,
    output int o2,
    output int o3
);
  /*verilator hier_block*/
  // Written only through the VPI, read only by logic computing a value
  int pb  /*verilator public_flat_rw*/ = 3;
  assign o1 = pb + a;

  // Written only through the VPI, feeding logic that writes a variable C++ code may write
  int pa  /*verilator public_flat_rw*/ = 2;
  int w1;
  int w2;
  always_comb begin
    w1 = a + pa;
    w2 = a * 2;
    if (a == 7) w2 = w1;
  end
  // verilator lint_off UNOPTPUBLIC
  int pc  /*verilator public*/  /*verilator public_flat_rw*/;
  // verilator lint_on UNOPTPUBLIC
  assign pc = w1 + w2;
  assign o2 = pc;

  int cnt = 0;
  always_ff @(posedge clk) cnt <= cnt + 1;
  assign o3 = cnt;
endmodule

// A block keeping state in logic reading a variable written only through the VPI
module lib_b (
    input int a,
    output int o4
);
  /*verilator hier_block*/
  int pq  /*verilator public_flat_rw*/ = 0;
  int lat;
  int q = 32'h100;
  always_latch begin
    q[0] = pq[0];
    if (pq > 0) lat = q;
  end
  assign o4 = lat + a;
endmodule
