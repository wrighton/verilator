// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=\"%s\" exp=\"%s\"\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // The index of a string written with an intra-assignment delay is the one after the delay,
  // and keeps its full value when wider than 32 bits (IEEE 1800-2023 6.16, 9.4.5)
  initial begin
    string str;
    logic [64:0] wide;
    str = "abc";
    wide = 65'd1;
    fork
      str[wide] = #2 "X";
      #1 wide = 65'h1_0000_0000;
    join
    `checks(str, "abc");
    wide = 65'h1_0000_0002;
    fork
      str[wide] = #2 "Y";
      #1 wide = 65'd2;
    join
    `checks(str, "abY");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
