// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A stream of a fixed-size unpacked array assigned to a slice of many elements, many times: the
// array is packed once for each assignment, not once for each element written (the .py checks the
// count of sources read once)
module t;
  byte unsigned a[0:8191];
  byte unsigned row[0:4095];
  longint unsigned s;
  int bad;
  int i;

  initial begin
    foreach (row[k]) row[k] = 8'(k * 3);
    s = 0;
    for (int n = 0; n < 2000; n++) begin
      i = n % 64;
      a[i+:4096] = {>>{row}};
      s += 64'(a[i+100]);
    end
    `checkd(s, 64'd88000);
    bad = 0;
    for (int k = 0; k < 4096; ++k) if (a[i+k] != row[k]) bad = bad + 1;
    `checkd(bad, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
