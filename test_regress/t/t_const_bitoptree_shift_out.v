// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  logic [6:0] u;
  // Inverted bits all shifted out of a term of an Xor
  logic x;
  logic [46:0] w;
  logic o1;
  assign x = ~u[6];
  assign w = 47'(x) >> 1'b1;
  assign o1 = u[3] ^ w[0];
  logic [46:0] w2;
  logic o2;
  assign w2 = 47'(x) >> 2'h2;
  assign o2 = u[3] ^ w2[0];
  logic y;
  logic [46:0] w3;
  logic o3;
  assign y = ~(u[6] ^ u[5]);
  assign w3 = 47'(y) >> 1'b1;
  assign o3 = u[3] ^ w3[0];
  // A reduction shifted out of a term of an Xor
  logic [39:0] e;
  logic [2:0] r0;
  logic r1;
  logic o5;
  assign r0 = 3'(^e) >> 1'b1;
  assign r1 = r0[2];
  assign o5 = u[3] ^ ~r1;
  // Some inverted bits still in range, so optimized
  logic [1:0] z;
  logic [46:0] w4;
  logic o4;
  assign z = ~u[6:5];
  assign w4 = 47'(z) >> 1'b1;
  assign o4 = u[3] ^ w4[0];

  initial begin
    for (int i = 0; i < 128; ++i) begin
      u = 7'(i);
      e = 40'(i) << 2;
      #1;
      `checkh(o1, u[3]);
      `checkh(o2, u[3]);
      `checkh(o3, u[3]);
      `checkh(o4, u[3] ^ ~u[6]);
      `checkh(o5, ~u[3]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
