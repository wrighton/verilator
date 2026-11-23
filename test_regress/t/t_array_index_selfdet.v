// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An index expression is self-determined (IEEE 1800-2023 11.5.1), whatever the array's bounds,
// and an index out of bounds reads the default value and writes nothing (IEEE 1800-2023 7.4.5).
// Each element holds its index plus 1000.

module t;
  // verilator lint_off WIDTH
  int a0[0:511];
  int a5[5:516];
  int an[-300:300];
  bit [516:5][15:0] pk;

  initial begin
    foreach (a0[k]) a0[k] = k + 1000;
    foreach (a5[k]) a5[k] = k + 1000;
    foreach (an[k]) an[k] = k + 1000;
    foreach (pk[k]) pk[k] = 16'(k + 1000);
  end

  // Signed index: 8'hfc >> 1 is 8'h7e, 126; 8'hfc >>> 1 is -2; 8'hfc << 1 is -8
  initial begin
    automatic byte r = -4;
    #1;
    `checkd(a0[r >> 1], 1126);
    `checkd(a5[r >> 1], 1126);
    `checkd(an[r >> 1], 1126);
    `checkd(int'(pk[r >> 1]), 1126);
    `checkd(an[r >>> 1], 998);
    `checkd(a5[r >>> 1], 0);
    `checkd(an[r << 1], 992);
    `checkd(an[r], 996);
    `checkd(a5[r], 0);
    a5[r >> 1] = 7;
    `checkd(a5[126], 7);
    pk[r >> 1] = 16'd8;
    `checkd(int'(pk[126]), 8);
  end

  // Signed arithmetic: 8'sd100 + 8'sd100 is -56; 4'sb1110 + 4'sb1110 is -4; its square is 4
  initial begin
    automatic byte a = 100;
    automatic byte b = 100;
    automatic bit signed [3:0] s4 = -2;
    #2;
    `checkd(an[a + b], 944);
    `checkd(a5[a + b], 0);
    `checkd(an[s4 + s4], 996);
    `checkd(an[s4 * s4], 1004);
    an[a + b] = 9;
    `checkd(an[-56], 9);
    `checkd(an[200], 1200);
  end

  // Unsigned index: 8'h80 << 1 and 8'h80 + 8'h80 are 0; adding the 32-bit 1 is 129
  initial begin
    automatic bit [7:0] u = 8'h80;
    #3;
    `checkd(a0[u << 1], 1000);
    `checkd(a5[u << 1], 0);
    `checkd(an[u << 1], 1000);
    `checkd(a0[u >> 1], 1064);
    `checkd(a5[u >> 1], 1064);
    `checkd(a0[u + u], 1000);
    `checkd(a5[u + u], 0);
    `checkd(a5[u + 1], 1129);
    a5[u << 1] = 5;
    `checkd(a5[256], 1256);
  end

  // Wide index: not truncated to the bits addressing the array
  initial begin
    automatic bit [39:0] w = 40'h10_0000_0080;
    automatic longint lw = -3;
    #4;
    `checkd(a0[w], 0);
    `checkd(a5[w], 0);
    `checkd(a5[w >> 30], 1064);
    `checkd(an[w - 40'h10_0000_0000], 1128);
    `checkd(an[lw], 997);
    `checkd(an[lw >>> 1], 998);
    `checkd(an[lw >> 1], 0);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Zero-based and packed: a negative index, and a packed element below the range, read the
  // default value
  initial begin
    automatic byte r = -4;
    automatic byte a = 100;
    automatic byte b = 100;
    automatic bit [7:0] u = 8'h80;
    #4;
    `checkd(a0[r], 0);
    `checkd(a0[a + b], 0);
    `checkd(int'(pk[u << 1]), 0);
  end
  // verilator lint_on WIDTH
endmodule
