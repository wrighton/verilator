// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  byte mem[8] = '{1, 2, 3, 4, 5, 6, 7, 8};
  byte dst[2];
  int idx = 2;

  initial begin
    `checks($sformatf("%p", mem[idx+:2]), "'{'h3, 'h4}");
    `checks($sformatf("%p", mem[idx-:2]), "'{'h2, 'h3}");
    dst = mem[idx+:2];
    `checkh(dst[0], 8'h3);
    `checkh(dst[1], 8'h4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
