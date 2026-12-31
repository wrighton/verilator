// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Selects out of range at positions that fold to constants, of variables not read otherwise

module t;
  logic [99:0] v = '1;
  logic [7:0] arr[4] = '{8'hff, 8'hff, 8'hff, 8'hff};
  logic [2:0] i = 0;
  logic a = 0;
  bit [2:0] r;

  // 33'(i[0]) / 2 is 0
  always_comb begin
    if (a == v[33'(i[0])/2+33'd200]) r[0] = 1;
    else r[0] = 0;
  end
  always_comb begin
    if (a == v[33'(i[0])/2-33'd1]) r[1] = 1;
    else r[1] = 0;
  end
  always_comb begin
    if (a == arr[1][33'(i[0])/2+33'd8]) r[2] = 1;
    else r[2] = 0;
  end

  initial begin
    #1;
    `checkd(r, 3'b111);
    a = 1;
    i = 1;
    #1;
    `checkd(r, 3'b000);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
