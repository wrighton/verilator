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
  // A force whose value calls a function: evaluated again only when an operand changes (IEEE
  // 1800-2023 10.6), not when a variable the function reads does
  int cfg = 5;
  int calls = 0;
  function automatic logic [7:0] getcfg(input string name, input logic [7:0] dflt);
    ++calls;
    return name == "a" ? 8'(cfg) : dflt;
  endfunction
  logic [7:0] q = 0;
  logic [7:0] r = 0;
  logic [7:0] sel = 8'h11;
  logic clk = 0;
  always #1 clk = ~clk;
  initial begin
    #2;
    force q = getcfg("a", 8'h0);
    force r = getcfg("b", sel);
    #1;
    `checkh(q, 8'h05);
    `checkh(r, 8'h11);
    `checkh(calls, 2);
    cfg = 9;
    #4;
    `checkh(q, 8'h05);
    `checkh(calls, 2);
    sel = 8'h22;
    #1;
    `checkh(r, 8'h22);
    `checkh(q, 8'h05);
    `checkh(calls, 3);
    release q;
    release r;
    #1;
    `checkh(q, 8'h05);
    q = 8'h33;
    #1;
    `checkh(q, 8'h33);
    `checkh(calls, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
