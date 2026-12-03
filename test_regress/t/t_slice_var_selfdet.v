// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The position of a slice is self-determined (IEEE 1800-2023 11.5.1), whatever the array's bounds,
// and a slice not entirely within the array reads the default value and writes nothing
// (IEEE 1800-2023 7.4.5). Each element holds its index plus 1000.

module t;
  int a0[0:511];
  int a5[5:516];
  int an[-300:300];
  int ad[516:5];

  initial begin
    foreach (a0[k]) a0[k] = k + 1000;
    foreach (a5[k]) a5[k] = k + 1000;
    foreach (an[k]) an[k] = k + 1000;
    foreach (ad[k]) ad[k] = k + 1000;
  end

  // Signed position: 8'hfc >> 1 is 126; 8'hfc >>> 1 is -2
  initial begin
    automatic byte r = -4;
    int s[2];
    #1;
    s = a5[r >> 1 +: 2];
    `checkd(s[0], 1126);
    `checkd(s[1], 1127);
    s = ad[r >> 1 +: 2];
    `checkd(s[0], 1127);
    `checkd(s[1], 1126);
    s = an[r >>> 1 +: 2];
    `checkd(s[0], 998);
    `checkd(s[1], 999);
    s = an[r >>> 1 -: 2];
    `checkd(s[0], 997);
    `checkd(s[1], 998);
    s = a5[r >>> 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = an[r +: 2];
    `checkd(s[0], 996);
    `checkd(s[1], 997);
    s = a0[r +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    a5[r >> 1 +: 2] = '{7, 8};
    `checkd(a5[126], 7);
    `checkd(a5[127], 8);
  end

  // Signed arithmetic: 8'sd100 + 8'sd100 is -56
  initial begin
    automatic byte a = 100;
    automatic byte b = 100;
    int s[2];
    #2;
    s = an[a + b +: 2];
    `checkd(s[0], 944);
    `checkd(s[1], 945);
    s = a5[a + b +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    an[a + b +: 2] = '{9, 10};
    `checkd(an[-56], 9);
    `checkd(an[-55], 10);
    `checkd(an[200], 1200);
    `checkd(an[201], 1201);
  end

  // Unsigned position: 8'h80 << 1 is 0; adding the 32-bit 1 is 129
  initial begin
    automatic bit [7:0] u = 8'h80;
    int s[2];
    #3;
    s = a5[u << 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = a0[u << 1 +: 2];
    `checkd(s[0], 1000);
    `checkd(s[1], 1001);
    s = a5[u >> 1 +: 2];
    `checkd(s[0], 1064);
    `checkd(s[1], 1065);
    s = a5[u + 1 +: 2];
    `checkd(s[0], 1129);
    `checkd(s[1], 1130);
    a5[u << 1 +: 2] = '{5, 6};
    `checkd(a5[256], 1256);
    `checkd(a5[257], 1257);
  end

  // Wide position
  initial begin
    automatic longint lw = -3;
    automatic bit [39:0] w = 40'h10_0000_0080;
    int s[2];
    #4;
    s = an[lw +: 2];
    `checkd(s[0], 997);
    `checkd(s[1], 998);
    s = an[lw >>> 1 +: 2];
    `checkd(s[0], 998);
    `checkd(s[1], 999);
    s = an[lw >> 1 +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    s = a5[w >> 30 +: 2];
    `checkd(s[0], 1064);
    `checkd(s[1], 1065);
    s = a5[w +: 2];
    `checkd(s[0], 0);
    `checkd(s[1], 0);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
