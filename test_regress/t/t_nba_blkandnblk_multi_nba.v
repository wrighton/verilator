// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Two blocking writers of overlapping bits of 'v', and a nonblocking write of v[0]. A procedure
// under '@(...)' runs only when its own event fires (IEEE 1800-2023 9.4.2): changing 'a' runs
// only the first writer, so v[7:4] then comes from 'a', not from 'b'.
module t;
  logic [7:0] v = 8'h00;
  logic [7:0] a = 8'h00;
  logic [7:0] b = 8'h00;

  always @(a) v = a;
  always @(b) v[7:4] = b[3:0];

  initial begin
    #1;
    b = 8'h05;
    #1;
    if (v !== 8'h50) $fatal(1, "step 1: got %h, expected 50", v);
    a = 8'h0f;
    #1;
    if (v !== 8'h0f) $fatal(1, "step 2: got %h, expected 0f", v);
    v[0] <= 1'b0;
    #1;
    if (v !== 8'h0e) $fatal(1, "step 3: got %h, expected 0e", v);
    $info("PASSED");
    $finish;
  end
endmodule
