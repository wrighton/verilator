// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t;
  logic [11:0] cnt = 12'h123;
  logic [3:0] k = 4'h9;
  wire [11:0] x = cnt;
  // Many continuous reads of all of 'x'
  wire [11:0] whole[80];
  for (genvar i = 0; i < 80; ++i) begin : g_whole
    assign whole[i] = x;
  end
  // Read bits of 'x' that no force, or only the force not reading them, supplies, so not after
  // the force reading them
  wire [3:0] z0;
  wire [3:0] z;
  assign z0 = x[7:4];
  assign z = x[11:8];

  initial begin
    force x[3:0] = z;
    force x[11:8] = k;
    #1;
    `checkh(x, 12'h929);
    `checkh(whole[79], 12'h929);
    `checkh(z0, 4'h2);
    cnt = 12'h5a6;
    k = 4'h3;
    #1;
    `checkh(x, 12'h3a3);
    `checkh(whole[0], 12'h3a3);
    `checkh(z0, 4'ha);
    `checkh(z, 4'h3);
    release x[3:0];
    release x[11:8];
    #1;
    `checkh(x, 12'h5a6);
    `checkh(whole[40], 12'h5a6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
